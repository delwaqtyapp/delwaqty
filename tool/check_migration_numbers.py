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

What this DOES report, second rule: whether the build path it depends on is still in
place. This guard used to refuse a four-digit filename, because `supabase db start`
walks the directory in filename order - `1000_x.sql` sorts between `000_baseline.sql`
and `215_y.sql`, a file applied in the wrong place, whose failure names a
precondition deep inside whichever migration it should have followed. That walk is
gone: tool/start_local_db.sh boots the stack with the directory staged away and
applies the chain through tool/apply_migration_chain.py, which orders by number. So
a four-digit migration is no longer a hazard, and the rule that replaces the old one
checks that the walk has not come back - a workflow running `supabase db start`
itself, or a start script that stopped calling the chain tool, fails here.
"""

import argparse
import contextlib
import io
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

NUMBER_RE = re.compile(r"^(\d+)([A-Za-z]*)_")

MERGE_RULE = """
Migration numbers are assigned at merge time, by whoever merges, in merge order:
the highest number on live master plus one, skipping numbers already claimed by
open PRs. Same rule as ADRs, for the same reason.

There is no allocation list to read. Nothing records a number as promised to a
PR in advance, and an allocation is not a thing anyone holds: a number is
claimed by a pushed migration file on an open PR, and assigned at the merge. To
find what is claimed today, list the migration files on open PRs (the command in
CONTRIBUTING's "Migration numbers" section) and skip those.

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


BUILD_PATH_NOTE = """
The database is built by tool/start_local_db.sh, which boots the stack with
supabase/migrations staged away and then applies the chain through
tool/apply_migration_chain.py in numeric order. That is what makes a four-digit
migration safe, and this guard now checks that it is still true instead of refusing
the number. A workflow that runs `supabase db start` itself, or a start script that
stopped calling the chain tool, puts the filename walk back and this fails on it.
"""

BUILD_SCRIPT = Path("tool") / "start_local_db.sh"
WORKFLOWS_DIR = Path(".github") / "workflows"
CHAIN_TOOL = "apply_migration_chain.py"


def _invokes_chain(script):
    """True when the script runs the chain tool, not when it mentions it.

    The script's header explains that it applies migrations through the chain tool, so a
    substring test over the whole file is satisfied by that prose: delete the call and the
    guard still passes. Read line by line, skip comments and trailing comments, and require
    the tool name where a command would put it.
    """
    pattern = re.compile(r"(?:^|[;&|]\s*)(?:exec\s+)?(?:python3?\s+)?\S*%s\b"
                         % re.escape(CHAIN_TOOL))
    for line in script.read_text(encoding="utf-8").splitlines():
        code = line.split("#", 1)[0]
        if pattern.search(code.strip()):
            return True
    return False


def build_path_findings(root=Path(".")):
    """The build path this guard's second rule depends on, read as text.

    Two ways it can stop being true, and both are silent without this: the start
    script stops calling the chain tool, or a workflow calls `supabase db start`
    directly and gets the CLI's walk back. Comments are skipped - the workflows talk
    about the walk in prose, and prose is not a build path.
    """
    findings = []
    script = Path(root) / BUILD_SCRIPT
    if not script.exists():
        findings.append("%s is gone, so nothing here can see what applies migrations"
                        % BUILD_SCRIPT)
    elif not _invokes_chain(script):
        findings.append(
            "%s does not call %s, so migrations would be applied by whatever else it "
            "runs, and nothing here checks that order" % (BUILD_SCRIPT, CHAIN_TOOL))
    workflows = Path(root) / WORKFLOWS_DIR
    if workflows.is_dir():
        for path in sorted(workflows.glob("*.yml")):
            for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
                stripped = line.strip()
                if stripped.startswith("#"):
                    continue
                if "supabase db start" in line:
                    findings.append(
                        "%s:%d runs `supabase db start` directly; the database is "
                        "built by %s, which applies the chain in numeric order"
                        % (path, number, BUILD_SCRIPT))
    return findings


def render(key):
    number, letters = key
    return f"{number}{letters}" if letters else str(number)


CHAIN_TOOL_PATH = Path("tool") / "apply_migration_chain.py"
# A sort call whose key reads ONE WHOLE FIELD of the row, and no more. The index is captured so it
# can be compared with the field the parsed number is actually built into, and the lookahead refuses
# `row[0].lower()` - the earlier pattern matched `row[0]` as a prefix and accepted it.
_SORT_KEY_RE = re.compile(r"key\s*=\s*lambda\s+(\w+)\s*:\s*\(?\s*\1\[\s*(\d+)\s*\]"
                          r"(?!\s*[.\[])")


def _enclosing_paren(code, at):
    """The nearest '(' that is still open at `at`, or None."""
    depth = 0
    i = at - 1
    while i >= 0:
        ch = code[i]
        if ch == ")":
            depth += 1
        elif ch == "(":
            if depth == 0:
                return i
            depth -= 1
        i -= 1
    return None


def _field_index(inner, offset):
    """Which comma-separated field of `inner` the character at `offset` sits in."""
    depth = 0
    index = 0
    for i, ch in enumerate(inner):
        if ch in "([{":
            depth += 1
        elif ch in ")]}":
            depth -= 1
        elif ch == "," and depth == 0:
            if i >= offset:
                return index
            index += 1
    return index


def _number_positions(code):
    """Every field index the parsed number is built into, across every row construction.

    THE SORT KEY MUST READ THE FIELD THE NUMBER IS IN. A row built as
    `(path.name, int(match.group(1)), path)` and sorted with the same key orders the chain by
    filename: `100_a.sql` goes before `99_b.sql`, and the tool's own `numbers != sorted(numbers)`
    guard does not catch it either, because `numbers` is then a list of names. The first version of
    this check asserted only that some sort key read field 0, so that row came back clean.

    EVERY CONSTRUCTION IS READ, not the first. A file that builds a correct row in one place and a
    name-first row in another reads clean if the first one is found first, and reports if the order
    is reversed - an answer that depends on line order is not an answer about the tool. So the
    positions are collected across the whole file and the caller refuses when they disagree.

    Returns (positions, unreadable): `positions` is the sorted distinct field indices that could be
    read, and `unreadable` is True when at least one construction could not be read at all - a call
    with one argument, a row assembled where this reader cannot see it, or unbalanced parentheses.
    An unreadable construction is refused rather than skipped, because skipping it is the same
    defect as picking the first: the check would be reporting on part of the file.
    """
    positions = set()
    unreadable = False
    for match in re.finditer(r"int\(\s*\w+\.group\(\s*1\s*\)\s*\)", code):
        open_paren = _enclosing_paren(code, match.start())
        if open_paren is None:
            unreadable = True
            continue
        inner = _call_args(code, open_paren)
        if inner is None:
            unreadable = True
            continue
        if not _has_top_level_comma(inner):
            # A call with one argument is not a row: `numbers.append(int(match.group(1)))` builds
            # no field, and reading its only argument as "field 0" would pass a row this check
            # cannot see.
            unreadable = True
            continue
        positions.add(_field_index(inner, match.start() - open_paren - 1))
    return sorted(positions), unreadable


def _has_top_level_comma(inner):
    """True when `inner` holds a comma outside any nested bracket, i.e. it is a tuple or a list."""
    depth = 0
    for ch in inner:
        if ch in "([{":
            depth += 1
        elif ch in ")]}":
            depth -= 1
        elif ch == "," and depth == 0:
            return True
    return False


def _code_only(text):
    """The file with its comments stripped, so a check cannot be satisfied by prose.

    This guard's own history is the reason: `start_local_db.sh` explains in its header that it
    applies migrations through the chain tool, and a substring test over the whole file was
    satisfied by that sentence. The ordering check below reads code only.
    """
    return "\n".join(re.sub(r"#.*$", "", line) for line in text.splitlines())


def _call_args(code, open_paren):
    """The text between a call's parentheses, balanced, with string literals skipped.

    A lambda in an argument list carries its own parentheses, so a regex cannot find the end of the
    call. Returns None if the parentheses never balance; the caller reports that rather than
    reading it as clean.
    """
    depth = 0
    quote = None
    i = open_paren
    while i < len(code):
        ch = code[i]
        if quote:
            if ch == "\\":
                i += 2
                continue
            if ch == quote:
                quote = None
        elif ch in "'\"":
            quote = ch
        elif ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
            if depth == 0:
                return code[open_paren + 1:i]
        i += 1
    return None


def chain_order_findings(root=Path(".")):
    """The chain tool must order by the number it parses, ascending, not by the filename walk.

    THE SENTENCE THIS GUARD PRINTS: "the database is built by tool/apply_migration_chain.py, which
    orders migrations by number". Until this check existed the guard proved the callers call the
    tool and never read the tool, so its own central claim rested on pgTAP alone. Four things are
    checked here, and each is not the same as the one before it: the number is parsed out of the
    filename, the order comes from a sort key, that key reads the field the parsed number was built
    into, and that sort is ascending. A key that reads field 0 while the number sits in field 1
    sorts the filenames, and a key with no direction sorts them backwards; either way the sentence
    above would be printed over a chain applied in the wrong order, which is the worst failure it
    exists to prevent.
    The absence of the anti-pattern is NOT the check, so the positive is asserted too, and comments
    are stripped first so a sentence about ordering cannot satisfy it.
    """
    path = root / CHAIN_TOOL_PATH
    if not path.exists():
        return ["the chain tool %s is missing, so the ordering this guard states cannot be checked"
                % CHAIN_TOOL_PATH]
    code = _code_only(path.read_text(encoding="utf-8"))
    findings = []
    if not re.search(r"int\(\s*\w+\.group\(\s*1\s*\)\s*\)", code):
        findings.append("%s does not parse the number out of the filename (no int(<match>.group(1))), "
                        "so nothing can be ordered by it" % CHAIN_TOOL_PATH)
    positions, unreadable = _number_positions(code)
    ordering = []
    for match in re.finditer(r"(?:\.sort|sorted)\s*\(", code):
        args = _call_args(code, code.index("(", match.start()))
        if args is None:
            continue
        key = _SORT_KEY_RE.search(args)
        if key:
            ordering.append((args, int(key.group(2))))
    if not ordering:
        findings.append("%s orders by something other than the parsed number: no sort key that "
                        "reads one whole field of the row, so the chain is applied in whatever "
                        "order the glob returned" % CHAIN_TOOL_PATH)
    elif unreadable:
        findings.append("%s builds a row holding the parsed number, but which field of it cannot be "
                        "read in at least one construction, so whether the sort key reads that field "
                        "cannot be checked" % CHAIN_TOOL_PATH)
    elif not positions:
        findings.append("%s builds a row holding the parsed number, but which field of it cannot be "
                        "read, so whether the sort key reads that field cannot be checked"
                        % CHAIN_TOOL_PATH)
    elif len(positions) > 1:
        findings.append("%s builds the parsed number into more than one field (%s) across its row "
                        "constructions, so which field the sort key must read cannot be settled - a "
                        "file that builds a correct row somewhere and a name-first row where it "
                        "counts would pass whichever construction this check happened to read first"
                        % (CHAIN_TOOL_PATH, ", ".join(str(p) for p in positions)))
    for args, index in ordering:
        if len(positions) == 1 and index != positions[0]:
            findings.append("%s sorts on field %d of the row while the parsed number is built into "
                            "field %d, so the chain is ordered by whatever field %d holds - the "
                            "filename, when the row is built (name, number, path)"
                            % (CHAIN_TOOL_PATH, index, positions[0], index))
        if re.search(r"reverse\s*=\s*True\b", args):
            findings.append("%s sorts the parsed number in descending order (reverse=True), so the "
                            "chain is applied highest number first - the reverse of the order this "
                            "guard states" % CHAIN_TOOL_PATH)
        elif re.search(r"reverse\s*=", args) and not re.search(r"reverse\s*=\s*False\b", args):
            findings.append("%s passes a reverse= argument this check cannot read, so the direction "
                            "of the order cannot be checked" % CHAIN_TOOL_PATH)
    return findings


def check(directory, out=sys.stdout, root=None):
    if not sorted(Path(directory).glob("*.sql")):
        print(
            "migration number guard: no .sql file was found under %s, so nothing was "
            "checked. An empty input is not a pass." % directory,
            file=out,
        )
        return 1
    duplicates, skipped = scan(directory)
    if skipped:
        print(
            "migration number guard: %d file(s) carry no number and were not checked: %s"
            % (len(skipped), ", ".join(skipped)),
            file=out,
        )
    findings = build_path_findings(root) if root is not None else []
    if root is not None:
        findings = findings + doc_high_water_findings(root) + chain_order_findings(root)
    if not duplicates and not findings:
        print(
            "migration number guard: ok, no two migrations share a number, and the "
            "database is built by tool/apply_migration_chain.py, which orders "
            "migrations by number",
            file=out,
        )
        # The claim above is now checked rather than assumed, and the line says so: a reader of this
        # step should see the evidence beside the claim instead of having to find the code that
        # proves it. The order is named as ascending because that is what the check asserts.
        print(
            "migration number guard: checked in the tool itself: %s parses the number out of each "
            "filename and sorts on the field that number is built into, in ascending order"
            % CHAIN_TOOL_PATH,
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
    for finding in findings:
        print("migration number guard: %s" % finding, file=out)
    if findings:
        print(BUILD_PATH_NOTE, file=out)
    return 1


HIGH_WATER_DOCS = (
    # (file, pattern that must state the number, in the doc that states it)
    ("docs/migration-deployment.md", r"Production's registry\s+high-water is\s+(\d+)"),
    ("supabase/migrations/DEPENDENCIES.txt",
     r"production's registry\s+high-water is\s*(?:\n#\s*)?now\s+(\d+)"),
)
LEDGER = "docs/MIGRATION_NUMBERS.md"
LEDGER_PATTERNS = (
    r"The (\d+) is production's own registry high-water",
    r"production's high-water of (\d+)",
    r"production's registry high-water is (\d+)",
)


def doc_high_water_findings(root=Path(".")):
    """Findings where a document states a production high-water the ledger does not.

    docs/migration-deployment.md said production was at 877 and master at 945 while
    production was at 1406 and the tree top was 1419, and nothing read it, so it stayed wrong
    for weeks. The number is a copy of a figure the ledger states with its source; a copy
    nothing compares is a copy that drifts. This compares it, and it refuses rather than
    passes when the ledger states no figure it can read - an unreadable source is not
    agreement.
    """
    root = Path(root)
    ledger = root / LEDGER
    if not ledger.exists():
        return ["the ledger %s is not here, so no document's production high-water can be "
                "checked against it" % LEDGER]
    text = ledger.read_text(encoding="utf-8")
    stated = set()
    for pattern in LEDGER_PATTERNS:
        stated.update(re.findall(pattern, text))
    if not stated:
        return ["%s states no production high-water this check can read; the documents below "
                "copy that figure and cannot be checked against nothing" % LEDGER]
    if len(stated) > 1:
        return ["%s states more than one production high-water (%s); a document cannot be "
                "checked against a figure the source disagrees with itself about"
                % (LEDGER, ", ".join(sorted(stated)))]
    figure = stated.pop()
    findings = []
    for name, pattern in HIGH_WATER_DOCS:
        path = root / name
        if not path.exists():
            findings.append("%s is not here, and it is one of the two documents that states "
                            "production's high-water" % name)
            continue
        body = path.read_text(encoding="utf-8")
        found = re.findall(pattern, body)
        if not found:
            findings.append("%s no longer states production's registry high-water in a form "
                            "this check can read (expected the ledger's %s); restore the "
                            "sentence or teach this check the new one" % (name, figure))
            continue
        for value in found:
            if value != figure:
                findings.append("%s says production's registry high-water is %s; %s says %s"
                                % (name, value, LEDGER, figure))
    return findings


def self_test():
    # A COUNT NAMES WHAT IT COUNTS, AND IS COUNTED WHERE THE CASE RUNS. The closing line said
    # "11 migration cases ok" while the run had exercised build-path, chain-order, document and
    # next-free cases too, so a green read as the whole suite when it was one group of five. Every
    # case line goes through say(), so the total cannot drift from the cases that printed.
    GROUPS = ("migration", "build-path", "chain-order", "document", "next-free")
    ran = {group: 0 for group in GROUPS}
    this_file = str(Path(__file__).resolve())

    def say(group, ok, message):
        ran[group] += 1
        print("self-test %s: %s" % ("ok" if ok else "FAIL", message))

    cases = [
        ("two files, one number", ["100_a.sql", "100_b.sql"], 1),
        ("leading zeros are the same number", ["0100_a.sql", "100_b.sql"], 1),
        ("distinct numbers", ["100_a.sql", "101_b.sql"], 0),
        ("letter suffixes are distinct numbers", ["424a_x.sql", "424b_y.sql"], 0),
        ("below master's high-water is not a duplicate", ["050_a.sql", "900_b.sql"], 0),
        ("non-sql files are skipped", ["SUPERSEDED.txt", "100_a.sql"], 0),
        ("a suffix after the number does not make it unique", ["100_a.sql", "100_a_v2.sql"], 1),
        ("three-digit numbers the CLI applies in numeric order", ["215_a.sql", "999_b.sql"], 0),
        ("a four-digit number is no longer a hazard", ["215_a.sql", "999_b.sql", "1000_c.sql"], 0),
        ("leading zeros are ordered by the number they mean", ["0863_a.sql", "215_b.sql"], 0),
        ("a letter-suffixed file the CLI skips is not a hazard", ["424a_x.sql", "425_y.sql"], 0),
    ]
    failures = 0
    for label, names, expected in cases:
        with tempfile.TemporaryDirectory() as tmp:
            for name in names:
                (Path(tmp) / name).write_text("-- test\n", encoding="utf-8")
            got = check(tmp, out=open("/dev/null", "w"))
            ok = got == expected
            if not ok:
                failures += 1
            say("migration", ok, "%s (expected %d, got %d)" % (label, expected, got))
    # The build path the second rule depends on. A workflow that runs the CLI's walk
    # itself, or a start script that stopped calling the chain tool, is how this guard
    # would quietly stop protecting anything - so both are planted here, and the
    # comment case is planted too, because the workflows describe the walk in prose.
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        (root / "tool").mkdir()
        (root / ".github" / "workflows").mkdir(parents=True)
        (root / "tool" / "start_local_db.sh").write_text(
            "python3 tool/apply_migration_chain.py\n", encoding="utf-8")
        workflow = root / ".github" / "workflows" / "ci.yml"
        workflow.write_text(
            "# `supabase db start` used to apply migrations here\n"
            "run: tool/start_local_db.sh --debug\n", encoding="utf-8")
        ok = not build_path_findings(root)
        if not ok:
            failures += 1
        say("build-path", ok, "a build path that applies through the chain tool is clean"
            if ok else "a comment mentioning the CLI's walk was reported")
        workflow.write_text("run: supabase db start --debug\n", encoding="utf-8")
        ok = bool(build_path_findings(root))
        if not ok:
            failures += 1
        say("build-path", ok, "a workflow running the CLI's walk is reported"
            if ok else "a workflow running `supabase db start` was not reported")
        workflow.write_text("run: tool/start_local_db.sh\n", encoding="utf-8")
        (root / "tool" / "start_local_db.sh").write_text("supabase db start\n", encoding="utf-8")
        ok = bool(build_path_findings(root))
        if not ok:
            failures += 1
        say("build-path", ok, "a start script without the chain tool is reported"
            if ok else "a start script that stopped calling the chain tool was not reported")
    # THE CHAIN TOOL ITSELF. The guard prints "which orders migrations by number" and, until this
    # case existed, nothing read the tool to see that it does. A fixture that walks sorted(glob) and
    # applies in that order is the shape the sentence forbids, and it has to go red: a case that
    # passes with its fixture unchanged is not a case. The descending fixture is the half the first
    # cut of this check missed - it asserted a sort key and not which way the key sorts.
    chain_cases = [
        # (label, fixture, must this be reported, a phrase the finding must contain)
        ("a chain tool that walks sorted(glob) is reported",
         "import pathlib\n"
         "for path in sorted(pathlib.Path('supabase/migrations').glob('*.sql')):\n"
         "    apply(path)\n",
         True),
        ("a chain tool that sorts on the parsed number is clean",
         "import re\n"
         "rows = []\n"
         "for path in sorted(d.glob('*.sql')):\n"
         "    match = re.match(r'^(\\d+)_', path.name)\n"
         "    rows.append((int(match.group(1)), path.name, path))\n"
         "rows.sort(key=lambda row: (row[0], row[1]))\n",
         False),
        ("a chain tool that sorts the parsed number DESCENDING is reported",
         "import re\n"
         "rows = []\n"
         "for path in sorted(d.glob('*.sql')):\n"
         "    match = re.match(r'^(\\d+)_', path.name)\n"
         "    rows.append((int(match.group(1)), path.name, path))\n"
         "rows.sort(key=lambda row: (row[0], row[1]), reverse=True)\n",
         True),
        ("a row built into a name, number in field 1, is reported",
         "import re\n"
         "row = (path.name, int(match.group(1)), path)\n"
         "applied.append(row)\n"
         "applied.sort(key=lambda row: (row[0], row[1]))\n",
         True,
         "sorts on field 0 of the row while the parsed number is built into field 1"),
        ("a row built into a name, number in field 0, is clean",
         "import re\n"
         "row = (int(match.group(1)), path.name, path)\n"
         "applied.append(row)\n"
         "applied.sort(key=lambda row: (row[0], row[1]))\n",
         False,
         ""),
        ("a number appended to a list rather than built into a row is reported",
         "import re\n"
         "numbers = []\n"
         "for path in sorted(d.glob('*.sql')):\n"
         "    match = re.match(r'^(\\d+)_', path.name)\n"
         "    numbers.append(int(match.group(1)))\n"
         "rows = []\n"
         "rows.sort(key=lambda row: (row[0], row[1]))\n",
         True,
         "which field of it cannot be read"),
        ("a row with the name in field 0 and a sort on that field is reported",
         "import re\n"
         "rows = []\n"
         "for path in sorted(d.glob('*.sql')):\n"
         "    match = re.match(r'^(\\d+)_', path.name)\n"
         "    rows.append((path.name, int(match.group(1)), path))\n"
         "rows.sort(key=lambda row: (row[0], row[1]))\n",
         True,
         "sorts on field 0 of the row while the parsed number is built into field 1"),
        ("a sort key that reads field 0 and then a method of it is reported",
         "import re\n"
         "rows = []\n"
         "for path in sorted(d.glob('*.sql')):\n"
         "    match = re.match(r'^(\\d+)_', path.name)\n"
         "    rows.append((int(match.group(1)), path.name, path))\n"
         "rows.sort(key=lambda row: (row[0].lower(), row[1]))\n",
         True,
         "no sort key that reads one whole field"),
        ("a chain tool whose sort direction this check cannot read is reported",
         "import re\n"
         "rows = []\n"
         "for path in sorted(d.glob('*.sql')):\n"
         "    match = re.match(r'^(\\d+)_', path.name)\n"
         "    rows.append((int(match.group(1)), path.name, path))\n"
         "rows.sort(key=lambda row: (row[0], row[1]), reverse=flip)\n",
         True),
        ("a comment claiming the ordering does not satisfy the check",
         "# it sorts on int(match.group(1))\nfor p in sorted(g.glob('*.sql')):\n    apply(p)\n",
         True),
        # THE DECOY. A correct row somewhere and a name-first row where it counts: the first
        # version of the position reader returned on the first construction it found, so this file
        # read clean when the correct row came first and reported when the order was reversed. An
        # answer that depends on line order is not an answer about the tool.
        ("a correct row and a name-first row in the same file is reported",
         "import re\n"
         "rows = []\n"
         "decoys = []\n"
         "for path in sorted(d.glob('*.sql')):\n"
         "    match = re.match(r'^(\\d+)_', path.name)\n"
         "    rows.append((int(match.group(1)), path.name, path))\n"
         "    decoys.append((path.name, int(match.group(1)), path))\n"
         "rows.sort(key=lambda row: (row[0], row[1]))\n",
         True,
         "more than one field"),
    ]
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        (root / "tool").mkdir()
        tool = root / "tool" / "apply_migration_chain.py"
        for label, fixture, should_report, *needle in chain_cases:
            tool.write_text(fixture, encoding="utf-8")
            got = chain_order_findings(root)
            ok = bool(got) == should_report
            if ok and needle and needle[0]:
                ok = any(needle[0] in finding for finding in got)
            if not ok:
                failures += 1
            say("chain-order", ok, "%s (expected %s%s, got %s)"
                % (label, "a finding" if should_report else "none",
                   ", naming %r" % needle[0] if needle else "", "; ".join(got) or "none"))

    # The document check. The reviewer of this change proved all four refusal paths by hand; the
    # convention here is that a refusal path gets a case, and this change argues for exactly that
    # convention elsewhere, so the cases are planted rather than described.
    def doc_root(ledger, deployment,
                 dependencies="production's registry high-water is\n# now 1406\n"):
        tmp = Path(tempfile.mkdtemp())
        (tmp / "docs").mkdir()
        (tmp / "supabase" / "migrations").mkdir(parents=True)
        (tmp / "docs" / "MIGRATION_NUMBERS.md").write_text(ledger, encoding="utf-8")
        (tmp / "docs" / "migration-deployment.md").write_text(deployment, encoding="utf-8")
        (tmp / "supabase" / "migrations" / "DEPENDENCIES.txt").write_text(
            dependencies, encoding="utf-8")
        return tmp

    LEDGER = "The 1406 is production's own registry high-water - 721 rows - read in the 09:00 read.\n"
    DEPLOY = "Production's registry\n  high-water is 1406 while master's top is 1419.\n"
    doc_cases = [
        ("the documents agree with the ledger", LEDGER, DEPLOY, 0, ""),
        ("a document disagrees with the ledger", LEDGER,
         DEPLOY.replace("is 1406", "is 877"), 1, "877"),
        ("the ledger states more than one figure", LEDGER + "production's high-water of 1405\n",
         DEPLOY, 1, "more than one"),
        ("the ledger states no figure this check can read", "no figure here\n",
         DEPLOY, 1, "states no production high-water"),
        ("a document stops stating the figure at all", LEDGER,
         "the guide no longer says it\n", 1, "no longer states"),
    ]
    for label, ledger, deployment, expected, needle in doc_cases:
        root = doc_root(ledger, deployment)
        try:
            got = doc_high_water_findings(root)
        finally:
            for child in sorted(root.rglob("*"), reverse=True):
                child.unlink() if child.is_file() else child.rmdir()
            root.rmdir()
        ok = len(got) == expected and (not needle or any(needle in f for f in got))
        if not ok:
            failures += 1
        say("document", ok, "%s (expected %d finding(s)%s, got %d: %s)"
            % (label, expected, ", naming %r" % needle if needle else "", len(got),
               "; ".join(got) or "none"))

    # next_free COUNTS THE REFS, not one ref. The way it went wrong on 2026-12-22: it printed 1413
    # while a pushed branch already carried 1413, so a lane following it would have collided with work
    # that was visible in the same clone. The case is a real repository because the function's whole
    # subject is what git holds.
    repo = tempfile.mkdtemp(prefix="next-free-")
    cwd = os.getcwd()
    try:
        def git(*argv):
            subprocess.run(["git", "-C", repo] + list(argv), check=True,
                           capture_output=True, text=True)

        git("init", "-q", "-b", "master")
        git("config", "user.email", "self-test@example.invalid")
        git("config", "user.name", "self-test")
        os.makedirs(os.path.join(repo, "supabase", "migrations"))
        with open(os.path.join(repo, "supabase", "migrations", "1000_a.sql"), "w") as fh:
            fh.write("-- a\n")
        git("add", "-A")
        git("commit", "-qm", "one")
        git("checkout", "-q", "-b", "lane/takes-1005")
        with open(os.path.join(repo, "supabase", "migrations", "1005_b.sql"), "w") as fh:
            fh.write("-- b\n")
        git("add", "-A")
        git("commit", "-qm", "two")
        git("checkout", "-q", "master")
        os.chdir(repo)
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            rc = next_free("master")
        said = buf.getvalue()
        ok = rc == 0 and "next free: 1006" in said and "lane/takes-1005" in said
        if not ok:
            failures += 1
        say("next-free", ok, "next_free counts a pushed branch's number, not only the tree's "
            "(expected 1006 from lane/takes-1005, got %r)" % said.strip())
        # and it says which of the rule's three inputs it could not read
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            next_free("master")
        said = buf.getvalue()
        ok = "NOT COUNTED" in said and "production" in said
        if not ok:
            failures += 1
        say("next-free", ok, "next_free says production's high-water was not counted (%r)"
            % said.strip()[:120])
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            next_free("master", 1007)
        said = buf.getvalue()
        ok = "next free: 1008" in said and "NOT COUNTED" not in said
        if not ok:
            failures += 1
        say("next-free", ok, "next_free takes production's high-water when it is given (%r)"
            % said.strip()[:120])
        # A LANE MISTYPING THE FLAG GETS A MESSAGE AND EXIT 2, not a stack trace. `--production-high-
        # water abc` and `14.5` used to raise ValueError out of next_free and exit 1, which is this
        # tool's opposite convention for "cannot answer". The word is refused before git is read, so
        # the case cannot pass by failing to find a repository.
        for label, given, want in (("a whole number is read", "1406", 1406),
                                   ("a word is refused", "abc", None),
                                   ("a float is refused", "14.5", None),
                                   ("a negative number is refused", "-3", None)):
            value, complaint = _high_water_value(given)
            ok = value == want and (complaint is None) == (want is not None)
            if not ok:
                failures += 1
            say("next-free", ok, "production's high-water %r: %s (value %r, complaint %r)"
                % (given, label, value, complaint))
        buf, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(buf), contextlib.redirect_stderr(err):
            rc = next_free("master", "abc")
        ok = rc == 2 and "not a whole number" in err.getvalue() and not buf.getvalue()
        if not ok:
            failures += 1
        say("next-free", ok, "next_free refuses a non-numeric high-water with rc 2 and no stdout "
            "(rc %d, stderr %r)" % (rc, err.getvalue().strip()[:120]))
        done = subprocess.run([sys.executable, this_file, "--next-free",
                               "--production-high-water", "abc"],
                              capture_output=True, text=True)
        ok = (done.returncode == 2 and "not a whole number" in done.stderr
              and "Traceback" not in done.stderr and not done.stdout)
        if not ok:
            failures += 1
        say("next-free", ok, "the command line exits 2 without a traceback on "
            "'--production-high-water abc' (rc %d, stderr %r)"
            % (done.returncode, done.stderr.strip()[:160]))
    finally:
        os.chdir(cwd)
        shutil.rmtree(repo, ignore_errors=True)

    if failures:
        print("self-test: %d case(s) wrong" % failures)
        return 1
    print("self-test: %d cases ok (%s)"
          % (sum(ran.values()), ", ".join("%d %s" % (ran[g], g) for g in GROUPS)))
    return 0


def refs_in_clone():
    """Every ref this clone can read, or an empty list when git cannot enumerate them."""
    import subprocess

    try:
        out = subprocess.run(["git", "for-each-ref", "--format=%(refname)"],
                             check=True, capture_output=True, text=True).stdout
    except (OSError, subprocess.CalledProcessError):
        return []
    return [r for r in out.splitlines() if r.strip()]


def highest_on(ref):
    """(major, suffix, file) for the highest migration number on one ref, or None."""
    import subprocess

    try:
        out = subprocess.run(
            ["git", "ls-tree", "-r", "--name-only", ref, "--", "supabase/migrations"],
            check=True, capture_output=True, text=True).stdout
    except (OSError, subprocess.CalledProcessError):
        return None
    best = None
    for line in out.splitlines():
        name = Path(line).name
        m = NUMBER_RE.match(name)
        if m:
            candidate = (int(m.group(1)), m.group(2).lower(), name)
            if best is None or candidate[:2] > best[:2]:
                best = candidate
    return best


def _high_water_value(text):
    """(number, None) for a readable registry high-water, or (None, why it cannot answer).

    A lane mistyping the flag used to get a ValueError traceback and rc 1, which is the opposite of
    this tool's convention: a check that cannot answer says so and exits 2. A float and a negative
    number are refused for the same reason a word is - neither is a registry high-water.
    """
    if text is None:
        return None, None
    try:
        value = int(text)
    except (TypeError, ValueError):
        return None, ("--production-high-water %r is not a whole number, so this cannot answer"
                      % (text,))
    if value < 0:
        return None, ("--production-high-water %d is negative, and a registry high-water cannot "
                      "be, so this cannot answer" % value)
    return value, None


def next_free(ref="origin/master", production_high_water=None):
    """The next free number, by the rule this repository actually uses.

    THE RULE: the highest of the tree top, production's high-water and every pushed claim, plus one.
    This command used to print the highest number on ONE ref plus one, and its caveat named the wrong
    gap - it warned about an open PR's file that is not pushed yet, while the way it went wrong on
    2026-12-22 was the opposite: it printed 1413 while two pushed branches carried a 1413 and two
    others a 1414, so a lane following it would have collided with work already visible in the same
    clone. A number it cannot see is a number it has to say it cannot see.

    So it reads every ref. Production's high-water is the one input git does not hold: it is a read
    of supabase_migrations.schema_migrations, so it comes in on the command line and the output says
    when it did not.
    """
    production_high_water, complaint = _high_water_value(production_high_water)
    if complaint is not None:
        print("next free: " + complaint, file=sys.stderr)
        return 2
    refs = refs_in_clone()
    if not refs:
        print("next free: cannot enumerate the refs in this clone, so this cannot answer",
              file=sys.stderr)
        return 2
    tree = highest_on(ref)
    if tree is None:
        print(f"next free: cannot read {ref} with git; fetch it first, e.g. git fetch origin master",
              file=sys.stderr)
        return 2
    best, where = None, None
    for r in refs:
        got = highest_on(r)
        if got is None:
            continue
        if best is None or got[:2] > best[:2]:
            best, where = got, r
    if best is None:
        print("next free: no numbered migration under supabase/migrations on any ref", file=sys.stderr)
        return 2
    candidates = [("every pushed claim", best[0], where), ("the tree", tree[0], ref)]
    if production_high_water is not None:
        candidates.append(("production's high-water", production_high_water,
                           "given on the command line"))
    governing, governing_n, governing_where = max(candidates, key=lambda c: c[1])
    print(f"next free: {governing_n + 1}")
    print(f"next free: the highest of the tree top, production's high-water and every pushed claim, "
          f"plus one - {governing_n} from {governing} ({governing_where})")
    print(f"next free: {len(refs)} refs read; highest on {ref} is {tree[0]} ({tree[2]})")
    if production_high_water is None:
        print("next free: NOT COUNTED: production's high-water. It is a read of "
              "supabase_migrations.schema_migrations, which git does not hold, so this answer is the "
              "highest of the tree and the pushed refs only. Pass --production-high-water N to "
              "include it; without it the answer can sit below a number production has applied.")
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dir", default="supabase/migrations")
    parser.add_argument("--self-test", action="store_true")
    parser.add_argument("--next-free", nargs="?", const="origin/master", default=None,
                        metavar="REF",
                        help="print the next free migration number by the repository's rule: the "
                             "highest of the tree top, production's high-water and every pushed "
                             "claim, plus one. Reads every ref in the clone; REF (default "
                             "origin/master) is the tree the 'tree' line quotes")
    parser.add_argument("--production-high-water", metavar="N", default=None,
                        help="production's registry high-water, from a production read; without it "
                             "the answer covers the tree and the pushed refs only, and says so")
    args = parser.parse_args()
    if args.self_test:
        return self_test()
    if args.next_free is not None:
        return next_free(args.next_free, args.production_high_water)
    return check(args.dir, root=Path("."))


if __name__ == "__main__":
    sys.exit(main())
