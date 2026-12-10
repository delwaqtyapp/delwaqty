#!/usr/bin/env python3
"""Refuse to run a rollback file that would defeat the runner's transaction.

`scripts/run_rollback.sh` applies a rollback with psql in one transaction and
ON_ERROR_STOP set. A guard that raises then aborts the whole file, and nothing
commits. Things in the file itself can undo that, and this is the check that
refuses them before psql connects:

  * a top-level COMMIT, ROLLBACK, END or ABORT. Each ends the runner's
    transaction early, so every statement after it runs outside one - including
    the DDL that follows a guard. That is the exact defect the runner exists to
    end, just moved inside the file.
  * a top-level BEGIN, for the same reason: psql already opened a transaction,
    and the file's own COMMIT closes that one.
  * a psql meta-command. psql ends a meta-command at the end of its line, not at
    a semicolon, so `\\set ON_ERROR_STOP off` turns off the stop the runner set,
    and a COMMIT on the next line is never checked because it sits in the same
    ';'-fragment as the meta-command. `\\i` and `\\ir` are worse: they run
    another file in the same session, and this checker never sees it, so a
    COMMIT in the included file ends the runner's transaction.

Reading a statement's first word only works if the scanner agrees with
PostgreSQL about what is a string, a comment and an identifier. It has to handle
nested block comments, escape strings (E'...'), and dollar signs inside
identifiers (t$archive$ is one identifier, not the start of a dollar-quoted
body); each of those, got wrong, hides a COMMIT from this check.

BEGIN_EXCEPTIONS is empty, and that is the point. It held four files (449, 451,
556, 601) whose BEGIN/COMMIT was taken for a hand-applied transaction. It was
not: a file that commits its own transaction is not atomic under the runner,
because the COMMIT releases everything above it and whatever follows runs
outside one - a guard after that point can fail with the work already
committed, which is the defect the runner exists to prevent. All eleven files
that opened their own transaction were boilerplate and the lines came out; the
list exists now only so a future file that genuinely cannot run in a
transaction (CREATE INDEX CONCURRENTLY is the usual reason) has one place to be
named, with its reason, instead of being skipped quietly.

It also refuses an empty file: a rollback that does nothing reads exactly like a
rollback that worked.

It also refuses a closing notice that states a fact about the migration ledger the
file never read. A notice is the one line an operator acts on after a rollback, so
one that describes the common case as if it were every case gets believed: 1154's
said a body had been restored on the path where nothing was restored, and 984's
asserted its ledger row was still there while querying a different version and
telling the operator a DELETE 0 meant the row had already gone. The rule is a shape
rule - a RAISE naming the ledger has to sit inside a branch whose condition came
from reading that version - and this is where it is enforced.

With no argument it checks every file under `supabase/rollback`, which is how CI
runs it. Until that was added, CI only ever ran `--self-test`: the scanner was
proven and no file in this repository was ever read by it, so a rollback with a
top-level BEGIN went green and the runner refused it at apply time instead.

## The shape of a reversal

The standard is four parts, decided 2026-12-10 and written out in
`docs/rollback-standard.md`:

  1. A rollback reverses a function by restoring a full known-good body with
     CREATE OR REPLACE. Never by surgery on the live body: no grepping for a
     comment, no anchored string replacement, no counting occurrences.
  2. It carries a drift pin: before it replaces, it asserts the body it is
     replacing is the one it expected.
  3. It asserts the shape of what it restored: contains the guard it must have,
     does not contain the one it must not.
  4. Every rollback file gets one execution in CI - apply, rollback, reapply.
     That half is a separate child and is not checked here; a file can satisfy
     every rule below and still be one nobody has ever run.

Parts 1 to 3 are checked here, per file, as four findings:

  surgery         reads the installed definition and executes a modified copy of
                  it (EXECUTE replace(<body>, ...), or EXECUTE of a variable
                  built from the body). The failure this hides: when the anchor
                  is absent the file either raises or, worse, skips that one
                  patch and does the rest of its work anyway.
  fragment-guard  tests a fragment against the installed body - position(...),
                  strpos(...), or the length(x)-length(replace(...)) count - and
                  branches on it. Correct only while the function's wording
                  never changes, and nothing detects when it does.
  no-pin          restores with CREATE OR REPLACE and never asserts that the
                  body it is replacing is the expected one, so a later edit to
                  that function turns the rollback into a silent reversal of the
                  wrong thing. 1305 did exactly that: it restored
                  admin_set_user_role with the new body, wider than the one it
                  was meant to put back.
  no-shape-assert restores and then asserts nothing about what it restored.

Every finding is baselined in `tool/rollback_shape_baseline.txt` for the files
that were written before the standard, one line per file and class with the
exact count, so this check is green on today's corpus and red on the next file
that adds one. The counts can only come down: a file whose count falls below its
line fails until the line is edited, which is what makes the list shrink.

The baseline may only shrink, and that is enforced rather than asked for. With
`--base-ref`, the baseline is read from the base branch as well, and a file or
class that is new, or whose count went up, fails. The one way through is a line
in `tool/rollback_shape_waivers.txt` naming the file, the class, the pull
request, the reason and an expiry date; a waiver is printed on every run whether
or not it was hit, and an expired waiver stops counting. **Touching the waivers
file needs a security verdict naming the waiver**, which is the rule this
repository already applies to money-path changes - a verdict, not a name in a
diff, because CI can see a name in a file and cannot see who reviewed it.

What a checker cannot see, and a reviewer must: whether the restored body is the
*right* known-good body. A full CREATE OR REPLACE of the wrong text passes all
four findings. Part 4 is the only thing that catches it, and until that child
exists the answer to "was this rollback ever run" is still no.
"""

import argparse
import re
import subprocess
import sys
import tempfile
from datetime import date
from pathlib import Path

BEGIN_EXCEPTIONS = {}
ROLLBACK_DIR = Path(__file__).resolve().parent.parent / "supabase" / "rollback"

ENDING = {"commit", "rollback", "end", "abort"}
OPENING = {"begin"}
DOLLAR_TAG = re.compile(r"\$([A-Za-z_][A-Za-z0-9_]*)?\$")


def _blanked(segment):
    """A skipped segment's replacement: nothing but its line breaks.

    The line breaks are kept so that a line-oriented scan - the meta-command
    check - still sees the same lines PostgreSQL does.
    """
    return "\n" * segment.count("\n")


def strip_sql(text):
    """Blank out comments, quoted strings, identifiers and dollar-quoted bodies.

    What is left is the statement skeleton: keywords at the top level only. A
    COMMIT inside a DO block, a comment or a string is not a top-level COMMIT and
    must not be refused, which is why this scans rather than greps.
    """
    out = []
    i = 0
    n = len(text)
    while i < n:
        ch = text[i]
        if text.startswith("--", i):
            j = text.find("\n", i)
            i = n if j == -1 else j
            out.append("\n")
            continue
        if text.startswith("/*", i):
            # PostgreSQL block comments nest: /* a /* b */ c */ is one comment.
            # Stopping at the first */ would read the tail as code, and a
            # string opened there swallows the COMMIT that follows.
            start = i + 2
            depth = 1
            i = start
            while i < n and depth:
                if text.startswith("/*", i):
                    depth += 1
                    i += 2
                elif text.startswith("*/", i):
                    depth -= 1
                    i += 2
                else:
                    i += 1
            out.append(_blanked(text[start:i]))
            continue
        escape_string = ch in "eE" and i + 1 < n and text[i + 1] == "'" and (
            i == 0 or not (text[i - 1].isalnum() or text[i - 1] in "_$")
        )
        if ch == "'" or escape_string:
            # In an escape string a backslash quotes the next character, so
            # \' does not close the literal. Read as a plain string, the quote
            # after the backslash ends it and the rest of the file is taken for
            # one string - which hides every statement after it.
            start = i
            if escape_string:
                i += 1
            i += 1
            while i < n:
                if escape_string and text[i] == "\\":
                    i += 2
                    continue
                if text[i] == "'":
                    if text.startswith("''", i):
                        i += 2
                        continue
                    i += 1
                    break
                i += 1
            out.append(_blanked(text[start:i]))
            continue
        if ch == '"':
            start = i
            i += 1
            while i < n:
                if text[i] == '"':
                    if text.startswith('""', i):
                        i += 2
                        continue
                    i += 1
                    break
                i += 1
            out.append(_blanked(text[start:i]))
            continue
        if ch == "$":
            # A dollar sign continues an identifier (t$archive$ is one name),
            # and only at a lexical boundary does it open a dollar-quoted body.
            # Read inside an identifier, the tag never closes and the rest of
            # the file - COMMIT included - is discarded.
            previous = text[i - 1] if i else ""
            if previous and (previous.isalnum() or previous in "_$"):
                out.append(ch)
                i += 1
                continue
            m = DOLLAR_TAG.match(text, i)
            if m:
                tag = m.group(0)
                j = text.find(tag, m.end())
                end = n if j == -1 else j + len(tag)
                out.append(_blanked(text[i:end]))
                i = end
                continue
        out.append(ch)
        i += 1
    return "".join(out)


def meta_commands(text):
    """Every psql meta-command line in the file, outside strings and comments."""
    found = []
    for line in strip_sql(text).splitlines():
        stripped = line.lstrip()
        if stripped.startswith("\\"):
            found.append(stripped.split()[0] if stripped.split() else "\\")
    return found


def top_level_words(text):
    """The first word of every top-level statement, lowercased."""
    words = []
    for statement in strip_sql(text).split(";"):
        stripped = statement.strip()
        if stripped:
            words.append(stripped.split()[0].lower())
    return words


LEDGER = "supabase_migrations.schema_migrations"
RAISE_WORDS = re.compile(r"\braise\b", re.I)
# "the 892 row", "no 892 row", "an 892 row", "892 rows", "row 892" - an absence claim is a
# claim. Matching only "the NNN row" missed every notice that said there was no row.
ROW_CLAIM = re.compile(r"\b(\d{3,4})[\s-]+rows?\b", re.I)
ROW_CLAIM_REVERSED = re.compile(r"\brows?\s+(\d{3,4})\b", re.I)
LEDGER_READ = re.compile(r"schema_migrations\b[^;]{0,600}?version\s*=\s*'(\d{3,4})'", re.I | re.S)
IF_LINE = re.compile(r"(?i)^(if|elsif|elseif)\b")
ELSE_LINE = re.compile(r"(?i)^else\b")
END_IF = re.compile(r"(?i)^end\s+if\b")
BEGIN_LINE = re.compile(r"(?i)^begin\b")
END_LINE = re.compile(r"(?i)^end\b")


def mask(text):
    """Blank comments, strings and quoted identifiers, keeping every offset.

    strip_sql replaces what it skips with line breaks, which is right for a
    statement scan and wrong here: this check has to read a RAISE's message out
    of the original file at the offset it found, and to do that the masked text
    has to be the same length as the file. Dollar-quoted bodies are left in
    place on purpose - the notices this check is about live inside DO blocks -
    and the strings inside them are masked by the same scan.
    """
    def blanked(segment):
        return "".join("\n" if c == "\n" else " " for c in segment)

    out = []
    i = 0
    n = len(text)
    while i < n:
        ch = text[i]
        if text.startswith("--", i):
            j = text.find("\n", i)
            j = n if j == -1 else j
            out.append(blanked(text[i:j]))
            i = j
            continue
        if text.startswith("/*", i):
            depth = 1
            start = i + 2
            i = start
            while i < n and depth:
                if text.startswith("/*", i):
                    depth += 1
                    i += 2
                elif text.startswith("*/", i):
                    depth -= 1
                    i += 2
                else:
                    i += 1
            out.append(blanked(text[start:i]))
            continue
        escape_string = ch in "eE" and i + 1 < n and text[i + 1] == "'" and (
            i == 0 or not (text[i - 1].isalnum() or text[i - 1] in "_$")
        )
        if ch == "'" or escape_string:
            start = i
            if escape_string:
                i += 1
            i += 1
            while i < n:
                if escape_string and text[i] == "\\":
                    i += 2
                    continue
                if text[i] == "'":
                    if text.startswith("''", i):
                        i += 2
                        continue
                    i += 1
                    break
                i += 1
            out.append(blanked(text[start:i]))
            continue
        if ch == '"':
            start = i
            i += 1
            while i < n:
                if text[i] == '"':
                    if text.startswith('""', i):
                        i += 2
                        continue
                    i += 1
                    break
                i += 1
            out.append(blanked(text[start:i]))
            continue
        out.append(ch)
        i += 1
    return "".join(out)


def strip_comments(text):
    """Blank comments only, keeping strings and every offset.

    The message a RAISE carries has to be read from a copy with comments removed: a comment
    between RAISE and its semicolon that happens to quote something would otherwise be read
    as part of the message, and a note about a row would become a claim about it.
    """
    out = []
    i = 0
    n = len(text)
    while i < n:
        if text.startswith("--", i):
            j = text.find("\n", i)
            j = n if j == -1 else j
            out.append("".join("\n" if c == "\n" else " " for c in text[i:j]))
            i = j
            continue
        if text.startswith("/*", i):
            depth = 1
            start = i + 2
            i = start
            while i < n and depth:
                if text.startswith("/*", i):
                    depth += 1
                    i += 2
                elif text.startswith("*/", i):
                    depth -= 1
                    i += 2
                else:
                    i += 1
            out.append("".join("\n" if c == "\n" else " " for c in text[start:i]))
            continue
        out.append(text[i])
        i += 1
    return "".join(out)


def raise_messages(text, code):
    """(line, offset, message) for every RAISE, with its message read back out."""
    found = []
    uncommented = strip_comments(text)
    for m in RAISE_WORDS.finditer(code):
        end = code.find(";", m.end())
        if end == -1:
            end = len(code)
        literals = re.findall(r"'((?:[^']|'')*)'", uncommented[m.end():end])
        found.append((code.count("\n", 0, m.start()) + 1, m.start(),
                      " ".join(literals).replace("''", "'")))
    return found


def enclosing_branches(code, stop):
    """The IF branches a statement at `stop` sits inside, outermost first."""
    stack = []
    lines = code[:stop].splitlines()
    i = 0
    while i < len(lines):
        t = lines[i].strip()
        if IF_LINE.match(t):
            condition = t
            while "then" not in condition.lower() and i + 1 < len(lines):
                i += 1
                condition += " " + lines[i].strip()
            condition = re.split(r"(?i)\bthen\b", condition)[0]
            if t[:2].lower() == "if":
                stack.append({"kind": "if", "condition": condition})
            elif stack and stack[-1]["kind"] == "if":
                stack[-1]["condition"] = condition
        elif ELSE_LINE.match(t):
            if stack and stack[-1]["kind"] == "if":
                stack[-1]["condition"] = "ELSE"
        elif END_IF.match(t):
            for k in range(len(stack) - 1, -1, -1):
                if stack[k]["kind"] == "if":
                    del stack[k:]
                    break
        elif BEGIN_LINE.match(t):
            stack.append({"kind": "block"})
        elif re.search(r"(?i)\bcase\b", t) or END_LINE.match(t):
            # CASE expressions are counted per line, not tested once per line: two CASEs opened
            # on one line with one END is a net +1, and a single yes/no test read it as a
            # balanced pair and then let the END pop the branch a notice sat in - which is how a
            # notice inside an IF first looked unconditional here.
            opened = len(re.findall(r"(?i)\bcase\b", t))
            closed = len(re.findall(r"(?i)\bend\b", t)) - len(
                re.findall(r"(?i)\bend\s+(?:if|loop|case)\b", t))
            if opened > closed:
                for _ in range(opened - closed):
                    stack.append({"kind": "case"})
            elif closed > opened:
                for _ in range(closed - opened):
                    # Only a CASE frame can be closed by an END that shares its line with other
                    # code: a bare END; closes a block, and a mid-line END closing a block would
                    # pop the branch a notice sits in.
                    if stack and stack[-1]["kind"] == "case":
                        stack.pop()
            elif END_LINE.match(t) and stack:
                stack.pop()
        i += 1
    return stack


def ledger_claim_problems(text):
    """Refuse a notice that states a fact about the ledger it never read.

    The rule, and the reason it is a rule: a closing notice is the one line an
    operator acts on after a rollback, so a notice that describes the common case
    as if it were every case is a comment that will be believed. A RAISE whose
    text names the migration ledger has to sit inside a branch whose condition
    came from reading the ledger for the version it names - or the file must not
    say it. 1154's notice said the rollback had restored a body on the path where
    it had restored nothing; 984's asserted the 984 row was still there while
    querying 837 and telling the operator a DELETE 0 meant it had already gone.
    """
    code = mask(text)
    messages = raise_messages(text, code)
    # The statements themselves are blanked before the structure scan: a RAISE carries CASE
    # expressions and their END, and those tokens would otherwise be read as block structure.
    spans = []
    for _, offset, _ in messages:
        end = code.find(";", offset)
        spans.append((offset, len(code) if end == -1 else end + 1))
    struct = list(code)
    for start, end in spans:
        for k in range(start, end):
            if struct[k] != "\n":
                struct[k] = " "
    struct = "".join(struct)
    problems = []
    for line, offset, message in messages:
        if LEDGER.lower() not in message.lower() and not ROW_CLAIM.search(message):
            continue
        named = set(ROW_CLAIM.findall(message)) | set(ROW_CLAIM_REVERSED.findall(message))
        named |= set(re.findall(r"version\s*=\s*'(\d{3,4})'", message))
        head = text[:offset]
        start = max(head.rfind("DO $"), head.rfind("do $"))
        region = text[start:offset] if start != -1 else head
        reads = set(LEDGER_READ.findall(region))
        if named and not named <= reads:
            problems.append(
                "line %d states a ledger fact about %s, and its block does not read %s from "
                "%s before it. Every version a notice names has to be read: a notice that "
                "names two rows and has read one of them is the case this check exists to "
                "catch. Read each row and branch the notice on what the read returned, or do "
                "not say it"
                % (line, " or ".join(sorted(named)), " or ".join(sorted(named - reads)), LEDGER))
            continue
        if not named and not reads:
            problems.append(
                "line %d states a ledger fact, and nothing in its block reads %s before "
                "it. Read the ledger and branch the notice on what the read returned, or "
                "do not say it" % (line, LEDGER))
            continue
        if not [b for b in enclosing_branches(struct, offset) if b["kind"] == "if"]:
            problems.append(
                "line %d is printed on every path through its block. A notice that states "
                "a ledger fact has to sit inside the branch whose condition came from the "
                "ledger read, so a path that did not check cannot announce it" % line)
    return problems


def problems_for(name, text):
    """Return the reasons this file must not go through the runner."""
    stem = name[: -len("_rollback.sql")] if name.endswith("_rollback.sql") else name
    words = top_level_words(text)
    if not words:
        return ["the file is empty: a rollback that does nothing reads exactly "
                "like a rollback that worked"]
    excepted = stem in BEGIN_EXCEPTIONS
    problems = []
    ending = set(words) & ENDING
    if excepted:
        # A named exception runs as its own transaction, so its COMMIT is the
        # transaction it opened, not an early end to the runner's.
        ending -= {"commit", "end"}
    for word in sorted(ending):
        problems.append(
            "it has a top-level %s;, which ends the runner's transaction early "
            "and leaves everything after it outside one - that is the defect the "
            "runner exists to end" % word.upper()
        )
    if OPENING & set(words) and not excepted:
        problems.append(
            "it has a top-level BEGIN;. psql already opened the runner's "
            "transaction, so this file's own COMMIT would close it early. If this "
            "rollback is meant to be applied by hand as its own transaction, add "
            "it to BEGIN_EXCEPTIONS in tool/check_rollback_file.py with the reason"
        )
    problems.extend(ledger_claim_problems(text))
    for command in sorted(set(meta_commands(text))):
        problems.append(
            "it has a psql meta-command (%s). psql ends a meta-command at the end "
            "of its line, not at a ';', so a statement after one is never checked "
            "and \\set ON_ERROR_STOP off turns the stop off; \\i runs another file "
            "this check never sees. Remove the meta-command and run the file "
            "without it" % command
        )
    return problems


def check(path, out=sys.stdout):
    p = Path(path)
    try:
        text = p.read_text(encoding="utf-8")
    except OSError as exc:
        print("%s: refused: cannot read the file: %s"
              % (p.name, exc.strerror or exc), file=out)
        return 2
    problems = problems_for(p.name, text)
    stem = p.name[: -len("_rollback.sql")] if p.name.endswith("_rollback.sql") else p.name
    if stem in BEGIN_EXCEPTIONS and not problems:
        print("%s: named exception, runs as its own transaction: %s"
              % (p.name, BEGIN_EXCEPTIONS[stem]), file=out)
    for problem in problems:
        print("%s: refused: %s" % (p.name, problem), file=out)
    return 2 if problems else 0


def self_test():
    cases = [
        ("a plain rollback is fine", "999_x_rollback.sql",
         "ALTER TABLE t ADD COLUMN c int;\nDROP TABLE u;\n", 0),
        ("top-level COMMIT is refused", "999_x_rollback.sql",
         "DO $$ BEGIN RAISE EXCEPTION 'x'; END $$;\nCOMMIT;\nDROP TABLE u;\n", 2),
        ("top-level ROLLBACK is refused", "999_x_rollback.sql",
         "ROLLBACK;\nDROP TABLE u;\n", 2),
        ("top-level END is refused", "999_x_rollback.sql",
         "END;\nDROP TABLE u;\n", 2),
        ("top-level ABORT is refused: it is ROLLBACK's alias", "999_x_rollback.sql",
         "ABORT;\nDROP TABLE u;\nSELECT 1/0;\n", 2),
        ("top-level BEGIN is refused", "999_x_rollback.sql",
         "BEGIN;\nDROP TABLE u;\nCOMMIT;\n", 2),
        ("the exception list is empty: a former exception is refused too",
         "449_customer_surface_hardening_rollback.sql",
         "BEGIN;\nDROP TABLE u;\nCOMMIT;\n", 2),
        ("a COMMIT inside a DO block is not top level", "999_x_rollback.sql",
         "DO $$ BEGIN EXECUTE 'COMMIT;'; END $$;\n", 0),
        ("a COMMIT in a comment is not top level", "999_x_rollback.sql",
         "-- COMMIT;\nDROP TABLE u;\n", 0),
        ("a COMMIT in a string is not top level", "999_x_rollback.sql",
         "SELECT 'COMMIT;';\n", 0),
        ("a COMMIT after a nested block comment is top level",
         "999_x_rollback.sql",
         "/* outer /* inner */ x */ COMMIT; DROP TABLE u;\n", 2),
        ("a COMMIT after an escape string is top level", "999_x_rollback.sql",
         "SELECT E'it\\'s';\nCOMMIT;\nDROP TABLE u;\n", 2),
        ("a dollar sign inside an identifier does not open a dollar quote",
         "999_x_rollback.sql",
         "DROP TABLE IF EXISTS t$archive$;\nCOMMIT;\nDROP TABLE u;\n", 2),
        ("a dollar-quoted body still hides a COMMIT", "999_x_rollback.sql",
         "DO $body$ BEGIN EXECUTE 'COMMIT;'; END $body$;\n", 0),
        ("a psql meta-command is refused", "999_x_rollback.sql",
         "\\set ON_ERROR_STOP off\nCOMMIT;\nDROP TABLE u;\n", 2),
        ("an include is refused: the checker never sees the included file",
         "999_x_rollback.sql",
         "\\i /tmp/end_session.sql\n", 2),
        ("a backslash inside a string is not a meta-command", "999_x_rollback.sql",
         "SELECT '\\i not_a_command';\n", 0),
        ("a comment-only file is empty", "999_x_rollback.sql",
         "-- nothing to do\n", 2),
        ("an empty file is refused", "999_x_rollback.sql", "", 2),
        ("a ledger claim with no ledger read is refused", "999_x_rollback.sql",
         "DO $d$ BEGIN RAISE NOTICE 'The 999 row is still there'; END $d$;\n", 2),
        ("a ledger claim whose block reads a different version is refused",
         "999_x_rollback.sql",
         "DO $d$ BEGIN\n"
         "  IF EXISTS (SELECT 1 FROM supabase_migrations.schema_migrations WHERE version = '111') THEN\n"
         "    RAISE NOTICE 'The 999 row is still there';\n"
         "  END IF;\n"
         "END $d$;\n", 2),
        ("a ledger claim outside any branch is refused even when the row was read",
         "999_x_rollback.sql",
         "DO $d$ DECLARE v_n int; BEGIN\n"
         "  SELECT count(*) INTO v_n FROM supabase_migrations.schema_migrations WHERE version = '999';\n"
         "  RAISE NOTICE 'The 999 row is still there';\n"
         "END $d$;\n", 2),
        ("a ledger claim under the branch its read produced is fine",
         "999_x_rollback.sql",
         "DO $d$ DECLARE v_state text; BEGIN\n"
         "  IF EXISTS (SELECT 1 FROM supabase_migrations.schema_migrations WHERE version = '999') THEN\n"
         "    v_state := 'recorded';\n"
         "  ELSE\n"
         "    v_state := 'absent';\n"
         "  END IF;\n"
         "  IF v_state = 'recorded' THEN\n"
         "    RAISE NOTICE 'ACTION REQUIRED: the 999 row is still there';\n"
         "  END IF;\n"
         "END $d$;\n", 0),
        ("a notice naming two rows has to have read both", "999_x_rollback.sql",
         "DO $d$ DECLARE v text; BEGIN\n"
         "  IF EXISTS (SELECT 1 FROM supabase_migrations.schema_migrations WHERE version = '892') THEN\n"
         "    v := 'recorded';\n"
         "  END IF;\n"
         "  IF v = 'recorded' THEN\n"
         "    RAISE NOTICE 'The 892 row and the 984 row are both still there';\n"
         "  END IF;\n"
         "END $d$;\n", 2),
        ("an absence claim with no table name is still a claim", "999_x_rollback.sql",
         "DO $d$ BEGIN RAISE NOTICE 'There is no 892 row anywhere'; END $d$;\n", 2),
        ("a bare RAISE carries the default EXCEPTION severity and is scanned",
         "999_x_rollback.sql",
         "DO $d$ BEGIN RAISE 'The 892 row is still there'; END $d$;\n", 2),
        ("a comment quoting a row is not part of the message", "999_x_rollback.sql",
         "DO $d$ DECLARE v text; BEGIN\n"
         "  IF EXISTS (SELECT 1 FROM supabase_migrations.schema_migrations WHERE version = '892') THEN v := 'recorded'; END IF;\n"
         "  IF v = 'recorded' THEN\n"
         "    RAISE NOTICE 'all clear'  -- the operator's note: 'the 984 row is still there'\n"
         "    ;\n"
         "  END IF;\n"
         "END $d$;\n", 0),
        ("a CASE closed on an ELSE line does not close the branch around it",
         "999_x_rollback.sql",
         "DO $d$ DECLARE v text; BEGIN\n"
         "  IF EXISTS (SELECT 1 FROM supabase_migrations.schema_migrations WHERE version = '892') THEN v := 'recorded'; END IF;\n"
         "  IF v = 'recorded' THEN\n"
         "    v := CASE WHEN true THEN 'a'\n"
         "         ELSE 'b' END;\n"
         "    RAISE NOTICE 'The 892 row is still there';\n"
         "  END IF;\n"
         "END $d$;\n", 0),
        ("two CASEs on one line with one END leave the branch open",
         "999_x_rollback.sql",
         "DO $d$ DECLARE v text; BEGIN\n"
         "  IF EXISTS (SELECT 1 FROM supabase_migrations.schema_migrations WHERE version = '892') THEN v := 'recorded'; END IF;\n"
         "  IF v = 'recorded' THEN\n"
         "    v := CASE WHEN true THEN CASE WHEN true THEN 'a' END\n"
         "         ELSE 'b' END;\n"
         "    RAISE NOTICE 'The 892 row is still there';\n"
         "  END IF;\n"
         "END $d$;\n", 0),
        ("a CASE inside one notice does not make the next branch look unconditional",
         "999_x_rollback.sql",
         "DO $d$ DECLARE v_state text; BEGIN\n"
         "  IF EXISTS (SELECT 1 FROM supabase_migrations.schema_migrations WHERE version = '999') THEN\n"
         "    v_state := 'recorded';\n"
         "  END IF;\n"
         "  IF v_state = 'recorded' THEN\n"
         "    RAISE NOTICE 'The 999 row is still there: %s', CASE WHEN true THEN format('x %s', 1) ELSE 'y' END;\n"
         "  ELSIF v_state = 'absent' THEN\n"
         "    RAISE NOTICE 'There is no 999 row: %s', CASE WHEN true THEN 'x' ELSE 'y' END;\n"
         "  END IF;\n"
         "END $d$;\n", 0),
    ]
    failures = 0
    for label, name, text, expected in cases:
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / name
            path.write_text(text, encoding="utf-8")
            got = check(path, out=open("/dev/null", "w"))
        if got != expected:
            failures += 1
        print("self-test %s: %s (expected %d, got %d)"
              % ("ok" if got == expected else "FAIL", label, expected, got))
    failures += shape_self_test()
    failures += waiver_self_test()
    if failures:
        print("self-test: %d of %d cases wrong" % (failures, len(cases)))
        return 1
    print("self-test: %d cases ok" % len(cases))
    return 0


SHAPE_BASELINE = Path(__file__).resolve().parent / "rollback_shape_baseline.txt"
SHAPE_WAIVERS = Path(__file__).resolve().parent / "rollback_shape_waivers.txt"
ROOT = Path(__file__).resolve().parent.parent

BODY_READ = re.compile(r"(pg_get_functiondef|pg_get_viewdef)\s*\(|\bprosrc\b", re.I)
DECLARE_WORD = re.compile(r"\bdeclare\b", re.I)
BEGIN_WORD = re.compile(r"\bbegin\b", re.I)
INTO_VAR = re.compile(r"\binto\s+([A-Za-z_]\w*)", re.I)
REPLACE_OF = re.compile(r"replace\s*\(\s*([A-Za-z_]\w*)", re.I)
EXEC_REPLACE = re.compile(r"execute\s+replace\s*\(\s*([A-Za-z_]\w*)", re.I)
EXEC_VAR = re.compile(r"execute\s+([A-Za-z_]\w*)\s*;", re.I)
EXEC_FORMAT = re.compile(r"execute\s+format\s*\(([^;]{0,900}?)\)\s*;", re.I | re.S)
FRAGMENT_TEST = re.compile(
    r"\b(?:position|strpos)\s*\([^;]{0,900}?\bin\s+([A-Za-z_]\w*)\s*\)", re.I | re.S)
FRAGMENT_TEST_ALT = re.compile(r"\bstrpos\s*\(\s*([A-Za-z_]\w*)\s*,", re.I)
COUNT_IDIOM = re.compile(
    r"length\s*\(\s*([A-Za-z_]\w*)\s*\)\s*-\s*length\s*\(\s*replace\s*\(\s*\1\s*,", re.I)
RESTORE = re.compile(r"create\s+or\s+replace\s+(?:function|procedure|view)", re.I)
PIN_DIRECT = re.compile(
    r"(?:md5|digest)\s*\(\s*(?:pg_get_functiondef|pg_get_viewdef)\s*\("
    r"|(?:pg_get_functiondef|pg_get_viewdef)\s*\([^()]*\)\s*(?:<>|!=|\bis\s+distinct\s+from\b)",
    re.I)
PIN_SITE = re.compile(
    r"(?:md5|digest)\s*\(\s*([A-Za-z_]\w*)\s*[,)]|[^A-Za-z_]([A-Za-z_]\w*)\s*(?:<>|!=|\bis\s+distinct\s+from\b)",
    re.I)
SHAPE_ASSERT = re.compile(r"\bassert\b|raise\s+exception", re.I)
IDENT = re.compile(r"[A-Za-z_]\w*")
SHAPE_CLASSES = ("surgery", "fragment-guard", "no-pin", "one-sided-pin",
                 "pin-not-both-ways", "no-shape-assert")
SHAPE_REASONS = {
    "surgery": "reverses a function by editing the live body instead of restoring a full one (standard part 1)",
    "fragment-guard": "decides or verifies a reversal by grepping a fragment of the installed body (standard part 1)",
    "no-pin": "restores a body with no drift pin on the body being replaced (standard part 2)",
    "one-sided-pin": "pins the body it replaces but not the body it installs, so a later patch is undone silently (standard part 5)",
    "pin-not-both-ways": "carries both pins but never compares the installed body against them after the restore, so the restore is unverified (standard part 5)",
    "no-shape-assert": "restores a body and asserts nothing about what it restored (standard part 3)",
}


def _line(code, offset):
    return code.count("\n", 0, offset) + 1


def declared_names(code):
    """Every variable a DECLARE block declares, lowercased.

    Read from the DECLARE block rather than from the assignment, because the
    assignment is ambiguous: `v text := pg_get_functiondef(...)` has two
    identifiers before the `:=`, and a pattern that starts at the first of them
    walks back into the statement before it and captures `DO`. The name is the
    first identifier of its own declaration, and that is where it is read.
    """
    names = set()
    for m in DECLARE_WORD.finditer(code):
        tail = code[m.end():]
        begin = BEGIN_WORD.search(tail)
        block = tail[:begin.start()] if begin else tail
        for decl in block.split(";"):
            name = re.match(r"\s*([A-Za-z_]\w*)", decl)
            if name:
                names.add(name.group(1).lower())
    return names


def assignments(code, declared):
    """[(name, text)] for every := or INTO whose left side is a declared variable."""
    pairs = []
    for m in re.finditer(r":=", code):
        end = code.find(";", m.end())
        end = len(code) if end == -1 else end
        rhs = code[m.end():end]
        lhs = code[max(0, m.start() - 120):m.start()]
        for candidate in reversed(IDENT.findall(lhs)):
            if candidate.lower() in declared:
                pairs.append((candidate.lower(), rhs))
                break
    for m in INTO_VAR.finditer(code):
        name = m.group(1).lower()
        if name not in declared:
            continue
        seg_start = max(code.rfind(";", 0, m.start()), code.rfind("begin", 0, m.start()))
        pairs.append((name, code[seg_start + 1:m.end() + 400]))
    return pairs


def body_variables(code):
    """The declared variables whose value is an installed definition, or derived from one."""
    declared = declared_names(code)
    pairs = assignments(code, declared)
    body = set()
    changed = True
    while changed:
        changed = False
        for name, rhs in pairs:
            if name in body:
                continue
            if BODY_READ.search(rhs) or any(
                    g.lower() in body for g in REPLACE_OF.findall(rhs)):
                body.add(name)
                changed = True
    return body


def shape_findings(text):
    """[(class, line)] for the five findings this file can see.

    Comments are blanked first, and that is load bearing in both directions: a
    rollback that *talks about* position() in a header comment must not be
    flagged, and a rollback that hides a fragment guard behind a comment must
    still be read. String literals are blanked with them, because the fragment
    being grepped for is a literal and a literal that begins with `--` - every
    comment marker this rule exists for - would otherwise be read as a comment
    and blank the rest of its line.
    """
    code = mask(text)
    if not code.strip():
        return []

    body = body_variables(code)
    found = []
    if body:
        for m in EXEC_REPLACE.finditer(code):
            if m.group(1).lower() in body:
                found.append(("surgery", _line(code, m.start())))
        for m in EXEC_VAR.finditer(code):
            if m.group(1).lower() in body:
                found.append(("surgery", _line(code, m.start())))
        for m in EXEC_FORMAT.finditer(code):
            if any(i.lower() in body for i in IDENT.findall(m.group(1))):
                found.append(("surgery", _line(code, m.start())))
        for rx in (FRAGMENT_TEST, FRAGMENT_TEST_ALT):
            for m in rx.finditer(code):
                if m.group(1).lower() in body:
                    found.append(("fragment-guard", _line(code, m.start())))
        for m in COUNT_IDIOM.finditer(code):
            if m.group(1).lower() in body:
                found.append(("fragment-guard", _line(code, m.start())))

    restores = list(RESTORE.finditer(code))
    if restores:
        sites = [m.start() for m in PIN_DIRECT.finditer(code)]
        for m in PIN_SITE.finditer(code):
            name = (m.group(1) or m.group(2) or "").lower()
            if name in body:
                sites.append(m.start())
        before = [s for s in sites if s < restores[0].start()]
        after = [s for s in sites if s > restores[-1].end()]
        if not sites:
            found.append(("no-pin", _line(code, restores[0].start())))
        elif len(sites) == 1:
            found.append(("one-sided-pin", _line(code, restores[0].start())))
        elif not before or not after:
            found.append(("pin-not-both-ways", _line(code, restores[0].start())))
        tail = code[restores[-1].end():]
        if not (SHAPE_ASSERT.search(tail) and (BODY_READ.search(tail) or body)):
            found.append(("no-shape-assert", _line(code, restores[-1].start())))
    return found


def read_shape_baseline(path):
    """{file: {class: (count, reason)}} from the baseline file."""
    entries = {}
    if not path.exists():
        return entries
    with open(path, encoding="utf-8") as fh:
        for line in fh:
            line = line.rstrip("\n")
            if not line.strip() or line.lstrip().startswith("#"):
                continue
            parts = line.split("\t")
            if len(parts) < 3:
                raise SystemExit("::error::%s: not a baseline line: %r" % (path, line))
            name, cls, count = parts[0].strip(), parts[1].strip(), parts[2].strip()
            if cls not in SHAPE_CLASSES:
                raise SystemExit("::error::%s: unknown class %r" % (path, cls))
            try:
                entries.setdefault(name, {})[cls] = (int(count),
                                                     parts[3].strip() if len(parts) > 3 else "")
            except ValueError:
                raise SystemExit("::error::%s: count is not a number: %r" % (path, line))
    return entries


def parse_baseline(text, origin="<baseline>"):
    """{file: {class: count}} from baseline text, so the same parser reads a git object."""
    entries = {}
    for line in text.splitlines():
        line = line.rstrip("\n")
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        parts = line.split("\t")
        if len(parts) < 3:
            raise SystemExit("::error::%s: not a baseline line: %r" % (origin, line))
        name, cls, count = parts[0].strip(), parts[1].strip(), parts[2].strip()
        if cls not in SHAPE_CLASSES:
            raise SystemExit("::error::%s: unknown class %r" % (origin, cls))
        try:
            entries.setdefault(name, {})[cls] = int(count)
        except ValueError:
            raise SystemExit("::error::%s: count is not a number: %r" % (origin, line))
    return entries


def read_waivers(path, today):
    """{(file, class): (pr, reason, expires, expired)} from the waivers file.

    A waiver is four fields and a consequence: the file and class it covers, the
    pull request, the reason, and an expiry date. The date is enforced here
    because a waiver with no expiry is a permanent exemption nobody revisits.
    """
    waivers = {}
    if not path.exists():
        return waivers
    for line in path.read_text(encoding="utf-8").splitlines():
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        parts = line.split("\t")
        if len(parts) < 5:
            raise SystemExit("::error::%s: a waiver needs file, class, PR, reason and expiry: %r"
                             % (path.name, line))
        name, cls, pr, reason, expires = (x.strip() for x in parts[:5])
        if cls not in SHAPE_CLASSES:
            raise SystemExit("::error::%s: unknown class %r" % (path.name, cls))
        try:
            expires_on = date.fromisoformat(expires)
        except ValueError:
            raise SystemExit("::error::%s: expiry is not a date: %r" % (path.name, expires))
        waivers[(name, cls)] = (pr, reason, expires_on, expires_on < today)
    return waivers


def baseline_regressions(base, current, waivers):
    """[(file, class, base count, current count)] that the baseline may not have.

    A line that is new, or a count that went up, is a regression. A count that
    went down or a line that was removed is the list shrinking, which is the
    only direction it is allowed to move.
    """
    problems = []
    for name, classes in sorted(current.items()):
        for cls, count in sorted(classes.items()):
            was = base.get(name, {}).get(cls, 0)
            waiver = waivers.get((name, cls))
            covered = waiver is not None and not waiver[3]
            if count > was and not covered:
                problems.append((name, cls, was, count))
    return problems


def base_baseline(ref):
    """The baseline as the base branch has it, read out of git rather than the worktree."""
    try:
        out = subprocess.run(["git", "-C", str(ROOT), "show",
                              "%s:tool/rollback_shape_baseline.txt" % ref],
                             capture_output=True, text=True)
    except OSError as exc:
        raise SystemExit("::error::cannot run git to read %s: %s" % (ref, exc))
    if out.returncode != 0:
        raise SystemExit("::error::cannot read tool/rollback_shape_baseline.txt at %s (%s), so the "
                         "baseline cannot be shown to have shrunk. A check that cannot answer "
                         "refuses." % (ref, out.stderr.strip()[:200]))
    return parse_baseline(out.stdout, "%s:tool/rollback_shape_baseline.txt" % ref)


def waiver_report(waivers, out=sys.stdout):
    """Print every waiver, hit or not, with its expiry. An unseen exemption is a forgotten one."""
    for (name, cls), (pr, reason, expires, expired) in sorted(waivers.items()):
        print("%s %s %s PR %s until %s - %s"
              % ("waiver EXPIRED:" if expired else "waiver:",
                 name, cls, pr, expires.isoformat(), reason), file=out)


def shape_check(paths, baseline_path, out=sys.stdout, base_ref=None, waiver_path=None,
                today=None):
    """Report the shape census and return the number of un-baselined findings."""
    today = today or date.today()
    waiver_path = waiver_path or SHAPE_WAIVERS
    waivers = read_waivers(waiver_path, today)
    waiver_report(waivers, out=out)
    baseline = read_shape_baseline(baseline_path)
    if not baseline:
        print("::error::%s is missing or empty, so every file with a finding fails. "
              "An absent baseline is not a pass." % baseline_path)
    seen = set()
    unbaselined = 0
    totals = dict.fromkeys(SHAPE_CLASSES, 0)
    files_with = 0
    for path in paths:
        text = path.read_text(encoding="utf-8", errors="replace")
        findings = shape_findings(text)
        if not findings:
            continue
        files_with += 1
        per = {}
        for cls, line in findings:
            per.setdefault(cls, []).append(line)
        for cls, lines in sorted(per.items()):
            totals[cls] += len(lines)
            entry = baseline.get(path.name, {}).get(cls)
            if entry is None:
                unbaselined += 1
                print("::error::%s:%d %s - %s, and the file is not in %s"
                      % (path.name, lines[0], cls, SHAPE_REASONS[cls], baseline_path.name),
                      file=out)
            elif entry[0] != len(lines):
                unbaselined += 1
                print("::error::%s:%d %s - the baseline says %d and the file has %d"
                      % (path.name, lines[0], cls, entry[0], len(lines)), file=out)
        seen.add(path.name)
    for name, classes in sorted(baseline.items()):
        if name not in seen:
            unbaselined += 1
            print("::error::%s is in %s with %d finding(s) and has none now, or is gone - "
                  "delete the line so the list shrinks" % (name, baseline_path.name,
                                                           sum(c[0] for c in classes.values())),
                  file=out)
    if base_ref:
        current = parse_baseline(baseline_path.read_text(encoding="utf-8"), baseline_path.name)
        base = base_baseline(base_ref)
        for name, cls, was, now in baseline_regressions(base, current, waivers):
            unbaselined += 1
            print("::error::%s %s is %d in this tree and %d at %s - the baseline may only shrink, "
                  "and a raised count needs a waiver with a security verdict"
                  % (name, cls, now, was, base_ref), file=out)
    print("shape census: %d rollback files, %d with a finding - surgery %d, fragment-guard %d, "
          "no-pin %d, one-sided-pin %d, pin-not-both-ways %d, no-shape-assert %d; %d un-baselined"
          % (len(paths), files_with, totals["surgery"], totals["fragment-guard"],
             totals["no-pin"], totals["one-sided-pin"], totals["pin-not-both-ways"],
             totals["no-shape-assert"], unbaselined),
          file=out)
    return unbaselined


def waiver_self_test():
    """Prove the baseline may not grow, that a waiver covers one, and that an expiry ends it."""
    failures = 0
    today = date(2026, 12, 10)
    base = {"a.sql": {"surgery": 2}, "b.sql": {"no-pin": 1}}
    cases = [
        ("the same baseline", base, {}, 0),
        ("a count that went down", {"a.sql": {"surgery": 1}}, {}, 0),
        ("a line that was removed", {"a.sql": {"surgery": 2}}, {}, 0),
        ("a count that went up", {"a.sql": {"surgery": 3}, "b.sql": {"no-pin": 1}}, {}, 1),
        ("a new line", {"a.sql": {"surgery": 2}, "c.sql": {"surgery": 1}}, {}, 1),
        ("a count that went up under a live waiver",
         {"a.sql": {"surgery": 3}},
         {("a.sql", "surgery"): ("PR 1700", "reviewed", date(2026, 12, 11), False)}, 0),
        ("a count that went up under an expired waiver",
         {"a.sql": {"surgery": 3}},
         {("a.sql", "surgery"): ("PR 1700", "reviewed", date(2026, 12, 9), True)}, 1),
        ("a waiver does not cover a different class",
         {"a.sql": {"fragment-guard": 1}},
         {("a.sql", "surgery"): ("PR 1700", "reviewed", date(2026, 12, 11), False)}, 1),
    ]
    for label, current, waivers, want in cases:
        got = len(baseline_regressions(base, current, waivers))
        if got != want:
            failures += 1
        print("waiver self-test %s: %s (expected %d, got %d)"
              % ("ok" if got == want else "FAIL", label, want, got))
    # and the parser refuses a waiver with no expiry, rather than treating it as permanent
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp) / "w.txt"
        path.write_text("a.sql\tsurgery\tPR 1\tno expiry given\n", encoding="utf-8")
        try:
            read_waivers(path, today)
            ok = False
        except SystemExit:
            ok = True
        if not ok:
            failures += 1
        print("waiver self-test %s: a waiver with no expiry is refused" % ("ok" if ok else "FAIL"))
    if failures:
        print("waiver self-test: %d of %d cases wrong" % (failures, len(cases) + 1))
    else:
        print("waiver self-test: %d cases ok" % (len(cases) + 1))
    return failures


def shape_self_test():
    """Prove each rule fires, and that it does not fire on the shapes it must not."""
    failures = 0
    cases = [
        ("a full-body restore with both pins and a shape assertion",
         "DO $d$ DECLARE v text := pg_get_functiondef('public.f()'::regprocedure);\n"
         "BEGIN\n"
         "  IF md5(v) <> 'abc' THEN RAISE EXCEPTION 'drift'; END IF;\n"
         "END $d$;\n"
         "CREATE OR REPLACE FUNCTION public.f() RETURNS void LANGUAGE sql AS $q$ SELECT 1 $q$;\n"
         "DO $e$ BEGIN\n"
         "  IF md5(pg_get_functiondef('public.f()'::regprocedure)) <> 'def' THEN RAISE EXCEPTION 'not restored'; END IF;\n"
         "  ASSERT position('guard' in pg_get_functiondef('public.f()'::regprocedure)) > 0;\n"
         "END $e$;\n", []),
        ("surgery: EXECUTE replace over the installed body",
         "DO $d$ DECLARE v text := pg_get_functiondef('public.f()'::regprocedure);\n"
         "BEGIN EXECUTE replace(v, 'a', 'b'); END $d$;\n", ["surgery"]),
        ("surgery: EXECUTE of a variable built from the body",
         "DO $d$ DECLARE v text := pg_get_functiondef('public.f()'::regprocedure);\n"
         "  w text;\n"
         "BEGIN w := replace(v, 'a', 'b'); EXECUTE w; END $d$;\n", ["surgery"]),
        ("fragment-guard: position on the installed body",
         "DO $d$ DECLARE v text := pg_get_functiondef('public.f()'::regprocedure);\n"
         "BEGIN IF position('-- 566: a key is mandatory' in v) = 0 THEN RAISE EXCEPTION 'gone'; END IF; END $d$;\n",
         ["fragment-guard"]),
        ("fragment-guard: the count idiom",
         "DO $d$ DECLARE v text := pg_get_functiondef('public.f()'::regprocedure); n int;\n"
         "BEGIN n := (length(v) - length(replace(v, 'x', ''))) / length('x');\n"
         "  IF n <> 1 THEN RAISE EXCEPTION 'n=%', n; END IF; END $d$;\n", ["fragment-guard"]),
        ("no-pin and no-shape-assert: a restore with neither",
         "CREATE OR REPLACE FUNCTION public.f() RETURNS void LANGUAGE sql AS $q$ SELECT 1 $q$;\n",
         ["no-pin", "no-shape-assert"]),
        ("one-sided-pin: one pin and no pin on what it installs",
         "DO $d$ DECLARE v text := pg_get_functiondef('public.f()'::regprocedure);\n"
         "BEGIN\n"
         "  IF md5(v) <> 'abc' THEN RAISE EXCEPTION 'drift'; END IF;\n"
         "END $d$;\n"
         "CREATE OR REPLACE FUNCTION public.f() RETURNS void LANGUAGE sql AS $q$ SELECT 1 $q$;\n"
         "DO $e$ BEGIN\n"
         "  ASSERT position('guard' in pg_get_functiondef('public.f()'::regprocedure)) > 0;\n"
         "END $e$;\n", ["one-sided-pin"]),
        ("pin-not-both-ways: both pins before the restore and none after",
         "DO $d$ DECLARE v text := pg_get_functiondef('public.f()'::regprocedure);\n"
         "BEGIN\n"
         "  IF md5(v) <> 'abc' THEN RAISE EXCEPTION 'drift'; END IF;\n"
         "  IF md5(v) <> 'abd' THEN RAISE EXCEPTION 'drift'; END IF;\n"
         "END $d$;\n"
         "CREATE OR REPLACE FUNCTION public.f() RETURNS void LANGUAGE sql AS $q$ SELECT 1 $q$;\n"
         "DO $e$ BEGIN\n"
         "  ASSERT position('guard' in pg_get_functiondef('public.f()'::regprocedure)) > 0;\n"
         "END $e$;\n", ["pin-not-both-ways"]),
        ("a fragment test in a comment is not a finding",
         "DO $d$ DECLARE v text := pg_get_functiondef('public.f()'::regprocedure);\n"
         "BEGIN\n"
         "  -- position('x' in v) was the old shape, and this file no longer does it\n"
         "  /* EXECUTE replace(v, 'a', 'b') */\n"
         "  IF md5(v) <> 'abc' THEN RAISE EXCEPTION 'drift'; END IF;\n"
         "END $d$;\n"
         "CREATE OR REPLACE FUNCTION public.f() RETURNS void LANGUAGE sql AS $q$ SELECT 1 $q$;\n"
         "DO $e$ BEGIN\n"
         "  IF md5(pg_get_functiondef('public.f()'::regprocedure)) <> 'def' THEN RAISE EXCEPTION 'no'; END IF;\n"
         "  ASSERT position('guard' in pg_get_functiondef('public.f()'::regprocedure)) > 0;\n"
         "END $e$;\n", []),
        ("a fragment test on a value that is not an installed body is not a finding",
         "DO $d$ DECLARE v_payload text := 'a b a';\n"
         "BEGIN IF position('b' in v_payload) = 0 THEN RAISE EXCEPTION 'no b'; END IF; END $d$;\n", []),
        ("a file with no body read and no restore is not a finding",
         "DROP TABLE IF EXISTS public.t;\n", []),
    ]
    for label, text, want in cases:
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "999_x_rollback.sql"
            path.write_text(text, encoding="utf-8")
            got = sorted({cls for cls, _line in shape_findings(text)})
        ok = got == sorted(want)
        if not ok:
            failures += 1
        print("shape self-test %s: %s (expected %s, got %s)"
              % ("ok" if ok else "FAIL", label, sorted(want), got))
    if failures:
        print("shape self-test: %d of %d cases wrong" % (failures, len(cases)))
    else:
        print("shape self-test: %d cases ok" % len(cases))
    return failures

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("file", nargs="?")
    parser.add_argument("--self-test", action="store_true")
    parser.add_argument("--shape-baseline", default=str(SHAPE_BASELINE),
                        help="baseline of the shape findings this repository already has")
    parser.add_argument("--waivers", default=str(SHAPE_WAIVERS),
                        help="waivers that allow a count to rise, each with an expiry")
    parser.add_argument("--base-ref", default=None,
                        help="a git ref whose baseline this tree's baseline may not exceed")
    args = parser.parse_args()
    if args.self_test:
        return self_test()
    if args.file:
        return check(args.file)
    paths = sorted(ROLLBACK_DIR.glob("*.sql"))
    if not paths:
        print("::error::no rollback files found under %s" % ROLLBACK_DIR)
        return 1
    failed = 0
    for path in paths:
        if check(path):
            failed += 1
    if failed:
        print("::error::%d of %d rollback files would defeat the runner's transaction "
              "or state a ledger fact they never read" % (failed, len(paths)))
        return 1
    unbaselined = shape_check(paths, Path(args.shape_baseline), base_ref=args.base_ref,
                              waiver_path=Path(args.waivers))
    if unbaselined:
        print("::error::%d shape finding(s) are not in %s, or a baseline line has drifted"
              % (unbaselined, Path(args.shape_baseline).name))
        return 1
    print("%d rollback files checked, none would defeat the runner's transaction, none states "
          "a ledger fact it never read, and none adds a shape finding" % len(paths))
    return 0


if __name__ == "__main__":
    sys.exit(main())
