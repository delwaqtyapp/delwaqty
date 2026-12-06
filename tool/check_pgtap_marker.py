#!/usr/bin/env python3
"""Decide whether a psql log line is the terminal marker for a numbered SQL test.

The pgTAP harness reads psql's output, and psql's format is not one thing. A
RAISE NOTICE arrives as "NOTICE:  <message>"; a statement or an error can carry
a "psql:<file>:<line>: " prefix; a test may put a topic between its own number
and the terminal phrase. Each of those shapes was found in a real log after the
regex had already been tightened twice, and every tightening was a patch to one
long expression that nobody could check against the shapes it was supposed to
accept.

So the shapes are a table. Each row is one shape that has been seen - or one
that must be refused - with what it has to decide. A new shape is a new row, and
its case runs in this file's own self-test.

If a shape turns up that this table cannot express, stop parsing psql output:
have the test insert a row into a marker table that the workflow queries, and
read that instead of the log. The limit is the format, not the pattern.

Usage:
  check_pgtap_marker.py --self-test
  check_pgtap_marker.py --file <log> --number <n>     # exit 0 when a marker for n is present
"""

import argparse
import re
import sys

# The accepted shape, in one place. Everything after the number is optional
# except the terminal phrase itself, and the boundary after the number is what
# stops 1968 from claiming 968's marker.
MARKER = re.compile(
    r"^[ \t]*"
    r"(?:psql:[^\s:]+:[0-9]+:[ \t]*)?"   # psql's optional file-and-line prefix
    r"(?:NOTICE:[ \t]*)?"                 # psql's label for a raised notice
    r"(?P<num>[0-9]+)"                    # the file's own number
    r"(?::|[ \t])"                        # a boundary: colon or whitespace
    r"[^:]*?"                             # optional topic text, no colon
    r":?[ \t]*all assertions passed[ \t]*$",
    re.IGNORECASE,
)

# (name, expected decision, log line, the number the file claims)
CASES = [
    ("plain", True, "968: all assertions passed", 968),
    ("notice", True, "NOTICE:  968: all assertions passed", 968),
    ("notice-extra-whitespace", True,
     "NOTICE:\t\t968:   all assertions passed   ", 968),
    ("psql-file-and-line-prefix", True,
     "psql:supabase/tests/968_merchant_finance_region_test.sql:123: "
     "NOTICE:  968: all assertions passed", 968),
    ("psql-prefix-without-notice", True,
     "psql:supabase/tests/968_merchant_finance_region_test.sql:123: "
     "968: all assertions passed", 968),
    ("topic-text", True, "968: the credit sale: all assertions passed", 968),
    ("topic-text-without-colon", True,
     "968 credit sale: all assertions passed", 968),
    ("indented", True, "   968: all assertions passed", 968),
    ("mid-line-mention", False,
     "# see 968: all assertions passed above", 968),
    ("mid-line-mention-after-a-word", False,
     "note 968: all assertions passed", 968),
    ("longer-number", False, "1968: all assertions passed", 968),
    ("shorter-number", False, "68: all assertions passed", 968),
    ("another-file-number", False, "969: all assertions passed", 968),
    ("wrong-terminal-phrase", False, "968: all assertions failed", 968),
    ("marker-inside-a-failing-line", False,
     "not ok 3 - 968: all assertions passed", 968),
]


def is_marker(line, number):
    """True when this line is the terminal marker for `number`, and no other."""
    match = MARKER.match(line)
    return bool(match) and match.group("num") == str(number)


def self_test():
    failures = 0
    for name, expected, line, number in CASES:
        got = is_marker(line, number)
        if got == expected:
            print(f"  ok   {name}: {'accepted' if got else 'refused'}")
        else:
            failures += 1
            print(f"  FAIL {name}: expected {'accepted' if expected else 'refused'},"
                  f" got {'accepted' if got else 'refused'} for {line!r}")
    print(f"check_pgtap_marker self-test: {len(CASES)} cases, "
          f"{'all as expected' if not failures else f'{failures} failure(s)'}")
    return failures


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--self-test", action="store_true")
    parser.add_argument("--file", help="psql output for one test file")
    parser.add_argument("--number", type=int, help="the number in the file's name")
    args = parser.parse_args(argv)

    if args.self_test:
        return 1 if self_test() else 0
    if not args.file or args.number is None:
        parser.error("--file and --number are required unless --self-test is given")

    try:
        with open(args.file, "r", encoding="utf-8", errors="replace") as handle:
            for line in handle:
                if is_marker(line.rstrip("\n"), args.number):
                    return 0
    except OSError as exc:
        print(f"check_pgtap_marker: cannot read {args.file}: {exc}", file=sys.stderr)
        return 2
    return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
