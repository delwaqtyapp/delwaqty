#!/usr/bin/env python3
"""Read the migration ledger back against the tree: every count, and every collision.

Why this exists. On 2026-12-22 the ledger was held three times in a row, and every hold was
the same defect in a different section: a number written in a heading or in a sentence that
the tree no longer agreed with. "3 migrations in the tree above the high-water" when there
were four. "NEXT FREE IS 1412" one merge before 1412 landed. "181 numbers claimed on pushed
refs, not on master" with two of them on master - one of those, 1369, had been on master for
weeks while the row called it a claim. Each was checkable against the tree with one command,
and nothing ran the command. A person reading carefully found all three, which is the
mechanism that fails when the person is busy.

Two halves, and both print their working:

  * THE COUNTS. Every number in a heading or in a sentence that the tree can settle is
    re-derived and compared: section 1 against the tree's distinct numbers at or above 1002,
    section 2 against its own rows and against the tree (no row there may be on master), the
    retired-row count against its rows, the migrations-above-the-high-water list, the
    pushed-ref claim pair, and section 10's population and identity arithmetic.
  * THE COLLISIONS. One number, one file, across every ref: a re-claimed number (the tree
    carries one file at that number and another ref carries a different one) and an
    unmerged duplicate (two files at one number on refs, neither on the tree). Section 5 is
    read back against what is found, so a collision the ledger does not record and a
    collision it records that the tree no longer shows are both findings.

What it cannot do. It cannot re-derive the production figures - the registry row count and
the high-water are reads, not derivations, and this checker compares them only for internal
arithmetic. It also cannot tell whether a sentence MEANS what it says: it checks the numbers
a sentence states against the tree, not the argument around them.

Usage:
    python3 tool/check_ledger.py [--root DIR] [--tree-ref origin/master]
                                 [--ledger docs/MIGRATION_NUMBERS.md] [--self-test]

Exit codes:
    0  every count agrees with the tree and every collision is recorded
    1  a count disagrees, or a collision is unrecorded or recorded-but-absent
    2  it cannot answer: no ledger, no tree, no refs, or a sentence it needs is gone
"""
import argparse
import os
import re
import subprocess
import sys

FLOOR = 1002


class Refused(Exception):
    """The check cannot answer. Never a pass."""


def git(root, *args):
    run = subprocess.run(['git', '-C', root] + list(args), capture_output=True, text=True)
    return run.returncode, run.stdout.strip()


def number(name):
    m = re.match(r'^(\d+)', name)
    return int(m.group(1)) if m else None


def tree_facts(root, ref):
    """What the tree at `ref` holds: file count, numbers, and the populations the ledger states."""
    rc, out = git(root, 'ls-tree', '-r', '--name-only', ref, 'supabase/migrations/')
    if rc != 0:
        raise Refused('cannot read %s: supabase/migrations' % ref)
    files = [os.path.basename(p) for p in out.splitlines() if p.endswith('.sql')]
    if not files:
        raise Refused('no migration file at %s - refusing rather than reporting clean' % ref)
    numbered = [(f, number(f)) for f in files if number(f) is not None]
    high_water = int(os.environ.get('LEDGER_HIGH_WATER', '1406'))
    at_or_below = [(f, n) for f, n in numbered if n <= high_water]
    below_no_baseline = [(f, n) for f, n in at_or_below if not f.startswith('000_baseline')]
    scan_population = [(f, n) for f, n in at_or_below if re.match(r'^\d+_', f)]
    return {
        'files': len(files),
        'numbers_above_floor': sorted({n for _, n in numbered if n >= FLOOR}),
        'above_high_water': sorted({n for _, n in numbered if n > high_water}),
        'at_or_below_files': len(at_or_below),
        'at_or_below_distinct': len({n for _, n in at_or_below}),
        'below_no_baseline_files': len(below_no_baseline),
        'below_no_baseline_distinct': len({n for _, n in below_no_baseline}),
        'scan_population_files': len(scan_population),
        'high_water': high_water,
        'basenames': {f for f, _ in numbered},
        'numbers': {n for _, n in numbered},
    }


def section_rows(text, start, end):
    rows, inside = [], False
    for line in text.splitlines():
        if re.match(start, line):
            inside = True
            continue
        if inside and re.match(end, line):
            break
        if inside:
            m = re.match(r'^\| (\d+[a-z]?) ', line)
            if m:
                rows.append(m.group(1))
    return rows


def parse_counts(text):
    """Every stated count this checker can compare. A missing sentence is a refusal."""
    def one(pattern, what, group=1):
        m = re.search(pattern, text, re.M)
        if not m:
            raise Refused('the ledger no longer states %s, so this check cannot answer' % what)
        return m.group(group)

    stated = {}
    stated['sec1'] = int(one(r'^## 1\. LANDED on master \((\d+) numbers at or above 1002\)',
                             'section 1\'s count'))
    stated['sec2'] = int(one(r'^## 2\. CLAIMED on pushed refs, not on master \((\d+) numbers\)',
                             'section 2\'s count'))
    stated['sec9'] = int(one(r'^## 9\. RETIRED ROWS - asserted, then withdrawn \((\d+)\)',
                             'section 9\'s count'))
    m = re.search(r'\*\*(\d+) migrations in the tree above production\'s high-water of (\d+):\s*([^*]+)\*\*', text)
    if not m:
        raise Refused('THE LINE no longer states the migrations above the high-water')
    stated['above_n'] = int(m.group(1))
    stated['above_hw'] = int(m.group(2))
    stated['above_list'] = sorted(int(x) for x in re.findall(r'\d+', m.group(3)))
    m = re.search(r'\*\*(\d+)\s+of the\s+(\d+)\s+pushed-ref claims', text)
    if not m:
        raise Refused('THE LINE no longer states the pushed-ref claim pair')
    stated['claims_n'] = int(m.group(1))
    stated['claims_total'] = int(m.group(2))
    # THE RESTATEMENT. The parity paragraph says the same figures the summary does, in its own sentence.
    # v245 was held because that paragraph kept the old pair while the summary and both headings moved,
    # and the first version of this checker read only the sentence the author was looking at. A count
    # stated twice is checked twice: a checker that reads one restatement of a figure is a checker that
    # agrees with whoever wrote it.
    m = re.search(r'\*\*(\d+)\*\*\s+numbers at or above 1002 exist only on pushed refs', text)
    if not m:
        raise Refused('the parity paragraph no longer states the pushed-ref total')
    stated['parity_total'] = int(m.group(1))
    m = re.search(r'\*\*(\d+)\*\*\s+of them (?:is|are) above', text)
    if not m:
        raise Refused('the parity paragraph no longer states how many are above the high-water')
    stated['parity_above'] = int(m.group(1))
    m = re.search(r'remaining\s+\*\*(\d+)\*\*\s+are at or below it', text)
    if not m:
        raise Refused('the parity paragraph no longer states the remainder at or below the high-water')
    stated['parity_rest'] = int(m.group(1))
    m = re.search(r'\*\*(\d+)\s*-\s*(\d+)\s*=\s*(\d+)\s*=\s*(\d+)\s*-\s*(\d+)\*\*', text)
    if not m:
        raise Refused('section 10 no longer states the identity 721 - 215 = 506 = 543 - 37')
    stated['identity'] = tuple(int(g) for g in m.groups())
    m = re.search(r'holds\s+\*\*(\d+)\*\*\s+`\.sql` files', text)
    if not m:
        raise Refused('section 10 no longer states the .sql file count')
    stated['sql_files'] = int(m.group(1))
    m = re.search(r'\*\*(\d+)\*\* of them carry a number at or below (\d+) across\s+\*\*(\d+)\*\*\s+distinct numbers', text)
    if not m:
        raise Refused('section 10 no longer states the at-or-below-mark population')
    stated['below_files'] = int(m.group(1))
    stated['below_mark'] = int(m.group(2))
    stated['below_distinct'] = int(m.group(3))
    m = re.search(r'\*\*(\d+)\s+files over\s+(\d+)\s+distinct numbers\*\*', text)
    if not m:
        raise Refused('section 10 no longer states the excluding-baseline population')
    stated['no_baseline_files'] = int(m.group(1))
    stated['no_baseline_distinct'] = int(m.group(2))
    m = re.search(r'object-presence scan read\s+\*\*(\d+)\*\*\s+files', text)
    if not m:
        raise Refused('section 10 no longer states the scan population')
    stated['scan_files'] = int(m.group(1))
    return stated


def compare(text, stated, facts):
    """Every comparison, with the command that derives it. Returns (checks, findings)."""
    checks, findings = [], []

    def check(name, stated_value, derived, command):
        ok = stated_value == derived
        checks.append((name, stated_value, derived, command, ok))
        if not ok:
            findings.append('%s: the ledger states %s, the tree gives %s'
                            % (name, stated_value, derived))

    rows1 = section_rows(text, r'^## 1\.', r'^## ')
    rows2 = section_rows(text, r'^## 2\.', r'^## ')
    rows9 = section_rows(text, r'^## 9\.', r'^## ')

    check('section 1 heading vs its rows', stated['sec1'], len(rows1), 'rows in section 1')
    check('section 1 heading vs the tree',
          stated['sec1'], len(facts['numbers_above_floor']),
          "git ls-tree -r --name-only %s supabase/migrations/ | sed 's#.*/##' | grep -oE '^[0-9]+' "
          "| awk '$1>=1002' | sort -n -u | wc -l" % '<tree-ref>')
    missing = sorted({int(n) for n in rows1} - facts['numbers'])
    if missing:
        findings.append('section 1 lists %s, which is not in the tree at all' % missing)
    check('section 2 heading vs its rows', stated['sec2'], len(rows2), 'rows in section 2')
    on_master = sorted({int(n) for n in rows2} & facts['numbers'])
    if on_master:
        findings.append('section 2 lists %s, which IS on the tree - those rows belong in section 1'
                        % on_master)
    check('section 9 heading vs its rows', stated['sec9'], len(rows9), 'rows in section 9')
    check('THE LINE: migrations above the high-water',
          stated['above_n'], len(stated['above_list']), 'the numbers listed in that sentence')
    check('THE LINE: the high-water it names', stated['above_hw'], facts['high_water'],
          'the high-water this run was given (LEDGER_HIGH_WATER, default 1406)')
    if stated['above_list'] != facts['above_high_water']:
        findings.append('THE LINE lists %s above the high-water; the tree has %s'
                        % (stated['above_list'], facts['above_high_water']))
    check('THE LINE: the pushed-ref claim total', stated['claims_total'], len(rows2),
          'rows in section 2')
    if stated['claims_n'] > stated['claims_total']:
        findings.append('THE LINE says %d of %d, which is more than the whole'
                        % (stated['claims_n'], stated['claims_total']))
    above = sum(1 for n in rows2 if int(n) > facts['high_water'])
    check('PARITY: the pushed-ref total', stated['parity_total'], len(rows2), 'rows in section 2')
    check('PARITY: those above the high-water', stated['parity_above'], above,
          'section 2 rows whose number is above the high-water')
    check('PARITY: the remainder at or below it', stated['parity_rest'], len(rows2) - above,
          'rows in section 2 minus those above the high-water')
    a, b, c, d, e = stated['identity']
    if a - b != c or c != d - e:
        findings.append('section 10 identity %d - %d = %d = %d - %d does not hold arithmetically'
                        % (a, b, c, d, e))
    check('section 10: .sql files in supabase/migrations', stated['sql_files'], facts['files'],
          'git ls-tree -r --name-only <tree-ref> supabase/migrations/ | grep -c "\\.sql$"')
    check('section 10: files at or below the mark', stated['below_files'],
          facts['at_or_below_files'], 'files with a number at or below the high-water')
    check('section 10: distinct numbers at or below the mark', stated['below_distinct'],
          facts['at_or_below_distinct'], 'the same set, distinct numbers')
    check('section 10: files at or below the mark, excluding the baseline',
          stated['no_baseline_files'], facts['below_no_baseline_files'],
          'the same set without 000_baseline.sql')
    check('section 10: distinct numbers excluding the baseline',
          stated['no_baseline_distinct'], facts['below_no_baseline_distinct'],
          'the same set, distinct numbers')
    check('section 10: the object scan population', stated['scan_files'],
          facts['scan_population_files'],
          'the same set, names matching ^[0-9]+_ (skips 424a/424b, keeps the baseline)')
    check('section 10: the mark the population is stated against',
          stated['below_mark'], facts['high_water'], 'the high-water this run was given')
    return checks, findings


def collisions(root, ref, ledger_text):
    """One number, one file, across every ref - and section 5 read back against it."""
    rc, out = git(root, 'for-each-ref', '--format=%(refname)', 'refs/remotes/origin/', 'refs/heads/')
    if rc != 0:
        raise Refused('cannot list refs in %s' % root)
    refs = [r for r in out.splitlines() if r]
    if not refs:
        raise Refused('no refs in %s - refusing rather than reporting clean' % root)
    rc, out = git(root, 'ls-tree', '-r', '--name-only', ref, 'supabase/migrations/')
    if rc != 0:
        raise Refused('cannot read %s' % ref)
    base = {}
    for path in out.splitlines():
        name = os.path.basename(path)
        n = number(name)
        if n is not None:
            base[name.split('_')[0]] = name
    claims = {}
    seen = {}
    for r in refs:
        rc, tree = git(root, 'rev-parse', '%s^{tree}' % r)
        if rc != 0:
            continue
        files = seen.get(tree)
        if files is None:
            rc, listing = git(root, 'ls-tree', '-r', '--name-only', r, 'supabase/migrations/')
            files = [os.path.basename(p) for p in listing.splitlines() if p.endswith('.sql')] if rc == 0 else []
            seen[tree] = files
        short = r.replace('refs/remotes/origin/', '').replace('refs/heads/', '')
        for f in files:
            m = re.match(r'^(\d+[a-z]?)_', f)
            if m:
                claims.setdefault(m.group(1), {}).setdefault(f, []).append(short)
    reclaimed, unmerged, below = [], [], []
    for n, files in claims.items():
        distinct = set(files)
        bucket = (reclaimed if int(re.match(r'\d+', n).group(0)) >= FLOOR else below)
        if n in base:
            others = distinct - {base[n]}
            if others:
                bucket.append((n, base[n], sorted(others)))
        elif len(distinct) > 1:
            bucket.append((n, None, sorted(distinct)))
    recorded = set()
    asserted = set()
    section = None
    for line in ledger_text.splitlines():
        if line.startswith('## '):
            section = '5' if line.startswith('## 5.') else ('4' if line.startswith('## 4.') else None)
            continue
        if section == '5':
            m = re.match(r'^\*\*(\d+[a-z]?)\*\*', line) or re.match(r'^-\s+\*\*(\d+[a-z]?)\*\*', line)
            if m:
                recorded.add(m.group(1))
                asserted.add(m.group(1))
        elif section == '4':
            m = re.match(r'^\|\s*(\d+[a-z]?)\s*\|', line)
            if m:
                recorded.add(m.group(1))
    found = {n for n, _, _ in reclaimed} | {n for n, _, _ in unmerged}
    # Every number at or above the floor that ANY fetchable ref carries, with one ref to point at. This is
    # the population section 2 claims to describe, and until now the checker compared section 2 against
    # origin/master alone - which is why two rows missing for numbers on pr/915 and pr/1655 read as green.
    ref_numbers = {}
    for n, files in claims.items():
        if int(re.match(r'\d+', n).group(0)) < FLOOR:
            continue
        for f, rs in files.items():
            ref_numbers.setdefault(n, (f, rs[0]))
    return {'refs': len(refs), 'reclaimed': reclaimed, 'unmerged': unmerged, 'below': below,
            'recorded': recorded, 'found': found, 'ref_numbers': ref_numbers,
            'unrecorded': sorted(found - recorded), 'absent': sorted(asserted - found)}


def self_test():
    failures = []
    facts = {'files': 10, 'numbers_above_floor': [1002, 1003, 1004], 'above_high_water': [1407],
             'at_or_below_files': 8, 'at_or_below_distinct': 8, 'below_no_baseline_files': 7,
             'below_no_baseline_distinct': 7, 'scan_population_files': 7, 'high_water': 1406,
             'basenames': set(), 'numbers': {1002, 1003, 1004, 1407}}

    good = """# T
## 1. LANDED on master (3 numbers at or above 1002)

| # | file on origin/master | state |
|---|---|---|
| 1002 | a.sql | LANDED |
| 1003 | b.sql | LANDED |
| 1004 | c.sql | LANDED |

## 2. CLAIMED on pushed refs, not on master (1 numbers)

| # | file | ref | state |
|---|---|---|---|
| 1500 | d.sql | lane/x | claim stands |

**1 migrations in the tree above production's high-water of 1406: 1407.** and **0 of the 1 pushed-ref claims
## Parity, second half

**1** numbers at or above 1002 exist only on pushed refs and never on master. **1** of them is above
production's high-water of 1406 - 1500 - and the remaining **0** are at or below it, which is the consequence
stated under THE LINE.

and **7 - 2 = 5 = 7 - 2** identity, and it holds **10** `.sql` files. **8** of them carry a number at or below 1406 across **8**
distinct numbers, and it is **7 files over 7 distinct numbers**, and the object-presence scan read **7** files.

## 9. RETIRED ROWS - asserted, then withdrawn (1)

| # | file |
|---|---|
| 1312 | x.sql |
"""
    stated = parse_counts(good)
    checks, findings = compare(good, stated, facts)
    if findings:
        failures.append('a ledger that agrees with the tree should pass, got: %s' % findings)

    # one count wrong in a heading is a finding, and it is named
    bad = good.replace('(3 numbers at or above 1002)', '(4 numbers at or above 1002)')
    _, findings = compare(bad, parse_counts(bad), facts)
    if not any('section 1 heading' in f for f in findings):
        failures.append('a wrong section-1 heading should be a finding, got: %s' % findings)

    # a section-2 row that is on master is a finding
    bad2 = good.replace('| 1500 | d.sql | lane/x | claim stands |',
                        '| 1500 | d.sql | lane/x | claim stands |\n| 1004 | c.sql | lane/x | claim stands |')
    _, findings = compare(bad2, parse_counts(bad2), facts)
    if not any('IS on the tree' in f for f in findings):
        failures.append('a section-2 row that is on master should be a finding, got: %s' % findings)

    # a missing sentence is a refusal, not a pass
    for pattern in ('THE LINE', '## 2. CLAIMED', 'identity'):
        broken = good
        if pattern == 'THE LINE':
            broken = good.replace('**1 migrations in the tree', 'the migrations in the tree')
        elif pattern == '## 2. CLAIMED':
            broken = good.replace('## 2. CLAIMED on pushed refs, not on master (1 numbers)',
                                  '## 2. Claims')
        else:
            broken = good.replace('**7 - 2 = 5 = 7 - 2**', 'the identity')
        try:
            parse_counts(broken)
            failures.append('a ledger with no %s sentence should refuse, got a parse' % pattern)
        except Refused:
            pass

    # the identity is checked arithmetically
    bad3 = good.replace('**7 - 2 = 5 = 7 - 2**', '**7 - 2 = 5 = 7 - 3**')
    _, findings = compare(bad3, parse_counts(bad3), facts)
    if not any('does not hold arithmetically' in f for f in findings):
        failures.append('an identity that does not hold should be a finding, got: %s' % findings)

    # THE HOLD THIS CASE COMES FROM. v245's parity paragraph kept the old pair while the summary and both
    # headings moved; a checker that reads one restatement of a figure agrees with whoever wrote it.
    bad4 = good.replace('**1** numbers at or above 1002 exist only on pushed refs',
                        '**2** numbers at or above 1002 exist only on pushed refs')
    _, findings = compare(bad4, parse_counts(bad4), facts)
    if not any('PARITY: the pushed-ref total' in f for f in findings):
        failures.append('a wrong pushed-ref total in the parity paragraph should be a finding, got: %s' % findings)

    bad5 = good.replace('the remaining **0** are at or below it', 'the remaining **1** are at or below it')
    _, findings = compare(bad5, parse_counts(bad5), facts)
    if not any('PARITY: the remainder' in f for f in findings):
        failures.append('a wrong remainder in the parity paragraph should be a finding, got: %s' % findings)

    # and a parity paragraph that is gone is a refusal, not a pass
    broken_parity = good.replace('**1** numbers at or above 1002 exist only on pushed refs',
                                 'the pushed refs hold some numbers')
    try:
        parse_counts(broken_parity)
        failures.append('a ledger with no parity sentence should refuse, got a parse')
    except Refused:
        pass

    if failures:
        for f in failures:
            sys.stderr.write('check_ledger --self-test: %s\n' % f)
        return 1
    print('check_ledger --self-test: 9 cases, all as expected')
    return 0


def main():
    ap = argparse.ArgumentParser(add_help=True)
    ap.add_argument('--root', default=os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    ap.add_argument('--tree-ref', default='origin/master')
    ap.add_argument('--ledger', default=None)
    ap.add_argument('--self-test', action='store_true')
    args = ap.parse_args()

    if args.self_test:
        return self_test()

    root = os.path.abspath(args.root)
    ledger = args.ledger or os.path.join(root, 'docs', 'MIGRATION_NUMBERS.md')
    try:
        if not os.path.isfile(ledger):
            raise Refused('no ledger at %s - it ships as a patch, so pass --ledger, or this '
                          'check cannot answer' % ledger)
        text = open(ledger, encoding='utf-8').read()
        rc, _ = git(root, 'rev-parse', '--git-dir')
        if rc != 0:
            raise Refused('%s is not a git checkout' % root)
        facts = tree_facts(root, args.tree_ref)
        stated = parse_counts(text)
        checks, findings = compare(text, stated, facts)
        coll = collisions(root, args.tree_ref, text)
    except Refused as refusal:
        sys.stderr.write('check_ledger: REFUSED: %s\n' % refusal)
        return 2

    for name, was, now, command, ok in checks:
        print('check_ledger: %-58s stated %-6s derived %-6s %s' %
              (name, was, now, 'ok' if ok else 'MISMATCH'))
        print('check_ledger:     command: %s' % command)
    for n in coll['unrecorded']:
        findings.append('COLLISION_UNRECORDED: the tree shows a collision at %s and section 5 does '
                        'not record it' % n)
    # SECTION 2 AGAINST EVERY REF, not against the tree. Section 2 is the population of numbers claimed on
    # a pushed ref and not on master; comparing it with origin/master alone asks the wrong question, so a
    # number claimed on a branch and missing from the table was a finding nobody could get from this tool.
    # Section 2 excludes master by definition, so a number the tree already carries is not its business.
    ref_numbers = {n: v for n, v in (coll.get('ref_numbers') or {}).items()
                   if int(re.match(r'\d+', n).group(0)) not in facts['numbers']}
    rows2 = section_rows(text, r'^## 2\.', r'^## ')
    for n in rows2:
        # A row whose number the tree now carries is already reported by the "IS on the tree" finding above.
        # Reporting it a second time as unbacked is one defect counted twice, and a checker that does that
        # trains the reader to skim - which is the opposite of what this one is for.
        if int(re.match(r'\d+', n).group(0)) in facts['numbers']:
            continue
        if n not in ref_numbers and int(re.match(r'\d+', n).group(0)) >= FLOOR:
            findings.append('SECTION2_UNBACKED: section 2 lists %s, and no fetchable ref carries a file at '
                            'that number' % n)
    for n in sorted(set(ref_numbers) - set(rows2), key=lambda x: int(re.match(r'\d+', x).group(0))):
        f, r = ref_numbers[n]
        findings.append('SECTION2_MISSING: %s carries %s at %s and section 2 has no row for it'
                        % (r, f, n))
    for n in coll['absent']:
        findings.append('RECORDED_NOT_PRESENT: the ledger records a collision at %s and no ref shows '
                        'one now' % n)
    print('check_ledger: collisions - refs scanned %d, re-claimed %d, unmerged duplicates %d, '
          'below the floor %d, recorded in the ledger %d'
          % (coll['refs'], len(coll['reclaimed']), len(coll['unmerged']), len(coll['below']),
             len(coll['recorded'])))
    if coll['below']:
        print('check_ledger: below the ledger floor %d, information only: %s'
              % (FLOOR, ', '.join(sorted((n for n, _, _ in coll['below']),
                                         key=lambda x: int(re.match(r'\d+', x).group(0))))))
    if findings:
        print('check_ledger: FINDINGS: %d' % len(findings))
        for f in findings:
            print('check_ledger:   %s' % f)
        return 1
    print('check_ledger: every count agrees with %s and every collision is recorded' % args.tree_ref)
    print('check_ledger: this proves the numbers in the file match the tree at that ref. It does not '
          'prove the sentences around them mean what they say, and it cannot re-derive the '
          'production figures - those are reads, not derivations.')
    return 0


if __name__ == '__main__':
    sys.exit(main())
