#!/usr/bin/env python3
"""Refuse a tool/check_*.py that ships no --self-test.

Why this exists: a checker that has never been shown to fail on a broken input
is a note that exits 0. The repository has paid for this twice. 613, 614 and 615
shipped rollbacks that did not parse, and nothing noticed because nothing ran
them. A pin measured 442's body while it meant 985's, twice, each time to match
a run that was measuring the harness instead of the database. In both cases the
missing thing was a fixture that fails when the guarded thing breaks.

What this proves, and what it does not: it proves every checker carries a
--self-test. It does not prove that self-test fails on a broken input, because
that would mean running it, and a static scan cannot. Presence is the part a
file can be read for; whether the fixture bites is what CI running
`--self-test` before the check proves, one step at a time.

The baseline is the debt that existed when this check landed. It only shrinks:
a baselined file that gains a --self-test fails this check, so its line has to
be deleted rather than forgotten.

Usage:
    python3 tool/check_self_test_coverage.py [--root DIR]

Exit codes:
    0  every tool/check_*.py carries a --self-test, and nothing baselined has one
    1  a checker ships none, or a baselined checker now has one
"""
import argparse
import glob
import os
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# Known debt at the moment this check landed, and nothing else. Each entry names
# why the file has no self-test yet. Adding a line is the thing this check
# exists to refuse; a reviewer should treat an added line as a defect.
BASELINE = {
    'tool/check_sql_parse.py':
        'it needs pglast, so its self-test has to run under the pinned parser '
        'that CI installs; that fixture is a separate piece of work',
}


def scan(root):
    problems = []
    checkers = sorted(glob.glob(os.path.join(root, 'tool', 'check_*.py')))
    if not checkers:
        problems.append('no tool/check_*.py found under %s: nothing was checked, so '
                        'nothing was proved' % root)
        return problems, 0
    for path in checkers:
        rel = os.path.relpath(path, root)
        with open(path, encoding='utf-8', errors='replace') as fh:
            text = fh.read()
        has = '--self-test' in text
        if not has and rel not in BASELINE:
            problems.append('%s ships no --self-test, so nothing has ever shown it can '
                            'fail' % rel)
        if has and rel in BASELINE:
            problems.append('%s now has a --self-test: the debt is paid, delete its line '
                            'from BASELINE' % rel)
    for rel in BASELINE:
        if not os.path.exists(os.path.join(root, rel)):
            problems.append('%s is in BASELINE and is not in the tree: a debt entry for a '
                            'file that is gone hides nothing and should be deleted' % rel)
    return problems, len(checkers)


def self_test():
    """Prove the scan fails when a checker has no fixture, and only then."""
    cases = []

    def build(name, files, baseline):
        d = tempfile.mkdtemp(prefix='selftest-cov-')
        os.makedirs(os.path.join(d, 'tool'))
        for fn, body in files.items():
            with open(os.path.join(d, 'tool', fn), 'w', encoding='utf-8') as fh:
                fh.write(body)
        globals()['BASELINE'] = baseline
        return d

    with_fixture = '#!/usr/bin/env python3\n# supports --self-test\n'
    without = '#!/usr/bin/env python3\nprint("ok")\n'

    cases.append(('all checkers carry a fixture', {'check_a.py': with_fixture}, {}, 0))
    cases.append(('one checker has none', {'check_a.py': with_fixture, 'check_b.py': without}, {}, 1))
    cases.append(('none is baselined and it has one',
                  {'check_b.py': with_fixture}, {'tool/check_b.py': 'x'}, 1))
    cases.append(('a baselined file that is gone',
                  {'check_a.py': with_fixture}, {'tool/check_z.py': 'x'}, 1))

    saved = dict(BASELINE)
    failures = []
    try:
        for label, files, baseline, want in cases:
            d = build(label, files, dict(baseline))
            problems, _ = scan(d)
            if len(problems) != want:
                failures.append('%s: expected %d problem(s), got %d' % (label, want, len(problems)))
    finally:
        BASELINE.clear()
        BASELINE.update(saved)

    if failures:
        for f in failures:
            sys.stderr.write('check_self_test_coverage --self-test: %s\n' % f)
        return 1
    print('check_self_test_coverage --self-test: %d case(s), all as expected' % len(cases))
    return 0


def main():
    ap = argparse.ArgumentParser(add_help=True)
    ap.add_argument('--self-test', action='store_true')
    ap.add_argument('--root', default=None)
    args = ap.parse_args()

    if args.self_test:
        return self_test()

    problems, n = scan(args.root or ROOT)
    for p in problems:
        print('check_self_test_coverage: %s' % p)
    print('check_self_test_coverage: %d checker(s), %d problem(s)' % (n, len(problems)))
    return 1 if problems else 0


if __name__ == '__main__':
    sys.exit(main())
