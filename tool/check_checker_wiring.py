#!/usr/bin/env python3
"""Refuse a `tool/check_*.py` that no workflow names.

Why this exists: the repository's checkers are not discovered by anything. A CI job
runs each one by name, so a checker that ships with a `--self-test`, refuses an
empty input, and is named by nobody has never run against the repository - and no
other check says so. `check_self_test_coverage.py` proves every checker carries a
self-test; `check_zero_input_refusal.py` proves every checker refuses an empty
input. Both are true of a checker that runs nowhere. That is the note this
repository keeps replacing, one layer down.

What this proves, and what it does not. It proves a checker's name appears in a
workflow file, on a line that is not a comment and not a step's display name. It
does not prove the step fires on the trigger you are reading: a checker named in a
workflow that runs only on `workflow_dispatch`, or behind a path filter that the
change does not match, is wired and still never runs. That difference is exactly
"ran and passed" against "ran somewhere else", and a presence check that reads as
a trigger check is the note in a louder voice. The limit is printed with every run
rather than left for a reader to assume.

Usage:
    python3 tool/check_checker_wiring.py [--root DIR]

Exit codes:
    0  every tool/check_*.py is named by a workflow file
    1  a checker is named by none, or there is nothing to check at all
"""
import argparse
import glob
import os
import re
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# A line that names a checker without running it. A comment is a note to a reader;
# a step's `name:` is a label in the log. Neither is a step.
NOT_A_RUN = re.compile(r'^\s*(#|-\s+name:|name:)')


def scan(root):
    """Return (checkers, workflows, unwired, problems)."""
    checkers = sorted(os.path.relpath(p, root)
                      for p in glob.glob(os.path.join(root, 'tool', 'check_*.py')))
    workflows = sorted(glob.glob(os.path.join(root, '.github', 'workflows', '*.yml'))
                       + glob.glob(os.path.join(root, '.github', 'workflows', '*.yaml')))
    problems = []
    if not checkers:
        return 0, 0, [], ['no tool/check_*.py was found under %s, so nothing was checked. '
                          'An empty input is not a pass.' % os.path.relpath(root, root)]
    if not workflows:
        return len(checkers), 0, [], ['no workflow file was found under .github/workflows, so '
                                      'no checker could be shown to run. An empty input is not '
                                      'a pass.']

    lines = []
    for path in workflows:
        with open(path, encoding='utf-8', errors='replace') as fh:
            for text in fh:
                if not NOT_A_RUN.match(text):
                    lines.append(text)
    blob = ''.join(lines)

    unwired = []
    for rel in checkers:
        name = os.path.basename(rel)
        if name not in blob:
            unwired.append(rel)
    for rel in unwired:
        problems.append('%s is named by no workflow, so nothing in CI ever runs it. Add a step '
                        'that runs it (with --self-test first, as the other checkers are), or '
                        'delete the checker: a check that runs nowhere is a note that exits 0.'
                        % rel)
    return len(checkers), len(workflows), unwired, problems


def self_test():
    """Prove the scan fails on an unwired checker, and only on that."""
    failures = []
    cases = [
        ('every checker named by a run line', 'run: python3 tool/check_a.py\n', 0),
        ('a checker named only in a comment', '# see tool/check_a.py\nrun: echo hi\n', 1),
        ('a checker named only as a step label', '- name: Run tool/check_a.py\nrun: echo hi\n', 1),
        ('a checker named nowhere', 'run: echo hi\n', 1),
    ]
    for label, workflow, want in cases:
        root = tempfile.mkdtemp(prefix='checker-wiring-selftest-')
        os.makedirs(os.path.join(root, 'tool'))
        os.makedirs(os.path.join(root, '.github', 'workflows'))
        with open(os.path.join(root, 'tool', 'check_a.py'), 'w', encoding='utf-8') as fh:
            fh.write('#!/usr/bin/env python3\n')
        with open(os.path.join(root, '.github', 'workflows', 'ci.yml'), 'w',
                  encoding='utf-8') as fh:
            fh.write(workflow)
        _, _, _, problems = scan(root)
        if len(problems) != want:
            failures.append('%s: expected %d problem(s), got %d: %s'
                            % (label, want, len(problems), '; '.join(problems)[:200] or 'none'))

    # A checker that is not a check_*.py is out of scope by name.
    root = tempfile.mkdtemp(prefix='checker-wiring-selftest-')
    os.makedirs(os.path.join(root, 'tool'))
    os.makedirs(os.path.join(root, '.github', 'workflows'))
    with open(os.path.join(root, 'tool', 'check_a.py'), 'w', encoding='utf-8') as fh:
        fh.write('#!/usr/bin/env python3\n')
    with open(os.path.join(root, 'tool', 'apply_migration.py'), 'w', encoding='utf-8') as fh:
        fh.write('#!/usr/bin/env python3\n')
    with open(os.path.join(root, '.github', 'workflows', 'ci.yml'), 'w', encoding='utf-8') as fh:
        fh.write('run: python3 tool/check_a.py\n')
    _, _, _, problems = scan(root)
    if problems:
        failures.append('a tool/ script that is not a checker should be out of scope, got: %s'
                        % '; '.join(problems)[:200])

    # Nothing to check is a refusal, not a pass.
    empty = tempfile.mkdtemp(prefix='checker-wiring-empty-')
    _, _, _, problems = scan(empty)
    if not problems:
        failures.append('an empty tree should fail, got a pass')

    # Checkers but no workflows is a refusal, not a pass.
    root = tempfile.mkdtemp(prefix='checker-wiring-nowf-')
    os.makedirs(os.path.join(root, 'tool'))
    with open(os.path.join(root, 'tool', 'check_a.py'), 'w', encoding='utf-8') as fh:
        fh.write('#!/usr/bin/env python3\n')
    _, _, _, problems = scan(root)
    if not problems:
        failures.append('checkers with no workflow file should fail, got a pass')

    if failures:
        for f in failures:
            sys.stderr.write('check_checker_wiring --self-test: %s\n' % f)
        return 1
    print('check_checker_wiring --self-test: %d cases, all as expected' % (len(cases) + 3))
    return 0


def main():
    ap = argparse.ArgumentParser(add_help=True)
    ap.add_argument('--self-test', action='store_true')
    ap.add_argument('--root', default=None)
    args = ap.parse_args()

    if args.self_test:
        return self_test()

    root = args.root or ROOT
    checkers, workflows, unwired, problems = scan(root)
    for p in problems:
        print('checker_wiring: %s' % p)
    print('checker_wiring: %d of %d checker(s) are named by a run line in one of %d workflow '
          'file(s); %d are named by none'
          % (checkers - len(unwired), checkers, workflows, len(unwired)))
    print('checker_wiring: this proves presence, not that the step fires on the trigger you are '
          'reading. A checker named in a workflow that runs only on dispatch, or behind a path '
          'filter the change does not match, is wired and still never runs.')
    return 1 if problems else 0


if __name__ == '__main__':
    sys.exit(main())
