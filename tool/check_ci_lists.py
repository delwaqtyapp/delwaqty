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
cannot: a rollback file that exists and is enforced by nothing. That is the 749
failure - the rollback was there, it parsed, and it left a cron job pointing at a
dropped function. tool/rollback_enforced_baseline.txt names the rollbacks that
were unenforced when this guard landed; the file may only shrink, so dropping a
line from ENFORCED, or adding a rollback without enforcing it, fails here.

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
import re
import sys
import tempfile
from pathlib import Path

ARRAY_START = re.compile(r"^(\s*)([A-Za-z_][A-Za-z0-9_]*)=\((.*)$")


def strip_shell_comment(text):
    """Drop a trailing # comment that bash would treat as one."""
    out = []
    quote = None
    for i, ch in enumerate(text):
        if quote:
            if ch == quote:
                quote = None
        elif ch in ("'", '"'):
            quote = ch
        elif ch == "#" and (i == 0 or text[i - 1].isspace()):
            break
        out.append(ch)
    return "".join(out)


def split_words(line):
    """Shell-style word split, so a quoted entry with spaces stays one entry."""
    try:
        return shlex.split(line, comments=False, posix=True)
    except ValueError:
        return line.split()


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
        rest = strip_shell_comment(m.group(3)).strip()
        entries = []
        if rest == ")":  # name=() on one line
            found.setdefault(name, []).append((line_no, entries))
            i += 1
            continue
        if rest.endswith(")"):
            entries = split_words(rest[:-1])
            found.setdefault(name, []).append((line_no, entries))
            i += 1
            continue
        i += 1
        while i < len(lines):
            body = strip_shell_comment(lines[i]).strip()
            if body == ")":
                break
            if body:
                entries.extend(split_words(body))
            i += 1
        found.setdefault(name, []).append((line_no, entries))
        i += 1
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


def check_enforced(path, out=sys.stdout):
    """No duplicate entries in ENFORCED (a plain list of strings)."""
    source = Path(path).read_text(encoding="utf-8")
    tree = ast.parse(source)
    for node in tree.body:
        if not isinstance(node, ast.Assign):
            continue
        targets = [t.id for t in node.targets if isinstance(t, ast.Name)]
        if "ENFORCED" not in targets:
            continue
        try:
            items = [str(ast.literal_eval(elt)) for elt in node.value.elts]
        except (AttributeError, ValueError):
            print("%s: ENFORCED is not a literal list of strings" % path, file=out)
            return 1
        problems = 0
        for entry, indexes in sorted(duplicates(items).items()):
            print(
                "%s:%d: ENFORCED lists %s twice (entries %s)"
                % (path, node.lineno, entry, ", ".join(str(i + 1) for i in indexes)),
                file=out,
            )
            problems += 1
        return problems
    print("%s: no ENFORCED list found" % path, file=out)
    return 1


def check_rollback_reverse(rollback_dir, enforced_path, baseline_path, out=sys.stdout):
    """Every rollback on disk is either enforced or named in the baseline."""
    enforced = enforced_stems(enforced_path, out=out)
    if enforced is None:
        return 1
    on_disk = {
        p.name[: -len("_rollback.sql")]
        for p in Path(rollback_dir).glob("*_rollback.sql")
    }
    baseline = set()
    if Path(baseline_path).exists():
        for line in Path(baseline_path).read_text(encoding="utf-8").splitlines():
            line = line.split("#", 1)[0].strip()
            if line:
                baseline.add(line)
    problems = 0
    for stem in sorted(enforced - on_disk):
        print("%s: ENFORCED names %s but there is no rollback file" % (enforced_path, stem), file=out)
        problems += 1
    for stem in sorted(on_disk - enforced - baseline):
        print(
            "%s: %s has a rollback that nothing enforces - add it to ENFORCED, or "
            "record it in %s if it predates the rule" % (rollback_dir, stem, baseline_path),
            file=out,
        )
        problems += 1
    for stem in sorted(baseline & enforced):
        print(
            "%s: %s is in the baseline and in ENFORCED - delete the baseline line"
            % (baseline_path, stem),
            file=out,
        )
        problems += 1
    for stem in sorted(baseline - on_disk):
        print(
            "%s: %s is in the baseline but has no rollback file - delete the line"
            % (baseline_path, stem),
            file=out,
        )
        problems += 1
    print(
        "rollback list: %d rollback(s) on disk, %d enforced, %d allowed by the baseline"
        % (len(on_disk), len(on_disk & enforced), len(baseline - enforced)),
        file=out,
    )
    return problems


def enforced_stems(path, out=sys.stdout):
    """Return the set of stems in ENFORCED, or None if the list cannot be read."""
    if not Path(path).exists():
        print("%s: no ENFORCED list found" % path, file=out)
        return None
    tree = ast.parse(Path(path).read_text(encoding="utf-8"))
    for node in tree.body:
        if not isinstance(node, ast.Assign):
            continue
        if not any(isinstance(t, ast.Name) and t.id == "ENFORCED" for t in node.targets):
            continue
        try:
            return {str(ast.literal_eval(elt)) for elt in node.value.elts}
        except (AttributeError, ValueError):
            print("%s: ENFORCED is not a literal list of strings" % path, file=out)
            return None
    print("%s: no ENFORCED list found" % path, file=out)
    return None


def run(workflow_dir=".github/workflows", enforced="tool/check_rollback_coverage.py",
        rollback_dir="supabase/rollback",
        baseline="tool/rollback_enforced_baseline.txt", out=sys.stdout):
    problems = 0
    files = sorted(Path(workflow_dir).glob("*.yml")) + sorted(
        Path(workflow_dir).glob("*.yaml")
    )
    for path in files:
        problems += check_workflow(path, out=out)
    if Path(enforced).exists():
        problems += check_enforced(enforced, out=out)
    if Path(rollback_dir).exists():
        problems += check_rollback_reverse(rollback_dir, enforced, baseline, out=out)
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
        ("unenforced rollback not in the baseline", ["a"], [], [], 1),
        ("unenforced rollback recorded in the baseline", ["a"], [], ["a"], 0),
        ("baseline line that is now enforced", ["a"], ["a"], ["a"], 1),
        ("ENFORCED entry with no rollback file", [], ["a"], [], 1),
        ("enforced and on disk", ["a"], ["a"], [], 0),
    ]
    for label, on_disk, enforced, baseline, expected in reverse_cases:
        with tempfile.TemporaryDirectory() as tmp:
            rb = Path(tmp) / "rollback"
            rb.mkdir()
            for stem in on_disk:
                (rb / (stem + "_rollback.sql")).write_text("-- x\n", encoding="utf-8")
            tool = Path(tmp) / "tool.py"
            tool.write_text(
                "ENFORCED = [%s]\n" % ", ".join('"%s"' % s for s in enforced),
                encoding="utf-8",
            )
            base = Path(tmp) / "baseline.txt"
            base.write_text("\n".join(baseline) + "\n", encoding="utf-8")
            got = check_rollback_reverse(rb, tool, base, out=open("/dev/null", "w"))
        if got != expected:
            failures += 1
        print("self-test %s: %s (expected %d, got %d)"
              % ("ok" if got == expected else "FAIL", label, expected, got))
    total = len(cases) + len(enforced_cases) + len(reverse_cases)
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
    parser.add_argument("--baseline", default="tool/rollback_enforced_baseline.txt")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        return self_test()
    return run(args.workflow_dir, args.enforced, args.rollback_dir, args.baseline)


if __name__ == "__main__":
    sys.exit(main())
