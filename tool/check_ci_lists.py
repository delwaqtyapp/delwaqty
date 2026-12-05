#!/usr/bin/env python3
"""CI list guard: a list that other people fold into must not drift silently.

Two shapes, and they fail for the same reason - a list several people append to
by hand, with nothing checking the result:

  * a bash array inside a workflow (`.github/workflows/*.yml`). Folds append a
    line to these. The admin audit folded master four times in one night and
    appended its pgTAP line to the same array each time; the file ended up
    listing that test four times. Harmless in effect - it would have run four
    times - but nothing in CI would have said a word.
  * ENFORCED in tool/check_rollback_coverage.py, the list of migrations whose
    rollback must be complete. A duplicate costs nothing there; the same
    hand-edit that duplicates a line can drop one instead, and a dropped line
    stops enforcing that rollback without any job going red.

It also closes the other direction of the rollback list, which a duplicate check
cannot: a migration that was enforced on the base branch and is not enforced
any more. That is the 749 failure in its cheapest form - the rollback is there,
it parses, it is no longer checked, and it leaves a cron job pointing at a
dropped function. The guard compares ENFORCED against the base branch and fails
on a dropped line.

It does not fail a PR that adds a rollback without adding it to ENFORCED. Most
rollbacks in the tree predate the rule (167 of 169 today) and 65 of the 100 open
PRs add one, so gating that would turn the queue red for doing normal work. The
count of unenforced rollbacks is printed instead, so it can be watched and
ratcheted on its own decision rather than as a side effect of this guard.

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
        if ch == "\\":
            # Outside quotes a backslash escapes the next character, so an
            # escaped paren is an entry character and not the terminator. This
            # matters only for files that have one, and a list is exactly where
            # someone writes one.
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
    """Return {name: [(line, [entry, ...]), ...]} for every bash array assignment."""
    found = {}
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
        found.setdefault(name, []).append((line_no, entries))
    return found


def duplicates(entries):
    """Return {entry: [index, ...]} for entries appearing more than once."""
    seen = {}
    for index, entry in enumerate(entries):
        seen.setdefault(entry, []).append(index)
    return {k: v for k, v in seen.items() if len(v) > 1}


def check_workflow(path, out=sys.stdout):
    text = Path(path).read_text(encoding="utf-8")
    arrays = parse_arrays(text)
    problems = 0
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


def enforced_assignments(tree):
    """Every top-level ENFORCED assignment, in source order."""
    return [
        node
        for node in tree.body
        if isinstance(node, ast.Assign)
        and any(isinstance(t, ast.Name) and t.id == "ENFORCED" for t in node.targets)
    ]


def enforced_items(node):
    """The literal strings of one ENFORCED assignment, or None if not a literal."""
    try:
        return [str(ast.literal_eval(elt)) for elt in node.value.elts]
    except (AttributeError, ValueError):
        return None


def check_enforced(path, out=sys.stdout):
    """One ENFORCED, with no duplicate entries (a plain list of strings)."""
    source = Path(path).read_text(encoding="utf-8")
    tree = ast.parse(source)
    nodes = enforced_assignments(tree)
    if not nodes:
        print("%s: no ENFORCED list found" % path, file=out)
        return 1
    problems = 0
    if len(nodes) > 1:
        # Python runs the last assignment, so the rollback check would read a
        # list that never runs while the effective one went unchecked. Same
        # shape as a check anchored on a label another change renamed.
        print(
            "%s: ENFORCED is assigned %d times (lines %s); Python runs the last "
            "one, so the check would read a list that does not run"
            % (path, len(nodes), ", ".join(str(n.lineno) for n in nodes)),
            file=out,
        )
        problems += 1
    items = enforced_items(nodes[-1])
    if items is None:
        print("%s: ENFORCED is not a literal list of strings" % path, file=out)
        return problems + 1
    for entry, indexes in sorted(duplicates(items).items()):
        print(
            "%s:%d: ENFORCED lists %s twice (entries %s)"
            % (path, nodes[-1].lineno, entry, ", ".join(str(i + 1) for i in indexes)),
            file=out,
        )
        problems += 1
    return problems


def rollback_reverse_issues(on_disk, enforced, base_enforced):
    """Compare the rollback list against the base branch.

    Returns (problems, stats). A problem is a dropped enforcement or an ENFORCED
    entry with no rollback file on disk. Adding a rollback without enforcing it
    is not a problem here; it shows up in stats.
    """
    problems = []
    for stem in sorted(base_enforced - enforced):
        problems.append(
            "%s was enforced on the base branch and is not enforced here - a "
            "rollback that nothing checks is how 749 shipped a rollback that "
            "left a cron job pointing at a dropped function" % stem
        )
    for stem in sorted(enforced - on_disk):
        problems.append("ENFORCED names %s but there is no rollback file for it" % stem)
    stats = {
        "on_disk": len(on_disk),
        "enforced": len(on_disk & enforced),
        "unenforced": len(on_disk - enforced),
        "base_enforced": len(base_enforced),
    }
    return problems, stats


def check_rollback_reverse(rollback_dir, enforced_path, base_ref, out=sys.stdout):
    enforced = enforced_stems(enforced_path, out=out)
    if enforced is None:
        return 1
    on_disk = {
        p.name[: -len("_rollback.sql")]
        for p in Path(rollback_dir).glob("*_rollback.sql")
    }
    base_enforced = enforced_stems_from_git(base_ref, enforced_path, out=out)
    problems = []
    if base_enforced is None:
        # Skipping the dropped-line check and printing ok is the shape this
        # guard exists to end: a check that could not run must not report that
        # it passed.
        problems.append(
            "could not read %s from %s, so the dropped-line check could not run "
            "- fetch the base branch (actions/checkout with fetch-depth: 0) or "
            "pass the PR's own --base-ref" % (enforced_path, base_ref)
        )
        base_enforced = set()
    reverse_problems, stats = rollback_reverse_issues(on_disk, enforced, base_enforced)
    problems.extend(reverse_problems)
    for problem in problems:
        print("rollback list: %s" % problem, file=out)
    print(
        "rollback list: %d rollback(s) on disk, %d enforced, %d enforced by nothing "
        "(base %s enforced %d)"
        % (stats["on_disk"], stats["enforced"], stats["unenforced"], base_ref,
           stats["base_enforced"]),
        file=out,
    )
    return len(problems)


def enforced_stems_from_git(base_ref, path, out=sys.stdout):
    """ENFORCED as it stands on base_ref, or None when the ref is not available."""
    try:
        source = subprocess.run(
            ["git", "show", "%s:%s" % (base_ref, path)],
            capture_output=True, text=True, check=True,
        ).stdout
    except (OSError, subprocess.CalledProcessError):
        return None
    try:
        tree = ast.parse(source)
    except SyntaxError:
        return None
    nodes = enforced_assignments(tree)
    if not nodes:
        return None
    items = enforced_items(nodes[-1])
    return None if items is None else set(items)


def enforced_stems(path, out=sys.stdout):
    """Return the set of stems in ENFORCED, or None if the list cannot be read."""
    if not Path(path).exists():
        print("%s: no ENFORCED list found" % path, file=out)
        return None
    tree = ast.parse(Path(path).read_text(encoding="utf-8"))
    nodes = enforced_assignments(tree)
    if not nodes:
        print("%s: no ENFORCED list found" % path, file=out)
        return None
    items = enforced_items(nodes[-1])
    if items is None:
        print("%s: ENFORCED is not a literal list of strings" % path, file=out)
        return None
    return set(items)


def run(workflow_dir=".github/workflows", enforced="tool/check_rollback_coverage.py",
        rollback_dir="supabase/rollback", base_ref="origin/master",
        out=sys.stdout):
    problems = 0
    files = sorted(Path(workflow_dir).glob("*.yml")) + sorted(
        Path(workflow_dir).glob("*.yaml")
    )
    for path in files:
        problems += check_workflow(path, out=out)
    if Path(enforced).exists():
        problems += check_enforced(enforced, out=out)
    if Path(rollback_dir).exists():
        problems += check_rollback_reverse(rollback_dir, enforced, base_ref, out=out)
    else:
        # Skipping the check and printing ok is the shape this guard exists to
        # end, and a missing directory is exactly what a bad checkout looks like.
        print(
            "%s: the rollback directory is missing, so the rollback checks did "
            "not run. That is not a pass - check the checkout." % rollback_dir,
            file=out,
        )
        problems += 1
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
    # ENFORCED: a literal list, a duplicate in it, and a missing list.
    enforced_cases = [
        ("clean ENFORCED", 'ENFORCED = [\n    "a",\n    "b",\n]\n', 0),
        ("duplicate ENFORCED", 'ENFORCED = [\n    "a",\n    "a",\n]\n', 1),
        ("missing ENFORCED", 'OTHER = []\n', 1),
        # Python runs the last assignment. A second ENFORCED is a problem in its
        # own right: the rollback check would read the list that does not run.
        ("ENFORCED assigned twice",
         'ENFORCED = [\n    "a",\n]\nENFORCED = [\n    "b",\n    "b",\n]\n', 2),
    ]
    for label, source, expected in enforced_cases:
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "tool.py"
            path.write_text(source, encoding="utf-8")
            got = check_enforced(path, out=open("/dev/null", "w"))
        if got != expected:
            failures += 1
        print("self-test %s: %s (expected %d, got %d)"
              % ("ok" if got == expected else "FAIL", label, expected, got))
    reverse_cases = [
        ("dropped enforcement", {"a"}, {"a", "b"}, {"a", "b"}, 1),
        ("new rollback not enforced is allowed", {"a", "b"}, {"a"}, {"a"}, 0),
        ("enforced entry with no rollback file", {"a"}, {"a", "b"}, {"a"}, 1),
        ("unchanged", {"a", "b"}, {"a", "b"}, {"a", "b"}, 0),
        ("newly enforced is fine", {"a", "b"}, {"a", "b"}, {"a"}, 0),
    ]
    for label, on_disk, enforced, base_enforced, expected in reverse_cases:
        problems, _stats = rollback_reverse_issues(on_disk, enforced, base_enforced)
        got = len(problems)
        if got != expected:
            failures += 1
        print("self-test %s: %s (expected %d, got %d)"
              % ("ok" if got == expected else "FAIL", label, expected, got))
    # The effective ENFORCED is the last assignment, because that is the one
    # Python runs. Reading the first one silently checks a different list.
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp) / "tool.py"
        path.write_text('ENFORCED = ["a"]\nENFORCED = ["b"]\n', encoding="utf-8")
        got = enforced_stems(path, out=open("/dev/null", "w"))
    ok = got == {"b"}
    if not ok:
        failures += 1
    print("self-test %s: the effective ENFORCED is the last assignment (got %r)"
          % ("ok" if ok else "FAIL", got))
    # A base ref that cannot be read must fail the guard. Skipping the
    # dropped-line check and reporting success is the shape this guard exists
    # to end.
    with tempfile.TemporaryDirectory() as tmp:
        rollback_dir = Path(tmp) / "rollback"
        rollback_dir.mkdir()
        (rollback_dir / "a_rollback.sql").write_text("-- x\n", encoding="utf-8")
        enforced_path = Path(tmp) / "cov.py"
        enforced_path.write_text('ENFORCED = ["a"]\n', encoding="utf-8")
        got = check_rollback_reverse(
            rollback_dir, enforced_path, "refs/heads/does-not-exist",
            out=open("/dev/null", "w"),
        )
    ok = got >= 1
    if not ok:
        failures += 1
    print("self-test %s: an unreadable base ref fails instead of skipping (got %d)"
          % ("ok" if ok else "FAIL", got))
    total = len(cases) + len(enforced_cases) + len(reverse_cases) + 2
    if failures:
        print("self-test: %d of %d cases wrong" % (failures, total))
        return 1
    print("self-test: %d cases ok" % total)
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--workflow-dir", default=".github/workflows")
    parser.add_argument("--enforced", default="tool/check_rollback_coverage.py")
    parser.add_argument("--rollback-dir", default="supabase/rollback")
    parser.add_argument("--base-ref", default="origin/master")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        return self_test()
    return run(args.workflow_dir, args.enforced, args.rollback_dir, args.base_ref)


if __name__ == "__main__":
    sys.exit(main())
