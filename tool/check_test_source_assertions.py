#!/usr/bin/env python3
"""Refuse a test that asserts on the source text of the object it is testing.

Why this exists: six to eight of the quarantined pgTAP files fail for one reason,
and it is not the schema. They assert the text of the thing that implements a
behaviour instead of the behaviour: an md5 of a function body (`424`, `414`), a
substring of a body that turns out to be in a comment (`443`), a policy helper
name the migration calls something else (`405`), a policy's qual text compared to
a copy of itself (`425`), a hardcoded list of the values a constraint happens to
hold (`444`).

The sentence that makes this a rule rather than a preference: those tests fail when
a comment changes and pass when behaviour breaks. That is a check that cannot fail
wearing the opposite mask, and it is worse, because a check that cannot fail is
merely useless while a test that fails on a comment trains everyone to edit the
test.

What to assert instead: the outcome of calling the thing, or the ACL that governs
it. Not the text of the function that implements it, not the name of the helper it
uses, and not the list of values a constraint holds today - derive that list from
the constraint.

What this check covers, and what it does not. It fails on the two shapes it can
read for exactly: a pinned 32-hex hash beside a read of a source object, and a
policy's qual text. A hash computed at runtime and compared with another runtime
measurement in the same file is not one of them: that is a behavioural proof - a
second apply rewrites nothing, or a body did not move - and flagging it taught
people to work around the rule instead of to test. Only a literal hash that a
comment change would invalidate is refused. It counts the other two shapes and prints them
without failing, because the substring shape is in fourteen live files and the
constraint-text shape in others, and turning fourteen reviewed tests red is a
decision for the repository rather than something a checker should do on its own.
It does not read what an assertion means: a baselined line says what the assertion
is for, not that it is right.

Usage:
    python3 tool/check_test_source_assertions.py [--root DIR]

Exit codes:
    0  no file outside the baseline asserts on a source md5 or a policy's qual text
    1  a file joined that population, a baseline line went stale, or there was
       nothing to scan at all
"""
import argparse
import glob
import os
import re
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BASELINE = 'tool/check_test_source_assertions_baseline.txt'

SOURCE = r"(?:pg_get_functiondef\s*\(|prosrc)"
HASH_LITERAL = re.compile(r"'[0-9a-f]{32}'", re.I)
READS_SOURCE = re.compile(SOURCE, re.I)
POLICY_TEXT = re.compile(r"\bpolqual\b", re.I)

# Reported, not failed. See the docstring for why.
BODY_SEARCH = re.compile(
    r"(?:position\s*\([^;]{0,80}\bin\s+" + SOURCE + r"|" + SOURCE + r"\s*(?:not\s+)?(?:i?like|~)\s*')",
    re.I)
CONSTRAINT_TEXT = re.compile(
    r"pg_get_constraintdef\s*\([^;]{0,120}(?:=|<>|is distinct from|\bin\s*\()", re.I)


def load_baseline(path):
    entries, problems = {}, []
    if not os.path.exists(path):
        return entries, problems
    with open(path, encoding='utf-8') as fh:
        for n, line in enumerate(fh, 1):
            line = line.strip()
            if not line or line.startswith('#'):
                continue
            if '|' not in line:
                problems.append('%s:%d: a baseline line needs <path>|<what the assertion is for>'
                                % (os.path.basename(path), n))
                continue
            rel, reason = line.split('|', 1)
            if not reason.strip():
                problems.append('%s:%d: %s has no reason'
                                % (os.path.basename(path), n, rel.strip()))
                continue
            entries[rel.strip()] = reason.strip()
    return entries, problems


def scan(root, baseline_path):
    """Return (scanned, asserting, reported, problems)."""
    tests_dir = os.path.join(root, 'supabase', 'tests')
    files = sorted(glob.glob(os.path.join(tests_dir, '**', '*.sql'), recursive=True))
    if not files:
        return 0, {}, {'body_search': [], 'constraint_text': []}, [
            'no .sql file was found under %s, so nothing was scanned. An empty input is not a '
            'pass.' % os.path.relpath(tests_dir, root)]

    baseline, problems = load_baseline(baseline_path)
    asserting, reported = {}, {'body_search': [], 'constraint_text': []}
    for path in files:
        rel = os.path.relpath(path, root)
        with open(path, encoding='utf-8', errors='replace') as fh:
            text = fh.read()
        if HASH_LITERAL.search(text) and READS_SOURCE.search(text):
            asserting[rel] = 'a pinned hash beside a read of a source object'
        elif POLICY_TEXT.search(text):
            asserting[rel] = "a policy's qual text"
        elif BODY_SEARCH.search(text):
            reported['body_search'].append(rel)
        if CONSTRAINT_TEXT.search(text):
            reported['constraint_text'].append(rel)

    for rel in sorted(asserting):
        if rel not in baseline:
            problems.append('%s asserts on %s instead of on the behaviour or the ACL. Call the '
                            'thing and assert what it did, or derive the list from the catalog, '
                            'or add a line to %s saying what the assertion is for.'
                            % (rel, asserting[rel], os.path.basename(baseline_path)))
    for rel in sorted(baseline):
        if not os.path.exists(os.path.join(root, rel)):
            problems.append('%s is in the baseline and is not in the tree: delete the line' % rel)
        elif rel not in asserting:
            problems.append('%s is in the baseline and no longer asserts on source text: delete '
                            'the line, the list only shrinks' % rel)
    return len(files), asserting, reported, problems


def self_test():
    failures = []

    def tree(body):
        root = tempfile.mkdtemp(prefix='source-assert-selftest-')
        tests = os.path.join(root, 'supabase', 'tests')
        os.makedirs(tests)
        with open(os.path.join(tests, 'case_test.sql'), 'w', encoding='utf-8') as fh:
            fh.write(body)
        return root, os.path.join(root, 'baseline.txt')

    cases = [
        ('a hash computed at runtime and compared with another runtime hash',
         "select md5(prosrc) = md5(pg_get_functiondef('public.f'::regproc)) from pg_proc;\n", 0),
        ('a runtime hash beside a pinned one in the same file',
         "select md5(prosrc), '23fb4da4e061c3b88aa483e234825932' from pg_proc;\n", 1),
        ('a pinned hash beside a read of a body',
         "select prosrc = '23fb4da4e061c3b88aa483e234825932' from pg_proc;\n", 1),
        ('a policy qual text',
         "select pg_get_expr(polqual, polrelid) from pg_policy;\n", 1),
        ('a hash with no source read in the file',
         "select '23fb4da4e061c3b88aa483e234825932';\n", 0),
        ('a behavioural assertion',
         "select public.f();\nassert 1 = 1;\n", 0),
    ]
    for label, body, want in cases:
        root, base = tree(body)
        open(base, 'w').close()
        _, _, _, problems = scan(root, base)
        if len(problems) != want:
            failures.append('%s: expected %d problem(s), got %d: %s'
                            % (label, want, len(problems), '; '.join(problems)[:200] or 'none'))

    # Baselined passes; baselined and no longer asserting fails.
    root, base = tree("select prosrc = '23fb4da4e061c3b88aa483e234825932' from pg_proc;\n")
    with open(base, 'w', encoding='utf-8') as fh:
        fh.write('supabase/tests/case_test.sql|detects which body is installed\n')
    _, _, _, problems = scan(root, base)
    if problems:
        failures.append('a baselined file should pass, got: %s' % '; '.join(problems)[:200])
    root, base = tree("select public.f();\n")
    with open(base, 'w', encoding='utf-8') as fh:
        fh.write('supabase/tests/case_test.sql|detects which body is installed\n')
    _, _, _, problems = scan(root, base)
    if not any('no longer asserts' in p for p in problems):
        failures.append('a baseline line that stopped asserting should fail, got: %s'
                        % ('; '.join(problems)[:200] or 'nothing'))

    # The reported shapes are counted, not failed.
    root, base = tree("select position('auth.uid()' in prosrc) from pg_proc;\n")
    open(base, 'w').close()
    scanned, asserting, reported, problems = scan(root, base)
    if problems or not reported['body_search']:
        failures.append('a body-substring search should be reported and not failed, got: %s'
                        % ('; '.join(problems)[:200] or 'no report'))

    # An empty input is a refusal, not a pass.
    empty = tempfile.mkdtemp(prefix='source-assert-empty-')
    _, _, _, problems = scan(empty, os.path.join(empty, 'baseline.txt'))
    if not problems:
        failures.append('an empty tree should fail, got a pass')

    if failures:
        for f in failures:
            sys.stderr.write('check_test_source_assertions --self-test: %s\n' % f)
        return 1
    print('check_test_source_assertions --self-test: %d cases, all as expected'
          % (len(cases) + 4))
    return 0


def main():
    ap = argparse.ArgumentParser(add_help=True)
    ap.add_argument('--self-test', action='store_true')
    ap.add_argument('--root', default=None)
    ap.add_argument('--baseline', default=None)
    args = ap.parse_args()

    if args.self_test:
        return self_test()

    root = args.root or ROOT
    baseline = args.baseline or os.path.join(root, BASELINE)
    scanned, asserting, reported, problems = scan(root, baseline)
    for p in problems:
        print('source_assert: %s' % p)
    entries, _ = load_baseline(baseline)
    print('source_assert: %d of %d test file(s) assert on the source text of an object (a pinned '
          'hash beside a read of a body, or a policy qual); %d are in the baseline, %d are '
          'new' % (len(asserting), scanned, len(entries),
                   len(set(asserting) - set(entries))))
    print('source_assert: %d file(s) search a function body for a substring and %d compare a '
          'constraint definition to a literal. Those are reported, not failed: the fix is a '
          'decision about live tests, not something a checker should take on its own.'
          % (len(reported['body_search']), len(reported['constraint_text'])))
    for rel in reported['body_search'] + reported['constraint_text']:
        print('source_assert:   %s' % rel)
    print('source_assert: this proves no new md5-of-body or policy-text assertion arrived. It does '
          'not read what an assertion means: a baseline line says what the assertion is for, not '
          'that it is right.')
    return 1 if problems else 0


if __name__ == '__main__':
    sys.exit(main())
