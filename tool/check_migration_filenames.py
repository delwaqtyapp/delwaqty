#!/usr/bin/env python3
"""Migration filename guard: a file the CLI will not apply must not pass CI.

`supabase db start` applies a migration only when its filename matches
`<digits>_<name>.sql`. Anything else is skipped with one log line -

    Skipping migration 424a_hardening_acl_and_helpers.sql... (file name must match pattern "<timestamp>_name.sql")

- and the job still concludes success. Master run 47603017949 is the evidence:
job "pgTAP RLS negative tests" 145935358496 passed with two of those lines in
its log, so the two files they named were never applied to a database this chain
built, and nothing in CI said so.

So this guard reads the same directory the CLI reads and fails when a file in it
would be skipped. There are two failures, because there are two fixes:

  * a .sql file whose name does not match the pattern. The fix is not a rename
    (a rename reorders the chain); it is to carry the contents in a numbered
    migration and retire the file.
  * an exception entry whose file is gone. The exception has outlived its
    reason, and a gate that stays green after the fix has stopped watching.
    Delete the entry in the same PR that removes the file.

Non-.sql files are not migrations and are not read at all: SUPERSEDED.txt draws
a skip line from the CLI too and is meant to sit there. The number of .sql files
read is printed on every run, so the size of the tree is never inferred from
prose.

The pattern enforced is the one every applied file in this tree satisfies and
the two skipped files break: digits, then an underscore, then a name. The CLI's
own message says `<timestamp>_name.sql`, but this chain has applied 3- and
4-digit prefixes for its whole history, so a stricter reading would fail the
entire tree.

Exit codes: 0 clean, 1 findings, 3 could not read the directory.
"""

import argparse
import re
import sys
import tempfile
from pathlib import Path

PATTERN = re.compile(r"^\d+_[^/]*\.sql$")
PATTERN_TEXT = "<digits>_<name>.sql"

# Each entry names its file, why it is still excused, and who owns removing it.
# The ceiling only comes down; the self-retirement check below is what makes the
# list disappear when the files do.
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


def check(directory, exceptions=None, ceiling=None):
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
                    f"excusing anything. Delete the entry in the same PR that removed the file; the "
                    f"ceiling of {ceiling} has to come down with it.",
                )
            )

    if len(exceptions) > ceiling:
        problems.append(
            (
                "ceiling",
                f"{len(exceptions)} exceptions are listed and the ceiling is {ceiling}: the list only "
                f"comes down, so a new entry needs a decision, not an append.",
            )
        )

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
    kinds = {kind for kind, _ in problems}
    if "nonconforming" in kinds:
        print(
            f"FAIL: {sum(1 for k, _ in problems if k == 'nonconforming')} .sql file(s) the CLI will "
            f"skip and CI would call green:"
        )
        for kind, text in problems:
            if kind == "nonconforming":
                print(f"  {text}")
    if "stale-exception" in kinds:
        print(
            f"FAIL: {sum(1 for k, _ in problems if k == 'stale-exception')} exception(s) that name a "
            f"file no longer in the tree:"
        )
        for kind, text in problems:
            if kind == "stale-exception":
                print(f"  {text}")
    if "ceiling" in kinds:
        print("FAIL: the exception list is over its ceiling:")
        for kind, text in problems:
            if kind == "ceiling":
                print(f"  {text}")
    if "unreadable" in kinds:
        for kind, text in problems:
            if kind == "unreadable":
                print(f"FAIL: {text}")
    return 1


def self_test():
    """Prove both failures fire and a clean tree passes, on trees built here."""
    cases = [
        ("clean", ["749_settlement_fix.sql", "903_incremental_pull_one_snapshot.sql", "SUPERSEDED.txt"], [], 0, []),
        ("one bad name", ["749_settlement_fix.sql", "424c_extra.sql"], [], 1, ["nonconforming"]),
        ("bad name that is excused", ["424a_hardening_acl_and_helpers.sql"], [{"file": "424a_hardening_acl_and_helpers.sql", "reason": "r", "owner": "o"}], 0, []),
        ("stale exception", ["749_settlement_fix.sql"], [{"file": "424a_hardening_acl_and_helpers.sql", "reason": "r", "owner": "o"}], 1, ["stale-exception"]),
        ("over the ceiling", ["424a_x.sql", "424b_y.sql", "424c_z.sql"], [{"file": "424a_x.sql", "reason": "r", "owner": "o"}, {"file": "424b_y.sql", "reason": "r", "owner": "o"}, {"file": "424c_z.sql", "reason": "r", "owner": "o"}], 1, ["ceiling"]),
    ]
    failures = 0
    for name, files, exceptions, want_problems, want_kinds in cases:
        with tempfile.TemporaryDirectory() as tmp:
            for f in files:
                Path(tmp, f).write_text("-- fixture\n")
            problems, _ = check(tmp, exceptions, 2)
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
    ap.add_argument("--self-test", action="store_true")
    args = ap.parse_args()
    if args.self_test:
        return self_test()
    if not Path(args.dir).is_dir():
        print(f"FAIL: {args.dir} is not a directory, so nothing was read", file=sys.stderr)
        return 3
    problems, lines = check(args.dir)
    return report(problems, lines)


if __name__ == "__main__":
    sys.exit(main())
