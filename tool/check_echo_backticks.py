#!/usr/bin/env python3
"""Find a variable inside backticks inside an echo, where the shell runs the variable as a command.

    echo "the value is `$thing`"     # runs the value of $thing as a command
    echo "the value is $thing"       # what was meant

The shell performs command substitution first, so the backticks hand the *value* of the variable to
the shell as a command line: a value of "hello world" becomes an attempt to run `hello`. The line
usually still prints something, which is why it survives review - what it also does is execute
whatever the value happens to be.

This is a class, not an instance. The instance that motivated it was fixed by hand in
tool/merge_gate.sh (printf, no backticks); a fix with no guard is a fix that comes back.

COVERAGE, stated on every run because a check that hides its limits is a check you cannot trust:

  * It reads tool/*.sh only, one line at a time, and only lines that contain the word echo. It does
    not read scripts/, .github/, or any other directory.
  * The echo filter narrows it more than the file pattern does: the same defect in an assignment
    (`msg="`$v`"`) is out of scope, because there is no echo on the line. That is a real gap and it
    is named here rather than left to be discovered.
  * Line at a time means a backtick pair split across two lines is not seen, and a heredoc body is
    read as ordinary lines - so a construct spanning lines can hide a pair.
  * Workflow `run:` blocks are NOT scanned. A backtick inside one is the same defect and this check
    says nothing about it. That gap is stated rather than silently skipped: closing it means parsing
    YAML and handing each run block to this same scan, which is a separate change.
  * It is over-inclusive in one direction: a backtick pair in a trailing comment on a line that also
    contains echo reads as a finding.

Exit 0 clean, 1 when it finds something, 2 on a usage or IO error. --self-test proves the check
fails on a planted backtick and stays quiet on a clean tree, including a single-quoted backtick that
the shell does not execute.
"""

from __future__ import annotations

import argparse
import pathlib
import re
import sys
import tempfile

COVERAGE = (
    "coverage: tool/*.sh, one line at a time, and only a line that contains the word echo. NOT "
    "scanned: scripts/, .github/ workflow run: blocks, any backtick pair split across two lines or "
    "inside a heredoc, and the same defect in an assignment (msg=\"`$v`\") because that line has no "
    "echo in it. Over-inclusive in one direction: a backtick pair in a trailing comment on a line "
    "that also contains echo reads as a finding."
)


def findings_in_line(line: str) -> bool:
    """True when this line runs a variable through backticks inside an echo.

    The scan walks the line once, tracking single quotes and double quotes, and pairing backticks. A
    pair whose body contains a `$` is the defect: the body is evaluated, so the variable is expanded
    to its value and then run as a command.

    Both quote characters matter, in opposite directions. Inside single quotes the shell substitutes
    nothing, so a backtick there is not a defect. Inside double quotes it does substitute, and an
    apostrophe there is an ordinary character - so a contraction in an English sentence must not be
    read as opening a single-quoted region, which is how this missed the shape tool/ writes most.

    A backslash-escaped backtick is a literal and starts no substitution. A line whose first
    non-space character is a hash is a comment and cannot run anything.
    """
    if line.lstrip().startswith("#"):
        return False
    if "echo" not in line:
        return False
    in_single = False
    in_double = False
    in_backtick = False
    body = []
    i = 0
    while i < len(line):
        ch = line[i]
        if in_backtick:
            if ch == "`":
                if "$" in "".join(body):
                    return True
                in_backtick = False
                body = []
            else:
                body.append(ch)
            i += 1
            continue
        if ch == "\\" and i + 1 < len(line) and line[i + 1] == "`":
            # An escaped backtick is a literal, wherever it sits.
            i += 2
            continue
        if ch == "'" and not in_double:
            in_single = not in_single
            i += 1
            continue
        if ch == '"' and not in_single:
            in_double = not in_double
            i += 1
            continue
        if ch == "`" and not in_single:
            in_backtick = True
            body = []
        i += 1
    return False


def scan(root: pathlib.Path) -> list[tuple[str, int, str]]:
    found: list[tuple[str, int, str]] = []
    paths = sorted(root.glob("tool/*.sh"))
    if not paths:
        # Nothing to read is not a clean tree. A checker that passes over an empty input is a checker
        # that reports green when it was pointed at the wrong place, which is the failure this
        # repository's zero-input rule exists to stop.
        print(f"check_echo_backticks: no tool/*.sh under {root}, so nothing was checked", file=sys.stderr)
        # 2, not 1: a refusal to check is not a finding, and a consumer that cannot tell them apart
        # reads "I could not look" as "I found something".
        raise SystemExit(2)
    for path in paths:
        try:
            text = path.read_text(encoding="utf-8", errors="replace")
        except OSError as exc:
            print(f"check_echo_backticks: cannot read {path}: {exc}", file=sys.stderr)
            raise SystemExit(2)
        for number, line in enumerate(text.splitlines(), start=1):
            if findings_in_line(line):
                found.append((str(path), number, line.strip()))
    return found


def self_test() -> int:
    failures = 0

    def check(name: str, ok: bool) -> None:
        nonlocal failures
        print(("PASS  " if ok else "FAIL  ") + name)
        if not ok:
            failures += 1

    # The shapes, in one table. The single-quoted case is the one that keeps this from being a
    # grep for a backtick: the shell does not substitute inside single quotes, so it is not a defect
    # and a check that flagged it would be turned off the first time it fired.
    cases = [
        ('echo "value is `$thing`"', True, "a variable inside backticks inside an echo"),
        ('echo "value is ${thing}"', False, "a plain expansion is not the defect"),
        ("echo 'value is `$thing`'", False, "single quotes: the shell does not substitute"),
        ('printf "%s\\n" "$thing"', False, "printf with no backticks"),
        ('echo "ran `date`"', False, "a command in backticks is intended, not a variable"),
        ('echo "a `$x` and `$y`"', True, "the first offending pair is enough"),
        ('log=$(echo "`$v`")', True, "the echo does not have to be the whole line"),
        (
            "echo \"can't read `$file`\"",
            True,
            "an apostrophe inside a double-quoted echo does not open a single-quoted region",
        ),
        ('# echo "value is `$thing`"', False, "a comment line cannot run anything"),
        ('echo "cost \\`$x\\`"', False, "an escaped backtick is a literal, not a substitution"),
    ]
    for line, want, name in cases:
        got = findings_in_line(line)
        check(f"{name}: {line!r}", got == want)

    with tempfile.TemporaryDirectory() as tmp:
        root = pathlib.Path(tmp)
        (root / "tool").mkdir()
        clean = root / "tool" / "clean.sh"
        clean.write_text('#!/usr/bin/env bash\necho "value is $thing"\nprintf "%s\\n" "$x"\n')
        check("a clean tree is green", scan(root) == [])

        planted = root / "tool" / "planted.sh"
        planted.write_text('#!/usr/bin/env bash\necho "value is `$thing`"\n')
        got = scan(root)
        check(
            "a planted backtick is found, with its file and line",
            len(got) == 1 and got[0][0].endswith("planted.sh") and got[0][1] == 2,
        )
        planted.unlink()
        check("removing it makes the tree green again", scan(root) == [])

    print("---")
    print(f"self-test: {'pass' if failures == 0 else f'{failures} failure(s)'}")
    return 1 if failures else 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--self-test", action="store_true", help="prove the check fails on a planted backtick")
    parser.add_argument("--root", default=".", help="repository root (default: the working directory)")
    args = parser.parse_args()

    if args.self_test:
        return self_test()

    print(COVERAGE)
    found = scan(pathlib.Path(args.root))
    for path, number, line in found:
        print(f"{path}:{number}: a variable inside backticks inside an echo runs the value as a command: {line}")
    if found:
        print(f"check_echo_backticks: {len(found)} finding(s)")
        return 1
    print("check_echo_backticks: no findings")
    return 0


if __name__ == "__main__":
    sys.exit(main())
