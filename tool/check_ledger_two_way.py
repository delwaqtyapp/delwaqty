#!/usr/bin/env python3
"""Check the migration-number ledger against a tree, in both directions.

The ledger (docs/MIGRATION_NUMBERS.md) states a two-way rule: every LANDED row
has a file at that number in the checked tree, and every numbered file at or
above the floor has a row. This prints both counts and fails when either side
is short, so a number that landed without a row - or a row that claims a file
which is not there - is a red run rather than something a reader has to notice.

  python3 tool/check_ledger_two_way.py --tree origin/master
  python3 tool/check_ledger_two_way.py --tree "$GITHUB_SHA" --base "$BASE_SHA" --floor 1002

Exit codes: 0 both directions agree, 2 a direction is short or the inputs
cannot be read. Never prints zero for an input it could not read.
"""
import argparse
import re
import subprocess
import sys

LEDGER = "docs/MIGRATION_NUMBERS.md"
MIGRATIONS = "supabase/migrations"
ROW_NUM = re.compile(r"^\**(\d{4})\**$")
ROW_RANGE = re.compile(r"^\**(\d{4})\**\s*[-\u2013]\s*\**(\d{4})")
FILENAME_NUM = re.compile(r"^(\d+)_")
STATE_LANDED = re.compile(r"\**\s*LANDED\b")


def git(*args):
    proc = subprocess.run(("git",) + args, capture_output=True, text=True)
    if proc.returncode:
        sys.exit("check_ledger_two_way: git %s failed: %s"
                 % (" ".join(args), proc.stderr.strip()))
    return proc.stdout


def read_ledger(tree):
    shown = subprocess.run(("git", "show", "%s:%s" % (tree, LEDGER)),
                           capture_output=True, text=True)
    if shown.returncode:
        return None
    return shown.stdout


def parse_rows(text):
    """Return [(line_no, [numbers], state_cell)] for every row with a number."""
    rows = []
    for line_no, line in enumerate(text.splitlines(), 1):
        if not line.startswith("|"):
            continue
        cells = [c.strip() for c in line.strip("|").split("|")]
        if len(cells) < 3:
            continue
        first = cells[0]
        span = ROW_RANGE.match(first)
        if span:
            lo, hi = int(span.group(1)), int(span.group(2))
            if hi < lo or hi - lo > 200:
                sys.exit("check_ledger_two_way: %s:%d has an unparseable range %r"
                         % (LEDGER, line_no, first))
            numbers = list(range(lo, hi + 1))
        else:
            single = ROW_NUM.match(first)
            if not single:
                continue
            numbers = [int(single.group(1))]
        rows.append((line_no, numbers, cells[-1]))
    return rows


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--tree", default="HEAD",
                    help="commit or ref whose tree is checked (default HEAD)")
    ap.add_argument("--base", default=None,
                    help="commit the change is compared against; a ledger present there "
                         "and absent from --tree is a deletion and fails")
    ap.add_argument("--floor", type=int, default=1002,
                    help="lowest migration number the ledger is expected to cover")
    args = ap.parse_args()

    sha = git("rev-parse", "--verify", args.tree + "^{commit}").strip()
    text = read_ledger(sha)
    if text is None:
        if args.base:
            base = git("rev-parse", "--verify", args.base + "^{commit}").strip()
            if read_ledger(base) is not None:
                print("ledger %s exists at the base %s (%s) and is absent from %s (%s):"
                      " this tree deletes it" % (LEDGER, args.base, base, args.tree, sha))
                return 2
            print("ledger %s is absent from both the base %s (%s) and %s (%s);"
                  " nothing to compare" % (LEDGER, args.base, base, args.tree, sha))
            return 0
        print("ledger %s is absent from %s (%s) and no base was given; nothing to compare"
              % (LEDGER, args.tree, sha))
        return 0

    tree = {}
    for line in git("ls-tree", "-r", sha, "--", MIGRATIONS).splitlines():
        meta, path = line.split("\t")
        tree[path.rsplit("/", 1)[-1]] = meta.split()[2]
    if not tree:
        sys.exit("check_ledger_two_way: no files under %s at %s" % (MIGRATIONS, sha))

    tree_numbers = {}
    for name in tree:
        match = FILENAME_NUM.match(name)
        if match:
            tree_numbers.setdefault(int(match.group(1)), []).append(name)

    rows = parse_rows(text)
    if not rows:
        sys.exit("check_ledger_two_way: no numbered rows parsed from %s at %s"
                 % (LEDGER, sha))

    covered = {n for _, numbers, _ in rows for n in numbers}
    landed = [(ln, numbers) for ln, numbers, state in rows
              if STATE_LANDED.match(state)]

    missing_file = [(ln, n) for ln, numbers in landed for n in numbers
                    if n not in tree_numbers]
    missing_row = sorted(n for n in tree_numbers
                         if n >= args.floor and n not in covered)

    print("tree %s (%s): %d files under %s, %d numbers at or above %d"
          % (args.tree, sha, len(tree), MIGRATIONS,
             len([n for n in tree_numbers if n >= args.floor]), args.floor))
    print("ledger: %d numbered rows covering %d numbers, %d LANDED rows"
          % (len(rows), len(covered), len(landed)))
    print("A. LANDED rows with no file on the tree: %d" % len(missing_file))
    for ln, n in missing_file[:20]:
        print("   line %d: %d has no file" % (ln, n))
    print("B. numbers at or above %d on the tree with no row: %d"
          % (args.floor, len(missing_row)))
    for n in missing_row[:20]:
        print("   %d: %s" % (n, ", ".join(sorted(tree_numbers[n]))))
    if missing_file or missing_row:
        print("FAIL")
        return 2
    print("OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
