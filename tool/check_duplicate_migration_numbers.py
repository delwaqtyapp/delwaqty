#!/usr/bin/env python3
"""check_duplicate_migration_numbers.py - one number, one file, across every ref.

Two shapes, both findings:
  re-claimed        the tree ref already carries a file at that number, and another ref
                    carries a different file at the same number
  unmerged-duplicate  no file at that number on the tree ref, but two different files at
                    that number on different refs

It then reads the ledger's section 5 and 5b back against what it found, so a collision
the ledger does not record is a finding and a collision the ledger records but the tree
no longer shows is a finding too. Below 1002 is reported as information, not a finding:
the ledger's floor is 1002.

Exit: 0 clean, 1 findings, 2 cannot answer.
"""
import argparse, os, re, subprocess, sys

def die(msg):
    sys.stderr.write('check_duplicate_migration_numbers: REFUSED: %s\n' % msg)
    sys.exit(2)

def git(root, *a):
    r = subprocess.run(['git', '-C', root] + list(a), capture_output=True, text=True)
    return r.returncode, r.stdout.strip()

def num(n):
    return int(re.match(r'\d+', n).group(0))

def ledger_collisions(path):
    """Numbers the ledger records as collisions: section 5's bullets, and section 4's vacated rows."""
    try:
        text = open(path, encoding='utf-8').read()
    except OSError:
        return set()
    nums = {'sec5': set(), 'sec4': set()}
    section = None
    for ln in text.splitlines():
        if ln.startswith('## '):
            if ln.startswith('## 4.'):
                section = '4'
            elif ln.startswith('## 5.'):
                section = '5'
            elif ln.startswith('## 6.') or ln.startswith('## 7.'):
                section = None
            else:
                section = 'other'
            continue
        if section == '4':
            m = re.match(r'^\|\s*(\d+[a-z]?)\s*\|', ln)
            if m:
                nums['sec4'].add(m.group(1))
        elif section == '5':
            m = re.match(r'^\*\*(\d+[a-z]?)\*\*\s*[-\u2013]', ln)
            if m:
                nums['sec5'].add(m.group(1))
            m2 = re.match(r'^-\s+\*\*(\d+[a-z]?)\*\*', ln)
            if m2:
                nums['sec5'].add(m2.group(1))
    return nums

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--root', default='.')
    ap.add_argument('--tree-ref', default='origin/master')
    ap.add_argument('--ledger', default=None)
    ap.add_argument('--json', action='store_true')
    a = ap.parse_args()

    root = os.path.abspath(a.root)
    rc, _ = git(root, 'rev-parse', '--git-dir')
    if rc != 0:
        die('%s is not a git checkout' % root)
    rc, out = git(root, 'for-each-ref', '--format=%(refname)', 'refs/remotes/origin/', 'refs/heads/')
    if rc != 0:
        die('cannot list refs in %s' % root)
    refs = [r for r in out.splitlines() if r]
    shortmap = {r.replace('refs/remotes/origin/', '').replace('refs/heads/', ''): r for r in refs}
    shortmap.update({'origin/' + k: v for k, v in list(shortmap.items()) if not k.startswith('origin/')})
    if a.tree_ref not in shortmap:
        die('tree ref %s is not present; fetch it first' % a.tree_ref)
    rc, out = git(root, 'ls-tree', '-r', '--name-only', a.tree_ref, 'supabase/migrations/')
    if rc != 0:
        die('cannot read %s' % a.tree_ref)
    master = {}
    for p in out.splitlines():
        b = os.path.basename(p)
        m = re.match(r'^(\d+[a-z]?)_', b)
        if m:
            master[m.group(1)] = b
    if not master:
        die('no migration files at %s - refusing rather than reporting clean' % a.tree_ref)

    seen_tree = {}
    claims = {}
    for ref in refs:
        rc, tree = git(root, 'rev-parse', '%s^{tree}' % ref)
        if rc != 0:
            continue
        files = seen_tree.get(tree)
        if files is None:
            rc, o2 = git(root, 'ls-tree', '-r', '--name-only', ref, 'supabase/migrations/')
            if rc != 0:
                continue
            files = [os.path.basename(p) for p in o2.splitlines() if p.endswith('.sql')]
            seen_tree[tree] = files
        short = ref.replace('refs/remotes/origin/', '').replace('refs/heads/', '')
        for f in files:
            m = re.match(r'^(\d+[a-z]?)_', f)
            if m:
                claims.setdefault(m.group(1), {}).setdefault(f, []).append(short)

    reclaimed, unmerged, low = [], [], []
    for n, files in claims.items():
        distinct = set(files)
        if n in master:
            others = distinct - {master[n]}
            if others:
                (reclaimed if num(n) >= 1002 else low).append(
                    {'num': n, 'base_file': master[n], 'other_files': sorted(others),
                     'refs': sorted({r for f in others for r in files[f]})})
        elif len(distinct) > 1:
            (unmerged if num(n) >= 1002 else low).append(
                {'num': n, 'files': sorted(distinct),
                 'refs': sorted({r for f in distinct for r in files[f]})})

    ledger = a.ledger
    if not ledger:
        for cand in (os.path.join(root, 'docs/MIGRATION_NUMBERS.md'),
                     os.path.join(root, 'MIGRATION_NUMBERS.current.md')):
            if os.path.exists(cand):
                ledger = cand
                break
    rec = ledger_collisions(ledger) if ledger and os.path.exists(ledger) else {'sec5': set(), 'sec4': set()}
    recorded = rec['sec5'] | rec['sec4']
    asserted = rec['sec5']

    findings = []
    found = set(r['num'] for r in reclaimed) | set(r['num'] for r in unmerged)
    for n in sorted(found - recorded, key=num):
        findings.append({'code': 'COLLISION_UNRECORDED', 'num': n,
                         'detail': 'the tree shows a collision at %s and section 5 of the ledger does not record it' % n})
    for n in sorted(asserted - found, key=num):
        findings.append({'code': 'RECORDED_NOT_PRESENT', 'num': n,
                         'detail': 'the ledger records a collision at %s and the tree no longer shows one' % n})

    if a.json:
        import json
        print(json.dumps({'tree_ref': a.tree_ref, 'refs_scanned': len(refs), 'reclaimed': reclaimed,
                          'unmerged_duplicates': unmerged, 'below_1002_information': low,
                          'ledger_recorded': sorted(recorded, key=num),
                          'ledger_asserted_section5': sorted(asserted, key=num), 'findings': findings,
                          'ok': not findings}, indent=1))
    else:
        print('refs scanned: %d, tree: %s (%d numbers)' % (len(refs), a.tree_ref, len(master)))
        print('re-claimed numbers: %d' % len(reclaimed))
        for r in sorted(reclaimed, key=lambda x: num(x['num'])):
            print('  %-6s base carries %s; %s claims %s' % (r['num'], r['base_file'],
                  ', '.join(r['refs'][:3]) + (' +%d' % (len(r['refs']) - 3) if len(r['refs']) > 3 else ''),
                  ', '.join(r['other_files'])))
        print('unmerged duplicate numbers: %d' % len(unmerged))
        for r in sorted(unmerged, key=lambda x: num(x['num'])):
            print('  %-6s %s' % (r['num'], ' | '.join(r['files'])))
        if low:
            print('below the ledger floor 1002, information only: %s' % ', '.join(sorted((r['num'] for r in low), key=num)))
        print('ledger records collisions at: %s' % (', '.join(sorted(recorded, key=num)) or 'none'))
        print('ledger section 5 asserts: %s' % (', '.join(sorted(asserted, key=num)) or 'none'))
        if findings:
            print('FINDINGS: %d' % len(findings))
            for f in findings:
                print('  %-22s %-6s %s' % (f['code'], f['num'], f['detail']))
        else:
            print('no findings: every collision in the tree is in the ledger, and every collision in the ledger is in the tree')
    return 1 if findings else 0

if __name__ == '__main__':
    sys.exit(main())
