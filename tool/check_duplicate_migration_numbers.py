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

def claimants(files, names):
    """One label per commit. A branch and its own pull ref are the same commit under two
    names; with pull refs read they would otherwise read as two claimants of one file."""
    by_sha = {}
    for n in names:
        for lbl, sha in files[n].items():
            cur = by_sha.get(sha)
            if cur is None or (cur.startswith('pr/') and not lbl.startswith('pr/')):
                by_sha[sha] = lbl
    return sorted(by_sha.values())


def num(n):
    return int(re.match(r'\d+', n).group(0))

# Every ref this tool reads gets one short name, and the three namespaces are not the
# same shape: a branch is its own name, and a pull ref is the number GitHub gave it.
# Stripping prefixes by hand left `refs/remotes/pull/1423` in the report, which is a
# name no other document uses; the ledger says `pr/1423`.
def label(ref):
    for prefix, fmt in (('refs/remotes/origin/', '%s'),
                        ('refs/heads/', '%s'),
                        ('refs/remotes/pull/', 'pr/%s'),
                        ('refs/remotes/upstream/', 'upstream/%s')):
        if ref.startswith(prefix):
            return fmt % ref[len(prefix):]
    return ref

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
    rc, out = git(root, 'for-each-ref', '--format=%(refname)', 'refs/remotes/origin/',
                  'refs/heads/', 'refs/remotes/pull/', 'refs/remotes/upstream/')
    if rc != 0:
        die('cannot list refs in %s' % root)
    refs = [r for r in out.splitlines() if r]
    # A question about every ref cannot be answered from one ref. A shallow or CI
    # checkout fetches origin/master and nothing else, and this tool would then report
    # "no findings" over a population it never read - the fail-open shape. It refuses
    # instead, and says what it saw, so the fix is a fetch rather than a shrug.
    if len(refs) < 2:
        die('only %d ref(s) present in %s (%s); a collision check over one ref cannot '
            'answer - fetch the branches and PR refs first, or do not read its silence '
            'as clean' % (len(refs), root, ', '.join(label(r) for r in refs) or 'none'))
    shortmap = {label(r): r for r in refs}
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
    commits = {}
    claims = {}
    for ref in refs:
        rc, tree = git(root, 'rev-parse', '%s^{tree}' % ref)
        if rc != 0:
            continue
        rc, sha = git(root, 'rev-parse', '%s^{commit}' % ref)
        if rc != 0:
            continue
        commits[ref] = sha
        files = seen_tree.get(tree)
        if files is None:
            rc, o2 = git(root, 'ls-tree', '-r', '--name-only', ref, 'supabase/migrations/')
            if rc != 0:
                continue
            files = [os.path.basename(p) for p in o2.splitlines() if p.endswith('.sql')]
            seen_tree[tree] = files
        short = label(ref)
        for f in files:
            m = re.match(r'^(\d+[a-z]?)_', f)
            if m:
                # Keyed by commit as well as by name: a branch and its own pull ref are
                # the same commit under two labels, and with pull refs read they would
                # otherwise be reported as two claimants of one file - a false positive
                # manufactured by making the tool see more.
                claims.setdefault(m.group(1), {}).setdefault(f, {})[short] = sha

    # The ref count is not the population. A fresh clone has origin/master and
    # heads/master pointing at the same commit, so two refs can be one state of the
    # tree - and the check would then report "no findings" over a population it never
    # read. Two distinct commits is the smallest population that can answer.
    if len(set(commits.values())) < 2:
        die('%d ref(s) but %d distinct commit(s) in %s: a collision check needs at least '
            'two states of the tree, and one commit is one tree. Fetch the branches and PR '
            'refs first, and do not read this tool\'s silence as clean'
            % (len(refs), len(set(commits.values())), root))

    reclaimed, unmerged, low = [], [], []
    for n, files in claims.items():
        distinct = set(files)
        if n in master:
            others = distinct - {master[n]}
            if others:
                (reclaimed if num(n) >= 1002 else low).append(
                    {'num': n, 'base_file': master[n], 'other_files': sorted(others),
                     'refs': claimants(files, others)})
        elif len(distinct) > 1:
            (unmerged if num(n) >= 1002 else low).append(
                {'num': n, 'files': sorted(distinct),
                 'refs': claimants(files, distinct)})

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
                          'refs_distinct_commits': len(set(commits.values())),
                          'refs_distinct_trees': len(seen_tree),
                          'unmerged_duplicates': unmerged, 'below_1002_information': low,
                          'ledger_recorded': sorted(recorded, key=num),
                          'ledger_asserted_section5': sorted(asserted, key=num), 'findings': findings,
                          'ok': not findings}, indent=1))
    else:
        print('refs scanned: %d (%d distinct commits, %d distinct trees), tree: %s (%d numbers)'
              % (len(refs), len(set(commits.values())), len(seen_tree), a.tree_ref, len(master)))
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
