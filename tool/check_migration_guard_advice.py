#!/usr/bin/env python3
"""A guard that names the file owing a missing object must not send an operator to the baseline.

875's refusal used to read '875 aborted: 651 objects missing', which named a file and a
number when the true state was one missing table. The fix names the object and the file that
creates it - and that fix carries a second hazard, because some of those files are
000_baseline.sql. On an existing database, which is the only place a guard like this ever
runs, applying the baseline is not a repair: the object is missing from the database, not
from the tree, so the repair is to create the object and re-run.

A guard that misdirects causes the incident it exists to prevent, so this check asserts the
distinction is still written in the message: any migration whose guard names
000_baseline.sql as the owing file must also carry advice not to apply the baseline. It is a
text check because a guard's advice is part of the guard, and a DO block's text is not stored
anywhere a database test could read it.

    python3 tool/check_migration_guard_advice.py [--self-test]

Exit 0 when every such guard carries the advice, 1 when one does not.
"""

from __future__ import annotations

import argparse
import re
import sys
import tempfile
from pathlib import Path

MIGRATIONS = Path("supabase/migrations")

# A string literal naming the baseline as the file that creates the object.
BASELINE_OWES = re.compile(r"'[^']*created by 000_baseline\.sql[^']*'", re.IGNORECASE)

# The advice that has to sit in the same file. Both halves must appear on one line, so a
# sentence can be read as a sentence rather than inferred from two unrelated fragments.
DO_NOT_APPLY = re.compile(r"^.*do not apply.*baseline.*$", re.IGNORECASE | re.MULTILINE)


def check_text(text: str) -> list[str]:
    """Return the problems with one migration's guard advice."""
    problems: list[str] = []
    if not BASELINE_OWES.search(text):
        return problems
    if not DO_NOT_APPLY.search(text):
        problems.append(
            "names 000_baseline.sql as the file owing a missing object but never says not to "
            "apply it: on an existing database the object is missing from the database, not "
            "from the tree, so the message must say to repair the object and re-run"
        )
    return problems


def check_tree(directory: Path) -> tuple[int, list[tuple[Path, list[str]]]]:
    checked = 0
    failures: list[tuple[Path, list[str]]] = []
    for path in sorted(directory.glob("*.sql")):
        text = path.read_text(encoding="utf-8", errors="replace")
        if not BASELINE_OWES.search(text):
            continue
        checked += 1
        problems = check_text(text)
        if problems:
            failures.append((path, problems))
    return checked, failures


def self_test() -> int:
    cases = [
        (
            "a guard naming the baseline with the advice",
            """
DO $a0$
BEGIN
  v_missing := array_append(v_missing, 'table public.regions - created by 000_baseline.sql');
  RAISE EXCEPTION '875 aborted: % missing. Do not apply 000_baseline.sql to an existing database; repair the object and re-run.', 1;
END $a0$;
""",
            0,
        ),
        (
            "a guard naming the baseline without the advice",
            """
DO $a0$
BEGIN
  v_missing := array_append(v_missing, 'table public.regions - created by 000_baseline.sql');
  RAISE EXCEPTION '875 aborted: % missing - apply that file before 875.', 1;
END $a0$;
""",
            1,
        ),
        (
            "a guard naming only an ordinary migration",
            """
DO $a0$
BEGIN
  v_missing := array_append(v_missing, 'function public.f() - created by 651_x.sql');
  RAISE EXCEPTION '875 aborted: % missing - apply that file before 875.', 1;
END $a0$;
""",
            0,
        ),
    ]
    failures = 0
    for label, text, want in cases:
        got = 1 if check_text(text) else 0
        if got != want:
            print(f"FAIL {label}: expected {want}, got {got}")
            failures += 1
        else:
            print(f"ok {label}")
    # The tree scan itself has to see a file, or this check would pass on an empty directory.
    with tempfile.TemporaryDirectory() as tmp:
        p = Path(tmp) / "900_case.sql"
        p.write_text(
            "DO $a0$ BEGIN v := array_append(v, 'table t - created by 000_baseline.sql'); "
            "RAISE EXCEPTION 'x'; END $a0$;",
            encoding="utf-8",
        )
        checked, found = check_tree(Path(tmp))
        if checked != 1 or len(found) != 1:
            print(f"FAIL the directory scan did not report the failing file (checked={checked}, found={len(found)})")
            failures += 1
        else:
            print("ok the directory scan reports a failing file")
    if failures:
        print(f"guard advice self-test: {failures} case(s) failed")
        return 1
    print("guard advice self-test: all cases passed")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--self-test", action="store_true", help="run the built-in cases and exit")
    parser.add_argument("--dir", default=str(MIGRATIONS), help="directory to scan")
    args = parser.parse_args()

    if args.self_test:
        return self_test()

    directory = Path(args.dir)
    if not directory.is_dir():
        print(f"guard advice: {directory} is not a directory", file=sys.stderr)
        return 1
    checked, failures = check_tree(directory)
    for path, problems in failures:
        for problem in problems:
            print(f"guard advice: {path.name}: {problem}")
    if failures:
        return 1
    print(f"guard advice: ok, {checked} migration(s) name the baseline and all of them say not to apply it")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
