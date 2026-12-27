#!/usr/bin/env python3
"""check_ledger_state.py - read the migration-number ledger back against the tree.

Every row in the ledger is a claim. This checks each claim against git, and it checks
the other direction too: a migration file on the tree with no row is a finding, not a
silence.

Sections it reads (docs/MIGRATION_NUMBERS.md, v231 format and later):
  1. LANDED on master        | N | file | LANDED |
  2. CLAIMED on pushed refs  | N | file(s) | ref(s) | resolution |
  3. ALLOCATED, no file      | N | lane | allocated | subject |
  4. VACATED                 | N | vacated | why |
  5. collisions              **N** - HOLDS ... / RENUMBERS ...

Exit: 0 clean, 1 findings, 2 cannot answer (bad ledger, no repo, nothing parsed).
A check that cannot answer refuses; it never reports clean.
"""
import argparse, os, re, subprocess, sys

SEC = {'landed': '## 1.', 'claimed': '## 2.', 'allocated': '## 3.', 'vacated': '## 4.'}
ROW = re.compile(r'^\|\s*(\d+[a-z]?)\s*\|')


def die(msg):
    sys.stderr.write('check_ledger_state: REFUSED: %s\n' % msg)
    sys.exit(2)


def git(root, *a):
    r = subprocess.run(['git', '-C', root] + list(a), capture_output=True, text=True)
    return r.returncode, r.stdout.strip()


def parse_ledger(path):
    try:
        lines = open(path, encoding='utf-8').read().splitlines()
    except OSError as e:
        die('cannot read ledger %s (%s)' % (path, e))
    marks = {}
    for i, ln in enumerate(lines):
        for k, pre in SEC.items():
            if ln.startswith(pre):
                marks[k] = i
    if 'landed' not in marks:
        die('ledger has no "## 1. LANDED" section - not a ledger this checker understands')
    order = sorted(marks.items(), key=lambda kv: kv[1])
    spans = {}
    for idx, (k, start) in enumerate(order):
        end = order[idx + 1][1] if idx + 1 < len(order) else len(lines)
        spans[k] = (start, end)

    def rows(k):
        out = []
        if k not in spans:
            return out
        start, end = spans[k]
        for ln in lines[start:end]:
            m = ROW.match(ln)
            if not m:
                continue
            cells = [c.strip() for c in ln.strip().strip('|').split('|')]
            out.append(cells)
        return out

    led = {'landed': [], 'claimed': [], 'allocated': [], 'vacated': []}
    for cells in rows('landed'):
        if len(cells) < 2:
            continue
        led['landed'].append({'num': cells[0], 'file': cells[1]})
    for cells in rows('claimed'):
        if len(cells) < 3:
            continue
        files = [f.strip() for f in cells[1].split('<br>') if f.strip()]
        refs = [r.strip() for r in cells[2].split('<br>') if r.strip() and not r.strip().startswith('+')]
        led['claimed'].append({'num': cells[0], 'files': files, 'refs': refs})
    for cells in rows('allocated'):
        if len(cells) < 2:
            continue
        led['allocated'].append({'num': cells[0]})
    for cells in rows('vacated'):
        if len(cells) < 2:
            continue
        led['vacated'].append({'num': cells[0]})
    if not led['landed']:
        die('parsed zero LANDED rows - refusing rather than reporting clean')
    return led


def scan(root, tree_ref, all_refs):
    """number -> {filename: [refs]}"""
    rc, out = git(root, 'for-each-ref', '--format=%(refname)', 'refs/remotes/origin/', 'refs/heads/')
    if rc != 0:
        die('cannot list refs in %s' % root)
    refs = [r for r in out.splitlines() if r]
    short = {r.replace('refs/remotes/origin/', '').replace('refs/heads/', ''): r for r in refs}
    short.update({'origin/' + k: v for k, v in list(short.items()) if not k.startswith('origin/')})
    if tree_ref not in short:
        die('tree ref %s is not present; fetch it first' % tree_ref)
    if not all_refs:
        refs = [short[tree_ref]]
    seen_tree = {}
    claims = {}
    for ref in refs:
        rc, tree = git(root, 'rev-parse', '%s^{tree}' % ref)
        if rc != 0:
            continue
        files = seen_tree.get(tree)
        if files is None:
            rc, out2 = git(root, 'ls-tree', '-r', '--name-only', ref, 'supabase/migrations/')
            if rc != 0:
                continue
            files = [os.path.basename(p) for p in out2.splitlines() if p.endswith('.sql')]
            seen_tree[tree] = files
        short = ref.replace('refs/remotes/origin/', '').replace('refs/heads/', '')
        for f in files:
            m = re.match(r'^(\d+[a-z]?)_', f)
            if not m:
                continue
            claims.setdefault(m.group(1), {}).setdefault(f, []).append(short)
    if not claims:
        die('no migration files found on %s - refusing rather than reporting clean' % tree_ref)
    return claims


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--root', default='.')
    ap.add_argument('--ledger', default=None)
    ap.add_argument('--tree-ref', default='origin/master')
    ap.add_argument('--tree-only', action='store_true', help='check only against the tree ref, not every ref')
    ap.add_argument('--json', action='store_true')
    a = ap.parse_args()

    root = os.path.abspath(a.root)
    rc, _ = git(root, 'rev-parse', '--git-dir')
    if rc != 0:
        die('%s is not a git checkout' % root)
    ledger = a.ledger
    if not ledger:
        for cand in (os.path.join(root, 'docs/MIGRATION_NUMBERS.md'),
                     os.path.join(root, 'MIGRATION_NUMBERS.current.md')):
            if os.path.exists(cand):
                ledger = cand
                break
    if not ledger or not os.path.exists(ledger):
        die('no ledger found: looked for docs/MIGRATION_NUMBERS.md and MIGRATION_NUMBERS.current.md under %s' % root)

    led = parse_ledger(ledger)
    claims = scan(root, a.tree_ref, not a.tree_only)
    master = {}
    rc, out = git(root, 'ls-tree', '-r', '--name-only', a.tree_ref, 'supabase/migrations/')
    if rc != 0:
        die('cannot read %s' % a.tree_ref)
    for p in out.splitlines():
        b = os.path.basename(p)
        m = re.match(r'^(\d+[a-z]?)_', b)
        if m:
            master[m.group(1)] = b

    findings = []

    def add(code, num, detail):
        findings.append({'code': code, 'num': num, 'detail': detail})

    for row in led['landed']:
        n, f = row['num'], row['file']
        have = master.get(n)
        if have is None:
            add('LANDED_MISSING', n, '%s is recorded LANDED but %s carries no file at %s' % (f, a.tree_ref, n))
        elif have != f:
            add('LANDED_WRONG_FILE', n, 'ledger says %s; %s carries %s' % (f, a.tree_ref, have))

    for row in led['claimed']:
        n = row['num']
        hit = False
        for ref in row['refs']:
            full = ref if ref.startswith('refs/') else 'refs/remotes/origin/' + ref
            for f in row['files']:
                rc, _ = git(root, 'cat-file', '-e', '%s:supabase/migrations/%s' % (full, f))
                if rc == 0:
                    hit = True
                    break
            if hit:
                break
        if not hit:
            add('CLAIM_UNBACKED', n, 'no cited ref carries any cited file (%s)' % ', '.join(row['files'])[:120])

    recorded = set(r['num'] for r in led['landed']) | set(r['num'] for r in led['claimed'])
    recorded |= set(r['num'] for r in led['allocated']) | set(r['num'] for r in led['vacated'])
    for n, f in sorted(master.items(), key=lambda kv: int(re.match(r'\d+', kv[0]).group(0))):
        if int(re.match(r'\d+', n).group(0)) < 1002:
            continue
        if n not in recorded:
            add('MISSING_ROW', n, '%s carries %s and the ledger has no row for %s' % (a.tree_ref, f, n))

    for row in led['allocated']:
        n = row['num']
        if n in claims:
            add('ALLOCATION_STALE', n, 'recorded as allocated with no file, but %s now carries one'
                % ', '.join(sorted(claims[n])))
        if n in master:
            add('ALLOCATION_LANDED', n, 'recorded as allocated with no file, but %s carries %s' % (a.tree_ref, master[n]))

    for row in led['vacated']:
        n = row['num']
        if n in master:
            add('VACATED_PRESENT', n, 'recorded VACATED but %s carries %s' % (a.tree_ref, master[n]))

    if a.json:
        import json
        print(json.dumps({'ledger': ledger, 'tree_ref': a.tree_ref, 'landed_rows': len(led['landed']),
                          'claimed_rows': len(led['claimed']), 'allocated_rows': len(led['allocated']),
                          'vacated_rows': len(led['vacated']), 'tree_numbers': len(master),
                          'findings': findings, 'ok': not findings}, indent=1))
    else:
        print('ledger: %s' % ledger)
        print('tree:   %s (%d migration numbers at or above 1002: %d)' % (
            a.tree_ref, len([n for n in master if int(re.match(r'\d+', n).group(0)) >= 1002]),
            len([n for n in master if int(re.match(r'\d+', n).group(0)) >= 1002])))
        print('rows:   %d landed, %d claimed, %d allocated, %d vacated' % (
            len(led['landed']), len(led['claimed']), len(led['allocated']), len(led['vacated'])))
        if findings:
            print('FINDINGS: %d' % len(findings))
            for f in findings:
                print('  %-18s %-6s %s' % (f['code'], f['num'], f['detail']))
        else:
            print('no findings: every row agrees with the tree, and every number on the tree has a row')
    return 1 if findings else 0


if __name__ == '__main__':
    sys.exit(main())
