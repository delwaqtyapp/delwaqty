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

Test files carry the same numbers, so they collide the same way. tool/
test_number_collisions.txt records the collisions that already exist, and this
checks it in BOTH directions: a collision that is not recorded fails, and a
recorded number that no longer collides also fails, because a list that is only
ever appended to becomes permission for a collision nobody looks at again.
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
    if not duplicates:
        print("migration number guard: ok, no two migrations share a number", file=out)
        return 0
    for key in sorted(duplicates):
        names = duplicates[key]
        print(
            "migration number guard: %d files claim number %s: %s"
            % (len(names), render(key), ", ".join(names)),
            file=out,
        )
    print(MERGE_RULE, file=out)
    return 1


def scan_tests(directory):
    """Return key -> sorted test filenames, for the test files that carry a number."""
    seen = {}
    for path in sorted(Path(directory).iterdir()):
        if not path.is_file() or not path.name.endswith(".sql"):
            continue
        key = number_key(path.name)
        if key is None:
            continue
        seen.setdefault(key, []).append(path.name)
    return seen


def read_allowlist(path):
    """Return the numbers the collision list records, as rendered strings."""
    numbers = set()
    try:
        text = Path(path).read_text(encoding="utf-8")
    except FileNotFoundError:
        return numbers
    for line in text.splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        numbers.add(line)
    return numbers


def check_tests(directory, allowlist_path, out=sys.stdout):
    """Check test-file numbers against the collision list, in both directions.

    An unrecorded collision fails. A recorded number that no longer collides also
    fails, until its line is deleted.
    """
    if not Path(directory).is_dir():
        print(
            "test number guard: %s is not a directory, so no test file was checked "
            "and nothing was proved" % directory,
            file=out,
        )
        return 1
    seen = scan_tests(directory)
    collisions = {k: v for k, v in seen.items() if len(v) > 1}
    allowed = read_allowlist(allowlist_path)
    collided = {render(k) for k in collisions}
    unlisted = sorted(k for k in collisions if render(k) not in allowed)
    stale = sorted(a for a in allowed if a not in collided)
    if not unlisted and not stale:
        print(
            "test number guard: ok, %d file(s) with a number checked, %d collision(s) recorded, "
            "none unrecorded, no recorded number is stale"
            % (sum(len(v) for v in seen.values()), len(collisions)),
            file=out,
        )
        return 0
    for key in unlisted:
        print(
            "test number guard: %d files claim test number %s: %s"
            % (len(collisions[key]), render(key), ", ".join(collisions[key])),
            file=out,
        )
    for number in stale:
        print(
            "test number guard: %s is recorded in %s but no longer collides; delete its line"
            % (number, allowlist_path),
            file=out,
        )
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
    failures += self_test_tests()
    if failures:
        print("self-test: %d case(s) wrong" % failures)
        return 1
    print("self-test: %d migration cases and %d test-number cases ok"
          % (len(cases), len(TEST_CASES)))
    return 0


TEST_CASES = [
    # label, test filenames, allowlist content, expected exit
    ("an unrecorded collision fails", ["400_a.sql", "400_b.sql"], "", 1),
    ("a recorded collision passes", ["400_a.sql", "400_b.sql"], "400\n", 0),
    ("a recorded number that no longer collides fails", ["400_a.sql"], "400\n", 1),
    ("distinct test numbers pass with an empty list", ["400_a.sql", "401_b.sql"], "", 0),
    ("letter suffixes are distinct numbers", ["424a_x.sql", "424b_y.sql"], "", 0),
    ("the list only shrinks: one recorded number does not excuse a second collision",
     ["400_a.sql", "400_b.sql", "500_a.sql", "500_b.sql"], "400\n", 1),
    ("a comment and a blank line in the list are not entries", ["400_a.sql", "400_b.sql"],
     "# header\n\n400\n", 0),
]


def self_test_tests():
    failures = 0
    for label, names, allow, expected in TEST_CASES:
        with tempfile.TemporaryDirectory() as tmp:
            tests = Path(tmp) / "tests"
            tests.mkdir()
            for name in names:
                (tests / name).write_text("-- test\n", encoding="utf-8")
            allowlist = Path(tmp) / "allow.txt"
            allowlist.write_text(allow, encoding="utf-8")
            got = check_tests(tests, allowlist, out=open("/dev/null", "w"))
            status = "ok" if got == expected else "FAIL"
            if got != expected:
                failures += 1
            print("self-test %s: %s (expected %d, got %d)" % (status, label, expected, got))
    return failures


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dir", default="supabase/migrations")
    parser.add_argument("--tests-dir", default="supabase/tests")
    parser.add_argument("--test-allowlist", default="tool/test_number_collisions.txt")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        return self_test()
    migrations = check(args.dir)
    tests = check_tests(args.tests_dir, args.test_allowlist)
    return max(migrations, tests)


if __name__ == "__main__":
    sys.exit(main())
