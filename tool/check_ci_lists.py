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

Two things it does care about, both in ci.yml's quarantine array:

  * the ceiling. QUARANTINE_CEILING lives in this file, not beside the array it
    constrains, so draining a line touches only the array and two drains cut from
    the same master cannot disagree about a number. A new quarantine line needs
    the ceiling raised here in the same PR, which keeps the decision visible.
  * the reason. A line whose reason names its object (function:, table:,
    trigger:, policy:, bucket:, migration:) is checked against the tree: does the
    object still exist, where does the tree say so, and does the file itself name
    it. A cause the tree no longer has is the cheapest unquarantine there is. The
    object is half a reason: the line must also say what the test expects of it,
    because the parser needs the name and the reader needs the expectation.
    Reasons that are prose only are counted on every run, so the number that
    cannot be checked is visible instead of assumed to be fine.
"""

import argparse
import ast
import os
import shlex
import subprocess
import re
import sys
import tempfile
from pathlib import Path

ARRAY_START = re.compile(r"^(\s*)([A-Za-z_][A-Za-z0-9_]*)=\((.*)$")

# The quarantine's ceiling, and why the number is here rather than next to the
# list it constrains.
#
# QUARANTINE_CEILING used to sit in .github/workflows/ci.yml beside the
# quarantine array and had to equal the array's length exactly, so every PR that
# drained a file deleted its line and lowered the number in the same file. Two
# drains cut from the same master each wrote 29 while removing a different line:
# each was right on its own, and merged the array held 28 lines under a ceiling of
# 29, so the next run failed for whoever touched the file next - a failure that
# looks like somebody else's mistake, in a file that lane had not edited. That is
# a property of where the number lived, not of the people editing it: the number
# constrained a list and lived inside it.
#
# So the number lives here, in a file a drain never touches, and the ceiling is a
# maximum rather than an equality. Draining a line now touches only the array,
# and two drains cannot disagree about anything. Adding a line is the direction
# that needs a decision, so a quarantine line whose file is not quarantined on the
# base branch fails unless this number was raised in the same PR.
QUARANTINE_CEILING = 30

# The object kinds a quarantine reason can name, and what this file can honestly
# say about each one. See resolve_object.
OBJECT_KINDS = ("function", "table", "trigger", "policy", "bucket", "migration")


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


def effective_enforced(tree):
    """ENFORCED as Python runs it, and the changes this cannot follow.

    Returns (items, problems). `items` is the list Python ends up with - the
    assignments and every `+=` extension, in source order - or None when it
    cannot be read statically.

    This has to match what the coverage check sees. That check imports the
    module, so it enforces the list Python builds; a reader that stopped at the
    last plain assignment would compare a shorter list against the base branch
    and call the difference a dropped enforcement. Anything that changes the
    name in a way this cannot follow is a problem rather than something to skip
    quietly.
    """
    items = None
    problems = []
    for node in tree.body:
        is_assign = isinstance(node, ast.Assign) and any(
            isinstance(t, ast.Name) and t.id == "ENFORCED" for t in node.targets
        )
        is_augment = (
            isinstance(node, ast.AugAssign)
            and isinstance(node.target, ast.Name)
            and node.target.id == "ENFORCED"
        )
        if is_assign:
            values = enforced_items(node)
            if values is None:
                problems.append(
                    "ENFORCED is not a literal list of strings (line %d)" % node.lineno
                )
                items = None
                continue
            items = list(values)
            continue
        if is_augment:
            values = enforced_items(node)
            if items is None or not isinstance(node.op, ast.Add) or values is None:
                problems.append(
                    "ENFORCED is changed at line %d in a way this check cannot read "
                    "as a list of strings" % node.lineno
                )
                items = None
                continue
            items.extend(values)
            continue
        if (
            isinstance(node, ast.Expr)
            and isinstance(node.value, ast.Call)
            and isinstance(node.value.func, ast.Attribute)
            and isinstance(node.value.func.value, ast.Name)
            and node.value.func.value.id == "ENFORCED"
        ):
            problems.append(
                "ENFORCED is changed by .%s() at line %d; the coverage check "
                "imports the module and enforces that change, so this reader "
                "would compare a different list - write ENFORCED as literal "
                "assignments or +=" % (node.value.func.attr, node.lineno)
            )
            items = None
    return items, problems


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
    items, unreadable = effective_enforced(tree)
    for problem in unreadable:
        print("%s: %s" % (path, problem), file=out)
    problems += len(unreadable)
    if items is None:
        if not unreadable:
            print("%s: ENFORCED is not a literal list of strings" % path, file=out)
            problems += 1
        return problems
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


def text_from_git(base_ref, path):
    """A file as it stands on base_ref, or None when the ref is not available."""
    try:
        return subprocess.run(
            ["git", "show", "%s:%s" % (base_ref, path)],
            capture_output=True, text=True, check=True,
        ).stdout
    except (OSError, subprocess.CalledProcessError):
        return None


def enforced_stems_from_git(base_ref, path, out=sys.stdout):
    """ENFORCED as it stands on base_ref, or None when the ref is not available."""
    source = text_from_git(base_ref, path)
    if source is None:
        return None
    try:
        tree = ast.parse(source)
    except SyntaxError:
        return None
    if not enforced_assignments(tree):
        return None
    items, problems = effective_enforced(tree)
    return None if problems or items is None else set(items)


def enforced_stems(path, out=sys.stdout):
    """Return the set of stems in ENFORCED, or None if the list cannot be read."""
    if not Path(path).exists():
        print("%s: no ENFORCED list found" % path, file=out)
        return None
    tree = ast.parse(Path(path).read_text(encoding="utf-8"))
    if not enforced_assignments(tree):
        print("%s: no ENFORCED list found" % path, file=out)
        return None
    items, problems = effective_enforced(tree)
    for problem in problems:
        print("%s: %s" % (path, problem), file=out)
    if problems or items is None:
        return None
    return set(items)


# --- the quarantine ---------------------------------------------------------
#
# A quarantine line says a file runs and still fails, for a reason. The reason is
# prose, and prose cannot be checked: "expects a region-scoped storage policy"
# reads the same whether that policy exists today or was dropped a year ago. A
# line whose reason names its object - function:, table:, trigger:, policy:,
# bucket:, migration: - can be asked a question the tree answers: does the object
# still exist, and where does the tree say so. A line whose cause names something
# the tree no longer has is the cheapest unquarantine there is, because the test
# asserts what the schema already dropped and updating it is mechanical. Nobody
# finds those by reading the reason line, which is why the reason is checked.

OBJECT_DECLARATION = re.compile(r"^([A-Za-z_][A-Za-z0-9_]*):(\S+)$")
MIGRATION_PREFIX = re.compile(r"^(\d+)")
SELF_PATH = "tool/check_ci_lists.py"

# A file that compares a quoted identifier against an object - `id =
# 'provider_documents'` - is asserting a spelling. Two spellings that differ only
# in - versus _ are the same object to a human and a different object to
# PostgreSQL, and a test quarantined over a spelling looks exactly like a test
# quarantined over a product decision.
IDENTITY_COMPARISON = re.compile(
    r"\b(?:id|name|bucket_id|policyname|tablename|relname|proname|trigger_name)"
    r"\s*=\s*'([^']*)'",
    re.I,
)


def migration_files(directory):
    """Migrations in the order PostgreSQL applies them: number, then name."""
    def key(path):
        m = MIGRATION_PREFIX.match(path.name)
        return (int(m.group(1)) if m else sys.maxsize, path.name)
    return sorted(Path(directory).glob("*.sql"), key=key)


def migration_texts(directory):
    """[(name, text)] in apply order, read once for every object resolved."""
    return [
        (path.name, path.read_text(encoding="utf-8", errors="replace"))
        for path in migration_files(directory)
    ]


def _line_of(text, offset):
    return text.count("\n", 0, offset) + 1


def resolve_object(kind, name, migrations):
    """Where the tree last creates or drops the object: (verdict, where, statement).

    verdict is "present" or "gone"; `where` is "file:line" of the statement the
    verdict was read from, so a reader can check it. A verdict that cannot say
    what it read is the defect, not the test of it.

    What each kind can honestly answer, and what it cannot:

      * function - present if any migration creates the name, at the first such
        statement. A DROP FUNCTION names one signature, a name with two
        signatures survives a drop of the other, and 693 creates the 9-arg
        pos_create_sale through EXECUTE, so nothing reading text sees that
        creation. Treating the last DROP as the removal of the name would call
        live functions gone, which is the wrong direction. "gone" therefore
        means no migration ever creates the name.
      * table, trigger, policy - the last statement naming the object wins, in
        apply order: those names are unique, so a drop really does remove it.
      * bucket - present if a migration inserts or updates the id in
        storage.buckets, gone if a later one deletes it.
      * migration - the numbered file exists.
    """
    escaped = re.escape(name)
    if kind == "migration":
        wanted = name.lstrip("0") or "0"
        found = ("gone", None, None)
        for filename, _text in migrations:
            stem = filename.split("_")[0]
            if (stem.lstrip("0") or "0") == wanted:
                found = ("present", "%s:1" % filename, None)
        return found
    if kind == "bucket":
        quoted = r"'\s*%s\s*'" % escaped
        insert = re.compile(r"(?:insert\s+into|update)\s+storage\.buckets[^;]*?%s" % quoted, re.I | re.S)
        delete = re.compile(r"delete\s+from\s+storage\.buckets[^;]*?%s" % quoted, re.I | re.S)
        found = ("gone", None, None)
        for filename, text in migrations:
            for pattern, verdict in ((insert, "present"), (delete, "gone")):
                for m in pattern.finditer(text):
                    found = (verdict, "%s:%d" % (filename, _line_of(text, m.start())),
                             " ".join(m.group(0).split())[:90])
        return found
    if kind == "function":
        pattern = re.compile(
            r"create\s+(?:or\s+replace\s+)?function\s+(?:public\.)?%s\s*\(" % escaped, re.I)
        found = ("gone", None, None)
        for filename, text in migrations:
            for m in pattern.finditer(text):
                # The last create is the body the tree ends with, so that is the
                # statement worth printing. A later DROP cannot be read as the
                # removal of the name: see the note above.
                found = ("present", "%s:%d" % (filename, _line_of(text, m.start())),
                         " ".join(m.group(0).split()))
        return found
    patterns = {
        "table": (r"create\s+table\s+(?:if\s+not\s+exists\s+)?(?:public\.)?%s\b" % escaped,
                  r"drop\s+table\s+(?:if\s+exists\s+)?(?:public\.)?%s\b" % escaped),
        "trigger": (r"create\s+(?:constraint\s+)?trigger\s+\"?%s\"?\b" % escaped,
                    r"drop\s+trigger\s+(?:if\s+exists\s+)?\"?%s\"?\b" % escaped),
        "policy": (r"create\s+policy\s+\"?%s\"?\b" % escaped,
                   r"drop\s+policy\s+(?:if\s+exists\s+)?\"?%s\"?\b" % escaped),
    }
    create, drop = patterns[kind]
    create_re, drop_re = re.compile(create, re.I), re.compile(drop, re.I)
    found = ("gone", None, None)
    for filename, text in migrations:
        for m in re.finditer(r"^.*$", text, re.M):
            line = m.group(0)
            if create_re.search(line):
                found = ("present", "%s:%d" % (filename, _line_of(text, m.start())),
                         " ".join(line.split())[:90])
            elif drop_re.search(line):
                found = ("gone", "%s:%d" % (filename, _line_of(text, m.start())),
                         " ".join(line.split())[:90])
    return found


def spelling_variants(text, name):
    """Quoted identifiers the file compares against that differ from name only in
    - versus _.

    A test that asserts a bucket called provider_documents against a tree that
    creates provider-documents fails on the spelling, and neither the reason line
    nor the file's own comments say so. This is the check asking the file the
    same question it asks the schema.
    """
    def normalise(value):
        return value.replace("-", "_").lower()

    wanted = normalise(name)
    found = []
    for m in IDENTITY_COMPARISON.finditer(text):
        value = m.group(1)
        if value != name and normalise(value) == wanted:
            found.append((value, _line_of(text, m.start())))
    return found


def quarantine_fields(entry):
    """(path, class, owner, reason) for one line, or None when a field is empty."""
    parts = entry.split("|")
    if len(parts) < 4:
        return None
    path, klass, owner = parts[0].strip(), parts[1].strip(), parts[2].strip()
    reason = "|".join(parts[3:]).strip()
    if not (path and klass and owner and reason):
        return None
    return path, klass, owner, reason


def quarantine_object(reason):
    """(kind, name) when the reason names its object; None when it is prose."""
    head, _, _rest = reason.partition(" ")
    m = OBJECT_DECLARATION.match(head)
    if not m:
        return None
    return (m.group(1), m.group(2))


def ceiling_from_text(source, name="QUARANTINE_CEILING"):
    """The ceiling as a copy of this file states it, or None."""
    if not source:
        return None
    m = re.search(r"^%s\s*=\s*(\d+)\s*(?:#.*)?$" % name, source, re.M)
    return int(m.group(1)) if m else None


def check_quarantine(workflow_path, migrations_dir, base_ref,
                     ceiling=QUARANTINE_CEILING, out=sys.stdout):
    """The quarantine array: its ceiling, its new lines, and whether its causes hold.

    The ceiling is compared against a number in this file, not against a number in
    the workflow, so draining a line touches only the array. A line whose file is
    not quarantined on the base branch is a new quarantine: it needs the ceiling
    raised in the same PR, which keeps the decision visible without making two
    drains collide over a number.
    """
    path = Path(workflow_path)
    if not path.exists():
        print("%s: missing, so the quarantine checks did not run - that is not a "
              "pass" % path, file=out)
        return 1
    problems = 0
    arrays, _unterminated = parse_arrays(path.read_text(encoding="utf-8"))
    blocks = arrays.get("quarantine") or []
    if not blocks:
        print("%s: no quarantine= array, so the ceiling and the object checks did "
              "not run - that is not a pass" % path, file=out)
        return 1
    line_no, entries = blocks[-1]
    if len(entries) > ceiling:
        print("%s:%d: %d quarantine line(s) against a ceiling of %d in %s. "
              "Draining a line needs no edit to the ceiling; adding one does, and "
              "needs the repo owner's word in the PR body."
              % (path, line_no, len(entries), ceiling, SELF_PATH), file=out)
        problems += 1
    records = []
    for entry in entries:
        fields = quarantine_fields(entry)
        if fields is None:
            print("%s: a quarantine line needs path, class, owner and reason: %s"
                  % (path, entry), file=out)
            problems += 1
            continue
        qpath, klass, owner, reason = fields
        obj = quarantine_object(reason)
        if obj is not None and obj[0] not in OBJECT_KINDS:
            print("%s: the reason for %s starts with %r, which reads as an object "
                  "declaration but is not one of %s. Fix the kind, or write the "
                  "reason without a word ending in a colon."
                  % (path, qpath, "%s:%s" % obj, ", ".join(OBJECT_KINDS)), file=out)
            problems += 1
            continue
        if obj is not None:
            # The object tells the parser what the line is about. A reader needs
            # the other half: what the test expects of that object, in the words of
            # whoever quarantined it. "function:pos_create_sale expects the 9-arg
            # form" is a line somebody can act on; "function:pos_create_sale" is
            # only a name.
            expectation = reason.partition(" ")[2].strip()
            if len(expectation.split()) < 4:
                print("%s: the reason for %s names %s:%s but does not say what the "
                      "test expects of it. Add the half-sentence - %s:%s expects ... "
                      "- so a reader learns why the line is here, not only what it "
                      "is about."
                      % (path, qpath, obj[0], obj[1], obj[0], obj[1]), file=out)
                problems += 1
                continue
        records.append((qpath, klass, owner, reason, obj))

    # A new quarantine is the direction that needs a decision. The ceiling is a
    # maximum, so without this a line could be added up to the ceiling with no
    # edit anywhere - the freedom that makes drains independent also makes adds
    # invisible.
    base_source = text_from_git(base_ref, str(path)) if base_ref else None
    if base_ref and base_source is None:
        print("%s: could not read this file from %s, so the new-quarantine check "
              "could not run - fetch the base branch (fetch-depth: 0) or pass "
              "--base-ref. That is not a pass." % (path, base_ref), file=out)
        problems += 1
    else:
        base_paths = set()
        if base_source is not None:
            base_arrays, _ = parse_arrays(base_source)
            for _line, base_entries in (base_arrays.get("quarantine") or []):
                for entry in base_entries:
                    fields = quarantine_fields(entry)
                    if fields:
                        base_paths.add(fields[0])
        new_paths = sorted({r[0] for r in records} - base_paths)
        base_ceiling = ceiling_from_text(text_from_git(base_ref, SELF_PATH)) if base_ref else None
        if new_paths:
            if base_ceiling is not None and ceiling <= base_ceiling:
                print("%s: %d new quarantine line(s) - %s - against a ceiling of %d "
                      "that was not raised. A new quarantine is a decision: raise "
                      "QUARANTINE_CEILING in %s in the same PR, and say whose word "
                      "it is in the PR body."
                      % (path, len(new_paths), ", ".join(new_paths), ceiling, SELF_PATH),
                      file=out)
                problems += 1

    migrations = migration_texts(migrations_dir) if Path(migrations_dir).is_dir() else None
    if migrations is None:
        print("%s: the migrations directory is missing, so no quarantine reason "
              "could be checked against the tree - that is not a pass" % migrations_dir,
              file=out)
        problems += 1

    resolvable = 0
    gone = 0
    variants = 0
    for qpath, _klass, _owner, reason, obj in records:
        if obj is None or migrations is None:
            continue
        kind, name = obj
        resolvable += 1
        verdict, where, statement = resolve_object(kind, name, migrations)
        if verdict == "present":
            print("quarantine %s: %s:%s is present, %s%s"
                  % (qpath, kind, name, where,
                     ": " + statement if statement else ""), file=out)
        else:
            gone += 1
            print("quarantine %s: %s:%s is in no migration%s - the cause this line "
                  "names is gone from the tree, and the test asserting it is the "
                  "cheapest unquarantine there is"
                  % (qpath, kind, name,
                     " (last statement %s: %s)" % (where, statement) if where else ""),
                  file=out)
        # A migration number is a citation, not an assertion: the test does not
        # have to name it, so the two checks below only make sense for objects the
        # test itself asserts.
        test_path = Path(qpath)
        if kind != "migration" and test_path.exists():
            test_text = test_path.read_text(encoding="utf-8", errors="replace")
            if name not in test_text:
                print("quarantine %s: the file never mentions %s, which is the "
                      "object its reason names - the reason and the file disagree"
                      % (qpath, name), file=out)
            for value, at in spelling_variants(test_text, name):
                variants += 1
                print("quarantine %s:%d: the file compares against %r; the tree has "
                      "%s %r at %s - the same object to a reader, a different one "
                      "to PostgreSQL"
                      % (qpath, at, value, kind, name, where or "nowhere"), file=out)
    print("quarantine: %d line(s) against a ceiling of %d in %s; %d name an object "
          "this check resolved (%d of those no longer in the tree), %d are prose "
          "only, so nothing about their cause can be checked; %d spelling "
          "mismatch(es)"
          % (len(records), ceiling, SELF_PATH, resolvable, gone,
             len(records) - resolvable, variants), file=out)
    return problems


def run(workflow_dir=".github/workflows", enforced="tool/check_rollback_coverage.py",
        rollback_dir="supabase/rollback", base_ref="origin/master",
        migrations_dir="supabase/migrations", out=sys.stdout):
    problems = 0
    files = sorted(Path(workflow_dir).glob("*.yml")) + sorted(
        Path(workflow_dir).glob("*.yaml")
    )
    for path in files:
        problems += check_workflow(path, out=out)
    problems += check_quarantine(Path(workflow_dir) / "ci.yml", migrations_dir,
                                 base_ref, out=out)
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


def quarantine_self_test():
    """The quarantine checks: fields, objects, the ceiling and the new-line rule.

    Returns (failures, cases).
    """
    failures = 0
    cases = 0

    def report(label, ok):
        nonlocal failures, cases
        cases += 1
        if not ok:
            failures += 1
        print("self-test %s: %s" % ("ok" if ok else "FAIL", label))

    report("a quarantine line splits into path, class, owner and reason",
           quarantine_fields("a.sql|MONEY|money chain|reason text")
           == ("a.sql", "MONEY", "money chain", "reason text"))
    report("a reason may contain a pipe",
           quarantine_fields("a.sql|M|o|reason | with a pipe")[3]
           == "reason | with a pipe")
    report("a line with three fields is not a line",
           quarantine_fields("a.sql|MONEY|money chain") is None)
    report("an empty reason is not a line",
           quarantine_fields("a.sql|MONEY|money chain|") is None)
    report("a reason that names its object is read as one",
           quarantine_object("function:pos_create_sale raises at line 57")
           == ("function", "pos_create_sale"))
    report("prose has no object",
           quarantine_object("phone resolution returns empty") is None)
    report("an unknown kind reads as an object declaration, so a typo cannot pass as prose",
           quarantine_object("fucntion:x y")[0] not in OBJECT_KINDS)

    with tempfile.TemporaryDirectory() as tmp:
        mig = Path(tmp)
        (mig / "001_a.sql").write_text(
            "create table t (a int);\n"
            "CREATE OR REPLACE FUNCTION public.f() returns int language sql as $$ select 1 $$;\n"
            "INSERT INTO storage.buckets (id, name, public)\n"
            "VALUES ('b', 'b', false);\n"
            "create trigger tr on t for each row execute function f();\n",
            encoding="utf-8")
        (mig / "002_b.sql").write_text(
            "drop table t;\n"
            "delete from storage.buckets where id = 'b';\n",
            encoding="utf-8")
        migrations = migration_texts(mig)
        report("a function any migration creates is present",
               resolve_object("function", "f", migrations)[0] == "present")
        report("a table a later migration drops is gone",
               resolve_object("table", "t", migrations)[0] == "gone")
        report("a bucket a later migration deletes is gone",
               resolve_object("bucket", "b", migrations)[0] == "gone")
        report("the verdict names the statement it read",
               resolve_object("table", "t", migrations)[1] == "002_b.sql:1")
        report("a migration number is a file",
               resolve_object("migration", "002", migrations)[0] == "present")
        report("a migration number with no file is gone",
               resolve_object("migration", "999", migrations)[0] == "gone")

    report("a spelling that differs only in - versus _ is reported",
           [v for v, _l in spelling_variants(
               "where id = 'provider_documents'", "provider-documents")]
           == ["provider_documents"])
    report("the same spelling is not a mismatch",
           spelling_variants("where id = 'provider-documents'",
                             "provider-documents") == [])

    # End to end, in a repository: the collision this exists to end. Two drains
    # cut from one base each removed a different line and each wrote the same new
    # number in the old arrangement, so the second one to merge left the array and
    # the number disagreeing. Here a drain touches only the array, so both land.
    def workflow(lines):
        return ("jobs:\n  t:\n    steps:\n      - run: |\n"
                "          quarantine=(\n"
                + "".join("            \"%s\"\n" % line for line in lines)
                + "          )\n")

    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        (root / "supabase" / "migrations").mkdir(parents=True)
        (root / "supabase" / "migrations" / "001_a.sql").write_text(
            "create table t (a int);\n", encoding="utf-8")
        (root / "tool").mkdir()
        (root / "tool" / "check_ci_lists.py").write_text(
            "QUARANTINE_CEILING = 30\n", encoding="utf-8")
        relative = Path(".github/workflows/ci.yml")
        (root / relative).parent.mkdir(parents=True)
        base_lines = ["a.sql|MONEY|m|table:t - the test expects t to keep its columns",
                      "b.sql|MONEY|m|prose only",
                      "c.sql|MONEY|m|prose only"]
        (root / relative).write_text(workflow(base_lines), encoding="utf-8")
        subprocess.run(["git", "init", "-q", str(root)], check=True)
        subprocess.run(["git", "-C", str(root), "add", "-A"], check=True)
        subprocess.run(["git", "-C", str(root), "-c", "user.name=t",
                        "-c", "user.email=t@example.invalid", "commit", "-qm", "base"],
                       check=True)
        here = os.getcwd()
        os.chdir(root)
        try:
            def problems_for(lines, ceiling=QUARANTINE_CEILING):
                (root / relative).write_text(workflow(lines), encoding="utf-8")
                with open(os.devnull, "w") as sink:
                    return check_quarantine(relative, "supabase/migrations", "HEAD",
                                            ceiling=ceiling, out=sink)

            report("the base itself passes", problems_for(base_lines) == 0)
            report("a drain touches only the array", problems_for(base_lines[:2]) == 0)
            report("a second drain from the same base also passes",
                   problems_for(base_lines[:1]) == 0)
            report("a new line without a raised ceiling fails",
                   problems_for(base_lines + ["d.sql|MONEY|m|prose only"]) == 1)
            report("a new line with a raised ceiling passes",
                   problems_for(base_lines + ["d.sql|MONEY|m|prose only"],
                                ceiling=31) == 0)
            report("a ceiling below the array fails",
                   problems_for(base_lines, ceiling=2) == 1)
            report("an object with no expectation is not a reason",
                   problems_for(["a.sql|MONEY|m|table:t"] + base_lines[1:]) == 1)
        finally:
            os.chdir(here)
    return failures, cases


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
    # ENFORCED: a literal list, a duplicate in it, and a missing list.
    enforced_cases = [
        ("clean ENFORCED", 'ENFORCED = [\n    "a",\n    "b",\n]\n', 0),
        ("duplicate ENFORCED", 'ENFORCED = [\n    "a",\n    "a",\n]\n', 1),
        ("missing ENFORCED", 'OTHER = []\n', 1),
        # Python runs the last assignment. A second ENFORCED is a problem in its
        # own right: the rollback check would read the list that does not run.
        ("ENFORCED assigned twice",
         'ENFORCED = [\n    "a",\n]\nENFORCED = [\n    "b",\n    "b",\n]\n', 2),
        # Python builds one list from the assignment and every +=. The coverage
        # check imports the module and enforces that list; a reader that stopped
        # at the assignment would compare a shorter list and call the difference
        # a dropped enforcement.
        ("ENFORCED extended with += is one list",
         'ENFORCED = [\n    "a",\n]\nENFORCED += [\n    "b",\n    "b",\n]\n', 1),
        ("ENFORCED changed by a method call cannot be read",
         'ENFORCED = ["a"]\nENFORCED.append("b")\n', 1),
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
    # The effective list is what the coverage check enforces, so += entries are
    # part of it - and a change that cannot be read must return None, not a
    # short list.
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp) / "tool.py"
        path.write_text('ENFORCED = ["a"]\nENFORCED += ["b"]\n', encoding="utf-8")
        got = enforced_stems(path, out=open("/dev/null", "w"))
        unreadable = Path(tmp) / "other.py"
        unreadable.write_text('ENFORCED = ["a"]\nENFORCED.append("b")\n', encoding="utf-8")
        got_unreadable = enforced_stems(unreadable, out=open("/dev/null", "w"))
    ok = got == {"a", "b"} and got_unreadable is None
    if not ok:
        failures += 1
    print("self-test %s: += is part of the effective list, an unreadable change is not a short list (got %r, %r)"
          % ("ok" if ok else "FAIL", got, got_unreadable))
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
    quarantine_failures, quarantine_cases = quarantine_self_test()
    failures += quarantine_failures
    total = (len(cases) + len(enforced_cases) + len(reverse_cases) + 3
             + quarantine_cases)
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
    parser.add_argument("--migrations-dir", default="supabase/migrations")
    parser.add_argument("--base-ref", default="origin/master")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        return self_test()
    return run(args.workflow_dir, args.enforced, args.rollback_dir, args.base_ref,
               args.migrations_dir)


if __name__ == "__main__":
    sys.exit(main())
