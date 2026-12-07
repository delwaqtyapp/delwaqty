#!/usr/bin/env python3
"""Refuse an apply while a master migration sits at or below the registry high-water.

Production's high-water is a number, and `tool/apply_migration.py` will not apply a file
whose digits are at or below it: `plan()` gives that file the reason "at or below the
registry high-water" and skips it, and the guard inside the batch raises the same thing.
Nothing fails loudly, so a migration that merges after the mark has moved past it is work
that never happens.

That is not hypothetical. 971 (PR #1015) sat below the mark while a backlog through 1000
was being planned: applying the backlog first moves the mark to 1000 and strands 971.
Main's rule from that night is the one this script enforces - no production apply until
every migration that will be needed has merged, and no migration numbered below the mark
left unrecorded.

Two ways it can go wrong, and this checks both:

  * a master migration numbered at or below the live high-water with no registry row;
  * a migration named with --require (default 971) that is not in this checkout, because
    then the apply is happening before the file it is waiting for has merged.

It never writes. The connection is opened with default_transaction_read_only=on, and the
only statement it sends is a SELECT against the registry.

Three files are deliberately not registry-tracked and are never reported: 000_baseline.sql,
the 301-326 geo seeds, and 588_sweep_grants_destructive.sql. A guard that cries wolf about
files that were never meant to be recorded gets switched off, and then it guards nothing.
Add to BY_DESIGN only with a reason in this docstring.

The 28 migrations already known to be below the mark without a registry row on 2026-12-07
are listed in tool/preflight_known_below_mark.txt, one number and a reason per line, and
they are reported as known rather than as failures. That list may only shrink: a number
whose file is now recorded, or whose file is gone, is itself a finding, so nobody can leave
a stale entry in it to keep the guard quiet.
"""

import argparse
import os
import re
import sys
from pathlib import Path

MIGRATIONS = Path("supabase/migrations")
KNOWN = Path("tool/preflight_known_below_mark.txt")
LEDGER = "supabase_migrations.schema_migrations"
BY_DESIGN_NAMES = {"000_baseline.sql", "588_sweep_grants_destructive.sql"}
BY_DESIGN_NUMBERS = set(range(301, 327))


def migration_numbers(directory=MIGRATIONS):
    """({number: filename}) for the migrations in this checkout."""
    numbers = {}
    for path in sorted(Path(directory).glob("*.sql")):
        match = re.match(r"^([0-9]+)_", path.name)
        if match:
            numbers[int(match.group(1))] = path.name
    return numbers


def by_design(number, name):
    return name in BY_DESIGN_NAMES or number in BY_DESIGN_NUMBERS


def read_registry(dsn):
    """(high-water, {recorded numbers}) read through a read-only session."""
    try:
        import psycopg2
    except ImportError:
        raise SystemExit(
            "preflight: psycopg2 is not installed, so the registry cannot be read. "
            "This check has no degraded mode: without the registry it can only guess, "
            "and a guess here is a guard that passes while checking nothing")
    connection = psycopg2.connect(dsn, connect_timeout=20)
    connection.set_session(readonly=True, autocommit=True)
    with connection.cursor() as cursor:
        cursor.execute("SHOW transaction_read_only")
        if cursor.fetchone()[0] != "on":
            raise SystemExit(
                "preflight: the session is not read-only, and this check is not allowed "
                "to write. Refusing to continue")
        cursor.execute("SELECT version FROM %s" % LEDGER)
        rows = [row[0] for row in cursor.fetchall()]
    numbers = set()
    for version in rows:
        match = re.match(r"^([0-9]+)", version or "")
        if match:
            numbers.add(int(match.group(1)))
    return (max(numbers) if numbers else 0), numbers


def load_known(path=KNOWN):
    """{number: reason} for migrations already known to be below the mark unrecorded."""
    known = {}
    if not Path(path).exists():
        return known
    for line in Path(path).read_text(encoding="utf-8").splitlines():
        line = line.split("#", 1)[0].strip()
        if not line:
            continue
        number, _, reason = line.partition(" ")
        known[int(number)] = reason.strip()
    return known


def findings(numbers, high_water, recorded, required, known=None):
    """The list this fails on, empty when the apply may proceed."""
    out = []
    for number in sorted(numbers):
        if number > high_water:
            continue
        name = numbers[number]
        if number in recorded or by_design(number, name):
            continue
        if known and number in known:
            continue
        out.append(
            "%s is numbered %d, at or below the registry high-water %d, and has no "
            "registry row: applying it later would be skipped with nothing written"
            % (name, number, high_water))
    for number in sorted(known or {}):
        if number in recorded:
            out.append(
                "%d is in tool/preflight_known_below_mark.txt but is now recorded: the "
                "entry is stale and has to come out, because the list may only shrink"
                % number)
        elif number not in numbers:
            out.append(
                "%d is in tool/preflight_known_below_mark.txt but no such migration is in "
                "%s: the entry is stale and has to come out" % (number, MIGRATIONS))
    for number in required:
        if number not in numbers:
            out.append(
                "no migration numbered %d is in %s, so the file this apply is waiting "
                "for has not merged" % (number, MIGRATIONS))
    return out


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dsn", default=os.environ.get("PREFLIGHT_DSN"),
                        help="read-only connection string for the target database")
    parser.add_argument("--dir", default=str(MIGRATIONS), help="migrations directory")
    parser.add_argument("--require", action="append", type=int, default=None,
                        help="a migration number that must be present (default 971)")
    parser.add_argument("--no-require", action="store_true",
                        help="check the high-water rule only")
    args = parser.parse_args(argv)

    required = [] if args.no_require else (args.require if args.require else [971])

    numbers = migration_numbers(args.dir)
    if not numbers:
        raise SystemExit("preflight: no numbered migrations under %s, so nothing was "
                         "checked. Refusing to report success" % args.dir)
    if not args.dsn:
        raise SystemExit("preflight: --dsn or PREFLIGHT_DSN is required; there is no "
                         "default target")

    high_water, recorded = read_registry(args.dsn)
    known = load_known()
    problems = findings(numbers, high_water, recorded, required, known)
    suppressed = [n for n in sorted(numbers)
                  if n <= high_water and n not in recorded and n in known]

    at_or_below = [n for n in numbers if n <= high_water]
    print("preflight: high-water %d, %d migrations in %s, %d at or below the mark, "
          "%d recorded, %d required present"
          % (high_water, len(numbers), args.dir, len(at_or_below),
             len([n for n in at_or_below if n in recorded]),
             len([n for n in required if n in numbers])))
    if suppressed:
        print("preflight: %d known-below-mark migration(s) reported as known, not as "
              "failures: %s" % (len(suppressed), ", ".join(str(n) for n in suppressed)))
    if problems:
        print("preflight: %d problem(s), so this apply must not run:" % len(problems))
        for line in problems:
            print("  - " + line)
        return 1
    print("preflight: ok, every migration at or below the high-water is recorded")
    return 0


if __name__ == "__main__":
    sys.exit(main())
