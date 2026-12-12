#!/usr/bin/env python3
"""ONE entry point for the delwaqty scan suite (DT-19(c) consolidation).

Runs all 22 scans (LESSON-010..031 + 038) over the 749 package, parses each
scan's FAIL count from its stdout — the runner is the single pass/fail
authority, because several scans always exit 0 — and writes a report
artifact (Markdown + JSON) that Gate 1 can attach to PR #611.

Package identity: by default the LOCAL build package
(~/workspace/delwaqty-settlement-fix/build + the 5 updated test files)
is scanned — that is the newest work. The runner records the local blob
shas AND the PR head sha, and flags in the report when the local SQL /
rollback differ from the PR head (unpushed work). Use --package head to
scan the PR head's files instead (fetched into live/package/).

Startup check: the live master sha must equal the cached master-tree
sha (reanchor-611-r10/trees/master_tree_full.json). If master moved, the
runner fails fast with a clear message instead of scanning stale files.

Usage: python3 run_all_scans.py [--sql PATH] [--test PATH]
         [--rollback PATH] [--updated PATH ...] [--pr N]
         [--package {local,head}] [--out-dir DIR]
         [--only LESSON[,LESSON...]] [--refresh]
Exit 0 iff TOTAL FAIL == 0 (and no scan crashed).
"""
import ast
import base64
import hashlib
import json
import os
import re
import subprocess
import sys
import time
from datetime import datetime

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)),
                                'scans'))
import scanlib  # noqa: E402

SUITE = os.path.dirname(os.path.abspath(__file__))
SCANS_DIR = os.path.join(SUITE, 'scans')
BUILD = '/home/hatch/workspace/delwaqty-settlement-fix/build'
UPD_DEFAULT = [
    '/home/hatch/workspace/reanchor-611-r8/updated/533_merchant_commission_wallet_test.sql',
    '/home/hatch/workspace/reanchor-611-r8/updated/604_platform_top_vulns_test.sql',
    '/home/hatch/workspace/reanchor-611-r9/updated/708_cash_settlement_after_collection_test.sql',
    '/home/hatch/workspace/reanchor-611-r9/updated/395_platform_credit_test.sql',
    '/home/hatch/workspace/reanchor-611-r9/updated/settlement_system_regression.sql',
]
TREE_JSON = '/home/hatch/workspace/reanchor-611-r10/trees/master_tree_full.json'
MIG_DIR = '/home/hatch/workspace/reanchor-611-r10/live/migrations'
TESTS_CACHE = os.path.join(SUITE, 'live', 'tests')
PACKAGE_DIR = os.path.join(SUITE, 'live', 'package')
ALLOWLIST = os.path.join(SUITE, 'manifests', '015-unaffected.json')
FIXTURE_ROOT = '/home/hatch/workspace/reanchor-611-r10'
PR_DEFAULT = 611


def blobsha(path):
    d = open(path, 'rb').read()
    return hashlib.sha1(b'blob %d\0' % len(d) + d).hexdigest()


def fetch_blob(sha, dest):
    if os.path.exists(dest):
        return dest
    d = scanlib.gh(f'/repos/{scanlib.REPO}/git/blobs/{sha}')
    with open(dest, 'wb') as f:
        f.write(base64.b64decode(d['content']))
    return dest


# ---------------------------------------------------------------- scans
# Each entry: (lesson, name, script, argv_fn, fail_parser, exits_nonzero)
# argv_fn(ctx) -> [argv...]; fail_parser(stdout, rc) -> (fails, notes)
# exits_nonzero: True if the scan itself exits 1 on FAIL (so a non-zero
# rc with a parsed FAIL count is expected, not a crash).
def _total_fail(out, rc):
    m = re.search(r'TOTAL FAIL: (\d+)', out)
    return (int(m.group(1)), '') if m else (None, 'no TOTAL FAIL line')


def _fwdref(out, rc):
    m = re.search(r'LESSON-011 (?:forward-reference )?FAILs: (.*)', out)
    if not m:
        return None, 'no LESSON-011 FAILs line'
    v = m.group(1).strip()
    if v == '0':
        return 0, ''
    try:
        return len(ast.literal_eval(v)), ''
    except Exception:
        return None, f'unparsable FAIL list: {v[:80]}'


def _suspicious(out, rc):
    m = re.search(r'total suspicious: (\d+)', out)
    return (int(m.group(1)), '') if m else (None, 'no total suspicious line')


def _insert_counts(out, rc):
    ns = re.findall(r'FAIL=(\d+)', out)
    if not ns:
        return None, 'no FAIL= lines'
    return sum(int(n) for n in ns), ''


def _rpc(out, rc):
    m = re.search(r'TOTAL FAIL: proof=(\d+) uncovered=(\d+) unknown=(\d+)', out)
    if not m:
        return None, 'no TOTAL FAIL proof= line'
    return sum(int(x) for x in m.groups()), ''


def _preconditions(out, rc):
    m = re.search(r'caller-role mismatches: (\d+)', out)
    return (int(m.group(1)), '') if m else (None, 'no mismatches line')


def _cleanup(out, rc):
    f = re.search(r'^FAIL: (\d+)', out, re.M)
    u = re.search(r'^UNRESOLVED: (\d+)', out, re.M)
    if not f or not u:
        return None, 'no FAIL:/UNRESOLVED: lines'
    return int(f.group(1)) + int(u.group(1)), ''


def _pdispatch(out, rc):
    if rc != 0:
        return 1, 'non-zero exit (assert failed)'
    if 'round-trip invariant holds' not in out:
        return 1, 'OK line missing'
    return 0, ''


SCANS = [
    ('010', 'scan_lesson010', 'scan_lesson010.py',
     lambda c: c['pr_files'], _total_fail, True),
    ('011', 'scan_fwdref', 'scan_fwdref.py',
     lambda c: [], _fwdref, False),
    ('011', 'scan_fwdref2', 'scan_fwdref2.py',
     lambda c: [], _fwdref, False),
    ('012', 'scan_index_volatility', 'scan_index_volatility.py',
     lambda c: [], _suspicious, False),
    ('013', 'scan_lesson013', 'scan_lesson013.py',
     lambda c: ['--sql', c['sql'], '--migrations-dir', MIG_DIR],
     _total_fail, True),
    ('014', 'scan_raise', 'scan_raise.py',
     lambda c: [], _total_fail, False),
    ('015', 'scan_lesson015', 'scan_lesson015.py',
     lambda c: ['--sql', c['sql'], '--pr', str(c['pr']),
                '--tree-json', TREE_JSON, '--tests-cache', TESTS_CACHE,
                '--allowlist', ALLOWLIST],
     _total_fail, True),
    ('016', 'check_fixture_schema', 'check_fixture_schema.py',
     lambda c: [], _total_fail, False),
    ('017', 'scan_insert_counts', 'scan_insert_counts.py',
     lambda c: c['pr_files'], _insert_counts, False),
    ('018', 'scan_extension_funcs', 'scan_extension_funcs.py',
     lambda c: c['pr_files'], _total_fail, True),
    ('019', 'verify_pdispatch_pair', 'verify_pdispatch_pair.py',
     lambda c: [], _pdispatch, True),
    ('020', 'scan_rpc_contracts', 'scan_rpc_contracts.py',
     lambda c: [], _rpc, False),
    ('021', 'scan_preconditions', 'scan_preconditions.py',
     lambda c: [], _preconditions, False),
    ('022', 'scan_returning_types', 'scan_returning_types.py',
     lambda c: c['pr_files'], _total_fail, True),
    ('023', 'scan_admin_toggle', 'scan_admin_toggle.py',
     lambda c: [c['sql'], c['test']], _total_fail, False),
    ('024', 'scan_lesson024', 'scan_lesson024.py',
     lambda c: [], _total_fail, True),
    ('025', 'scan_cleanup_order', 'scan_cleanup_order.py',
     lambda c: [c['test']], _cleanup, True),
    ('026', 'scan_lesson026', 'scan_lesson026.py',
     lambda c: [c['test']], _total_fail, True),
    ('029', 'scan_lesson029', 'scan_lesson029.py',
     lambda c: [c['test']], _total_fail, True),
    ('030', 'scan_lesson030', 'scan_lesson030.py',
     lambda c: [c['test']], _total_fail, True),
    ('031', 'scan_lesson031', 'scan_lesson031.py',
     lambda c: [c['sql'], c['test']], _total_fail, True),
    ('038', 'scan_lesson038', 'scan_lesson038.py',
     lambda c: [c['test']], _total_fail, True),
]


def parse_args(argv):
    c = {'sql': BUILD + '/749_settlement_fix.sql',
         'test': BUILD + '/749_settlement_fix_test.sql',
         'rollback': BUILD + '/749_settlement_fix_rollback.sql',
         'updated': list(UPD_DEFAULT),
         'pr': PR_DEFAULT, 'package': 'local',
         'out_dir': os.path.join(SUITE, 'reports'),
         'only': None, 'refresh': False}
    i = 0
    while i < len(argv):
        a = argv[i]
        if a == '--sql':
            i += 1; c['sql'] = argv[i]
        elif a == '--test':
            i += 1; c['test'] = argv[i]
        elif a == '--rollback':
            i += 1; c['rollback'] = argv[i]
        elif a == '--updated':
            i += 1; c['updated'].append(argv[i])
        elif a == '--pr':
            i += 1; c['pr'] = int(argv[i])
        elif a == '--package':
            i += 1; c['package'] = argv[i]
        elif a == '--out-dir':
            i += 1; c['out_dir'] = argv[i]
        elif a == '--only':
            i += 1; c['only'] = argv[i].split(',')
        elif a == '--refresh':
            c['refresh'] = True
        else:
            print(f'unknown argument: {a}', file=sys.stderr)
            sys.exit(2)
        i += 1
    if c['package'] not in ('local', 'head'):
        print('--package must be local or head', file=sys.stderr)
        sys.exit(2)
    c['pr_files'] = [c['sql'], c['test'], c['rollback']] + c['updated']
    return c


def main():
    ctx = parse_args(sys.argv[1:])
    t0 = time.time()

    # ---- startup check: live master == cached master tree -------------
    tree = json.load(open(TREE_JSON))
    cached_master = tree['sha']
    live_master = scanlib.gh(f'/repos/{scanlib.REPO}/commits/master')['sha']
    if live_master != cached_master:
        print(f'ABORT: live master moved: {live_master[:7]} != cached tree '
              f'master {cached_master[:7]} ({TREE_JSON}). Re-fetch the '
              f'master tree + migration cache before scanning — the suite '
              f'would be scanning stale files.')
        sys.exit(2)
    pr = scanlib.gh(f'/repos/{scanlib.REPO}/pulls/{ctx["pr"]}')
    head = pr['head']['sha']
    base = pr['base']['sha']
    print(f'master OK: {live_master[:7]} (== cached tree)')
    print(f'PR #{ctx["pr"]}: head {head[:7]}, base {base[:7]}, '
          f'mergeable={pr["mergeable"]}, files={pr["changed_files"]}')

    # ---- package identity ---------------------------------------------
    if ctx['package'] == 'head':
        if ctx['refresh'] or not os.path.isdir(PACKAGE_DIR):
            os.makedirs(PACKAGE_DIR, exist_ok=True)
        head_tree = scanlib.gh(
            f'/repos/{scanlib.REPO}/git/trees/{head}?recursive=1')
        by_path = {e['path']: e['sha'] for e in head_tree['tree']
                   if e['type'] == 'blob'}
        want = {
            'supabase/migrations/749_settlement_fix.sql': 'sql',
            'supabase/tests/749_settlement_fix_test.sql': 'test',
            'supabase/rollback/749_settlement_fix_rollback.sql': 'rollback',
            'supabase/tests/395_platform_credit_test.sql': 'upd395',
            'supabase/tests/533_merchant_commission_wallet_test.sql': 'upd533',
            'supabase/tests/604_platform_top_vulns_test.sql': 'upd604',
            'supabase/tests/708_cash_settlement_after_collection_test.sql': 'upd708',
            'supabase/tests/settlement_system_regression.sql': 'updreg',
        }
        upd = []
        for repo_path, key in want.items():
            dest = fetch_blob(by_path[repo_path],
                              os.path.join(PACKAGE_DIR,
                                           os.path.basename(repo_path)))
            if key == 'sql':
                ctx['sql'] = dest
            elif key == 'test':
                ctx['test'] = dest
            elif key == 'rollback':
                ctx['rollback'] = dest
            else:
                upd.append(dest)
        ctx['updated'] = upd
        ctx['pr_files'] = [ctx['sql'], ctx['test'], ctx['rollback']] + upd
        print('package: PR head files fetched into live/package/')

    local_blobs = {}
    for key, path in (('sql', ctx['sql']), ('test', ctx['test']),
                      ('rollback', ctx['rollback'])):
        local_blobs[key] = blobsha(path) if os.path.exists(path) else None
    for p in ctx['updated']:
        local_blobs[os.path.basename(p)] = blobsha(p)
    # head blobs for the same files (for the divergence note)
    head_tree = scanlib.gh(f'/repos/{scanlib.REPO}/git/trees/{head}?recursive=1')
    head_by_path = {e['path']: e['sha'] for e in head_tree['tree']
                    if e['type'] == 'blob'}
    head_blobs = {
        'sql': head_by_path.get('supabase/migrations/749_settlement_fix.sql'),
        'test': head_by_path.get('supabase/tests/749_settlement_fix_test.sql'),
        'rollback': head_by_path.get(
            'supabase/rollback/749_settlement_fix_rollback.sql'),
    }
    divergent = [k for k in ('sql', 'rollback')
                 if local_blobs.get(k) and head_blobs.get(k)
                 and local_blobs[k] != head_blobs[k]]
    if divergent:
        print(f'PACKAGE NOTE: local {", ".join(divergent)} differ from PR '
              f'head {head[:7]} (unpushed work — the report describes the '
              f'LOCAL package, not the head).')
    else:
        print('package: local files == PR head')

    # ---- env for the scans --------------------------------------------
    env = dict(os.environ)
    env.update({
        'SCAN_SQL': ctx['sql'],
        'SCAN_TEST': ctx['test'],
        'SCAN_ROLLBACK': ctx['rollback'],
        'SCAN_PR': str(ctx['pr']),
        'SCAN_MASTER': live_master,
        'SCAN_TREE_JSON': TREE_JSON,
        'SCAN_TESTS_CACHE': TESTS_CACHE,
        'SCAN_015_ALLOWLIST': ALLOWLIST,
        'SCAN_LIVE_MIGRATIONS': MIG_DIR,
        'SCAN_FIXTURE_ROOT': FIXTURE_ROOT,
        'SCAN_BUILD': PACKAGE_DIR if ctx['package'] == 'head' else BUILD,
        'SCAN_ROOT': '/home/hatch/workspace',
        'SCAN_RAISE_FILES': ':'.join(ctx['pr_files']),
    })

    # ---- run the scans -------------------------------------------------
    selected = [s for s in SCANS
                if ctx['only'] is None or s[0] in ctx['only']]
    results = []
    total_fail = 0
    for lesson, name, script, argv_fn, parser, exits_nz in selected:
        args = argv_fn(ctx)
        start = time.time()
        try:
            r = subprocess.run(['python3', os.path.join(SCANS_DIR, script)] + args,
                               capture_output=True, text=True, env=env,
                               timeout=900)
            out, rc = r.stdout, r.returncode
            err = r.stderr
        except subprocess.TimeoutExpired:
            out, rc, err = '', -1, 'TIMEOUT after 900s'
        dur = time.time() - start
        fails, note = parser(out, rc)
        crashed = False
        if fails is None:
            crashed = True
            fails = 1
            note = (note + f' (rc={rc})') if note else f'rc={rc}'
            if 'Traceback' in err:
                note += '; traceback in stderr'
        elif rc != 0 and not exits_nz:
            # a scan that normally exits 0 died — treat as a crash, not a
            # clean FAIL count
            crashed = True
            fails = fails + 1 if fails == 0 else fails
            note = f'unexpected non-zero exit rc={rc}' + (f'; {note}' if note else '')
        total_fail += fails
        # keep the FAIL lines for the report
        fail_lines = [l for l in out.splitlines()
                      if re.search(r'FAIL|ERROR|Exception', l)][:12]
        results.append({
            'lesson': lesson, 'scan': name, 'script': script,
            'argv': args, 'fails': fails, 'exit_code': rc,
            'duration_s': round(dur, 1), 'crashed': crashed,
            'note': note, 'fail_lines': fail_lines,
            'stdout_tail': out.splitlines()[-6:],
        })
        status = 'CRASH' if crashed else ('FAIL' if fails else 'PASS')
        print(f'[{status}] LESSON-{lesson} {name}: FAIL={fails} '
              f'(rc={rc}, {dur:.1f}s)' + (f' — {note}' if note else ''))

    # ---- report artifact ----------------------------------------------
    stamp = datetime.now().strftime('%Y%m%d-%H%M')
    os.makedirs(ctx['out_dir'], exist_ok=True)
    stem = f'scan-report-pr{ctx["pr"]}-{head[:7]}-{stamp}'
    verdict = 'PASS' if total_fail == 0 else 'FAIL'
    report = {
        'suite': 'delwaqty-scan-suite (DT-19(c) consolidation)',
        'generated_at': datetime.now().isoformat(timespec='seconds'),
        'pr': ctx['pr'], 'head': head, 'base': base,
        'master': live_master, 'master_matches_cached_tree': True,
        'package': ctx['package'],
        'package_files': ctx['pr_files'],
        'local_blobs': local_blobs, 'head_blobs': head_blobs,
        'local_differs_from_head': divergent,
        'total_fail': total_fail, 'verdict': verdict,
        'duration_s': round(time.time() - t0, 1),
        'scans': results,
    }
    md = []
    md.append(f'# Scan report — PR #{ctx["pr"]} (749 settlement fix)\n')
    md.append(f'**Verdict: {verdict} — TOTAL FAIL: {total_fail}**\n')
    md.append(f'Generated: {report["generated_at"]} | '
              f'suite: `delwaqty-scan-suite` (DT-19(c)) | '
              f'run time: {report["duration_s"]}s\n')
    md.append('## Package\n')
    md.append(f'- PR head: `{head}` (base `{base}`, mergeable={pr["mergeable"]})\n')
    md.append(f'- Master: `{live_master}` (== cached master tree)\n')
    md.append(f'- Scanned package: **{ctx["package"]}**\n')
    md.append('- Local blobs:\n')
    for k, v in local_blobs.items():
        md.append(f'  - `{k}`: `{v}`\n')
    if divergent:
        md.append(f'\n> **PACKAGE NOTE:** local {", ".join(divergent)} differ '
                  f'from PR head `{head[:7]}` — unpushed work. This report '
                  f'describes the LOCAL package, not the head. '
                  f'(Local SQL/rollback carry the LESSON-028 batch-sum fix.)\n')
    md.append('\n## Results\n')
    md.append('| Lesson | Scan | FAIL | Exit | Time | Note |\n')
    md.append('|---|---|---|---|---|---|\n')
    for r in results:
        md.append(f'| {r["lesson"]} | {r["scan"]} | {r["fails"]} | '
                  f'{r["exit_code"]} | {r["duration_s"]}s | {r["note"]} |\n')
    md.append(f'\n**TOTAL FAIL: {total_fail}**\n')
    for r in results:
        if r['fail_lines']:
            md.append(f'\n### LESSON-{r["lesson"]} {r["scan"]} '
                      f'(FAIL={r["fails"]})\n')
            md.append('```\n' + '\n'.join(r['fail_lines']) + '\n```\n')
    md_text = ''.join(md)
    with open(os.path.join(ctx['out_dir'], stem + '.md'), 'w') as f:
        f.write(md_text)
    with open(os.path.join(ctx['out_dir'], stem + '.json'), 'w') as f:
        json.dump(report, f, indent=1)
    print(f'\nTOTAL FAIL: {total_fail} — verdict {verdict}')
    print(f'report: {ctx["out_dir"]}/{stem}.md (+ .json)')
    sys.exit(0 if total_fail == 0 else 1)


if __name__ == '__main__':
    main()
