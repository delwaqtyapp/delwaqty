#!/usr/bin/env python3
"""Refuse a new ASSERT in a migration.

`1001_return_stock_rowcount.sql:52` states the doctrine in its own words: "RAISE, never
ASSERT - plpgsql.check_asserts is a session setting an applier can switch off". A guard
written as ASSERT therefore passes silently on any applier that has the setting off, which
is the one thing a precondition must never do.

The doctrine was written down and not enforced. Converting the existing ones is a sweep, not
a guard - ASSERT raises SQLSTATE P0004 and RAISE EXCEPTION raises P0001, so every test,
rollback and caller that keys on the code sees a different answer - so this is the guard,
and it works against a pinned baseline:

  * a migration that is not in the baseline and contains an ASSERT is refused;
  * a baseline file whose count RISES is refused;
  * a baseline file whose count falls is allowed, and the baseline is then stale in the safe
    direction - run --write-baseline to shrink it, which is the only way it should ever move;
  * the baseline's total is printed on every run, so it cannot drift quietly.

What counts as an ASSERT: the keyword in code position. Not in a line comment, not in a
block comment, not inside a string literal, and not inside a comment or a string that sits
INSIDE a dollar-quoted body - which is where the house style lives, because the mandated
guard is `RAISE EXCEPTION 'ASSERT FAILED: ...'` and the word in that message is prose.

That last case is the reason this scanner keeps a stack instead of recursing. A body is not
a slice to be handed to this function again: a body can itself contain a dollar-quoted
string (1246 and 749 do), and recursing on the slice reaches the inner delimiter with no
idea which context opened it, and refuses the file as unterminated. So the scanner pushes a
tag when it opens a body and keeps going, popping on the matching close; comments and
strings are blanked by the same code at every depth.

Run it:
    python3 tool/check_no_assert.py                 # the check
    python3 tool/check_no_assert.py --self-test     # the scanner's own cases
    python3 tool/check_no_assert.py --write-baseline
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path
from typing import Dict, List, Tuple

HERE = Path(__file__).resolve().parent
DEFAULT_DIR = HERE.parent / "supabase" / "migrations"
DEFAULT_BASELINE = HERE / "no_assert_baseline.txt"

ASSERT_WORD = re.compile(r"\bASSERT\b", re.IGNORECASE)
DOLLAR_TAG = re.compile(r"\$([A-Za-z_][A-Za-z0-9_]*)?\$")


class ScanError(Exception):
    """The scanner could not read a file. Never a finding: a refusal."""


def code_only(text: str) -> str:
    """`text` with comments and literals blanked out, same length, offsets preserved.

    Blanked rather than removed so a reported line number still points at the original file.

    Dollar quoting is modelled the way PostgreSQL does it, and that is subtler than it looks.
    A dollar-quoted body ends at the FIRST occurrence of its own tag in the raw text - a tag
    inside what a human reads as a comment still closes the body, because the outer parser
    does not know plpgsql. So inside a body the closing tag is checked before anything else,
    and every blanking run is clamped so it cannot swallow it. A different tag inside a body
    is a nested string, and everything in it is prose.

    The first cut of this file skipped bodies entirely, which counted `RAISE EXCEPTION
    'ASSERT FAILED: ...'` - the mandated guard - as an ASSERT. The second cut recursed on the
    body slice, which refuses 1246 and 749 as unterminated. This one keeps a stack and checks
    termination on raw text.
    """
    out = list(text)
    i, n = 0, len(text)
    stack: List[Tuple[str, str]] = []  # (tag, 'body' | 'string')

    def blank(a: int, b: int) -> None:
        for k in range(a, min(b, n)):
            if out[k] != "\n":
                out[k] = " "

    def next_close(tag: str, frm: int) -> int:
        found = text.find(tag, frm)
        return n if found == -1 else found

    while i < n:
        if stack:
            tag, kind = stack[-1]
            if text.startswith(tag, i):
                stack.pop()
                blank(i, i + len(tag))
                i += len(tag)
                continue
            if kind == "string":
                blank(i, i + 1)
                i += 1
                continue
            close = next_close(tag, i)

        c = text[i]
        nxt = text[i + 1] if i + 1 < n else ""

        if c == "-" and nxt == "-":
            j = i
            while j < n and text[j] != "\n":
                j += 1
            if stack:
                j = min(j, close)
            blank(i, j)
            i = j
            continue

        if c == "/" and nxt == "*":
            depth, j = 1, i + 2
            while j < n and depth:
                if text[j] == "/" and j + 1 < n and text[j + 1] == "*":
                    depth += 1
                    j += 2
                elif text[j] == "*" and j + 1 < n and text[j + 1] == "/":
                    depth -= 1
                    j += 2
                else:
                    j += 1
            if stack:
                j = min(j, close)
            blank(i, j)
            i = j
            continue

        if c == "$":
            m = DOLLAR_TAG.match(text, i)
            if m:
                tag = m.group(0)
                blank(i, m.end())
                stack.append((tag, "body" if not stack else "string"))
                i = m.end()
                continue

        escapes = False
        if c in "eE" and nxt == "'" and (i == 0 or not (text[i - 1].isalnum() or text[i - 1] == "_")):
            blank(i, i + 1)
            i += 1
            c = text[i]
            escapes = True

        if c == "'":
            j = i + 1
            while j < n:
                if escapes and text[j] == "\\":
                    j += 2
                    continue
                if text[j] == "'":
                    if j + 1 < n and text[j + 1] == "'":
                        j += 2
                        continue
                    j += 1
                    break
                j += 1
            if stack:
                j = min(j, close)
            blank(i, j)
            i = j
            continue

        if c == '"':
            j = i + 1
            while j < n:
                if text[j] == '"':
                    if j + 1 < n and text[j + 1] == '"':
                        j += 2
                        continue
                    j += 1
                    break
                j += 1
            if stack:
                j = min(j, close)
            blank(i, j)
            i = j
            continue

        i += 1

    if stack:
        raise ScanError("unterminated dollar-quoted string %s" % stack[-1][0])
    return "".join(out)


def count_asserts(path: Path) -> List[int]:
    """Line numbers of every ASSERT in code position in one file."""
    try:
        text = path.read_text(encoding="utf-8")
    except OSError as error:
        raise ScanError("cannot read %s: %s" % (path, error))
    stripped = code_only(text)
    return [stripped.count("\n", 0, m.start()) + 1 for m in ASSERT_WORD.finditer(stripped)]


def scan(directory: Path) -> Dict[str, List[int]]:
    if not directory.is_dir():
        raise ScanError("%s is not a directory" % directory)
    found: Dict[str, List[int]] = {}
    for path in sorted(directory.glob("*.sql")):
        lines = count_asserts(path)
        if lines:
            found[path.name] = lines
    return found


def read_baseline(path: Path) -> Dict[str, int]:
    if not path.is_file():
        raise ScanError("baseline %s is missing; run --write-baseline once and commit it" % path)
    counts: Dict[str, int] = {}
    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        name, _, number = line.rpartition(" ")
        if not name or not number.isdigit():
            raise ScanError("baseline line is not '<file> <count>': %r" % raw)
        counts[name.strip()] = int(number)
    if not counts:
        raise ScanError("baseline %s is empty, which would refuse every existing file" % path)
    return counts


def write_baseline(path: Path, found: Dict[str, List[int]]) -> None:
    lines = [
        "# ASSERTs in code position, per migration. This list may only shrink.",
        "# Regenerate with: python3 tool/check_no_assert.py --write-baseline",
        "# %d files, %d statements" % (len(found), sum(len(v) for v in found.values())),
    ]
    for name in sorted(found):
        lines.append("%s %d" % (name, len(found[name])))
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")


def check(directory: Path, baseline_path: Path) -> int:
    found = scan(directory)
    # scan() returns only the files that carry an ASSERT, so an empty result means either
    # "no migration has one" or "no migration was read at all". Those are opposite answers
    # and the second one is the case that goes green, so it is asked separately.
    if not any(directory.glob("*.sql")):
        print("no-assert: no .sql file was found under %s, so nothing was checked. An empty "
              "input is not a pass." % directory, file=sys.stderr)
        return 2
    baseline = read_baseline(baseline_path)
    print("no-assert: baseline holds %d files / %d ASSERTs; the tree has %d files / %d ASSERTs"
          % (len(baseline), sum(baseline.values()), len(found), sum(len(v) for v in found.values())))
    problems: List[str] = []
    for name, lines in sorted(found.items()):
        if name not in baseline:
            problems.append("%s carries %d ASSERT(s) at line(s) %s and is not in the baseline"
                            % (name, len(lines), ", ".join(map(str, lines[:8]))))
        elif len(lines) > baseline[name]:
            problems.append("%s carries %d ASSERT(s) at line(s) %s, up from %d in the baseline"
                            % (name, len(lines), ", ".join(map(str, lines[:8])), baseline[name]))
    for name, expected in sorted(baseline.items()):
        if name not in found:
            print("no-assert: %s is in the baseline with %d and now has none - run "
                  "--write-baseline to shrink the list" % (name, expected))
    if problems:
        for problem in problems:
            print("no-assert: FAIL: %s" % problem, file=sys.stderr)
        print("no-assert: RAISE, never ASSERT - plpgsql.check_asserts is a session setting an "
              "applier can switch off (1001:52). Convert the guard, or add the file to the "
              "baseline with a reason.", file=sys.stderr)
        return 1
    print("no-assert: no migration added an ASSERT")
    return 0


def self_test() -> int:
    cases: List[Tuple[str, str, int]] = [
        ("an ASSERT in code is counted",
         "BEGIN\n  ASSERT v_oid IS NOT NULL, 'missing';\nEND\n", 1),
        ("an ASSERT in a line comment is not",
         "-- RAISE, never ASSERT - check_asserts can be off\nSELECT 1;\n", 0),
        ("an ASSERT in a block comment is not",
         "/* ASSERT v_oid IS NOT NULL */\nSELECT 1;\n", 0),
        ("an ASSERT inside a string literal is not",
         "SELECT 'ASSERT v_oid IS NOT NULL';\n", 0),
        ("an ASSERT inside a dollar-quoted body IS counted",
         "DO $b$\nBEGIN\n  ASSERT 1 = 1;\nEND\n$b$;\n", 1),
        ("a nested block comment hides its ASSERT",
         "/* outer /* inner ASSERT */ still comment ASSERT */\nSELECT 1;\n", 0),
        ("a quoted identifier is not code for this purpose",
         'SELECT "ASSERT" FROM t;\n', 0),
        ("two ASSERTs on separate lines both count",
         "ASSERT a;\nSELECT 1;\nASSERT b;\n", 2),
        # The house style. This is the case the first cut of this file failed: the word
        # ASSERT in the RAISE message is prose, and a scanner that skips a dollar-quoted
        # body instead of scanning it counts it as a guard.
        ("the mandated guard names ASSERT in its message and is not counted",
         "DO $g$\nBEGIN\n  RAISE EXCEPTION 'ASSERT FAILED: v_oid is null';\nEND\n$g$;\n", 0),
        ("a comment inside a body hides its ASSERT",
         "DO $g$\nBEGIN\n  -- ASSERT 1 = 1;\n  NULL;\nEND\n$g$;\n", 0),
        ("a string inside a body hides its ASSERT",
         "DO $g$\nBEGIN\n  RAISE NOTICE 'do not ASSERT here';\nEND\n$g$;\n", 0),
        ("a dollar-quoted string inside a body is entered, not treated as unterminated",
         "DO $outer$\nBEGIN\n  EXECUTE $inner$ SELECT 1 $inner$;\n  ASSERT 1 = 1;\nEND\n$outer$;\n", 1),
    ]
    failures = 0
    for name, text, expected in cases:
        try:
            got = len(ASSERT_WORD.findall(code_only(text)))
        except ScanError as error:
            print("self-test FAILED: %s - scanner refused: %s" % (name, error), file=sys.stderr)
            failures += 1
            continue
        if got != expected:
            print("self-test FAILED: %s - expected %d, got %d" % (name, expected, got),
                  file=sys.stderr)
            failures += 1
        else:
            print("self-test ok: %s (%d)" % (name, expected))

    import tempfile
    with tempfile.TemporaryDirectory() as tmp:
        d = Path(tmp) / "migrations"
        d.mkdir()
        (d / "1000_a.sql").write_text("ASSERT 1 = 1;\n", encoding="utf-8")
        (d / "1001_b.sql").write_text("-- ASSERT only in a comment\nSELECT 1;\n", encoding="utf-8")
        baseline = Path(tmp) / "baseline.txt"
        write_baseline(baseline, scan(d))
        if check(d, baseline) != 0:
            print("self-test FAILED: a matching baseline should pass", file=sys.stderr)
            failures += 1
        else:
            print("self-test ok: a matching baseline passes")
        (d / "1002_c.sql").write_text("ASSERT 2 = 2;\n", encoding="utf-8")
        if check(d, baseline) != 1:
            print("self-test FAILED: a new file with an ASSERT must be refused", file=sys.stderr)
            failures += 1
        else:
            print("self-test ok: a new file with an ASSERT is refused")
        (d / "1002_c.sql").unlink()
        (d / "1000_a.sql").write_text("ASSERT 1 = 1;\nASSERT 3 = 3;\n", encoding="utf-8")
        if check(d, baseline) != 1:
            print("self-test FAILED: a baseline file whose count rises must be refused",
                  file=sys.stderr)
            failures += 1
        else:
            print("self-test ok: a baseline file whose count rises is refused")
        (d / "1000_a.sql").write_text("SELECT 1;\n", encoding="utf-8")
        if check(d, baseline) != 0:
            print("self-test FAILED: a count that falls must pass", file=sys.stderr)
            failures += 1
        else:
            print("self-test ok: a count that falls passes, and the stale line is printed")
        # A tree with no migrations in it is the case that goes green: every baseline line
        # reads as stale, nothing is added, and the run would report that no migration added
        # an ASSERT without having read a single migration. It is a refusal, not a pass.
        empty = Path(tmp) / "no_migrations"
        empty.mkdir()
        if check(empty, baseline) != 2:
            print("self-test FAILED: a tree with no migrations must be refused, not passed",
                  file=sys.stderr)
            failures += 1
        else:
            print("self-test ok: a tree with no migrations is refused, not passed")

    if failures:
        print("self-test: %d case(s) failed" % failures, file=sys.stderr)
        return 1
    print("self-test: ok")
    return 0


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--dir", default=str(DEFAULT_DIR), help="migrations directory")
    parser.add_argument("--baseline", default=str(DEFAULT_BASELINE), help="pinned baseline file")
    parser.add_argument("--write-baseline", action="store_true",
                        help="rewrite the baseline from the tree (only ever to shrink it)")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args(argv)

    if args.self_test:
        return self_test()
    try:
        if args.write_baseline:
            found = scan(Path(args.dir))
            write_baseline(Path(args.baseline), found)
            print("no-assert: baseline written: %d files / %d ASSERTs"
                  % (len(found), sum(len(v) for v in found.values())))
            return 0
        return check(Path(args.dir), Path(args.baseline))
    except ScanError as error:
        print("no-assert: cannot answer: %s" % error, file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
