#!/usr/bin/env python3
"""Generate tool/null_comparison_baseline.txt from the pgTAP test that enforces it.

The 1397 test carries the list of functions that compare a nullable column of a public
table with a bare `<>`, because a pgTAP file cannot read a file from disk and
a Python checker has no database. That makes the array the enforcer and this file
the review copy - two copies of one list, which is exactly the shape that drifts.

So the review copy is generated from the enforcer, never edited by hand:

    python3 tool/gen_null_comparison_baseline.py            # write the file
    python3 tool/gen_null_comparison_baseline.py --check    # fail if it differs

`--check` is what CI runs. It compares the generated text to the file on disk and
exits 1 with the first differing line, so a change to the array that forgets the
file is a red step rather than a stale list that reads as current.

What this does not do: it does not decide whether the list is right. It only makes
sure the two copies are the same list. Whether a signature belongs on it is the
test's question, and the three ways the test fails are documented in its header.
"""

import argparse
import pathlib
import re
import sys

TEST = pathlib.Path("supabase/tests/1397_null_comparison_guard_test.sql")
OUT = pathlib.Path("tool/null_comparison_baseline.txt")

HEADER = """\
# The bare `<>` on a nullable column: what the schema held when the ratchet was set.
#
# GENERATED FILE. Written by tool/gen_null_comparison_baseline.py from the array in
# supabase/tests/1397_null_comparison_guard_test.sql, which is the enforcer. Do not edit this
# file by hand: edit the array, then run the generator. `python3 tool/gen_null_comparison_baseline.py
# --check` fails when the two disagree, so a hand edit here is a red step rather than a stale list.
#
# One function signature per line, in the form pg_proc.oid::regprocedure::text prints. These are
# the functions that compare a nullable column of a public table with a bare `<>` in the body the
# chain installs at 1397, measured by that test on the database the chain builds - not by grepping
# the files, because this repository re-emits bodies by splicing text and a file holds the body it
# replaced.
#
# WHAT THIS LIST IS. A work list, not a settlement. Each of these is a guard that does not fire on
# the row whose column is NULL, and each needs the decision 1397 made for five of them: is the
# column really nullable here, and if it is, does the guard need `IS DISTINCT FROM`. Nobody has
# read them. The list is meant to be emptied one reviewed function at a time.
#
# The scan resolves an alias through the body's FROM/JOIN clauses and its SELECT ... INTO
# rowtype targets; the INTO branch is 1397's, because the four functions it fixed read
# their rows that way and a FROM/JOIN-only scan counted their comparisons as unresolvable.
# The list below is the post-1397 surface measured on the live bodies 2026-12-15: the
# four fixed functions are absent from it, which is the witness that the five comparisons
# are fixed, and no other bare comparison on a nullable column stands outside it.
#
# HOW IT IS ENFORCED. The test fails in three ways: a function not on this list appears (a new
# offender), a function on it no longer appears (a stale entry, removed in the change that fixed
# it), or one of the four functions 1397 fixed appears (a regression, named individually).
"""


def array_from_test(text):
    m = re.search(r"v_known\s+text\[\]\s*:=\s*ARRAY\[(.*?)\n  \];", text, re.S)
    if not m:
        raise SystemExit("gen_null_comparison_baseline: no v_known array in %s" % TEST)
    items = re.findall(r"'((?:[^']|'')*)'", m.group(1))
    if not items:
        raise SystemExit("gen_null_comparison_baseline: the v_known array is empty")
    return sorted({i.replace("''", "'") for i in items})


def render(items):
    return HEADER + "\n".join(items) + "\n"


def main(argv):
    ap = argparse.ArgumentParser()
    ap.add_argument("--check", action="store_true",
                    help="fail if the file on disk differs from the generated text")
    args = ap.parse_args(argv)

    if not TEST.exists():
        print("gen_null_comparison_baseline: %s is missing" % TEST, file=sys.stderr)
        return 2
    items = array_from_test(TEST.read_text(encoding="utf-8"))
    want = render(items)

    if args.check:
        if not OUT.exists():
            print("gen_null_comparison_baseline: %s is missing; run the generator" % OUT,
                  file=sys.stderr)
            return 1
        have = OUT.read_text(encoding="utf-8")
        if have != want:
            have_lines = have.splitlines()
            want_lines = want.splitlines()
            for n, (a, b) in enumerate(zip(have_lines, want_lines), 1):
                if a != b:
                    print("gen_null_comparison_baseline: %s differs from the test's array at line %d\n"
                          "  on disk: %s\n  from the array: %s\n"
                          "Run python3 tool/gen_null_comparison_baseline.py and commit the result."
                          % (OUT, n, a, b), file=sys.stderr)
                    return 1
            print("gen_null_comparison_baseline: %s has %d line(s), the array has %d; run the generator"
                  % (OUT, len(have_lines), len(want_lines)), file=sys.stderr)
            return 1
        print("gen_null_comparison_baseline: ok, %d signature(s), the file matches the test's array"
              % len(items))
        return 0

    OUT.write_text(want, encoding="utf-8")
    print("gen_null_comparison_baseline: wrote %d signature(s) to %s" % (len(items), OUT))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
