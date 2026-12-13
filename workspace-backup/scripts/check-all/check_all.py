#!/usr/bin/env python3
"""check-all — ONE command that runs every local pre-push check for a PR.

Checks, in order:
  0. resolve target  — PR -> head/base/changed files (GitHub API).
  1. tree verify     — the local Postgres pilot tree must equal the target
                       head's tree (supabase/migrations, supabase/tests,
                       .github/workflows/ci.yml). Files the PR changed are
                       synced from the head (the head is authoritative);
                       a file the PR did NOT change that differs from base
                       is TAMPERED -> FAIL, refuse. (Pilot condition 1:
                       SHA-verify every file against the target head.)
                       The pgTAP file order is regenerated from the head's
                       ci.yml before the pilot runs.
  2. scans           — the consolidated scan suite (DT-19(c)):
                       run_all_scans.py --pr N --package {local,head}.
                       PASS iff its TOTAL FAIL == 0.
  3. pilot           — local Postgres (DT-19(a)): reset_db.sh &&
                       run_migrations.sh && run_pgtap.sh. PASS iff all
                       three exit 0 (run_pgtap.sh exits 1 on any "not ok").
  4. dart format     — `dart format --output=none --set-exit-if-changed`
                       on the PR's changed .dart files. SKIPPED when the PR
                       changes no Dart files.
  5. flutter analyze — only when the PR changes Dart files AND a local
                       repo checkout is available (--repo-root, or
                       CHECK_ALL_REPO_ROOT). SKIPPED otherwise (CI is the
                       authority for analyze; a checkout with fetched
                       dependencies is required to run it locally).

Exit 0 iff no check FAILs (SKIPPED is not a failure). A Markdown +
JSON summary is written to runs/pr<PR>-<head7>-<stamp>/.

Usage:
  python3 check_all.py --pr 611 [--head SHA] [--package {local,head}]
      [--strict] [--skip-pilot] [--skip-dart] [--out-dir DIR]
      [--repo-root PATH]
  --strict: refuse on ANY pilot-tree mismatch (no sync). Default: sync
      only files the PR changed, refuse on tampered files.
  --head: test this exact head sha instead of the PR's current head.
      (The scan suite always tests the PR head; if --head differs, the
      summary says so explicitly.)
CI stays the authority: a green local run is necessary, never
sufficient, for CI green. Nothing here merges, opens a PR, or touches
prod.
"""
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import time
from datetime import datetime

sys.path.insert(0, '/home/hatch/workspace/delwaqty-scan-suite/scans')
import scanlib  # noqa: E402

CHECK_ALL = os.path.dirname(os.path.abspath(__file__))
SCAN_SUITE = '/home/hatch/workspace/delwaqty-scan-suite'
PILOT = '/home/hatch/workspace/pg-pilot'
PILOT_MIG = os.path.join(PILOT, 'supabase', 'migrations')
PILOT_TESTS = os.path.join(PILOT, 'supabase', 'tests')
PILOT_CI = os.path.join(PILOT, 'supabase', 'ci.yml')
PILOT_ORDER = os.path.join(PILOT, 'logs', 'test_order.json')
DART = '/home/hatch/flutter-3.50.1/bin/dart'
FLUTTER = '/home/hatch/flutter-3.50.1/bin/flutter'
REPO = 'delwaqtyapp/delwaqty'

# Pilot-tree paths that are verified (relative to the pilot supabase/ root).
VERIFY_PREFIXES = ('supabase/migrations/', 'supabase/tests/')


def blobsha(data: bytes) -> str:
    return hashlib.sha1(b'blob %d\0' % len(data) + data).hexdigest()


def fetch_blob(sha: str) -> bytes:
    import base64
    d = scanlib.gh(f'/repos/{REPO}/git/blobs/{sha}')
    return base64.b64decode(''.join(d['content'].split()))


def fetch_file_at_ref(repo_path: str, ref: str) -> bytes:
    import base64
    d = scanlib.gh(f'/repos/{REPO}/contents/{repo_path}?ref={ref}')
    assert d.get('encoding') == 'base64' and 'content' in d, \
        f'bad payload for {repo_path}@{ref[:7]}: {str(d)[:200]}'
    return base64.b64decode(''.join(d['content'].split()))


def git_tree(sha: str) -> dict:
    """path -> blob sha for a commit (recursive, blobs only)."""
    t = scanlib.gh(f'/repos/{REPO}/git/trees/{sha}?recursive=1')
    assert not t.get('truncated'), f'tree truncated for {sha[:7]}'
    return {e['path']: e['sha'] for e in t['tree'] if e['type'] == 'blob'}


def pr_files(pr: int) -> list:
    out = []
    page = 1
    while True:
        batch = scanlib.gh(
            f'/repos/{REPO}/pulls/{pr}/files?per_page=100&page={page}')
        out.extend(batch)
        if len(batch) < 100:
            break
        page += 1
    return out


def run(cmd, cwd=None, env=None, timeout=900):
    t0 = time.time()
    try:
        r = subprocess.run(cmd, cwd=cwd, env=env, capture_output=True,
                           text=True, timeout=timeout)
        return r.returncode, r.stdout, r.stderr, time.time() - t0
    except subprocess.TimeoutExpired as e:
        out = (e.stdout or b'').decode() if isinstance(e.stdout, bytes) \
            else (e.stdout or '')
        err = (e.stderr or b'').decode() if isinstance(e.stderr, bytes) \
            else (e.stderr or '')
        return -1, out, err + f'\nTIMEOUT after {timeout}s', time.time() - t0


def parse_args(argv):
    c = {'pr': None, 'head': None, 'package': 'head', 'strict': False,
         'skip_pilot': False, 'skip_dart': False, 'out_dir': None,
         'repo_root': os.environ.get('CHECK_ALL_REPO_ROOT')}
    i = 0
    while i < len(argv):
        a = argv[i]
        if a == '--pr':
            i += 1; c['pr'] = int(argv[i])
        elif a == '--head':
            i += 1; c['head'] = argv[i]
        elif a == '--package':
            i += 1; c['package'] = argv[i]
        elif a == '--strict':
            c['strict'] = True
        elif a == '--skip-pilot':
            c['skip_pilot'] = True
        elif a == '--skip-dart':
            c['skip_dart'] = True
        elif a == '--out-dir':
            i += 1; c['out_dir'] = argv[i]
        elif a == '--repo-root':
            i += 1; c['repo_root'] = argv[i]
        else:
            print(f'unknown argument: {a}', file=sys.stderr)
            sys.exit(2)
        i += 1
    if c['pr'] is None:
        print('--pr N is required', file=sys.stderr)
        sys.exit(2)
    if c['package'] not in ('local', 'head'):
        print('--package must be local or head', file=sys.stderr)
        sys.exit(2)
    return c


def main():
    ctx = parse_args(sys.argv[1:])
    t_start = time.time()
    stamp = datetime.now().strftime('%Y%m%d-%H%M%S')
    results = []  # {check, status, duration_s, detail}

    def record(check, status, dur, detail=''):
        results.append({'check': check, 'status': status,
                        'duration_s': round(dur, 1), 'detail': detail})
        print(f'[{status}] {check} ({dur:.1f}s)'
              + (f' — {detail}' if detail else ''))

    # ---- 0. resolve target --------------------------------------------
    t0 = time.time()
    pr = scanlib.gh(f'/repos/{REPO}/pulls/{ctx["pr"]}')
    pr_head = pr['head']['sha']
    base = pr['base']['sha']
    head = ctx['head'] or pr_head
    head_note = '' if head == pr_head else \
        f'WARNING: --head {head[:7]} != PR head {pr_head[:7]}; scans test ' \
        f'the PR head, pilot/tree test --head'
    files = pr_files(ctx['pr'])
    changed = [f['filename'] for f in files]
    dart_files = [f for f in changed if f.endswith('.dart')]
    record('resolve-target', 'PASS', time.time() - t0,
           f"PR #{ctx['pr']}: head {head[:7]}, base {base[:7]}, "
           f"mergeable={pr.get('mergeable')}, {len(changed)} changed files, "
           f"{len(dart_files)} Dart" + (f'. {head_note}' if head_note else ''))
    print(f'  changed: {", ".join(changed)}')

    out_dir = ctx['out_dir'] or os.path.join(
        CHECK_ALL, 'runs', f"pr{ctx['pr']}-{head[:7]}-{stamp}")
    os.makedirs(out_dir, exist_ok=True)
    tmpdir = os.path.join(out_dir, 'tmp')
    os.makedirs(tmpdir, exist_ok=True)
    env = dict(os.environ)
    env['TMPDIR'] = tmpdir  # /tmp is a 512M tmpfs — keep scratch on disk

    # ---- 1. tree verify (+ sync) ---------------------------------------
    t0 = time.time()
    head_tree = git_tree(head)
    base_tree = git_tree(base)
    local_files = {}  # pilot-relative path -> (full path, blob sha)
    for root, _, names in os.walk(PILOT_MIG):
        for n in names:
            if n.endswith('.sql'):
                p = os.path.join(root, n)
                local_files['supabase/migrations/' +
                            os.path.relpath(p, PILOT_MIG)] = p
    for root, _, names in os.walk(PILOT_TESTS):
        for n in names:
            if n.endswith('.sql'):
                p = os.path.join(root, n)
                local_files['supabase/tests/' +
                            os.path.relpath(p, PILOT_TESTS)] = p
    local_files['.github/workflows/ci.yml'] = PILOT_CI
    synced, tampered, missing = [], [], []
    for rel, full in sorted(local_files.items()):
        if not os.path.exists(full):
            missing.append(rel)
            continue
        data = open(full, 'rb').read()
        local_sha = blobsha(data)
        h, b = head_tree.get(rel), base_tree.get(rel)
        if h is None and b is None:
            tampered.append(f'{rel} (orphan: in neither head nor base tree)')
            continue
        expected = h if (h is not None and h != b) else (h or b)
        if local_sha == expected:
            continue
        pr_changed = h is not None and h != b
        if pr_changed and not ctx['strict']:
            new_data = fetch_blob(h)
            assert blobsha(new_data) == h, f'blob mismatch fetching {rel}'
            with open(full, 'wb') as f:
                f.write(new_data)
            synced.append(rel)
        else:
            tampered.append(f'{rel} (local {local_sha[:7]} != '
                            f'expected {expected[:7]}'
                            f'{" — PR did not change it" if not pr_changed else " — strict mode"})')
    # PR-added files missing from the pilot tree
    for rel, h in sorted(head_tree.items()):
        if not (rel.startswith(VERIFY_PREFIXES)
                or rel == '.github/workflows/ci.yml'):
            continue
        if rel == '.github/workflows/ci.yml':
            continue  # handled above as PILOT_CI
        if rel not in local_files:
            if ctx['strict']:
                tampered.append(f'{rel} (missing from pilot tree — strict)')
                continue
            dest = os.path.join(PILOT, rel)
            os.makedirs(os.path.dirname(dest), exist_ok=True)
            data = fetch_blob(h)
            assert blobsha(data) == h
            with open(dest, 'wb') as f:
                f.write(data)
            synced.append(rel + ' (new)')
    # re-verify after sync
    for rel, full in sorted(local_files.items()):
        if rel in [s.split(' (')[0] for s in synced]:
            data = open(full, 'rb').read()
            h, b = head_tree.get(rel), base_tree.get(rel)
            expected = h if (h is not None and h != b) else (h or b)
            if blobsha(data) != expected:
                tampered.append(f'{rel} (sync failed to converge)')
    verify_detail = {
        'head': head, 'base': base, 'files_checked': len(local_files),
        'synced': synced, 'tampered': tampered, 'missing': missing,
    }
    with open(os.path.join(out_dir, 'verify.json'), 'w') as f:
        json.dump(verify_detail, f, indent=1)
    if tampered or missing:
        record('tree-verify', 'FAIL', time.time() - t0,
               f"{len(tampered)} tampered/missing, {len(synced)} synced; "
               f"refusing — see verify.json")
        for t in tampered + missing:
            print(f'  !! {t}')
        return finish(ctx, results, out_dir, t_start, head, base)
    record('tree-verify', 'PASS', time.time() - t0,
           f"{len(local_files)} files == head tree; synced {len(synced)}: "
           + (', '.join(synced) if synced else 'none needed'))
    for s in synced:
        print(f'  synced: {s}')

    # regenerate the pgTAP file order from the head's ci.yml
    t0 = time.time()
    ci_yml = fetch_file_at_ref('.github/workflows/ci.yml', head).decode()
    order = re.findall(r'^\s*-\s*f\s+(supabase/tests/\S+\.sql)',
                       ci_yml, re.M)
    assert order, 'no -f supabase/tests/ lines in head ci.yml'
    assert order[0].endswith('supabase_test_helpers_0_0_6.sql'), \
        f'unexpected first test file: {order[0]}'
    if os.path.exists(PILOT_ORDER):
        shutil.copy(PILOT_ORDER, PILOT_ORDER + '.bak')
    with open(PILOT_ORDER, 'w') as f:
        json.dump(order, f, indent=1)
    record('test-order', 'PASS', time.time() - t0,
           f'{len(order)} test files from head ci.yml '
           f'(749 at position {order.index("supabase/tests/749_settlement_fix_test.sql") + 1 if "supabase/tests/749_settlement_fix_test.sql" in order else "n/a"})')

    # ---- 2. scans -------------------------------------------------------
    t0 = time.time()
    scans_dir = os.path.join(out_dir, 'scans')
    os.makedirs(scans_dir, exist_ok=True)
    rc, out, err, dur = run(
        ['python3', os.path.join(SCAN_SUITE, 'run_all_scans.py'),
         '--pr', str(ctx['pr']), '--package', ctx['package'],
         '--out-dir', scans_dir],
        env=env, timeout=900)
    m = re.search(r'TOTAL FAIL: (\d+)', out)
    total_fail = int(m.group(1)) if m else None
    if rc == 0 and total_fail == 0:
        record('scans', 'PASS', dur, 'TOTAL FAIL: 0')
    else:
        detail = (f'rc={rc}, TOTAL FAIL={total_fail}'
                  if total_fail is not None else f'rc={rc}, no TOTAL FAIL line')
        for line in out.splitlines():
            if 'ABORT' in line:
                detail += f'; {line}'
        record('scans', 'FAIL', dur, detail)
    print('  --- scans tail ---')
    print('\n'.join(out.splitlines()[-4:]))

    # ---- 3. pilot -------------------------------------------------------
    pilot_dir = os.path.join(out_dir, 'pilot')
    os.makedirs(pilot_dir, exist_ok=True)
    if ctx['skip_pilot']:
        record('pilot', 'SKIPPED', 0, '--skip-pilot')
    else:
        t0 = time.time()
        pilot_ok = True
        pilot_notes = []
        for step, script, timeout in (
                ('reset', 'reset_db.sh', 300),
                ('migrate', 'run_migrations.sh', 600),
                ('pgtap', 'run_pgtap.sh', 600)):
            rc, out, err, dur = run(
                ['bash', os.path.join(PILOT, 'scripts', script)],
                cwd=os.path.join(PILOT, 'scripts'), env=env, timeout=timeout)
            print(f'  --- pilot/{step} rc={rc} ({dur:.1f}s) ---')
            print('\n'.join((out + err).splitlines()[-6:]))
            if rc != 0:
                pilot_ok = False
                pilot_notes.append(f'{step} rc={rc}')
                break
            pilot_notes.append(f'{step} ok ({dur:.0f}s)')
        # copy the pilot logs into the run dir (self-contained artifact)
        for name in ('migrate.log', 'pgtap.log'):
            src = os.path.join(PILOT, 'logs', name)
            if os.path.exists(src):
                shutil.copy(src, os.path.join(pilot_dir, name))
        shutil.copy(PILOT_ORDER, os.path.join(pilot_dir, 'test_order.json'))
        not_ok = 0
        ok_count = 0
        pgtap_log = os.path.join(PILOT, 'logs', 'pgtap.log')
        if os.path.exists(pgtap_log):
            text = open(pgtap_log, errors='replace').read()
            # assertion lines only (" ok N - ..."); bare "ok" lines are
            # per-file/plan summaries and are not assertions.
            ok_count = len(re.findall(r'^[ \t]*ok [0-9]+ - ', text, re.M))
            not_ok = len(re.findall(
                r'^[ \t]*not ok [0-9]+ - ', text, re.M))
        record('pilot', 'PASS' if pilot_ok else 'FAIL', time.time() - t0,
               '; '.join(pilot_notes) +
               f'; pgtap ok={ok_count} not-ok-lines={not_ok}')

    # ---- 4. dart format --------------------------------------------------
    dart_dir = os.path.join(out_dir, 'dart')
    if ctx['skip_dart']:
        record('dart-format', 'SKIPPED', 0, '--skip-dart')
        record('flutter-analyze', 'SKIPPED', 0, '--skip-dart')
    elif not dart_files:
        record('dart-format', 'SKIPPED', 0, 'no Dart files changed on the PR')
        record('flutter-analyze', 'SKIPPED', 0,
               'no Dart files changed on the PR')
    else:
        t0 = time.time()
        os.makedirs(dart_dir, exist_ok=True)
        fetched = []
        for rel in dart_files:
            dest = os.path.join(dart_dir, os.path.basename(rel))
            data = fetch_file_at_ref(rel, head)
            with open(dest, 'wb') as f:
                f.write(data)
            fetched.append(dest)
        if not os.path.exists(DART):
            record('dart-format', 'SKIPPED', time.time() - t0,
                   f'dart binary not found at {DART}')
            record('flutter-analyze', 'SKIPPED', 0, 'dart binary not found')
        else:
            rc, out, err, dur = run(
                [DART, 'format', '--output=none', '--set-exit-if-changed']
                + fetched, env=env, timeout=300)
            if rc == 0:
                record('dart-format', 'PASS', dur,
                       f'{len(fetched)} changed Dart files formatted')
            else:
                bad = (out + err).strip().splitlines()[-3:]
                record('dart-format', 'FAIL', dur, '; '.join(bad))
            # ---- 5. flutter analyze -------------------------------------
            t0 = time.time()
            root = ctx['repo_root']
            if not root or not os.path.isfile(os.path.join(root, 'pubspec.yaml')):
                record('flutter-analyze', 'SKIPPED', 0,
                       'no local repo checkout (--repo-root or '
                       'CHECK_ALL_REPO_ROOT) — covered by CI')
            elif not os.path.isfile(os.path.join(
                    root, '.dart_tool', 'package_config.json')):
                record('flutter-analyze', 'SKIPPED', 0,
                       'checkout dependencies not fetched '
                       '(no .dart_tool/package_config.json) — run '
                       '`flutter pub get` in the checkout, or rely on CI')
            else:
                rc, out, err, dur = run(
                    [FLUTTER, 'analyze'], cwd=root, env=env, timeout=600)
                tail = '\n'.join((out + err).splitlines()[-8:])
                if rc == 0:
                    record('flutter-analyze', 'PASS', dur, 'no issues')
                else:
                    record('flutter-analyze', 'FAIL', dur, tail)

    return finish(ctx, results, out_dir, t_start, head, base)


def finish(ctx, results, out_dir, t_start, head, base):
    total = time.time() - t_start
    fails = [r for r in results if r['status'] == 'FAIL']
    verdict = 'PASS' if not fails else 'FAIL'
    summary = {
        'tool': 'delwaqty-check-all (check_all.py)',
        'generated_at': datetime.now().isoformat(timespec='seconds'),
        'pr': ctx['pr'], 'head': head, 'base': base,
        'package': ctx['package'], 'verdict': verdict,
        'duration_s': round(total, 1), 'checks': results,
    }
    with open(os.path.join(out_dir, 'summary.json'), 'w') as f:
        json.dump(summary, f, indent=1)
    md = [f'# check-all — PR #{ctx["pr"]} (head `{head[:7]}`, '
          f'base `{base[:7]}`)\n',
          f'\n**Verdict: {verdict}** — {len(fails)} FAIL, '
          f'{len(results) - len(fails)} PASS/SKIPPED — '
          f'{total:.0f}s total\n',
          f'Generated: {summary["generated_at"]} | package: '
          f'{ctx["package"]}\n',
          '\n| Check | Status | Time | Detail |\n',
          '|---|---|---|---|\n']
    for r in results:
        md.append(f'| {r["check"]} | {r["status"]} | {r["duration_s"]}s | '
                  f'{r["detail"]} |\n')
    md.append('\nCI stays the authority: a green local run is necessary, '
              'never sufficient, for CI green.\n')
    with open(os.path.join(out_dir, 'SUMMARY.md'), 'w') as f:
        f.write(''.join(md))
    print(f'\n== VERDICT: {verdict} ({len(fails)} FAIL) in {total:.0f}s ==')
    print(f'summary: {out_dir}/SUMMARY.md (+ summary.json)')
    sys.exit(0 if verdict == 'PASS' else 1)


if __name__ == '__main__':
    main()
