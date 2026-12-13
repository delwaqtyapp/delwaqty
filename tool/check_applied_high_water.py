#!/usr/bin/env python3
"""Fail when the ledger's applied high-water is out of date against production.

THE ONE FACT THE TREE CANNOT SEE. `supabase/migrations/RESERVATIONS.txt` splits every migration
number at production's applied high-water: at or below it a number is `applied`, above it and in
the tree it is `merged`. Production advances. On the day the money chain applies past the recorded
high-water, every `merged` line above the old line is really `applied`, and the block says the
opposite of the truth - with nothing failing, because the guard compares the block to the tree and
the tree has not moved.

So the check that needs production is not the guard. It cannot run on a pull request, because a
pull request cannot answer a question about a database, and a red on a PR for a fact the PR cannot
change is how a lane learns to read past reds. It runs on a schedule and it fails to the people who
own the ledger.

Two ways to run it:

  --applied-high-water N   the applied set was read from production and the highest applied
                           migration is N. Fails when N is above the recorded high-water: the
                           block is now wrong above that line and must be regenerated with
                           `tool/gen_migration_reservations.py --high-water N`.
  --max-age-days N         nobody has recorded a read in N days. Fails, because a high-water that
                           was read once and never again is the same as a guess that happens to be
                           old - and the whole point of recording `high_water_read` separately from
                           the generation date is that an ordinary merge regenerates the file
                           without looking at production.

With neither, it exits 2 rather than passing. A check that cannot see what it is checking has not
passed; it has not run.

The read itself is not in the repository. There is no production credential here and there should
not be: whoever holds production's applied set passes it in, and this file only judges it.
"""

import argparse
import importlib.util
import sys
from datetime import date, datetime
from pathlib import Path

LEDGER = Path("supabase/migrations/RESERVATIONS.txt")


def generator():
    path = Path(__file__).resolve().parent / "gen_migration_reservations.py"
    spec = importlib.util.spec_from_file_location("gen_migration_reservations", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def judge(applied=None, max_age_days=None, ledger=None, today=None):
    """(exit code, message) for the high-water question. No printing, so the cases can call it."""
    ledger = Path(ledger or LEDGER)
    today = today or date.today()
    if not ledger.exists():
        return 2, "%s is not here, so there is no recorded high-water to judge" % ledger
    generation = generator().read_generation(ledger.read_text(encoding="utf-8"))
    if generation is None:
        return 2, "%s does not record a high-water (no '# generated: ' line), so there is nothing to compare" % ledger
    _generated_on, recorded, read_on, _top = generation
    if applied is not None:
        if applied > recorded:
            return 1, ("production has applied past the recorded high-water: the applied set now "
                       "reaches %d and the block was generated at %d. Every `merged` line above %d "
                       "is really `applied` and the block says the opposite. Re-read the applied set "
                       "and regenerate: python3 tool/gen_migration_reservations.py --high-water %d"
                       % (applied, recorded, recorded, applied))
        return 0, ("the recorded high-water %d is at or above the applied set %d, so the block is "
                   "not behind production" % (recorded, applied))
    if max_age_days is not None:
        try:
            read_at = datetime.strptime(read_on, "%Y-%m-%d").date()
        except ValueError:
            return 2, "%s records high_water_read=%r, which is not a date" % (ledger, read_on)
        age = (today - read_at).days
        if age > max_age_days:
            return 1, ("nobody has recorded reading production's applied set since %s (%d days, "
                       "limit %d). The recorded high-water is %d and it may be stale. Re-read it "
                       "and regenerate with python3 tool/gen_migration_reservations.py "
                       "--high-water <n>" % (read_on, age, max_age_days, recorded))
        return 0, ("production's applied set was last recorded as read on %s, %d day(s) ago, "
                   "within the %d-day limit" % (read_on, age, max_age_days))
    return 2, ("no applied set was supplied and no age limit was given, so this check has nothing "
               "to judge. Pass --applied-high-water <n> with what production says, or "
               "--max-age-days <n> to fail when the last recorded read is too old")


def self_test():
    import tempfile
    cases = [
        ("an applied set at the recorded high-water is fine", 1290, None, 0),
        ("an applied set above it is a failure", 1320, None, 1),
        ("an applied set below it is fine: the block is not behind", 1200, None, 0),
        ("a read recorded today is within a 30-day limit", None, 30, 0),
        ("a read 45 days old fails a 30-day limit", None, 30, 1),
        ("no applied set and no limit is not a pass", None, None, 2),
    ]
    failures = 0
    for label, applied, age_limit, expected in cases:
        with tempfile.TemporaryDirectory() as tmp:
            ledger = Path(tmp) / "RESERVATIONS.txt"
            read_on = "2026-12-10" if age_limit is None or age_limit >= 30 else "2026-10-26"
            if label.startswith("a read 45 days old"):
                read_on = "2026-10-26"
            ledger.write_text(
                "# GENERATED by tool/gen_migration_reservations.py\n"
                "# generated: date=2026-12-10 high_water=1290 high_water_read=%s tree_top=1320\n"
                "1290 applied backfill a.sql\n" % read_on, encoding="utf-8")
            got, message = judge(applied=applied, max_age_days=age_limit, ledger=ledger,
                                 today=date(2026, 12, 10))
        status = "ok" if got == expected else "FAIL"
        if got != expected:
            failures += 1
        print("self-test %s: %s (expected %d, got %d)" % (status, label, expected, got))
    # A ledger that is not there, and one with no generation line: both exit 2, because "cannot
    # see it" is not "fine".
    with tempfile.TemporaryDirectory() as tmp:
        missing = Path(tmp) / "RESERVATIONS.txt"
        got, _ = judge(applied=1290, ledger=missing)
        if got != 2:
            failures += 1
            print("self-test FAIL: a missing ledger was not reported (got %d)" % got)
        else:
            print("self-test ok: a missing ledger is not a pass")
        missing.write_text("1290 applied backfill a.sql\n", encoding="utf-8")
        got, _ = judge(applied=1290, ledger=missing)
        if got != 2:
            failures += 1
            print("self-test FAIL: a ledger with no high-water was not reported (got %d)" % got)
        else:
            print("self-test ok: a ledger with no recorded high-water is not a pass")
    if failures:
        print("self-test: %d case(s) wrong" % failures)
        return 1
    print("self-test: 8 case(s) ok")
    return 0


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--applied-high-water", type=int, default=None)
    parser.add_argument("--max-age-days", type=int, default=None)
    parser.add_argument("--ledger", default=None)
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args(argv)
    if args.self_test:
        return self_test()
    code, message = judge(applied=args.applied_high_water, max_age_days=args.max_age_days,
                          ledger=args.ledger)
    print("applied high-water: %s" % message, file=sys.stdout if code == 0 else sys.stderr)
    return code


if __name__ == "__main__":
    sys.exit(main())
