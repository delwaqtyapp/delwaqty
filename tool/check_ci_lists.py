#!/usr/bin/env python3
"""CI list guard: a list that other people fold into must not drift silently.

Two shapes, and they fail for the same reason - a list several people append to
by hand, with nothing checking the result:

  * a bash array inside a workflow (`.github/workflows/*.yml`). Folds append a
    line to these. The admin audit folded master four times in one night and
    appended its pgTAP line to the same array each time; the file ended up
    listing that test four times. Harmless in effect - it would have run four
    times - but nothing in CI would have said a word.
This guard used to compare ENFORCED in tool/check_rollback_coverage.py against
the base branch, and fail when a migration enforced on base was enforced by
nothing here - the 749 failure in its cheapest form: the rollback is there, it
parses, it is no longer checked, and it leaves a cron job pointing at a dropped
function.

That comparison is gone, and not because it was wrong. check_rollback_coverage.py
no longer keeps a list: it sweeps every migration that ships a rollback, so there
is no hand-kept list left to drop a line from and nothing for a base-versus-head
comparison to compare. The property the comparison protected is now guaranteed by
construction rather than by a list, which is the better place for it - a list that
has to be kept in step is exactly what let a green tick cover files it never
opened.

The guard reports:
  * a name assigned as an array more than once in one workflow file, and
  * any entry listed twice in the same array, with both line numbers.

It does not care what the entries are, so it survives the arrays being renamed
or replaced - #720 drops the hand-written files= array for a glob and adds
quarantine= and exclusions= in its place, and this check reads whichever arrays
the file has.
"""

import argparse
import ast
import shlex
import subprocess
import re
import io
import sys
import tempfile
from pathlib import Path

ARRAY_START = re.compile(r"^(\s*)([A-Za-z_][A-Za-z0-9_]*)=\((.*)$")


def strip_shell_comment(text):
    """Drop a trailing # comment that bash would treat as one.

    Inside double quotes a backslash escapes the next character, so `"a\" # b"`
    is one entry containing a quote and a hash, not a string that ends at the
    escaped quote followed by a comment. Reading it the second way truncated the
    rest of the line and hid every entry on it.
    """
    out = []
    quote = None
    i = 0
    while i < len(text):
        ch = text[i]
        if quote == '"' and ch == "\\" and i + 1 < len(text):
            out.append(ch)
            out.append(text[i + 1])
            i += 2
            continue
        if quote:
            if ch == quote:
                quote = None
        elif ch in ("'", '"'):
            quote = ch
        elif ch == "#" and (i == 0 or text[i - 1].isspace()):
            break
        out.append(ch)
        i += 1
    return "".join(out)


def split_words(line):
    """Shell-style word split, so a quoted entry with spaces stays one entry."""
    try:
        return shlex.split(line, comments=False, posix=True)
    except ValueError:
        return line.split()


def split_array_line(body):
    """Split one line of an array body into (words, closed).

    `closed` says whether the array's closing parenthesis is on this line. It is
    found by scanning rather than by looking for a trailing ")", because a
    quoted entry can contain one: "a)" is an entry, not the terminator. Getting
    that wrong either ate the paren and swallowed the rest of the file, or left
    the last entry of the array unread.
    """
    quote = None
    close_at = None
    i = 0
    while i < len(body):
        ch = body[i]
        if quote != "'" and ch == "\\" and i + 1 < len(body):
            # A backslash escapes the next character outside quotes and inside
            # double quotes, so an escaped paren is an entry character and not
            # the terminator. Inside single quotes it is a literal character:
            # 'a\\' is an entry ending in a backslash, and skipping the closing
            # quote there left the string open, so the array's closing paren was
            # read as text and every entry after it went unread.
            i += 2
            continue
        if quote:
            if ch == quote:
                quote = None
        elif ch in ("'", '"'):
            quote = ch
        elif ch == ")":
            close_at = i
        i += 1
    if close_at is None:
        return split_words(body), False
    return split_words(body[:close_at]), True


def parse_arrays(text):
    """Return ({name: [(line, [entry, ...]), ...]}, [unterminated start lines])."""
    found = {}
    unterminated = []
    lines = text.splitlines()
    i = 0
    while i < len(lines):
        m = ARRAY_START.match(lines[i])
        if not m:
            i += 1
            continue
        name = m.group(2)
        line_no = i + 1
        entries = []
        closed = False
        # Entries on the opening line: `files=(a.sql` and `files=(a.sql b.sql)`
        # both put real entries there, and skipping them undercounted the list.
        rest = strip_shell_comment(m.group(3)).strip()
        if rest:
            words, closed = split_array_line(rest)
            entries.extend(words)
        i += 1
        while not closed and i < len(lines):
            body = strip_shell_comment(lines[i]).strip()
            if not body:
                i += 1
                continue
            if body == ")":
                closed = True
            else:
                words, closed = split_array_line(body)
                entries.extend(words)
            i += 1
        if not closed:
            # An array that never closes swallowed the rest of the file, and the
            # checks below then reported the arrays they did read as if that were
            # all of them. A guard that cannot tell "nothing to check" from "the
            # check stopped early" has to say so.
            unterminated.append(line_no)
        found.setdefault(name, []).append((line_no, entries))
    return found, unterminated


def duplicates(entries):
    """Return {entry: [index, ...]} for entries appearing more than once."""
    seen = {}
    for index, entry in enumerate(entries):
        seen.setdefault(entry, []).append(index)
    return {k: v for k, v in seen.items() if len(v) > 1}


def check_workflow(path, out=sys.stdout):
    text = Path(path).read_text(encoding="utf-8")
    arrays, unterminated = parse_arrays(text)
    problems = 0
    for line_no in unterminated:
        print(
            "%s:%d: an array is never closed, so every entry after this line was "
            "read as part of it and nothing below was checked" % (path, line_no),
            file=out,
        )
        problems += 1
    for name in sorted(arrays):
        blocks = arrays[name]
        if len(blocks) > 1:
            where = ", ".join(str(line) for line, _ in blocks)
            print(
                "%s: array %s= is assigned %d times (lines %s)"
                % (path, name, len(blocks), where),
                file=out,
            )
            problems += 1
        for line_no, entries in blocks:
            for entry, indexes in sorted(duplicates(entries).items()):
                print(
                    "%s:%d: array %s= lists %s twice (entries %s)"
                    % (
                        path,
                        line_no,
                        name,
                        entry,
                        ", ".join(str(i + 1) for i in indexes),
                    ),
                    file=out,
                )
                problems += 1
    return problems


# THE REQUIRED CONTEXTS THAT MUST ALWAYS REPORT. `Analyze & Format` and `Test` are required status
# checks, so a job-level condition that can skip them makes the context vanish and branch protection
# waits for ever - which happened on #1527. The jobs therefore carry `if: ${{ always() }}` and their
# Dart steps are conditional instead.
#
# This exists because of what the always() guard replaced: ci.yml used to publish a SECOND check run
# under each of those names - conclusion success, zero steps, title "no Dart changes, nothing ran" -
# so that a path filter could not make the context vanish. When the job itself became always(), that
# publisher was left in place, and it could only do one thing: add a newer green under a name whose
# real job might be red. On #1655 at 5c88d286 it did exactly that. The steps are deleted; this rule
# keeps the reason they were safe to delete, so a future path filter on those jobs fails here
# instead of quietly taking a required context out of every non-Dart pull request.
REQUIRED_ALWAYS_JOBS = ("Analyze & Format", "Test")


def check_required_context_jobs(path, out=sys.stdout):
    path = Path(path)
    if not path.exists():
        return 0
    lines = path.read_text(encoding="utf-8").splitlines()
    starts = [i for i, line in enumerate(lines) if line[:2] == "  " and line.strip().endswith(":") and line[2] != " "]
    problems = 0
    for index, start in enumerate(starts):
        end = starts[index + 1] if index + 1 < len(starts) else len(lines)
        block = lines[start:end]
        name = None
        for line in block:
            stripped = line.strip()
            if stripped.startswith("name: "):
                name = stripped[len("name: "):].strip()
                break
        if name not in REQUIRED_ALWAYS_JOBS:
            continue
        guard = [line.strip() for line in block if line.startswith("    if:")]
        if not guard or "always()" not in guard[0]:
            print(
                "%s:%d: the job publishing the required context %r does not carry "
                "`if: ${{ always() }}` (its condition is %s), so a job-level skip can "
                "take a required check off every head it filters. The Dart steps are "
                "the ones that should be conditional, not the job."
                % (str(path), start + 1, name, guard[0] if guard else "absent"),
                file=out,
            )
            problems += 1
    return problems


def run(workflow_dir=".github/workflows", out=sys.stdout):
    problems = 0
    files = sorted(Path(workflow_dir).glob("*.yml")) + sorted(
        Path(workflow_dir).glob("*.yaml")
    )
    if not files:
        print(
            "ci list guard: no workflow file was found under %s, so nothing was "
            "checked. An empty input is not a pass." % workflow_dir,
            file=out,
        )
        return 1
    for path in files:
        problems += check_workflow(path, out=out)
        if path.name == "ci.yml":
            problems += check_required_context_jobs(path, out=out)
    if problems:
        print(
            "\nA list several people fold into by hand drifts: the same line gets "
            "appended twice, or the line next to it gets dropped. Fix the list, "
            "not the check.",
            file=out,
        )
        return 1
    print(
        "ci list guard: ok, %d workflow file(s), no array assigned twice and no "
        "duplicate entries" % len(files),
        file=out,
    )
    return 0


def self_test():
    cases = [
        ("clean array", ["x=(", "  a", "  b", ")"], 0),
        ("one duplicate", ["x=(", "  a", "  b", "  a", ")"], 1),
        ("assigned twice", ["x=(", "  a", ")", "x=(", "  b", ")"], 1),
        ("empty arrays are fine", ["x=()", "y=()"], 0),
        ("comment lines are ignored", ["x=(", "  # a", "  a", ")"], 0),
        ("trailing comment ignored", ["x=(", "  a  # a", ")"], 0),
        ("quoted hash is an entry", ["x=(", '  "a#b"', ")"], 0),
        ("three duplicates are three", ["x=(", "  a", "  a", "  a", ")"], 1),
        # A list several people fold into by hand does not always put one entry
        # per line: the opening line can carry entries, the closing paren can
        # sit on the last entry, and an escaped quote must not turn the rest of
        # the line into a comment. Each of these used to hide a duplicate.
        ("entry on the opening line of a multiline array", ["x=(a", "  a", ")"], 1),
        ("duplicate on the closing line", ["x=(", "  a", "  a)"], 1),
        ("escaped quote keeps the rest of the line",
         ["x=(", '  "a\\" # b" dup dup', ")"], 1),
        ("an escaped paren does not end the array", ["x=(", "  \\) dup dup", ")"], 1),
        # Inside single quotes a backslash is a literal character. Skipping the
        # character after it swallowed the closing quote, so the paren was read
        # as text and the entries after it - including this duplicate - went
        # unread.
        ("a backslash in single quotes does not escape the closing quote",
         ["x=(", "  'a\\' b b)"], 1),
        # An array that never closes eats the rest of the file. Reporting the
        # arrays it did read as if that were all of them is the shape this guard
        # exists to end.
        ("an array that never closes is a problem", ["x=(", "  a"], 1),
    ]
    failures = 0
    for label, lines, expected in cases:
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "ci.yml"
            path.write_text("\n".join(lines) + "\n", encoding="utf-8")
            got = check_workflow(path, out=open("/dev/null", "w"))
        if got != expected:
            failures += 1
        print("self-test %s: %s (expected %d, got %d)"
              % ("ok" if got == expected else "FAIL", label, expected, got))
    total = len(cases)
    if failures:
        print("self-test: %d of %d cases wrong" % (failures, total))
        return 1
    # The required-context guard, in both directions: a job named for a required context must carry
    # always(), and one that carries a condition instead must be reported. Without the second case
    # this would be a rule that cannot fail on the tree it was written for.
    with tempfile.TemporaryDirectory() as td:
        good = Path(td) / "ci.yml"
        good.write_text(
            "jobs:\n"
            "  analyze:\n"
            "    name: Analyze & Format\n"
            "    if: ${{ always() }}\n"
            "    steps:\n"
            "      - run: true\n",
            encoding="utf-8",
        )
        if check_required_context_jobs(good, out=io.StringIO()) == 0:
            total += 1
            print("self-test ok: a required-context job with always() passes")
        else:
            print("self-test FAIL: a required-context job with always() was reported")
            return 1
        for condition in (None, "if: github.event_name == 'pull_request'"):
            bad = Path(td) / "ci.yml"
            body = "jobs:\n  analyze:\n    name: Analyze & Format\n"
            if condition:
                body += "    " + condition + "\n"
            body += "    steps:\n      - run: true\n"
            bad.write_text(body, encoding="utf-8")
            if check_required_context_jobs(bad, out=io.StringIO()) == 1:
                total += 1
                print("self-test ok: a required-context job without always() is reported (%s)"
                      % (condition or "no if at all"))
            else:
                print("self-test FAIL: a required-context job without always() passed (%s)"
                      % (condition or "no if at all"))
                return 1
    print("self-test: %d cases ok" % total)
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--workflow-dir", default=".github/workflows")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        return self_test()
    return run(args.workflow_dir)


if __name__ == "__main__":
    sys.exit(main())
