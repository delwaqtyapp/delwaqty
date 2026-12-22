#!/usr/bin/env python3
"""Refuse a test file that calls a pgTAP assertion without a plan.

Why this exists: on 2026-12-22 PR #2070 went red with "You tried to run a test
without a plan! Gotta have a plan" - a new file under `supabase/tests` called
`select is(...)` thirteen times and never called `plan()`, so pgTAP raised on the
first assertion. Nothing in the repository caught it before a CI cycle: the
SQL-parse checker's default directories are `supabase/migrations` and
`supabase/rollback`, so no file under `supabase/tests` is parsed by it at all.

What this check can see, and what it cannot. It does not ask every file under
`supabase/tests` for a plan - 382 of the 436 files there are not pgTAP files at
all, they fail by raising and the exit code is the verdict, and a blanket rule
would be red on all of them. The population that matters is the files that call a
pgTAP assertion: 54 of them on a2ea6f919, and every one carries `plan(` or
`no_plan(`. A file that joins that population without a plan is the defect.

It cannot tell you the plan is the RIGHT number. Counting plan items statically
needs pgTAP's own notion of one: a `select case` that emits `skip(..., 1)` in one
arm and `is(...)` in the other is one item either way, and a plain grep for
`select is(` undercounts that shape by one - which is how 1406's file read as 11
against a passing plan(12). The number is a measurement, not a grep, and this
check deliberately does not pretend to make it.

Usage:
    python3 tool/check_test_plan.py [--root DIR] [--self-test]

Exit codes:
    0  every file that calls a pgTAP assertion also carries a plan
    1  a file calls an assertion without one
    2  no file under supabase/tests was found to scan, so the check cannot answer
"""
import argparse
import glob
import os
import re
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

ASSERTION = re.compile(
    r"(?im)^\s*(?:select|perform)\s+(?:is|isnt|ok|throws_ok|lives_ok|results_eq|set_eq|bag_eq"
    r"|has_table|has_column|has_function|has_index|has_policy|col_default_is|col_not_null"
    r"|col_is_pk|pass|fail)\s*\(")
PLAN = re.compile(r"(?i)\b(?:plan|no_plan)\s*\(")

SKIP_DIRS = ('vendor', 'quarantine')
CI_YML = os.path.join('.github', 'workflows', 'ci.yml')


def ci_quarantine(root):
    """Paths named in ci.yml's QUARANTINE table, which run and still fail.

    A quarantined file that calls an assertion without a plan would otherwise be
    refused here before the quarantine could excuse it - a red on correct work,
    which is how a checker gets deleted. Read from ci.yml rather than duplicated,
    so the two lists cannot drift apart.

    ci.yml carries two tables of test paths and only one of them is this one:
    the exclusion table is `<path>|<reason>` (two fields, files that do not run)
    and the quarantine table is `<path>|<class>|<owner>|<reason>` (four fields,
    files that run on purpose). Matching any line with a pipe took ten files out
    of the first table as well; the field count is what tells them apart.
    """
    path = os.path.join(root, CI_YML)
    if not os.path.isfile(path):
        return None
    out = set()
    text = open(path, encoding='utf-8', errors='replace').read()
    for line in text.splitlines():
        m = re.match(r'\s*"?(supabase/tests/[^"|]+?)\s*\|', line)
        if not m:
            continue
        if line.count('|') < 3:
            continue
        out.add(m.group(1))
    return out


def scan(root, excluded=frozenset()):
    """Return (scanned, with_assertions, problems, skipped)."""
    tests = os.path.join(root, 'supabase', 'tests')
    files = sorted(glob.glob(os.path.join(tests, '**', '*.sql'), recursive=True))
    files = [f for f in files
             if not any('/%s/' % d in f.replace(os.sep, '/') for d in SKIP_DIRS)]
    before = len(files)
    if excluded:
        files = [f for f in files
                 if os.path.relpath(f, root).replace(os.sep, '/') not in excluded]
    skipped = before - len(files)
    scanned = 0
    with_assertions = []
    problems = []
    for path in files:
        scanned += 1
        try:
            text = open(path, encoding='utf-8', errors='replace').read()
        except OSError as exc:
            problems.append('%s: unreadable (%s)' % (os.path.relpath(path, root), exc))
            continue
        if not ASSERTION.search(text):
            continue
        rel = os.path.relpath(path, root).replace(os.sep, '/')
        with_assertions.append(rel)
        if not PLAN.search(text):
            problems.append('%s calls a pgTAP assertion but has no plan( or no_plan()'
                            % rel)
    return scanned, with_assertions, problems, skipped


def self_test():
    failures = []

    def tree(files):
        root = tempfile.mkdtemp(prefix='test-plan-selftest-')
        tests = os.path.join(root, 'supabase', 'tests')
        os.makedirs(tests)
        for name, body in files.items():
            with open(os.path.join(tests, name), 'w', encoding='utf-8') as fh:
                fh.write(body)
        return root

    body = ("begin;\nselect plan(1);\nselect is(1, 1, 'one');\nselect * from finish(true);\nrollback;\n")
    noplan = "begin;\nselect is(1, 1, 'one');\nrollback;\n"
    plain = "begin;\nselect 1;\nrollback;\n"

    # A file with a plan passes.
    _, pop, problems, _ = scan(tree({'a_test.sql': body}))
    if problems or pop != ['supabase/tests/a_test.sql']:
        failures.append('a planned pgTAP file should pass, got: %s' % (problems or pop))

    # A file with an assertion and no plan fails, and is named.
    _, _, problems, _ = scan(tree({'b_test.sql': noplan}))
    if not any('b_test.sql' in p and 'no plan' in p for p in problems):
        failures.append('an unplanned pgTAP file should fail by name, got: %s'
                        % ('; '.join(problems) or 'nothing'))

    # Uppercase SELECT plan( counts.
    _, _, problems, _ = scan(tree({'c_test.sql': noplan.replace("select is(", "SELECT plan(1);\nselect is(")}))
    if problems:
        failures.append('an uppercase plan line should count, got: %s' % '; '.join(problems))

    # no_plan() counts.
    _, _, problems, _ = scan(tree({'d_test.sql': "begin;\nselect no_plan();\nselect is(1,1,'x');\nrollback;\n"}))
    if problems:
        failures.append('no_plan() should count, got: %s' % '; '.join(problems))

    # A file that is not pgTAP at all is out of the population.
    _, pop, problems, _ = scan(tree({'e_test.sql': plain}))
    if problems or pop:
        failures.append('a file with no assertion is out of scope, got: %s' % (problems or pop))

    # vendor and quarantine are out of scope.
    root = tree({})
    for d in ('vendor', 'quarantine'):
        os.makedirs(os.path.join(root, 'supabase', 'tests', d))
        with open(os.path.join(root, 'supabase', 'tests', d, 'f.sql'), 'w') as fh:
            fh.write(noplan)
    _, pop, problems, _ = scan(root)
    if problems or pop:
        failures.append('vendor and quarantine are out of scope, got: %s' % (problems or pop))

    # An empty tree is a refusal, not a pass.
    empty = tempfile.mkdtemp(prefix='test-plan-empty-')
    scanned, pop, problems, _ = scan(empty)
    if scanned or pop or problems:
        failures.append('an empty tree should report nothing scanned, got: %s'
                        % (scanned, pop, problems))

    # A file named in ci.yml's exclusion table is skipped, and the skip is counted.
    root = tree({'f_test.sql': noplan, 'g_test.sql': body})
    os.makedirs(os.path.join(root, '.github', 'workflows'))
    with open(os.path.join(root, '.github', 'workflows', 'ci.yml'), 'w',
              encoding='utf-8') as fh:
        fh.write('            "supabase/tests/f_test.sql|SEC556|security reviewer|reads as '
                 'authenticated, access revoked"\n')
    excluded = ci_quarantine(root)
    _, pop, problems, skipped = scan(root, excluded or frozenset())
    if problems or pop != ['supabase/tests/g_test.sql'] or skipped != 1:
        failures.append('a file named in ci.yml exclusions should be skipped and counted, '
                        'got pop=%s problems=%s skipped=%s' % (pop, problems, skipped))

    # A two-field exclusion line is a different table and must not be skipped here.
    root = tree({'k_test.sql': noplan})
    os.makedirs(os.path.join(root, '.github', 'workflows'))
    with open(os.path.join(root, '.github', 'workflows', 'ci.yml'), 'w',
              encoding='utf-8') as fh:
        fh.write('            "supabase/tests/k_test.sql|a fixture, not a test"\n')
    excluded = ci_quarantine(root)
    _, pop, problems, skipped = scan(root, excluded or frozenset())
    if skipped != 0 or not any('k_test.sql' in p for p in problems):
        failures.append('a two-field exclusion line must not be read as quarantine, '
                        'got skipped=%s problems=%s' % (skipped, problems))

    # No ci.yml is not an error, but it is not an empty exclusion list either.
    bare = tree({'h_test.sql': noplan})
    if ci_quarantine(bare) is not None:
        failures.append('a tree with no ci.yml should report no exclusion list, got: %r'
                        % (ci_quarantine(bare),))

    if failures:
        for f in failures:
            sys.stderr.write('check_test_plan --self-test: %s\n' % f)
        return 1
    print('check_test_plan --self-test: 10 cases, all as expected')
    return 0


def main():
    ap = argparse.ArgumentParser(add_help=True)
    ap.add_argument('--self-test', action='store_true')
    ap.add_argument('--root', default=None)
    args = ap.parse_args()

    if args.self_test:
        return self_test()

    root = args.root or ROOT
    excluded = ci_quarantine(root)
    scanned, pop, problems, skipped = scan(root, excluded or frozenset())
    if scanned == 0:
        sys.stderr.write('test_plan check: no .sql file under %s/supabase/tests, so there is '
                         'nothing to scan and this check cannot answer\n' % root)
        return 2
    for p in problems:
        print('test_plan: %s' % p)
    print('test_plan: %d of %d file(s) under supabase/tests call a pgTAP assertion; '
          '%d of those carry plan( or no_plan('
          % (len(pop), scanned, len(pop) - len(problems)))
    if excluded is None:
        print('test_plan: no .github/workflows/ci.yml under this root, so no exclusion '
              'table was read: a quarantined file would be judged like any other')
    else:
        print('test_plan: %d file(s) skipped, named in ci.yml\'s quarantine table; the count '
              'is printed so the skip cannot grow quietly' % skipped)
    print('test_plan: this proves a planned population did not grow an unplanned member. '
          'It does not prove any plan number is right: counting plan items needs pgTAP\'s own '
          'notion of one, and a grep undercounts a select case that skips in one arm.')
    return 1 if problems else 0


if __name__ == '__main__':
    sys.exit(main())
