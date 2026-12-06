#!/usr/bin/env python3
"""Migration filename guard: a file the CLI will not apply must not pass CI.

`supabase db start` applies a migration only when its filename matches the CLI's
own pattern, and skips the rest with one log line -

    Skipping migration 424a_hardening_acl_and_helpers.sql... (file name must match pattern "<timestamp>_name.sql")

- and the job still concludes success. Master run 47603017949 is the evidence:
job "pgTAP RLS negative tests" 145935358496 passed with two of those lines in
its log, so the two files they named were never applied to a database this chain
built, and nothing in CI said so.

THE PATTERN IS THE CLI'S, NOT OURS. CLI_PATTERN_SOURCE below is the upstream
pattern copied verbatim from supabase/cli's migration history module
(apps/cli/src/command-internal/migration-history.ts, MIGRATE_FILE_PATTERN) for
the CLI version this repo pins in .github/workflows (3.2.0). There is no second
regex here, because a second regex is how this guard grew two holes in one
afternoon: `\\d` accepted Arabic-Indic digits the CLI skips, and `[^/]*` accepted
a newline the CLI's `.` does not. A pattern written next to the real one drifts
from it, and every drift is silent in the same direction - we accept a name the
CLI refuses.

Two things keep it honest. It is matched with fullmatch, so Python's `$`
(which also matches before a trailing newline, unlike JavaScript's) cannot make
`749_x.sql\\n` pass. And the self-test asserts the vendored string itself and
then pins the behaviours that differ if anyone rewrites it: a non-ASCII digit,
a newline inside the name, a trailing newline, an empty name, a letter after
the digits.

What that cannot do, stated plainly: if upstream ever tightens the pattern, this
copy keeps the old one and the gate goes quiet again. The pin is the CLI version
in the workflows; bumping it means re-reading the upstream pattern and updating
this constant, and the self-test's first case fails the moment the string
changes.

The guard fails on four things, because they have four different fixes:

  * a .sql file whose name does not match the CLI pattern. The fix is not a
    rename (a rename reorders the chain); it is to carry the contents in a
    numbered migration and retire the file.
  * an exception entry whose file is gone. The exception has outlived its
    reason, and a gate that stays green after the fix has stopped watching.
    Delete the entry in the same PR that removes the file.
  * a ceiling or a granted set that no longer matches the list. The count stops
    an append; the granted set stops a swap, where one retired exception is
    replaced by a different bad file and the count never moves.
  * a tree too small to be the tree. A run that reads nothing and exits 0 is a
    green light for a check that did not happen.

Non-.sql files are not migrations and are not read at all: SUPERSEDED.txt draws
a skip line from the CLI too and is meant to sit there. The number of .sql files
read is printed on every run, so the size of the tree is never inferred from
prose, and names are printed with control characters escaped so a newline in a
filename cannot forge a log line.

Exit codes: 0 clean, 1 findings, 3 could not run.
"""

import argparse
import re
import sys
import tempfile
from pathlib import Path

# Verbatim from supabase/cli (MIGRATE_FILE_PATTERN), CLI 3.2.0 as pinned in
# .github/workflows/ci.yml and harness-suites.yml. Do not edit this by hand
# except to follow an upstream change, and say which version you followed.
CLI_PATTERN_SOURCE = r"^([0-9]+)_(.*)\.sql$"
PATTERN = re.compile(CLI_PATTERN_SOURCE)
PATTERN_TEXT = "<digits>_<name>.sql"

# Each entry names its file, why it is still excused, and who owns removing it.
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

# The set the ceiling was granted for, as one line. The count alone lets one
# retired exception be swapped for a different bad file without the number
# moving; this makes that a second, visible edit that has to say why.
EXCEPTIONS_GRANTED = "424a_hardening_acl_and_helpers.sql,424b_prod_backports.sql"

# A floor, not a count. The guard's job is to prove the tree it read is the tree
# the CLI will read, and a run that reads nothing has proved nothing. 405 .sql
# files exist at the head this landed on; 300 is deliberately far enough below
# that ordinary work never touches it, and a real shrink below it is a decision
# someone makes here, with the number in front of them.
MIN_EXPECTED_SQL_FILES = 300


def display(name):
    """Escape control characters so a filename cannot forge a line in the log."""
    return "".join(c if 32 <= ord(c) < 127 else f"\\x{ord(c):02x}" for c in name)


def matches_cli(name):
    """True when the CLI would apply this filename."""
    return PATTERN.fullmatch(name) is not None


def scan(directory):
    """Return (conforming, nonconforming, ignored) for *.sql under directory."""
    conforming, nonconforming, ignored = [], [], []
    for path in sorted(Path(directory).iterdir()):
        if not path.is_file():
            continue
        if not path.name.endswith(".sql"):
            ignored.append(path.name)
            continue
        if matches_cli(path.name):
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


def check(directory, exceptions=None, ceiling=None, granted=None, floor=None):
    """Return (problems, lines). problems is a list of (kind, text) pairs."""
    exceptions = EXCEPTIONS if exceptions is None else exceptions
    ceiling = EXCEPTION_CEILING if ceiling is None else ceiling
    granted = EXCEPTIONS_GRANTED if granted is None else granted
    directory = Path(directory)
    if not directory.is_dir():
        return [("unreadable", f"{directory} is not a directory")], []

    conforming, nonconforming, ignored = scan(directory)
    excused_by_name = {e["file"]: e for e in exceptions}
    problems, lines = [], []

    total = len(conforming) + len(nonconforming)
    lines.append(f"migration filenames: read {total} .sql files under {directory}")
    for name in ignored:
        lines.append(f"  ignored (not .sql): {display(name)}")

    for name in nonconforming:
        if name in excused_by_name:
            entry = excused_by_name[name]
            lines.append(f"  excused: {display(name)}  ({entry['owner']})")
            continue
        problems.append(
            (
                "nonconforming",
                f"{display(name)}: does not match the CLI pattern {CLI_PATTERN_SOURCE} "
                f"({PATTERN_TEXT}), so `supabase db start` prints "
                f'"Skipping migration {display(name)}... (file name must match pattern "<timestamp>_name.sql")" '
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
                    f"{display(name)}  ({entry['owner']}): the file is gone, so this exception is no "
                    f"longer excusing anything. Delete the entry in the same PR that removed the "
                    f"file, lower EXCEPTION_CEILING to the new count, and update EXCEPTIONS_GRANTED, "
                    f"all in that same edit.",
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

    granted_set = tuple(sorted(x.strip() for x in granted.split(",") if x.strip()))
    listed_set = tuple(sorted(excused_by_name))
    if granted_set != listed_set:
        problems.append(
            (
                "exception-set",
                f"the exceptions listed are {list(listed_set)} and EXCEPTIONS_GRANTED records "
                f"{list(granted_set)}. A ceiling only counts entries, so without this one retired "
                f"exception could be swapped for a different bad file and the count would never "
                f"move. If the set really did change, update EXCEPTIONS_GRANTED in the same edit and "
                f"say in the commit why that file is excused.",
            )
        )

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
            "OK: every .sql file under supabase/migrations matches the CLI pattern, "
            "or is an excused skip listed above"
        )
        return 0
    print("")
    groups = [
        ("nonconforming", "FAIL: {n} .sql file(s) the CLI will skip and CI would call green:"),
        ("stale-exception", "FAIL: {n} exception(s) that name a file no longer in the tree:"),
        ("ceiling-mismatch", "FAIL: the exception ceiling does not match the list:"),
        ("exception-set", "FAIL: the exceptions are not the set the ceiling was granted for:"),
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
    """Prove the pattern is the CLI's, and that every failure fires."""
    exc_a = {"file": "424a_hardening_acl_and_helpers.sql", "reason": "r", "owner": "o"}
    exc_b = {"file": "424b_prod_backports.sql", "reason": "r", "owner": "o"}
    granted_both = "424a_hardening_acl_and_helpers.sql,424b_prod_backports.sql"

    # The vendored pattern, pinned. If someone rewrites it, this fails first.
    pattern_cases = [
        ("749_settlement_fix.sql", True),
        ("20261206010101_x.sql", True),
        ("749_.sql", True),                       # upstream (.*) allows an empty name
        ("424a_hardening_acl_and_helpers.sql", False),   # a letter after the digits
        (".749_x.sql", False),                    # leading dot
        ("\u0667\u0664\u0669_fix.sql", False),    # Arabic-Indic digits: [0-9] only
        ("\uff17\uff14\uff19_fix.sql", False),    # full-width digits
        ("749_fix\nname.sql", False),             # newline inside the name: '.' stops at it
        ("749_fix.sql\n", False),                 # trailing newline: fullmatch, not $
        ("749_fix.sql", True),
    ]
    failures = 0
    for name, want in pattern_cases:
        got = matches_cli(name)
        if got != want:
            failures += 1
            print(f"  SELF-TEST FAIL pattern {display(name)}: matches={got}, want {want}")
    if failures == 0:
        print(f"  self-test ok: the pattern is the CLI's, {len(pattern_cases)} cases")
    if PATTERN.flags & re.DOTALL:
        failures += 1
        print("  SELF-TEST FAIL: the pattern was compiled with DOTALL, which lets '.' match a newline")
    if PATTERN.pattern != CLI_PATTERN_SOURCE:
        failures += 1
        print("  SELF-TEST FAIL: the compiled pattern is not the vendored CLI pattern")

    tree_cases = [
        # name, files, exceptions, ceiling, granted, floor, expected kinds
        ("clean", ["749_settlement_fix.sql", "903_incremental_pull_one_snapshot.sql", "SUPERSEDED.txt"], [], 0, "", None, []),
        ("one bad name", ["749_settlement_fix.sql", "424c_extra.sql"], [], 0, "", None, ["nonconforming"]),
        ("bad name that is excused", [exc_a["file"]], [exc_a], 1, exc_a["file"], None, []),
        ("stale exception", ["749_settlement_fix.sql"], [exc_a], 1, exc_a["file"], None, ["stale-exception"]),
        ("ceiling above the list", [exc_a["file"]], [exc_a], 2, exc_a["file"], None, ["ceiling-mismatch"]),
        ("ceiling below the list", [exc_a["file"]], [exc_a], 0, exc_a["file"], None, ["ceiling-mismatch"]),
        # the count matches, the set does not: a retired exception swapped for another bad file
        ("exception swapped, count unchanged", ["749_settlement_fix.sql", exc_b["file"]], [exc_b], 1, exc_a["file"], None, ["exception-set"]),
        ("empty tree under a floor", [], [], 0, "", 300, ["floor"]),
        ("one file under a floor", ["749_settlement_fix.sql"], [], 0, "", 300, ["floor"]),
    ]
    for name, files, exceptions, ceiling, granted, floor, want_kinds in tree_cases:
        with tempfile.TemporaryDirectory() as tmp:
            for f in files:
                Path(tmp, f).write_text("-- fixture\n")
            problems, _ = check(tmp, exceptions, ceiling, granted, floor)
            kinds = [kind for kind, _ in problems]
            if sorted(kinds) != sorted(want_kinds):
                failures += 1
                print(f"  SELF-TEST FAIL {name}: got {kinds}, want {want_kinds}")
            else:
                print(f"  self-test ok: {name}")

    total_cases = len(pattern_cases) + 2 + len(tree_cases)
    if failures:
        print(f"SELF-TEST FAILED: {failures} of {total_cases} cases")
        return 1
    print(f"self-test: {total_cases} of {total_cases} cases behaved as intended")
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
