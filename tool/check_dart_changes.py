#!/usr/bin/env python3
"""Dart detector: does this diff reach Dart work, or can the Dart gates skip it?

The `analyze` and `test` jobs are required checks, so they run on every head
and always report (if: always()). The steps that need Dart are the ones that
are conditional, not the job - the same shape as `pgtap-rls` and the same
reason: a job-level skip let #1527's diff make a required check vanish, and
branch protection waited on it forever.

This script is the detector those steps read. It takes the changed files on
stdin (one per line, as `git diff --name-only` prints them) and prints exactly
one line: `dart=true` or `dart=false`. Nothing else goes to stdout; a refusal
goes to stderr and exits non-zero.

A file reaches Dart when any of these holds, in this order:

  * it ends in `.dart`, anywhere in the tree. A `.dart` file in a path nobody
    expected - `tool/`, `integration_test/`, `supabase/functions/` - is still
    Dart, and a detector that only knew the paths it was written for would
    have called it no-Dart and let a green no-op cover real work. That is the
    case this script exists to catch, and it is pinned by a test below.
  * it is in a path that can break Dart compilation: the `android` pattern the
    `changes` job already keeps (`android/`, `ios/`, `lib/`, `test/`, the
    build and pubspec files, `assets/`, `tool/`).
  * it matches no class this detector knows. A path with no class is not
    evidence it cannot reach Dart, so it runs the gates - the same fail-open
    as the `unclassified` branch of the `changes` job, which runs the DB gate
    "rather than assume they cannot reach it".

Only a file in a known class that cannot reach Dart - the docs, the schema
and test trees, the workflows, a top-level `.md` - answers `dart=false`. A
diff of only such files is the no-op path, and the workflow says so in the
check run it writes, not in a summary nobody opens.

An empty input is refused, not passed: a detector that has seen no files has
answered nothing, and the workflow treats a refusal as fail-open (the gates
run).
"""

import argparse
import re
import select
import sys

# What can break Dart compilation: the `android` pattern the `changes` job
# keeps. Kept in step with it by hand; if that pattern changes, this one
# changes in the same commit, and the self-test below is what says so.
DART_REACHABLE = re.compile(
    r"^(android/|ios/|lib/|test/|build\.yaml$|l10n\.yaml$|"
    r"analysis_options\.yaml$|pubspec\.(yaml|lock)$|assets/|tool/)"
)

# The classes this detector knows. A file matching none of them is
# unclassified and fails open. Copied from the `known` pattern in the
# `changes` job: the classes that cannot reach SQL are the same classes that
# cannot reach Dart, because both lists are "paths whose content cannot reach
# the thing being gated". If that pattern changes, this one changes in the
# same commit.
KNOWN = re.compile(
    r"^(android/|ios/|lib/|test/|assets/|supabase/|\.github/|docs/|"
    r"[^/]*\.md$|pubspec\.(yaml|lock)$|build\.yaml$|l10n\.yaml$|"
    r"analysis_options\.yaml$|"
    r"tool/(check_sql_parse|check_rollback_sql|check_rollback_file|"
    r"check_rollback_coverage|check_migration_numbers|check_migration_filenames|"
    r"check_ci_lists|check_cron_reschedule)\.py$|"
    r"tool/(migration_txn_lint\.sh|edge_safety_test\.cjs|"
    r"check_merchant_insert_arity\.py)$)"
)


def classify(files):
    """Return 'true' if any file can reach Dart, 'false' if none can.

    Returns None when there are no files at all: an empty input is refused by
    the caller, not answered.
    """
    seen = [f.strip() for f in files if f.strip()]
    if not seen:
        return None
    for path in seen:
        if path.endswith(".dart"):
            return "true"
        if DART_REACHABLE.match(path):
            return "true"
        if not KNOWN.match(path):
            return "true"
    return "false"


def read_input():
    """Read the changed files from stdin without waiting on an empty one.

    stdin is a pipe the caller filled (the changes job) or /dev/null (an
    empty input, which is refused). It can also be an open pipe with nothing
    in it - a terminal, or a harness that never closes it - and a plain
    read() would wait on that forever, which is how the zero-input probe
    hung on this checker. select() with no data in a second means nobody
    is sending files, so that is an empty input too, refused the same way.
    """
    try:
        ready, _, _ = select.select([sys.stdin], [], [], 1)
    except (OSError, ValueError):
        return []
    if not ready:
        return []
    return sys.stdin.read().splitlines()


def run(out=sys.stdout, err=sys.stderr):
    files = read_input()
    answer = classify(files)
    if answer is None:
        print(
            "dart detector: no changed files were given, so nothing was "
            "classified. An empty input is not a pass.",
            file=err,
        )
        return 1
    print("dart=%s" % answer, file=out)
    return 0


def self_test():
    cases = [
        # A .dart file is Dart wherever it lives. These three are the case the
        # script exists for: a detector that only knew the paths it was
        # written for would have called each of them no-Dart.
        ("a .dart file in lib/", ["lib/main.dart"], "true"),
        ("a .dart file in an unexpected path: tool/",
         ["tool/helper.dart"], "true"),
        ("a .dart file in an unexpected path: integration_test/",
         ["integration_test/app_test.dart"], "true"),
        ("a .dart file in an unexpected path: supabase/functions/",
         ["supabase/functions/foo.dart"], "true"),
        ("a .dart file at the repo root", ["main.dart"], "true"),
        # tool/ is in the Dart-reachable pattern, so any file under it runs
        # the gates - including a change to this detector itself.
        ("a tool script", ["tool/check_ci_lists.py"], "true"),
        ("a change to this detector itself",
         ["tool/check_dart_changes.py"], "true"),
        # Known classes that cannot reach Dart.
        ("docs only", ["docs/guide.md", "README.md"], "false"),
        ("a workflow-only change",
         [".github/workflows/ci.yml"], "false"),
        ("SQL only", ["supabase/migrations/1234_x.sql"], "false"),
        ("a non-Dart file under supabase/functions",
         ["supabase/functions/foo.ts"], "false"),
        # One Dart file among docs is enough.
        ("one .dart file among docs",
         ["docs/guide.md", "lib/foo.dart"], "true"),
        # A path with no class is not evidence it cannot reach Dart.
        ("an unclassified file fails open",
         ["newdir/file.txt"], "true"),
        # Empty input is refused, not passed.
        ("empty input is refused", [], None),
    ]
    failures = 0
    for label, files, expected in cases:
        got = classify(files)
        ok = got == expected
        if not ok:
            failures += 1
        print("self-test %s: %s (expected %s, got %s)"
              % ("ok" if ok else "FAIL", label, expected, got))
    total = len(cases)
    if failures:
        print("self-test: %d of %d cases wrong" % (failures, total))
        return 1
    print("self-test: %d cases ok" % total)
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        return self_test()
    return run()


if __name__ == "__main__":
    sys.exit(main())
