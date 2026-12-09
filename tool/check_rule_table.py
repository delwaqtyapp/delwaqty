#!/usr/bin/env python3
"""Every row of the rule table in AGENTS.md must name a check, or say plainly
that it is not enforced.

Why this exists: section 0 of AGENTS.md is the only place that says which rules
are real. It is a table a person writes by hand, and a hand-written table drifts:
a row picks up a sentence that reads like policy and names nothing that fails,
and from then on the file claims a rule it does not have. R9 in that table is
the rule that forbids exactly that, and until this check existed nothing enforced
R9 on the table itself.

A row passes when it names a check in this repository (a `tool/` path), names a
test that runs in this repository (a `supabase/tests/` path), says plainly that
it is not enforced (NOT ENFORCED), or names a check that lives outside this
repository (outside this repository). R3 is the fourth shape: the merge gate
does fail a merge, it is just not in this tree.

A named test must be in the tree. R7's check is a SQL test rather than a
`tool/` script, and the first version of this check could not see it: it read
R7's row as naming nothing and would have forced the row to say NOT ENFORCED
while a test that does fail was shipping in the same commit. A check whose
model of "a check" is a directory is the defect this table exists to catch, so
the marker carries an existence requirement with it.

What this proves, and what it does not: it proves every row names something that
is in the tree, or says plainly that it is not enforced. It does not prove the
named thing fails when the guarded thing breaks. That is what each check's own
--self-test is for, and a table cannot read one. The honest limit is written
here rather than implied.

Usage:
    python3 tool/check_rule_table.py [--file PATH]

Exit codes:
    0  every row names a check or says it is not enforced
    1  a row names neither, or the table is not in the tree at all
"""
import argparse
import os
import re
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_FILE = 'AGENTS.md'

ROW = re.compile(r'^\|\s*(R\d+)\s*\|')
SECTION = re.compile(r'^##\s+0\.')

# A row is satisfied by any one of these. Kept as three markers rather than one
# because they are three different true statements, and collapsing them would
# let a row say "NOT ENFORCED" about a gate that does enforce, or name a tool
# that has nothing to do with it.
MARKERS = (
    ('tool/', 'names a check in this repository'),
    ('supabase/tests/', 'names a test that runs in this repository'),
    ('NOT ENFORCED', 'says plainly that it is not enforced'),
    ('outside this repository', 'names a check that fails, elsewhere'),
)

# Markers whose named path must be in the tree. Only the test marker: a row may
# name a `tool/` check that an unmerged PR carries, and it says which PR in the
# same cell, but a test that ships with the row that names it has no such excuse.
MUST_EXIST = ('supabase/tests/',)
TEST_PATH = re.compile(r'supabase/tests/[\w./-]+\.sql')


def cells(line):
    """Split a markdown table row into its cells, on unescaped pipes."""
    body = line.strip()
    if body.startswith('|'):
        body = body[1:]
    if body.endswith('|'):
        body = body[:-1]
    return [c.strip() for c in body.split('|')]


def scan(path, root=None):
    """Return (rows, problems). rows is a count, problems is a list of strings."""
    root = root or ROOT
    with open(path, encoding='utf-8') as fh:
        lines = fh.read().split('\n')

    start = None
    for i, line in enumerate(lines):
        if SECTION.match(line):
            start = i
            break
    if start is None:
        return 0, ['no section 0 in %s: the rule table this check guards is not in '
                   'the tree. Land the table, or this check has nothing to guard and '
                   'will not report a pass.' % os.path.relpath(path, ROOT)]

    end = len(lines)
    for i in range(start + 1, len(lines)):
        if lines[i].startswith('## '):
            end = i
            break

    rows = 0
    problems = []
    for i in range(start, end):
        m = ROW.match(lines[i])
        if not m:
            continue
        rows += 1
        rule = m.group(1)
        # The last non-empty cell is the "what fails when it is broken" column.
        cs = [c for c in cells(lines[i]) if c]
        if len(cs) < 3:
            problems.append('%s: row has %d cell(s), so it names no check' % (rule, len(cs)))
            continue
        last = cs[-1]
        if not any(marker in last for marker, _ in MARKERS):
            problems.append('%s: names no check and does not say it is not enforced: %s'
                            % (rule, last[:90]))
            continue
        for marker in MUST_EXIST:
            if marker not in last:
                continue
            named = TEST_PATH.findall(last)
            if not named:
                problems.append('%s: names %s but no path under it, so nothing can be run'
                                % (rule, marker))
            for rel in named:
                if not os.path.exists(os.path.join(root, rel)):
                    problems.append('%s: names %s, which is not in the tree'
                                    % (rule, rel))
    if rows == 0:
        problems.append('section 0 in %s has no rule rows: an empty table passes every '
                        'row it does not have' % os.path.relpath(path, ROOT))
    return rows, problems


def self_test():
    """Prove the scan fails on a table that drifts, and only then."""
    good = (
        '## 0. Rules are checks\n\n'
        '| # | Rule | What fails |\n'
        '|---|---|---|\n'
        '| R1 | A rollback exists. | `tool/check_rollback_presence.py` fails. |\n'
        '| R5 | A number comes from a tool. | **NOT ENFORCED, and no check will be built.** |\n'
        '| R3 | A verdict names the head. | **Enforced outside this repository:** the gate. |\n'
    )
    drifted = good + '| R9 | A check line names something. | This one is a judgement call. |\n'
    no_table = '# Contributing\n\n## 1. Nothing here\n\n| R1 | x | y |\n'
    empty_table = '## 0. Rules are checks\n\n| # | Rule | What fails |\n|---|---|---|\n'
    names_a_test = (
        '## 0. Rules are checks\n\n'
        '| # | Rule | What fails |\n'
        '|---|---|---|\n'
        '| R7 | A sale reaches the books. | `supabase/tests/1116_x_test.sql` fails. |\n'
    )
    names_a_missing_test = (
        '## 0. Rules are checks\n\n'
        '| # | Rule | What fails |\n'
        '|---|---|---|\n'
        '| R7 | A sale reaches the books. | `supabase/tests/9999_nowhere_test.sql` fails. |\n'
    )

    cases = [
        ('a table where every row names a check', good, 0, 3),
        ('a row that names nothing', drifted, 1, 4),
        ('a file with no section 0', no_table, 1, 0),
        ('a section 0 with no rows', empty_table, 1, 0),
        ('a row that names a test in the tree', names_a_test, 0, 1),
        ('a row that names a test that is not in the tree', names_a_missing_test, 1, 1),
    ]
    failures = []
    tmp = tempfile.mkdtemp(prefix='rule-table-selftest-')
    os.makedirs(os.path.join(tmp, 'supabase', 'tests'))
    with open(os.path.join(tmp, 'supabase', 'tests', '1116_x_test.sql'), 'w') as fh:
        fh.write('-- fixture\n')
    for i, (label, text, want_problems, want_rows) in enumerate(cases):
        path = os.path.join(tmp, 'case%d.md' % i)
        with open(path, 'w', encoding='utf-8') as fh:
            fh.write(text)
        rows, problems = scan(path, root=tmp)
        if len(problems) != want_problems or rows != want_rows:
            failures.append('%s: expected %d problem(s) and %d row(s), got %d and %d'
                            % (label, want_problems, want_rows, len(problems), rows))
    if failures:
        for f in failures:
            sys.stderr.write('check_rule_table --self-test: %s\n' % f)
        return 1
    print('check_rule_table --self-test: %d case(s), all as expected' % len(cases))
    return 0


def main():
    ap = argparse.ArgumentParser(add_help=True)
    ap.add_argument('--self-test', action='store_true')
    ap.add_argument('--file', default=None)
    args = ap.parse_args()

    if args.self_test:
        return self_test()

    path = args.file or os.path.join(ROOT, DEFAULT_FILE)
    if not os.path.exists(path):
        sys.stderr.write('check_rule_table: %s is not in the tree, so nothing was '
                         'checked; treating that as a failure\n' % path)
        return 1
    rows, problems = scan(path)
    for p in problems:
        print('check_rule_table: %s' % p)
    print('check_rule_table: %d row(s), %d problem(s)' % (rows, len(problems)))
    return 1 if problems else 0


if __name__ == '__main__':
    sys.exit(main())
