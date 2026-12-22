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
read for exactly: a pinned 32-hex hash in a file that reads a source object (an md5
of a body, or a policy's qual text). It counts the other shapes and prints them
without failing, because the substring shape is in fourteen live files and the
constraint-text shape in others, and turning fourteen reviewed tests red is a
decision for the repository rather than something a checker should do on its own.
It does not read what an assertion means: a baselined line says what the assertion
is for, not that it is right.

A PIN IS NOT A MEASUREMENT, AND THIS USED TO CONFUSE THEM. The rule above is about
a hash baked into a test as an expectation: it fails when the source changes for an
innocent reason, which is what trains people to edit the test. A file that captures
md5(prosrc) and length, runs the migration, and compares the value to the value it
captured is doing the opposite - it pins nothing and proves the object did not move.
1243_reapply_is_a_noop_test.sql is that shape, and the first version of this check
refused it for containing the word prosrc. So the test for a pin is a 32-hex
literal beside a read of a source object, not a read of a source object on its own.
Files that capture a source md5 and pin no hash are printed, not failed, so the
population stays visible instead of disappearing from the report.

THE BASELINE MOVES WITH THE RULE, IN THE SAME COMMIT. Narrowing what counts as a
pin makes baseline lines stale - the checker then says "is in the baseline and no
longer asserts on source text: delete the line" - and deleting those lines is only
correct where the new rule is. On a branch that still carries the old classifier the
same files are flagged, so the deletion turns them into new violations instead. A
branch with the rule and not the baseline fails here, because the file is flagged as
new. The other direction does not: a branch with the baseline and not the rule passes and
prints "0 are new", because this check reads one tree and never reads AGENTS.md. R13 names
that direction NOT ENFORCED for exactly that reason, so it is a reviewer's obligation and
not something this file can be trusted to catch.

What it cannot distinguish, stated so nobody reads more into a pass than is there:
* a 32-hex literal in the file that has nothing to do with the body it also reads
  (a blob hash, a checksum of a fixture) is treated as a pin. Over-flagging is the
  safe direction; the fix is a baseline line, not a narrower rule.
* a pin assembled at run time - a hash concatenated from parts, or read from a
  table - is invisible to it.
* a captured value compared to a value captured somewhere the regex cannot see
  (another session, a dblink) looks exactly like the shape this admits.

Usage:
    python3 tool/check_test_source_assertions.py [--root DIR]

Exit codes:
    0  no file outside the baseline pins a source hash or a policy's qual text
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
MD5_OF_SOURCE = re.compile(r"md5\s*\(\s*" + SOURCE, re.I)
HASH_LITERAL = re.compile(r"'[0-9a-f]{32}'", re.I)
READS_SOURCE = re.compile(SOURCE, re.I)
POLICY_TEXT = re.compile(r"\bpolqual\b", re.I)

# Reported, not failed. See the docstring for why.
BODY_SEARCH = re.compile(
    r"(?:position\s*\([^;]{0,80}\bin\s+" + SOURCE + r"|" + SOURCE + r"\s*(?:not\s+)?(?:i?like|~)\s*')",
    re.I)
CONSTRAINT_TEXT = re.compile(
    r"pg_get_constraintdef\s*\([^;]{0,120}(?:=|<>|is distinct from|\bin\s*\()", re.I)


def classify(text):
    """Name the shape this file asserts on, or None if it is not a source assertion.

    A pin is a literal expectation beside a read of the source: the file says what
    the body must hash to. A file that only reads the hash and compares it to a
    value it captured itself pins nothing (1243's re-apply test), so the read alone
    is not enough - that was the defect this rule had.
    """
    if POLICY_TEXT.search(text):
        return "a policy's qual text"
    if HASH_LITERAL.search(text) and READS_SOURCE.search(text):
        return 'a pinned hash beside a read of a source object'
    return None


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
        return 0, {}, {'body_search': [], 'constraint_text': [], 'captured_md5': []}, [
            'no .sql file was found under %s, so nothing was scanned. An empty input is not a '
            'pass.' % os.path.relpath(tests_dir, root)]

    baseline, problems = load_baseline(baseline_path)
    asserting, reported = {}, {'body_search': [], 'constraint_text': [], 'captured_md5': []}
    for path in files:
        rel = os.path.relpath(path, root)
        with open(path, encoding='utf-8', errors='replace') as fh:
            text = fh.read()
        shape = classify(text)
        if shape:
            asserting[rel] = shape
        elif MD5_OF_SOURCE.search(text):
            # Measures the body against a value it captured itself. Pins nothing.
            reported['captured_md5'].append(rel)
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
        ('a pinned md5 of a function body',
         "select md5(pg_get_functiondef('public.f'::regproc)) = '23fb4da4e061c3b88aa483e234825932';\n", 1),
        ('a pinned hash beside a read of a body',
         "select prosrc = '23fb4da4e061c3b88aa483e234825932' from pg_proc;\n", 1),
        ('a policy qual text',
         "select pg_get_expr(polqual, polrelid) from pg_policy;\n", 1),
        ('a hash with no source read in the file',
         "select '23fb4da4e061c3b88aa483e234825932';\n", 0),
        ('a behavioural assertion',
         "select public.f();\nassert 1 = 1;\n", 0),
        # The shape this check used to refuse for containing the word prosrc: capture
        # the hash, run the migration, compare the hash to the one it captured. No
        # literal, so nothing is pinned. 1243_reapply_is_a_noop_test.sql is this case
        # in the live tree, and 1398's re-apply section is the second one.
        ('a body hash captured and compared to itself',
         "create temp table b as select md5(prosrc) as m from pg_proc;\n"
         "select is(md5(prosrc), (select m from b)) from pg_proc;\n", 0),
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

    # A captured body hash pins nothing, so it passes - but it must still be counted,
    # or the population disappears from the report and the next reader cannot see it.
    root, base = tree("create temp table b as select md5(prosrc) as m from pg_proc;\n"
                      "select is(md5(prosrc), (select m from b)) from pg_proc;\n")
    open(base, 'w').close()
    scanned, asserting, reported, problems = scan(root, base)
    if problems or not reported['captured_md5']:
        failures.append('a captured body hash should pass and be reported as captured, got: %s'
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
          % (len(cases) + 5))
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
    print('source_assert: %d file(s) capture md5 of a source object and pin no hash, so they '
          'compare a value to a value they captured themselves. That is a measurement, not a '
          'pin, and it is reported rather than failed.' % len(reported['captured_md5']))
    print('source_assert: %d file(s) search a function body for a substring and %d compare a '
          'constraint definition to a literal. Those are reported, not failed: the fix is a '
          'decision about live tests, not something a checker should take on its own.'
          % (len(reported['body_search']), len(reported['constraint_text'])))
    for rel in reported['body_search'] + reported['constraint_text'] + reported['captured_md5']:
        print('source_assert:   %s' % rel)
    print('source_assert: this proves no new md5-of-body or policy-text assertion arrived. It does '
          'not read what an assertion means: a baseline line says what the assertion is for, not '
          'that it is right.')
    return 1 if problems else 0


if __name__ == '__main__':
    sys.exit(main())
