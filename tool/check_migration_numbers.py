#!/usr/bin/env python3
"""Migration number guard: no two files in supabase/migrations/ share a number,
and no two files in supabase/tests/ share one either.

The number is the leading digits of the filename before the first underscore,
plus any letters attached to them: 863_foo.sql is 863, 424a_foo.sql is 424a and
424b_foo.sql is 424b, and 0863_foo.sql is 863 again.

What this does NOT report: a migration numbered below the highest number on
master. That is not a duplicate, it is the merge-time rule working, and a guard
that fired on it would turn every open PR numbered under master's high-water
red for being correct.

What it does report: two files in the same tree that would both land in
supabase/migrations under one number. That collision the merge-time rule cannot
settle on its own - both files survive the merge and the chain applies two
migrations under one number in filename order.

What this does NOT check, and why: test filenames. This guard used to police
them too, against an allowlist of numbers that already collided. That rule cannot
tell the two cases apart. Two files claiming one migration number is a defect; a
migration with several suites is design, and supabase/tests/983 has seven by
intent - one per writer - while eleven other numbers collide the same way. The
rule fired on the second case and called it the first, on twelve numbers that
were all legitimate. A filename in supabase/tests/ is descriptive; the number in
supabase/migrations/ is ordering. One rule cannot police both.

If a test-number check ever comes back, it has to allow many suites per
migration number and catch only a genuine duplicate. tool/test_number_collisions.txt
is kept, emptied, with that note in it.

What this DOES report, second rule: a file whose position in the CLI's walk differs
from its numeric position. `supabase db start` applies migrations by walking the
directory in filename order, and that walk is text, not arithmetic - so `1000_x.sql`
sorts between `000_baseline.sql` and `215_y.sql` and runs before every three-digit
migration. That is not a duplicate and it is not a merge-time number question; it is
a file that would be applied in the wrong place, and the failure it produces names a
precondition deep inside whichever migration it should have followed.
"""

import argparse
import re
import sys
import tempfile
from pathlib import Path

NUMBER_RE = re.compile(r"^(\d+)([A-Za-z]*)_")

MERGE_RULE = """
Migration numbers are assigned at merge time, by whoever merges, in merge order:
the highest number on live master plus one, skipping numbers already claimed by
open PRs. Same rule as ADRs, for the same reason.

A PR body that says "this is 820" is telling you what the file is called today,
not what it will be called on master - the rename is part of the merge. Two open
PRs claiming one number is not a conflict to resolve; neither keeps it.

This guard fires only on two files that would both exist in supabase/migrations
after the merge. A file numbered below master's high-water mark is not a
duplicate and is not reported.
"""


def number_key(name):
    """Return a comparable key for a migration filename, or None if it has none."""
    m = NUMBER_RE.match(name)
    if not m:
        return None
    return (int(m.group(1)), m.group(2).lower())


def scan(directory):
    """Return (duplicates, skipped). duplicates maps key -> sorted filenames."""
    seen = {}
    skipped = []
    for path in sorted(Path(directory).iterdir()):
        if not path.is_file() or not path.name.endswith(".sql"):
            skipped.append(path.name)
            continue
        key = number_key(path.name)
        if key is None:
            skipped.append(path.name)
            continue
        seen.setdefault(key, []).append(path.name)
    duplicates = {k: v for k, v in seen.items() if len(v) > 1}
    return duplicates, skipped


WALL = """
There is no safe number at or above 1000 while CI builds its database with
`supabase db start`: that command orders migrations by filename, so a four-digit
number is applied immediately after `000_baseline.sql`. A number below 999 is not a
workaround either - it would be applied before 984, 985 and 999. The cap lifts when
the CI database is built by an applier we control instead of the CLI's directory
walk; until then the highest usable number is 999.
"""

# What `supabase db start` will actually apply: <digits>_<name>.sql. A letter
# suffix (424a, 424b) does not match its pattern, so those files are skipped and
# cannot be mis-ordered - including them here would report a hazard on a tree the
# CLI handles correctly.
CLI_APPLIED_RE = re.compile(r"^(\d+)_[^/]*\.sql$")


def cli_order_hazards(directory):
    """Adjacent pairs the CLI's filename walk applies in the wrong numeric order.

    Returns [(name_applied_first, name_applied_second)]. Empty means the CLI applies
    this directory in numeric order, which is the only thing the walk has to get right.

    The pairs are the actual reversals, not displaced positions: two files, named, in
    the order the walk puts them, so the message can say "this one is applied before
    that one although its number is higher". A displaced-position report names files
    that are in the right relative order and leaves the reader to find the wrong pair.
    """
    applied = []
    for path in Path(directory).iterdir():
        if not path.is_file():
            continue
        match = CLI_APPLIED_RE.match(path.name)
        if not match:
            continue
        applied.append((path.name, int(match.group(1))))
    by_name = sorted(applied)
    reversals = []
    for index in range(len(by_name) - 1):
        first, first_number = by_name[index]
        second, second_number = by_name[index + 1]
        if first_number > second_number:
            reversals.append((first, second))
    return reversals


def render(key):
    number, letters = key
    return f"{number}{letters}" if letters else str(number)


def check(directory, out=sys.stdout):
    duplicates, skipped = scan(directory)
    if skipped:
        print(
            "migration number guard: %d file(s) carry no number and were not checked: %s"
            % (len(skipped), ", ".join(skipped)),
            file=out,
        )
    hazards = cli_order_hazards(directory)
    if not duplicates and not hazards:
        print(
            "migration number guard: ok, no two migrations share a number, and the "
            "CLI's filename walk applies this directory in numeric order",
            file=out,
        )
        return 0
    for key in sorted(duplicates):
        names = duplicates[key]
        print(
            "migration number guard: %d files claim number %s: %s"
            % (len(names), render(key), ", ".join(names)),
            file=out,
        )
    if duplicates:
        print(MERGE_RULE, file=out)
    for first, second in hazards:
        print(
            "migration number guard: %s is applied before %s by `supabase db start`, "
            "which walks the directory by filename - and %s has the higher number. "
            "The migration that should have run first is the one whose precondition "
            "the other file will fail on."
            % (first, second, first),
            file=out,
        )
    if hazards:
        print(WALL, file=out)
    return 1


def self_test():
    cases = [
        ("two files, one number", ["100_a.sql", "100_b.sql"], 1),
        ("leading zeros are the same number", ["0100_a.sql", "100_b.sql"], 1),
        ("distinct numbers", ["100_a.sql", "101_b.sql"], 0),
        ("letter suffixes are distinct numbers", ["424a_x.sql", "424b_y.sql"], 0),
        ("below master's high-water is not a duplicate", ["050_a.sql", "900_b.sql"], 0),
        ("non-sql files are skipped", ["SUPERSEDED.txt", "100_a.sql"], 0),
        ("a suffix after the number does not make it unique", ["100_a.sql", "100_a_v2.sql"], 1),
        ("three-digit numbers the CLI applies in numeric order", ["215_a.sql", "999_b.sql"], 0),
        ("a four-digit number sorts before every three-digit one", ["215_a.sql", "999_b.sql", "1000_c.sql"], 1),
        ("leading zeros sort before the number they mean", ["0863_a.sql", "215_b.sql"], 1),
        ("a letter-suffixed file the CLI skips is not a hazard", ["424a_x.sql", "425_y.sql"], 0),
    ]
    failures = 0
    for label, names, expected in cases:
        with tempfile.TemporaryDirectory() as tmp:
            for name in names:
                (Path(tmp) / name).write_text("-- test\n", encoding="utf-8")
            got = check(tmp, out=open("/dev/null", "w"))
            status = "ok" if got == expected else "FAIL"
            if got != expected:
                failures += 1
            print("self-test %s: %s (expected %d, got %d)" % (status, label, expected, got))
    # The message has to name the pair, not describe a position: a guard that says
    # "this file would be applied where that one belongs" leaves the reader to find
    # the reversal. This asserts both filenames appear in the output.
    import io as _io
    with tempfile.TemporaryDirectory() as tmp:
        for name in ["215_a.sql", "999_b.sql", "1000_c.sql"]:
            (Path(tmp) / name).write_text("-- test\n", encoding="utf-8")
        buffer = _io.StringIO()
        check(tmp, out=buffer)
        text = buffer.getvalue()
        for name in ("1000_c.sql", "215_a.sql"):
            if name not in text:
                failures += 1
                print("self-test FAIL: the reversal message does not name %s" % name)
        if "is applied before" not in text:
            failures += 1
            print("self-test FAIL: the reversal message does not say which is applied first")
        else:
            print("self-test ok: the reversal message names both files")
    if failures:
        print("self-test: %d case(s) wrong" % failures)
        return 1
    print("self-test: %d migration cases ok" % len(cases))
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dir", default="supabase/migrations")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        return self_test()
    return check(args.dir)


if __name__ == "__main__":
    sys.exit(main())
