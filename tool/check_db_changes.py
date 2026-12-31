#!/usr/bin/env python3
"""DB detector: does this diff reach database work, or can the pgTAP steps skip it?

`pgtap-rls` is a required check, so the job runs on every head and always
reports (if: always()). The steps that need a database are the ones that are
conditional, not the job - a job-level skip let #1527's diff make a required
check vanish, and branch protection waited on it forever.

That leaves the other half: on a diff with no SQL the job reports success with
every database step skipped, and to anything that reads a status and a
conclusion that green is indistinguishable from "the suite ran and passed".
This script is how the job proves the claim instead of asserting it. It takes
the changed files on stdin (one per line, as `git diff --name-only` prints
them) and prints exactly one line: `db=true` or `db=false`. Nothing else goes
to stdout; a refusal goes to stderr and exits non-zero.

A file reaches the database when any of these holds, in this order:

  * it ends in `.sql`, anywhere in the tree. The extension is the signal, not
    the directory: a migration that reached a directory this detector was not
    written for is exactly the case worth catching, and the cost of the rule
    being too wide is one pgTAP run on a PR that did not need it. A `.sql` file
    in a known class is not swallowed by that class.
  * it matches the database pattern: the schema tree, the workflows that run
    the database, and the tool scripts that build or generate SQL. A change to
    `tool/start_local_db.sh` is pgTAP's own first step, so it is database work
    even though it contains no SQL.
  * it is a `lib/` Dart file and the diff text mentions Supabase, an RPC call
    or a table query. A PR that only changes call sites used to skip the DB
    gate entirely; this is review item 25, kept.
  * it matches no class this detector knows. A path with no class is not
    evidence it cannot reach the database, so it runs the gate - fail open,
    and the workflow names the paths it could not classify.

Only a file in a known class that cannot reach the database - the app trees,
the docs, the workflows' own non-database files, the validating tool scripts -
answers `db=false`.

An empty input is refused, not passed: a detector that has seen no files has
answered nothing, and a no-op green built on it would be a green with nothing
behind it.

The workflow calls this script twice: once in `changes` to decide whether the
database steps run, and once in the `db=false` branch of `pgtap-rls` to check
that answer against the same diff. That second call is the point of this file.
A copy of the rule in the job would prove a copy of the rule, and the two
copies would drift; the fix would become the bug wearing a fix.
"""

from __future__ import annotations

import argparse
import re
import sys

# The database pattern, unchanged from the `changes` job it was lifted out of.
DB_PATTERN = re.compile(
    r"^(supabase/|\.github/workflows/"
    r"|tool/start_local_db\.sh$"
    r"|tool/apply_migration_chain\.py$"
    r"|tool/gen_geo_places_517\.py$"
    r"|tool/gen_geo_boundaries\.py$"
    r"|tool/gen_regions_names_515\.py$"
    r"|tool/gen_regions_names_516\.py$)"
)

# Classes that cannot reach the database. A path on neither this list nor the
# pattern above is unclassified on purpose: that is how the next generator gets
# noticed instead of silently skipped.
KNOWN = re.compile(
    r"^(android/|ios/|lib/|test/|assets/|supabase/|\.github/|docs/|[^/]*\.md$"
    r"|pubspec\.(yaml|lock)$|build\.yaml$|l10n\.yaml$|analysis_options\.yaml$"
    r"|tool/(check_sql_parse|check_rollback_sql|check_rollback_file|check_rollback_coverage"
    r"|check_migration_numbers|check_migration_filenames|check_ci_lists|check_cron_reschedule"
    r"|check_flutter_pin|check_no_assert|check_db_changes|count_test_assertions)\.py$"
    r"|tool/(no_assert_baseline|assert_count_baseline)\.txt$"
    r"|tool/(migration_txn_lint\.sh|edge_safety_test\.cjs|check_merchant_insert_arity\.py)$"
    r"|tools/arb_deep_check\.py$)"
)

DART_FILE = re.compile(r"^lib/.*\.dart$")
SUPABASE_TOUCH = re.compile(r"supabase|Supabase|\.rpc\(|\.from\(")


def classify(files: list[str], diff_text: str = "") -> str | None:
    """'true', 'false', or None when there is nothing to classify."""
    files = [f for f in (line.strip() for line in files) if f]
    if not files:
        return None
    for path in files:
        if path.endswith(".sql") or DB_PATTERN.match(path):
            return "true"
    if any(DART_FILE.match(path) for path in files) and SUPABASE_TOUCH.search(diff_text):
        return "true"
    for path in files:
        if not KNOWN.match(path):
            return "true"
    return "false"


def prove(files: list[str], diff_text: str = "") -> tuple[int, str]:
    """(exit code, message) for the no-op branch's claim that this diff is no database work.

    A diff that does reach the database is refused here, and that is the whole boundary of
    this file: such a diff takes the other branch, where the suite runs. Whether the suite
    that runs actually asserted anything is not a question this detector can answer - a
    green from a file that ran no assertions and a green from a file that ran forty are the
    same bit, and the count is tool/count_test_assertions.py's business, not this file's.
    """
    verdict = classify(files, diff_text)
    if verdict is None:
        return 2, ("refused: no changed files on stdin, so this detector has answered nothing")
    if verdict == "false":
        kept = [f for f in (line.strip() for line in files) if f]
        return 0, "proved: %d changed file(s), none of them reaches the database" % len(kept)
    for path in (p.strip() for p in files if p.strip()):
        if path.endswith(".sql"):
            return 1, ("this diff claims no database work but %s is a .sql file, and a .sql "
                       "file is database work wherever it sits" % path)
        if DB_PATTERN.match(path) or not KNOWN.match(path):
            return 1, ("this diff claims no database work but %s reaches the database" % path)
    return 1, ("this diff claims no database work but a lib/ Dart file touches Supabase, "
               "so the database steps must run")


def run() -> int:
    diff_text = ""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--self-test", action="store_true")
    parser.add_argument("--diff-file", default=None,
                        help="file holding the diff text, for the Supabase call-site rule")
    parser.add_argument("--prove-no-sql", action="store_true",
                        help="exit 1 unless this diff is a proven no-database diff")
    args = parser.parse_args()
    if args.self_test:
        return self_test()
    if args.diff_file:
        try:
            with open(args.diff_file, encoding="utf-8", errors="replace") as fh:
                diff_text = fh.read()
        except OSError as exc:
            print("refused: cannot read %s: %s" % (args.diff_file, exc), file=sys.stderr)
            return 2
    files = sys.stdin.read().splitlines()
    verdict = classify(files, diff_text)
    if verdict is None:
        print("refused: no changed files on stdin, so this detector has answered nothing",
              file=sys.stderr)
        return 2
    if args.prove_no_sql:
        code, message = prove(files, diff_text)
        print(message, file=sys.stderr if code else sys.stdout)
        return code
    print("db=%s" % verdict)
    return 0


def self_test() -> int:
    cases = [
        # Reach the database.
        ("a migration", ["supabase/migrations/1234_x.sql"], "", "true"),
        ("a pgTAP test", ["supabase/tests/0001_x.sql"], "", "true"),
        ("a workflow edit", [".github/workflows/ci.yml"], "", "true"),
        ("the local database script", ["tool/start_local_db.sh"], "", "true"),
        ("a lib call site touching supabase",
         ["lib/features/x.dart"], "+ final rows = await supabase.from('t').select();", "true"),
        # The case this file exists for: a .sql file under a directory the
        # database pattern does not name. It is not in the pattern, so it is
        # not in KNOWN either, so it is unclassified and runs the gate. A
        # detector that classified by extension alone would call it no-database
        # and let a green no-op cover a schema change.
        ("a .sql file outside supabase/", ["db/adhoc/fix.sql"], "", "true"),
        ("a .sql file under a tool fixture", ["tool/fixtures/x/1002_base.sql"], "", "true"),
        # The extension decides, not the directory: a .sql file inside a class that
        # otherwise cannot reach the database is still database work, because the thing
        # being defended against is a migration that is not where anyone expected it.
        ("a .sql file inside a known class", ["test/fixtures/x.sql"], "", "true"),
        ("a .sql file at the tree root", ["adhoc_fix.sql"], "", "true"),
        # Known classes that cannot reach the database.
        ("docs only", ["docs/guide.md", "README.md"], "", "false"),
        ("Dart with no Supabase touch", ["lib/features/x.dart"], "- final x = 1;", "false"),
        ("a validating tool script", ["tool/check_sql_parse.py"], "", "false"),
        # One database-reaching file among docs is enough.
        ("one migration among docs",
         ["docs/guide.md", "supabase/migrations/1234_x.sql"], "", "true"),
        # Empty input is refused, not passed.
        ("empty input is refused", [], "", None),
        # The boundary, pinned because it is the case this file cannot answer: a diff that
        # does touch SQL classifies db=true, so the no-op branch never runs for it and
        # nothing here speaks about whether the suite asserted anything. A green from a
        # suite that ran zero assertions is count_test_assertions.py's business.
        ("a diff that touches SQL is never a proved no-op",
         ["supabase/tests/0001_x.sql"], "", "true"),
    ]
    failures = 0
    for label, files, diff_text, expected in cases:
        got = classify(files, diff_text)
        ok = got == expected
        if not ok:
            failures += 1
        print("self-test %s: %s (expected %s, got %s)"
              % ("ok" if ok else "FAIL", label, expected, got))
    # The proof path, exercised directly: the classifier answering "true" is not the same
    # as the branch refusing, and only the refusal keeps a no-op green honest.
    proof_cases = [
        ("a docs-only diff is proved", ["docs/guide.md"], "", 0),
        ("an empty diff is refused", [], "", 2),
        ("a migration is refused and named",
         ["supabase/migrations/1234_x.sql"], "", 1),
        ("an unclassified .sql file is refused and named",
         ["scripts/adhoc/fix.sql"], "", 1),
        ("a .sql file inside a known class is refused and named",
         ["test/fixtures/x.sql"], "", 1),
        ("a lib call site touching Supabase is refused",
         ["lib/features/x.dart"], "await supabase.from('t').select();", 1),
    ]
    for label, files, diff_text, expected in proof_cases:
        code, message = prove(files, diff_text)
        ok = code == expected
        if not ok:
            failures += 1
        print("self-test %s: %s (expected exit %s, got %s: %s)"
              % ("ok" if ok else "FAIL", label, expected, code, message))
    total = len(cases) + len(proof_cases)
    if failures:
        print("self-test: %d of %d cases wrong" % (failures, total))
        return 1
    print("self-test: %d cases ok" % total)
    return 0


def main() -> int:
    return run()


if __name__ == "__main__":
    sys.exit(main())
