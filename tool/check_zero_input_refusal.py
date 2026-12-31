#!/usr/bin/env python3
"""Prove that every check refuses an empty input, rather than reporting a pass.

The defect this exists for: a completeness check listed a directory that the
step above had already emptied, and printed a pass on zero files. The number was
believed because nothing compared it against a total. A check cannot know the
right total in general. It can always know the total is zero, and zero is the
case that goes green.

So this runs every tool/check_*.py against an empty input and requires a
nonzero exit. Every checker needs an entry in TABLE: one that is not here has
never been shown to refuse, and that absence is itself a failure.

Three outcomes are told apart, because two of them used to look the same:
  refused  nonzero, and the output is a sentence
  crashed  nonzero, and the output is a traceback. Green for the wrong reason:
           the checker fell over instead of refusing, and a missing file today
           is an unreadable file tomorrow
  passed   exit 0 on nothing, which is the failure this file exists for

What this proves: a checker does not pass when it examined nothing.
What it does not prove: that a nonzero count is the right count. Nothing outside
a checker can know its denominator, so that half of the rule is discipline, and
the line that carries it is printed in the summary rather than implied.

Usage:
    python3 tool/check_zero_input_refusal.py [--root DIR] [--self-test]

Exit codes:
    0  every checker refused an empty input with a sentence
    1  a checker passed on nothing, crashed, or has no entry
"""
import argparse
import glob
import os
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# checker -> argv for an empty input. {root} is a temp directory with nothing in
# it, or a path inside it that does not exist.
TABLE = {
    'tool/check_cancellable_workflows.py': ['--root', '{root}'],
    'tool/check_checker_wiring.py': ['--root', '{root}'],
    'tool/check_ci_lists.py': ['--workflow-dir', '{root}'],
    'tool/check_honest_state.py': ['--file', '{root}/AGENTS.md'],
    'tool/check_cron_reschedule.py': ['--root', '{root}'],
    'tool/check_flutter_pin.py': ['--root', '{root}'],
    # Reads the changed files, one per line, from stdin. The probe runs it
    # with no arguments, so its stdin is the probe's empty stdin - that is
    # the empty input, and it must refuse it, not pass on nothing.
    'tool/check_dart_changes.py': [],
    # Reads the changed files, one per line, from stdin, like the Dart detector above:
    # the probe's empty stdin is the empty input, and an empty diff is refused (exit 2)
    # rather than read as "nothing reaches the database".
    'tool/check_db_changes.py': [],
    'tool/check_merchant_insert_arity.py': ['{root}'],
    'tool/check_ar_register.py': ['--root', '{root}'],
    'tool/check_migration_filenames.py': ['--dir', '{root}'],
    'tool/check_migration_numbers.py': ['--dir', '{root}'],
    'tool/check_money_rowcount.py': ['--root', '{root}'],
    # Needs a git checkout and a high-water before it can say anything. Pointed at an empty
    # directory it refuses with a sentence (exit 2), which is the answer it owes: a check that
    # cannot see the tree must not pass on nothing.
    'tool/check_pr_migration_deadness.py': ['--root', '{root}'],
    'tool/check_pr_base.py': ['--pr', '0'],
    # Reads the comments on a pull request and refuses a head no verdict names.
    # Pointed at pull request 0 it refuses rather than passing over an empty
    # comment list: "no pull request number was given", exit 3.
    'tool/check_pr_verdict.py': ['--pr', '0'],
    'tool/check_rollback_coverage.py': ['{root}/none.sql'],
    'tool/check_rollback_file.py': ['{root}/none.sql'],
    # Not a path: this checker's input is a diff plus a database, and with no migration named there
    # is nothing for it to run a rollback of. Its own rule is that an empty list is a refusal rather
    # than a pass - "an empty list here would assert nothing while reading as a pass" - so the probe
    # passes a database URL it never reaches and no files, and requires that refusal.
    'tool/check_rollback_restores.py': ['--db-url', 'postgresql://postgres@127.0.0.1:1/none'],
    # Not a path: its input is a gitleaks report plus a register, and with neither it refuses rather
    # than reporting a history it never read.
    'tool/check_secret_history.py': [],
    'tool/check_rollback_sql.py': ['{root}/none.sql'],
    'tool/check_rule_table.py': ['--file', '{root}/AGENTS.md'],
    'tool/check_self_test_coverage.py': ['--root', '{root}'],
    'tool/check_sql_parse.py': ['{root}/none.sql'],
    'tool/check_test_clock_pins.py': ['--root', '{root}'],
    # Compares the default-ACL query in 1412's DO block with the copy its test carries.
    # Pointed at a tree with no migration and no test it refuses rather than reporting a
    # copy that agrees with nothing: "no supabase/migrations/1412_..., so this check cannot
    # answer", exit 2.
    'tool/check_default_acl_query_copy.py': ['--root', '{root}'],
    'tool/check_ledger.py': ['--root', '{root}'],
    'tool/check_test_source_assertions.py': ['--root', '{root}'],
    # This file is a checker too, and it gets the same question: pointed at a
    # tree with no checkers in it, it must refuse rather than report a clean run
    # over nothing. Its probe finds no files, which is exactly the case below.
    'tool/check_zero_input_refusal.py': ['--root', '{root}'],
    # A checker that arrived on master after this table was written. The table is
    # the population the probe walks, so a checker missing from it is a checker
    # nobody has ever shown to refuse an empty input - which is the defect this
    # check exists to find, found in its own table first.
    'tool/check_chain_registry.py': ['--repo-root', '{root}'],
    # Reads every DO block that compares a token against a function body and refuses a
    # postcheck already true of the pre-image. Pointed at a tree with no migrations it
    # refuses rather than passing over nothing: "postcheck check: no migrations under
    # <dir>/supabase/migrations", exit 2.
    'tool/check_postcheck_tokens.py': ['--tree', '{root}'],
    # Reads the required-context list live from the API and compares it with a
    # recorded baseline. Pointed at a baseline that is not there it refuses
    # rather than passing over nothing: "REFUSED: <path> is missing, so there is
    # nothing to compare against", exit 2. It cannot be pointed at an empty tree,
    # because the tree is not its input; the API is. Its own --self-test covers
    # the case where a baseline exists but records nothing.
    'tool/check_required_contexts.py': ['--baseline', '{root}/none.txt'],
    # Reads the repository impl files and enumerates their await sites. Pointed at
    # a tree with none of them it refuses rather than reporting every site bounded:
    # "no lib/data/repositories/*_repository_impl.dart under <root>, so nothing was
    # checked", exit 1.
    'tool/check_read_bounds.py': ['--root', '{root}'],
    # Refuses a tree with no migrations rather than reporting that no migration added an
    # ASSERT over zero files: "no .sql file was found under <dir>, so nothing was checked",
    # exit 2.
    'tool/check_no_assert.py': ['--dir', '{root}'],
    # Compares a migration's removed-text pattern list with the array that mirrors it in its pgTAP
    # test. Pointed at a tree with no supabase/migrations it refuses rather than comparing two
    # absent lists: "REFUSED: no supabase/migrations under ..., so there is nothing to compare",
    # exit 2. An empty population is the defect it exists to catch, so it is never a pass.
    'tool/check_pattern_lists.py': ['--root', '{root}'],
    # Compares the staging edge-function inventory with the repository.
    # Pointed at an inventory file that is not there (in a tree with no
    # functions either) it refuses rather than passing over nothing:
    # "no supabase/functions/ under ...", exit 2.
    'tool/check_staging_edge_functions.py': ['--inventory', '{root}/none.json',
                                              '--root', '{root}'],
    # Reads tool/*.sh. Pointed at a tree with none of them it refuses rather than reporting a clean
    # tree: "no tool/*.sh under <root>, so nothing was checked", exit 2. A backtick check that passes
    # over an empty directory is a check that reports green when it was pointed at the wrong place.
    'tool/check_echo_backticks.py': ['--root', '{root}'],
}

TRACEBACK = 'Traceback (most recent call last)'


def probe(root, rel, argv, empty):
    args = [sys.executable, os.path.join(root, rel)] + [a.format(root=empty) for a in argv]
    try:
        p = subprocess.run(args, cwd=root, capture_output=True, text=True, timeout=120)
    except subprocess.TimeoutExpired:
        return 'crashed', 'timed out'
    text = (p.stdout or '') + (p.stderr or '')
    tail = text.strip().split('\n')[-1][:120] if text.strip() else '(no output)'
    if p.returncode == 0:
        return 'passed', tail
    if TRACEBACK in text:
        return 'crashed', tail
    return 'refused', tail


def scan(root):
    checkers = sorted(os.path.relpath(p, root)
                      for p in glob.glob(os.path.join(root, 'tool', 'check_*.py')))
    missing = [c for c in checkers if c not in TABLE]
    results = []
    empty = tempfile.mkdtemp(prefix='zero-input-')
    try:
        for rel in checkers:
            if rel not in TABLE:
                continue
            kind, tail = probe(root, rel, TABLE[rel], empty)
            results.append((rel, kind, tail))
    finally:
        shutil.rmtree(empty, ignore_errors=True)
    return checkers, missing, results


def self_test():
    """Prove the runner tells a refusal from a pass and from a crash."""
    d = tempfile.mkdtemp(prefix='zero-selftest-')
    os.makedirs(os.path.join(d, 'tool'))
    bodies = {
        'check_refuses.py': '#!/usr/bin/env python3\nimport sys\nprint("nothing to check, refusing")\nsys.exit(1)\n',
        'check_passes.py': '#!/usr/bin/env python3\nprint("ok, 0 files")\n',
        'check_crashes.py': '#!/usr/bin/env python3\nraise FileNotFoundError("x")\n',
    }
    for name, body in bodies.items():
        with open(os.path.join(d, 'tool', name), 'w', encoding='utf-8') as fh:
            fh.write(body)

    saved = dict(TABLE)
    failures = []
    try:
        TABLE.clear()
        for name in bodies:
            TABLE['tool/' + name] = []
        _, missing, results = scan(d)
        kinds = {rel: kind for rel, kind, _ in results}
        if missing:
            failures.append('expected no missing entries, got %r' % missing)
        if kinds.get('tool/check_refuses.py') != 'refused':
            failures.append('expected the refusing checker to be refused, got %r'
                            % kinds.get('tool/check_refuses.py'))
        if kinds.get('tool/check_passes.py') != 'passed':
            failures.append('expected the passing checker to be caught, got %r'
                            % kinds.get('tool/check_passes.py'))
        if kinds.get('tool/check_crashes.py') != 'crashed':
            failures.append('expected the crashing checker to be told apart, got %r'
                            % kinds.get('tool/check_crashes.py'))
    finally:
        TABLE.clear()
        TABLE.update(saved)
        shutil.rmtree(d, ignore_errors=True)

    if failures:
        for f in failures:
            sys.stderr.write('check_zero_input_refusal --self-test: %s\n' % f)
        return 1
    print('check_zero_input_refusal --self-test: 3 case(s), all as expected')
    return 0


def main():
    ap = argparse.ArgumentParser(add_help=True)
    ap.add_argument('--self-test', action='store_true')
    ap.add_argument('--root', default=None)
    args = ap.parse_args()

    if args.self_test:
        return self_test()

    root = args.root or ROOT
    checkers, missing, results = scan(root)

    problems = 0
    if not checkers:
        print('zero-input: no tool/check_*.py was found under %s, so nothing was '
              'probed. An empty input is not a pass.' % root)
        problems += 1
    for rel in missing:
        print('zero-input: %s has no entry in TABLE, so nothing has ever shown it '
              'refuses an empty input' % rel)
        problems += 1
    for rel, kind, tail in results:
        if kind == 'passed':
            print('zero-input: PASSED ON NOTHING %s exits 0 on an empty input: %s' % (rel, tail))
            problems += 1
        elif kind == 'crashed':
            print('zero-input: CRASHED %s exits nonzero with a traceback, not a refusal: %s'
                  % (rel, tail))
            problems += 1
        else:
            print('zero-input: refused %s: %s' % (rel, tail))

    counts = {}
    for _, kind, _ in results:
        counts[kind] = counts.get(kind, 0) + 1
    print('')
    print('zero-input: %d checker(s) probed: %d refused, %d passed on nothing, %d crashed, '
          '%d missing an entry'
          % (len(checkers), counts.get('refused', 0), counts.get('passed', 0),
             counts.get('crashed', 0), len(missing)))
    print('zero-input: the population is tool/check_*.py - %d Python checkers. Runners outside '
          'that set are NOT covered here: a workflow job, a .sql read or a shell script that '
          'asserts nothing still passes, and this count is not evidence about any of them.'
          % len(checkers))
    print('zero-input: this proves a checker does not pass on nothing. It does not prove a '
          'nonzero count is the right count: nothing outside a checker can know its '
          'denominator, so that half is discipline.')
    return 1 if problems else 0


if __name__ == '__main__':
    sys.exit(main())
