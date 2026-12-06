#!/usr/bin/env python3
"""Migration filename guard: a file the CLI will not apply must not pass CI.

`supabase db start` applies a migration only when its filename matches the CLI's
own pattern, `^([0-9]+)_(.*)\\.sql$`, and skips the rest with one log line -

    Skipping migration 424a_hardening_acl_and_helpers.sql... (file name must match pattern "<timestamp>_name.sql")

- and the job still concludes success. Master run 47603017949 is the evidence:
job "pgTAP RLS negative tests" 145935358496 passed with two of those lines in
its log, so the two files they named were never applied to a database this chain
built, and nothing in CI said so.

So this guard reads the same directory the CLI reads and fails when a file in it
would be skipped. There are three failures, because there are three fixes:

  * a .sql file whose name does not match the pattern. The fix is not a rename
    (a rename reorders the chain); it is to carry the contents in a numbered
    migration and retire the file.
  * an exception entry whose file is gone. The exception has outlived its
    reason, and a gate that stays green after the fix has stopped watching.
    Delete the entry in the same PR that removes the file.
  * a ceiling that no longer matches the list. The ceiling is what stops a new
    exception being appended without a decision, so it has to come down with
    every retirement, in the same edit.

Non-.sql files are not migrations and are not read at all: SUPERSEDED.txt draws
a skip line from the CLI too and is meant to sit there. The number of .sql files
read is printed on every run, so the size of the tree is never inferred from
prose.

The pattern is the CLI's, not Python's idea of a digit: `[0-9]`, ASCII only. A
`\\d` here would accept ٧٤٩_fix.sql, which the CLI skips, and a guard that
accepts a filename the real pattern rejects is the defect it was written to
close. A test for exactly that case is in the self-test.

Exit codes: 0 clean, 1 findings, 3 could not read the directory.
"""

import argparse
import re
import sys
import tempfile
from pathlib import Path

# The CLI's own pattern is ^([0-9]+)_(.*)\.sql$ - ASCII digits, then a name.
# [^/] rather than . keeps a path separator from being read as part of a name.
PATTERN = re.compile(r"^[0-9]+_[^/]*\.sql$")
PATTERN_TEXT = "<digits>_<name>.sql"

# Each entry names its file, why it is still excused, and who owns removing it.
# The ceiling below must equal this list's length; both come down together.
EXCEPTIONS = [
    {
        "file": "424a_hardening_acl_and_helpers.sql",
        "reason": "skipped by the CLI since it was added; its nine REVOKE EXECUTE statements are carried in a numbered migration instead of a rename",
        "owner": "cashier team, migration 905",
    },
    {
        "file": "424b_prod_backports.sql",
        "reason": "skipped by the CLI since it was added; a fresh build gets its effects from the numbered migration that carries them",
        "owner": "cashier team, migration 905",
    },
]
EXCEPTION_CEILING = 2

# A floor, not a count. The guard's job is to prove the tree it read is the tree
# the CLI will read, and a run that reads nothing has proved nothing: zero
# conforming, zero excused, exit 0 is a green light for an empty check, which is
# the silent skip this file exists to close, one level up. 405 .sql files exist
# at the head this landed on; 300 is deliberately far enough below that ordinary
# work never touches it, and a real shrink below it is a decision someone makes
# here, with the number in front of them.
MIN_EXPECTED_SQL_FILES = 300


def scan(directory):
    """Return (conforming, nonconforming, ignored) for *.sql under directory."""
    conforming, nonconforming, ignored = [], [], []
    for path in sorted(Path(directory).iterdir()):
        if not path.is_file():
            continue
        if not path.name.endswith(".sql"):
            ignored.append(path.name)
            continue
        if PATTERN.match(path.name):
            conforming.append(path.name)
        else:
            nonconforming.append(path.name)
    return conforming, nonconforming, ignored


def floor_problem(total, floor):
    """Return a problem when the tree is too small to be the tree, else None."""
    if floor is None or total >= floor:
        return None
    return (
        "floor",
        f"read {total} .sql file(s) under supabase/migrations and the floor is {floor}. A run that "
        f"reads nothing, or next to nothing, proves nothing: a guard that counts zero files and "
        f"exits 0 is a green light for a check that did not happen. If the tree really did shrink "
        f"this far, lower MIN_EXPECTED_SQL_FILES here, deliberately, in the same change.",
    )


def check(directory, exceptions=None, ceiling=None, floor=None):
    """Return (problems, lines). problems is a list of (kind, text) pairs."""
    exceptions = EXCEPTIONS if exceptions is None else exceptions
    ceiling = EXCEPTION_CEILING if ceiling is None else ceiling
    directory = Path(directory)
    if not directory.is_dir():
        return [("unreadable", f"{directory} is not a directory")], []

    conforming, nonconforming, ignored = scan(directory)
    excused_by_name = {e["file"]: e for e in exceptions}
    problems, lines = [], []

    lines.append(
        f"migration filenames: read {len(conforming) + len(nonconforming)} .sql files under {directory}"
    )
    for name in ignored:
        lines.append(f"  ignored (not .sql): {name}")

    for name in nonconforming:
        if name in excused_by_name:
            entry = excused_by_name[name]
            lines.append(f"  excused: {name}  ({entry['owner']})")
            continue
        problems.append(
            (
                "nonconforming",
                f"{name}: does not match {PATTERN_TEXT}, so `supabase db start` prints "
                f'"Skipping migration {name}... (file name must match pattern "<timestamp>_name.sql")" '
                f"and the job still concludes success. Carry its contents in a numbered migration; "
                f"do not rename it, a rename reorders the chain.",
            )
        )

    present = set(conforming) | set(nonconforming)
    for name, entry in excused_by_name.items():
        if name not in present:
            problems.append(
                (
                    "stale-exception",
                    f"{name}  ({entry['owner']}): the file is gone, so this exception is no longer "
                    f"excusing anything. Delete the entry in the same PR that removed the file, and "
                    f"lower EXCEPTION_CEILING to the new count in the same edit.",
                )
            )

    if len(exceptions) != ceiling:
        problems.append(
            (
                "ceiling-mismatch",
                f"{len(exceptions)} exception(s) are listed and EXCEPTION_CEILING is {ceiling}. The "
                f"ceiling is what makes a new exception a decision rather than an append, so it has "
                f"to equal the list: retiring an entry lowers it in the same edit, and adding one "
                f"raises it deliberately.",
            )
        )

    total = len(conforming) + len(nonconforming)
    floor_hit = floor_problem(total, floor)
    if floor_hit is not None:
        problems.append(floor_hit)

    unexcused = sum(1 for name in nonconforming if name not in excused_by_name)
    lines.append(
        f"{len(conforming)} conform, {len(exceptions)} excused of a ceiling of {ceiling}, "
        f"{unexcused} unexcused"
    )
    return problems, lines


def report(problems, lines):
    for line in lines:
        print(line)
    if not problems:
        print(
            "OK: every .sql file under supabase/migrations is one the CLI will apply, "
            "or an excused skip listed above"
        )
        return 0
    print("")
    groups = [
        ("nonconforming", "FAIL: {n} .sql file(s) the CLI will skip and CI would call green:"),
        ("stale-exception", "FAIL: {n} exception(s) that name a file no longer in the tree:"),
        ("ceiling-mismatch", "FAIL: the exception ceiling does not match the list:"),
        ("floor", "FAIL: the tree read is too small to be the tree:"),
        ("unreadable", "FAIL: nothing was read:"),
    ]
    for kind, heading in groups:
        texts = [text for k, text in problems if k == kind]
        if not texts:
            continue
        print(heading.format(n=len(texts)))
        for text in texts:
            print(f"  {text}")
    return 1


def self_test():
    """Prove every failure fires and a clean tree passes, on trees built here."""
    exc_a = {"file": "424a_hardening_acl_and_helpers.sql", "reason": "r", "owner": "o"}
    cases = [
        # name, files, exceptions, ceiling, expected problem count, expected kinds
        ("clean", ["749_settlement_fix.sql", "903_incremental_pull_one_snapshot.sql", "SUPERSEDED.txt"], [], 0, 0, []),
        ("one bad name", ["749_settlement_fix.sql", "424c_extra.sql"], [], 0, 1, ["nonconforming"]),
        ("bad name that is excused", ["424a_hardening_acl_and_helpers.sql"], [exc_a], 1, 0, []),
        ("stale exception", ["749_settlement_fix.sql"], [exc_a], 1, 1, ["stale-exception"]),
        ("ceiling above the list", ["424a_hardening_acl_and_helpers.sql"], [exc_a], 2, 1, ["ceiling-mismatch"]),
        ("ceiling below the list", ["424a_hardening_acl_and_helpers.sql"], [exc_a], 0, 1, ["ceiling-mismatch"]),
        # the CLI's pattern is [0-9]; Python's \d would accept these and skip them in CI
        ("non-ASCII digits", ["\u0667\u0664\u0669_fix.sql"], [], 0, 1, ["nonconforming"]),
        ("non-ASCII digits, full-width", ["\uff17\uff14\uff19_fix.sql"], [], 0, 1, ["nonconforming"]),
        ("a leading dot is not a migration", [".749_fix.sql.swp"], [], 0, 0, []),
        # the floor is what stops a wrong tree reading as a clean one
        ("empty tree under a floor", [], [], 0, 1, ["floor"]),
        ("one file under a floor", ["749_settlement_fix.sql"], [], 0, 1, ["floor"]),
    ]
    failures = 0
    for name, files, exceptions, ceiling, want_problems, want_kinds in cases:
        with tempfile.TemporaryDirectory() as tmp:
            for f in files:
                Path(tmp, f).write_text("-- fixture\n")
            want_floor = 300 if want_kinds == ["floor"] else None
            problems, _ = check(tmp, exceptions, ceiling, want_floor)
            kinds = [kind for kind, _ in problems]
            if len(problems) != want_problems or sorted(kinds) != sorted(want_kinds):
                failures += 1
                print(f"  SELF-TEST FAIL {name}: got {len(problems)} {kinds}, want {want_problems} {want_kinds}")
            else:
                print(f"  self-test ok: {name}")
    if failures:
        print(f"SELF-TEST FAILED: {failures} of {len(cases)} cases")
        return 1
    print(f"self-test: {len(cases)} of {len(cases)} cases behaved as intended")
    return 0


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--dir", default="supabase/migrations")
    ap.add_argument("--floor", type=int, default=MIN_EXPECTED_SQL_FILES,
                    help="minimum .sql files a real run must read (default %(default)s)")
    ap.add_argument("--self-test", action="store_true")
    args = ap.parse_args()
    if args.self_test:
        return self_test()
    if not Path(args.dir).is_dir():
        print(f"FAIL: {args.dir} is not a directory, so nothing was read", file=sys.stderr)
        return 3
    try:
        problems, lines = check(args.dir, floor=args.floor)
    except Exception as err:  # noqa: BLE001 - a guard that cannot run must not pass
        print(f"FAIL: the guard could not evaluate {args.dir}: {type(err).__name__}: {err}", file=sys.stderr)
        return 3
    return report(problems, lines)


if __name__ == "__main__":
    sys.exit(main())
