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

--require-record is a second mode with a different policy. The default check is
the run-time one and must pass for every rollback in the tree, because a rollback
refused during an incident is worse than an unrecorded one, and the 205 rollbacks
written before `supabase_migrations.rollback_records` existed carry no record.
--require-record is the CI mode: it is what a new or changed rollback file has to
satisfy, so the requirement adopts without breaking the files already there. The
sweep that brings the older files up to it is a separate change, and it runs after
the CI step so the two cannot disagree.

THE RECORD ITSELF, and the two things about it that a first version got wrong:

    DO $record$
    BEGIN
      IF to_regclass('supabase_migrations.rollback_records') IS NOT NULL THEN
        INSERT INTO supabase_migrations.rollback_records (version, reason)
        VALUES ('984', 'what this rollback undoes, in its own words')
        ON CONFLICT (version) DO UPDATE
          SET rolled_back_at = now(), reason = excluded.reason, operator = current_user;
      END IF;
    END
    $record$;

  * Guarded by to_regclass(), because a database that predates 1038 has no table
    and a rollback must still run there.
  * An UPSERT, because these rollback files are written to survive a second run
    and a bare INSERT is the one statement in them that cannot: the second run
    hits the primary key and aborts the rollback. A rollback refused during an
    incident is worse than an unrecorded one, which is the sentence this whole
    mode exists to serve, so the record must not be the thing that breaks it.
"""

import argparse
import re
import sys
import tempfile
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


RECORD_TABLE = "supabase_migrations.rollback_records"


def without_comments(text):
    """The file with comments blanked and strings kept.

    strip_sql() blanks strings too, which is right for a keyword scan and wrong
    here: the version a rollback records is a string literal, and the whole point
    of checking it is that it is the file's own version.
    """
    out, i, n = [], 0, len(text)
    while i < n:
        if text.startswith("--", i):
            j = text.find("\n", i)
            i = n if j == -1 else j
            out.append("\n")
            continue
        if text.startswith("/*", i):
            depth, j = 1, i + 2
            while j < n and depth:
                if text.startswith("/*", j):
                    depth, j = depth + 1, j + 2
                elif text.startswith("*/", j):
                    depth, j = depth - 1, j + 2
                else:
                    j += 1
            out.append(_blanked(text[i:j]))
            i = j
            continue
        out.append(text[i])
        i += 1
    return "".join(out)


_POSITIVE_GUARD = r"to_regclass\(\s*'%s'\s*\)\s+is\s+not\s+null"
_NEGATIVE_GUARD = r"to_regclass\(\s*'%s'\s*\)\s+is\s+null"


def _guard_condition(body, at):
    """The IF condition that wraps the INSERT at `at`, or "" when no IF does.

    The guard is the nearest `if ... then` above the INSERT, not a fixed window and not everything
    since the last semicolon: a record can sit after other statements inside the same THEN branch -
    a RAISE NOTICE, a check - and it is still guarded by that IF. Reading back to the previous
    semicolon refused those, which is a false refusal in a shape a careful author writes.

    A to_regclass() in an earlier statement guards nothing, because the nearest IF is then some
    other test, and that is what makes this the right question to ask.
    """
    lowered = body[:at].lower()
    then_at = lowered.rfind("then")
    if then_at < 0:
        return ""
    if_at = lowered.rfind("if", 0, then_at)
    if if_at < 0:
        return ""
    return lowered[if_at:then_at]


def record_problems(name, text):
    """What a rollback file must carry so that it records that it ran.

    A rollback keeps its migration's registry row, because deleting the row would
    not make the file applicable again and would discard the record that it ran.
    So the registry cannot say a fix is gone, and supabase_migrations.rollback_records
    is the only place that can. The record has to be written by the rollback
    itself: an operator step is the advice this replaces.

    Required, and each requirement is here because of a way it can be wrong:
      * an INSERT into the table, or the rollback is invisible;
      * guarded by to_regclass() IS NOT NULL, or the rollback fails on a database
        that predates the table, which is every database until 1038 is applied -
        and the guard has to be the positive test, because `IS NULL` inverts it:
        the record then runs only where the table is absent and never runs on the
        database that has it, which is every database after 1038;
      * naming this file's own version, or a copy from another rollback records
        the wrong migration as rolled back;
      * surviving a second run, or the record is what makes a re-run fail.

    EVERY record INSERT is read, not the first. A guarded upsert followed by a bare
    INSERT used to pass, and the bare one is the statement that breaks a re-run.
    """
    body = without_comments(text)
    lowered = body.lower()
    match = re.match(r"^(\d+[A-Za-z]*)", name)
    if not match:
        return ["the file name carries no version, so a rollback record cannot "
                "name it"]
    version = match.group(1)
    table = re.escape(RECORD_TABLE)
    starts = [m.start() for m in
              re.finditer(r"insert\s+into\s+" + table, lowered)]
    if not starts:
        return ["no rollback record: there is no INSERT INTO %s. The registry row "
                "stays after a rollback, so this table is the only place that says "
                "the fix is gone" % RECORD_TABLE]
    # Both checks are scoped to each INSERT and to the guard around it, not to the
    # file. A file that records the wrong version but mentions the right one
    # somewhere else - in a notice, in a string, in another statement - passed a
    # file-wide check, and the version is the one thing the record exists to carry.
    problems = []
    for at in starts:
        end = lowered.find(";", at)
        statement = body[at:] if end < 0 else body[at:end + 1]
        guard = _guard_condition(body, at)
        positive = re.search(_POSITIVE_GUARD % table, guard)
        if positive is None:
            if re.search(_NEGATIVE_GUARD % table, guard):
                problems.append(
                    "the INSERT INTO %s is guarded by to_regclass('%s') IS NULL, so the "
                    "record runs only on a database that has no table - on every database "
                    "after 1038 it never runs, and this check would report the rollback as "
                    "recorded. Make the guard IS NOT NULL"
                    % (RECORD_TABLE, RECORD_TABLE))
            elif "to_regclass" in guard:
                problems.append(
                    "the guard around the INSERT INTO %s tests to_regclass('%s') in a form "
                    "this check cannot read, so whether the record runs on a database that "
                    "has the table cannot be checked" % (RECORD_TABLE, RECORD_TABLE))
            else:
                problems.append(
                    "the INSERT INTO %s is not guarded by to_regclass('%s') IS NOT NULL, so "
                    "the rollback fails on a database that predates the table"
                    % (RECORD_TABLE, RECORD_TABLE))
        if "'%s'" % version not in statement:
            problems.append("the record does not name this file's version '%s', so it "
                            "would record a different migration as rolled back" % version)
        if "on conflict" not in statement.lower():
            problems.append("the record is a bare INSERT, so a second run of this rollback fails on the "
                            "primary key and the rollback is refused by its own record - a rollback that "
                            "cannot be re-run during an incident is worse than an unrecorded one. Make it "
                            "ON CONFLICT (version) DO UPDATE")
    return problems


def drops_record_table(text):
    """Whether this rollback DROPs the record table, which is its own exception.

    The table has to be the OBJECT of the DROP. The first version tested "drop table" and the table
    name separately, anywhere in the file, so a rollback that recorded itself in that table and
    dropped something else was excused from recording itself - 984 and 892 are exactly that file,
    and they were passing --require-record on the strength of the record they had just written.
    A check excused by the thing it is checking is the defect this mode exists to catch.
    """
    body = without_comments(text).lower()
    return re.search(r"drop\s+table\s+(?:if\s+exists\s+)?%s\b" % re.escape(RECORD_TABLE),
                     body) is not None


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


def check(path, out=sys.stdout, require_record=False):
    p = Path(path)
    try:
        text = p.read_text(encoding="utf-8")
    except OSError as exc:
        print("%s: refused: cannot read the file: %s"
              % (p.name, exc.strerror or exc), file=out)
        return 2
    problems = problems_for(p.name, text)
    if require_record:
        # THE SECOND MODE. The default check is the run-time one and must pass for every rollback in the
        # tree, because a rollback refused during an incident is worse than an unrecorded one and the
        # rollbacks written before the table existed carry no record. --require-record is the CI mode: what
        # a new or changed rollback file has to satisfy, so the requirement adopts without breaking the
        # files already there. A file that DROPs the record table is its own exception, and the exception
        # has to be the table as the object of the DROP - a check excused by the thing it is checking is
        # the defect this mode exists to catch.
        if drops_record_table(text):
            print("%s: named exception, it drops the record table and so cannot "
                  "write a record into it" % p.name, file=out)
        else:
            problems = problems + record_problems(p.name, text)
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
    record_cases = [
        ("a rollback with a guarded upsert naming its own version is fine",
         "892_x_rollback.sql",
         "DO $r$ BEGIN IF to_regclass('supabase_migrations.rollback_records') IS NOT "
         "NULL THEN INSERT INTO supabase_migrations.rollback_records (version, reason) "
         "VALUES ('892', 'why') ON CONFLICT (version) DO UPDATE "
         "SET rolled_back_at = now(); END IF; END $r$;\n", 0),
        ("a guarded but bare INSERT is a problem: a second run is refused by its own record",
         "892_x_rollback.sql",
         "DO $r$ BEGIN IF to_regclass('supabase_migrations.rollback_records') IS NOT "
         "NULL THEN INSERT INTO supabase_migrations.rollback_records (version, reason) "
         "VALUES ('892', 'why'); END IF; END $r$;\n", 1),
        ("no record at all is a problem", "892_x_rollback.sql", "DROP TABLE u;\n", 1),
        ("an unguarded record is a problem", "892_x_rollback.sql",
         "INSERT INTO supabase_migrations.rollback_records (version) VALUES ('892') ON CONFLICT (version) DO UPDATE SET rolled_back_at = now();\n", 1),
        ("a record naming another version is a problem", "892_x_rollback.sql",
         "DO $r$ BEGIN IF to_regclass('supabase_migrations.rollback_records') IS NOT "
         "NULL THEN INSERT INTO supabase_migrations.rollback_records (version) VALUES "
         "('984') ON CONFLICT (version) DO UPDATE SET rolled_back_at = now(); END IF; END $r$;\n", 1),
        ("a right version mentioned elsewhere does not cover a wrong one",
         "892_x_rollback.sql",
         "DO $r$ BEGIN IF to_regclass('supabase_migrations.rollback_records') IS NOT "
         "NULL THEN INSERT INTO supabase_migrations.rollback_records (version) VALUES "
         "('984') ON CONFLICT (version) DO UPDATE SET rolled_back_at = now(); END IF; END $r$;\n"
         "-- 892 was rolled back here\n"
         "RAISE NOTICE '892 rolled back';\n", 1),
        ("a guard elsewhere in the file does not guard the INSERT",
         "892_x_rollback.sql",
         "SELECT to_regclass('supabase_migrations.rollback_records');\n"
         "DO $r$ BEGIN INSERT INTO supabase_migrations.rollback_records (version) "
         "VALUES ('892') ON CONFLICT (version) DO UPDATE SET rolled_back_at = now(); END $r$;\n", 1),
        ("a record mentioned only in a comment does not count", "892_x_rollback.sql",
         "-- INSERT INTO supabase_migrations.rollback_records VALUES ('892');\n"
         "DROP TABLE u;\n", 1),
        ("the file that drops the record table is its own exception",
         "1038_x_rollback.sql",
         "DO $r$ BEGIN DROP TABLE supabase_migrations.rollback_records; END $r$;\n", 0),
        # THE POLARITY. `IS NULL` inverts the guard: the record runs only where the table is
        # absent and never on the database that has it, and the check used to ask only that
        # to_regclass() appeared. One token, and the gate that exists to require the record
        # reported the rollback as recorded.
        ("a guard that tests to_regclass IS NULL is reported", "892_x_rollback.sql",
         "DO $r$ BEGIN IF to_regclass('supabase_migrations.rollback_records') IS NULL THEN "
         "INSERT INTO supabase_migrations.rollback_records (version) VALUES ('892') "
         "ON CONFLICT (version) DO UPDATE SET rolled_back_at = now(); END IF; END $r$;\n", 1),
        # EVERY record, not the first. The bare INSERT after a guarded upsert is the statement
        # that breaks a re-run, and the check stopped at the first one it found.
        ("a guarded upsert followed by a bare INSERT is reported", "892_x_rollback.sql",
         "DO $r$ BEGIN IF to_regclass('supabase_migrations.rollback_records') IS NOT NULL THEN "
         "INSERT INTO supabase_migrations.rollback_records (version) VALUES ('892') "
         "ON CONFLICT (version) DO UPDATE SET rolled_back_at = now(); END IF; "
         "INSERT INTO supabase_migrations.rollback_records (version) VALUES ('892'); END $r$;\n", 1),
        # A guard the parser cannot read is refused rather than counted as satisfied.
        ("a guard the parser cannot read is reported", "892_x_rollback.sql",
         "DO $r$ BEGIN IF to_regclass('supabase_migrations.rollback_records') <> 'x' THEN "
         "INSERT INTO supabase_migrations.rollback_records (version) VALUES ('892') "
         "ON CONFLICT (version) DO UPDATE SET rolled_back_at = now(); END IF; END $r$;\n", 1),
        # And the other direction: a record after another statement inside the same THEN branch is
        # still guarded by that IF, which a check reading back to the previous semicolon refused.
        ("a record after a notice inside the same IF is clean", "892_x_rollback.sql",
         "DO $r$ BEGIN IF to_regclass('supabase_migrations.rollback_records') IS NOT NULL THEN "
         "RAISE NOTICE 'recording'; "
         "INSERT INTO supabase_migrations.rollback_records (version) VALUES ('892') "
         "ON CONFLICT (version) DO UPDATE SET rolled_back_at = now(); END IF; END $r$;\n", 0),
        ("mentioning the table and dropping another one is not the exception",
         "892_x_rollback.sql",
         "DO $r$ BEGIN DROP TABLE public._892_revoked; END $r$;\n"
         "-- this rollback does not drop supabase_migrations.rollback_records\n", 1),
    ]
    for label, name, text, expected in record_cases:
        got = len(record_problems(name, text))
        if expected == 0 and drops_record_table(text):
            got = 0
        ok = (got == expected)
        if not ok:
            failures += 1
        print("self-test %s: %s (expected %d problem(s), got %d)"
              % ("ok" if ok else "FAIL", label, expected, got))
    if failures:
        print("self-test: %d of %d cases wrong" % (failures, len(cases)))
        return 1
    print("self-test: %d cases ok" % (len(cases) + len(record_cases)))
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("file", nargs="?")
    parser.add_argument("--require-record", action="store_true",
                        help="also require the rollback to write its own record into "
                             "supabase_migrations.rollback_records. This is the CI mode; it is not the "
                             "run-time check, because the rollbacks written before the table existed would "
                             "all be refused, and a refused rollback during an incident is worse than an "
                             "unrecorded one")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        return self_test()
    if args.file:
        return check(args.file, require_record=args.require_record)
    paths = sorted(ROLLBACK_DIR.glob("*.sql"))
    if not paths:
        print("::error::no rollback files found under %s" % ROLLBACK_DIR)
        return 1
    failed = 0
    for path in paths:
        if check(path, require_record=args.require_record):
            failed += 1
    if failed:
        # A COUNT NAMES WHAT IT COUNTS. The mode changes what is being counted, so the summary line has to
        # say which mode ran: --require-record counts files that carry no record (or defeat the runner),
        # the default counts files that would defeat the runner.
        if args.require_record:
            print("::error::%d of %d rollback files carry no rollback record or would defeat the "
                  "runner's transaction (--require-record)" % (failed, len(paths)))
        else:
            print("::error::%d of %d rollback files would defeat the runner's transaction "
                  "or state a ledger fact they never read" % (failed, len(paths)))
        return 1
    print("%d rollback files checked, none would defeat the runner's transaction and "
          "none states a ledger fact it never read" % len(paths))
    return 0


if __name__ == "__main__":
    sys.exit(main())
