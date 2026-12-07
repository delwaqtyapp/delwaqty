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
  * a statement that removes rows from the migration ledger. That row records
    that the version ran, and when an apply's outcome is unknown it is the only
    evidence of whether the work landed. Deleting it never made the file
    applicable again either - the applier refuses a version at or below the
    high-water - so the row stays, a change that has to go back on goes forward
    as a new migration numbered above the high-water, and the rollback is
    recorded in supabase_migrations.rollback_records. Prose is not a statement:
    the same words in a comment, or in a quoted notice that tells an operator
    what to run, pass this check.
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

With no argument it checks every file under `supabase/rollback`, which is how CI
runs it. Until that was added, CI only ever ran `--self-test`: the scanner was
proven and no file in this repository was ever read by it, so a rollback with a
top-level BEGIN went green and the runner refused it at apply time instead.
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
    """A skipped segment's replacement: one space and its line breaks.

    The line breaks are kept so that a line-oriented scan - the meta-command
    check - still sees the same lines PostgreSQL does. The space is kept
    because PostgreSQL reads a comment, a string and a quoted identifier as
    whitespace: `DELETE/*x*/FROM` is DELETE FROM to the server, and blanking it
    to "" glued the two words into DELETEFROM, which no pattern matches. The
    same space is what stops `del/*x*/ete` from becoming `delete`: that is a
    syntax error to PostgreSQL, and refusing it would be a false refusal.
    One character, both directions, and the pair below tests both.
    """
    if not segment:
        return ""
    return " " + "\n" * segment.count("\n")


def _lex(text, keep_literals=False, keep_dollar_bodies=False):
    """Walk SQL once, blanking what is not code and collecting literals.

    This is the only lexer in this file. It used to have a twin - strip_sql
    below is the wrapper now - and the twin was the weaker copy: it knew about
    comments and single quotes and nothing about quoted identifiers or
    dollar-quoted bodies, and every construct that could hide a DELETE was a
    construct the twin did not understand. Two scanners that must agree with
    PostgreSQL about the same text disagree eventually; one scanner cannot.

    Blanked means replaced by one space and the segment's line breaks, which is
    what PostgreSQL reads it as. Literals are collected as (prefix, content),
    where prefix is the blanked text before the opening quote, so a caller can
    see the word in front of the literal.

    keep_dollar_bodies exists because the two callers want opposite things from
    a DO block and both are right: a COMMIT inside one is not a top-level
    COMMIT, so the keyword scan must not see it; a DELETE inside one is still
    the file doing it, so the ledger scan must. That is a flag on one lexer, not
    a second lexer.
    """
    out = []
    literals = []
    tags = []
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
            body = text[start:i]
            content = body[2:-1] if escape_string else body[1:-1]
            literals.append(("".join(out), content))
            out.append(content if keep_literals else _blanked(body))
            continue
        if ch == '"':
            # A quoted identifier is one name, and it may contain an apostrophe.
            # Read as a string, that apostrophe opens a literal that swallows
            # every statement after it - a DELETE included.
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
            previous = text[i - 1] if i else ""
            if previous and (previous.isalnum() or previous in "_$"):
                out.append(ch)
                i += 1
                continue
            if tags and text.startswith(tags[-1], i):
                closing = tags.pop()
                out.append(_blanked(closing))
                i += len(closing)
                continue
            m = DOLLAR_TAG.match(text, i)
            if m:
                tag = m.group(0)
                if keep_dollar_bodies:
                    out.append(_blanked(tag))
                    i = m.end()
                    tags.append(tag)
                    continue
                j = text.find(tag, m.end())
                end = n if j == -1 else j + len(tag)
                out.append(_blanked(text[i:end]))
                i = end
                continue
        out.append(ch)
        i += 1
    return "".join(out), literals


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


def strip_sql(text):
    """Blank everything that is not a top-level keyword."""
    return _lex(text)[0]


def _walk_strings(text, keep_literals):
    """(blanked, literals) with dollar-quoted bodies walked, not skipped.

    A statement inside a DO block's body is still this file running it, so the
    ledger scan reads the body; the keyword scan above does not.
    """
    return _lex(text, keep_literals, keep_dollar_bodies=True)


def without_comments_and_strings(text):
    """Blank comments and single-quoted literals, keeping dollar-quoted bodies.

    A quoted literal is prose: a RAISE NOTICE that spells out a statement is
    telling a person what to run, not running it. Prose is not what this guard
    refuses. What it refuses is the file doing it, and a statement inside a DO
    block's body is still the file doing it - unless the body hands it to
    EXECUTE as a literal, which dynamic_ledger_writes() reads separately.
    """
    return _walk_strings(text, keep_literals=False)[0]


EXECUTE_BEFORE = re.compile(
    r"\bexecute\s*(?:immediate\s*)?[eE]?$", re.IGNORECASE)


def dynamic_ledger_writes(text):
    """The ledger writes this file hands to EXECUTE as a quoted literal.

    EXECUTE 'DELETE FROM ...' is the file doing it through one layer of
    indirection, and the literal is SQL: it is lexed by the same rules as the
    file, because a comment inside it is whitespace to PostgreSQL too.
    Not covered: a statement built at run time from parts, such as
    EXECUTE format('DELETE FROM %I.%I', a, b), where the literal does not
    contain the table's name.
    """
    hits = []
    for prefix, content in _walk_strings(text, keep_literals=True)[1]:
        if not EXECUTE_BEFORE.search(prefix.rstrip()):
            continue
        hits.extend(_ledger_hits(_lex(content)[0]))
    return hits


LEDGER_WRITES = re.compile(
    r'\b(delete\s+from|truncate(?:\s+table)?)\s+'
    r'(?:([A-Za-z_][\w$]*|"[^"]+")\s*\.\s*)?'
    r'([A-Za-z_][\w$]*|"[^"]+")',
    re.IGNORECASE)


DELETE_WRITES = re.compile(
    r'\bdelete\s+from\s+'
    r'(?:([A-Za-z_][\w$]*|"[^"]+")\s*\.\s*)?'
    r'([A-Za-z_][\w$]*|"[^"]+")',
    re.IGNORECASE)

# The delete form, under the name the rest of the file already uses.
LEDGER_WRITES = DELETE_WRITES

TRUNCATE_WRITES = re.compile(r'\btruncate\b(?:\s+table\b)?', re.IGNORECASE)
TRUNCATE_TARGET = re.compile(
    r'\s*(?:([A-Za-z_][\w$]*|"[^"]+")\s*\.\s*)?([A-Za-z_][\w$]*|"[^"]+")',
    re.IGNORECASE)


def _name(schema, table):
    return "%s.%s" % (
        (schema or "supabase_migrations").strip().strip('"').lower(),
        table.strip('"').lower())


def _is_ledger(schema, table):
    schema = (schema or "").strip().strip('"').lower()
    return table.strip('"').lower() == "schema_migrations" and schema in (
        "", "supabase_migrations")


def _truncate_hits(text):
    """Every TRUNCATE target, not only the first.

    TRUNCATE a, supabase_migrations.schema_migrations is one statement with two
    targets. A pattern that captures a single target sees `a`, finds nothing,
    and the ledger goes with it.
    """
    hits = []
    for head in TRUNCATE_WRITES.finditer(text):
        rest = text[head.end():].split(";", 1)[0]
        for part in rest.split(","):
            match = TRUNCATE_TARGET.match(part)
            if match and _is_ledger(match.group(1), match.group(2)):
                hits.append("TRUNCATE " + _name(match.group(1), match.group(2)))
    return hits


def _ledger_hits(text):
    """The ledger writes visible in already-blanked SQL text."""
    hits = []
    for match in DELETE_WRITES.finditer(text):
        if _is_ledger(match.group(1), match.group(2)):
            hits.append("DELETE " + _name(match.group(1), match.group(2)))
    hits.extend(_truncate_hits(text))
    return hits


def ledger_writes(text):
    """The statements in this file that remove rows from the migration ledger.

    A rollback that deletes its own registry row destroys the record that the
    version ran, and when an apply's outcome is unknown that row is the only
    evidence of whether the work landed. The applier also refuses a file at or
    below the high-water, so the deletion never made the file applicable again -
    it only removed the record. Reported as a statement, not as prose.
    """
    hits = _ledger_hits(without_comments_and_strings(text))
    hits.extend(dynamic_ledger_writes(text))
    return hits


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
    for statement in sorted(set(ledger_writes(text))):
        problems.append(
            "it contains %s, which removes rows from the migration ledger. The "
            "row is the record that this version ran, and it is the only evidence "
            "of whether the work landed when an apply's outcome is unknown. The "
            "row stays; a change that has to go back on is re-applied forward as a "
            "new migration numbered above the high-water, and the rollback is "
            "recorded in supabase_migrations.rollback_records"
            % statement
        )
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
    text = p.read_text(encoding="utf-8")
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
        # ---- lexer pairs, one per construct that could hide a ledger write.
        # Both halves of each pair are the test: a lexer loosened enough to
        # pass the second case lets the first through, and one tightened enough
        # to catch the first by matching raw text refuses the third.
        ("pair: a comment between DELETE and FROM is whitespace",
         "999_x_rollback.sql",
         "delete/*x*/from supabase_migrations.schema_migrations;\n", 2),
        ("pair: a comment inside a word does not make a keyword",
         "999_x_rollback.sql",
         "SELECT del/*x*/ete FROM t;\n", 0),
        ("pair: EXECUTE of an E-string is dynamic SQL too",
         "999_x_rollback.sql",
         "DO $$ BEGIN EXECUTE E'delete from supabase_migrations.schema_migrations'; END $$;\n", 2),
        ("pair: EXECUTE of a harmless E-string is fine",
         "999_x_rollback.sql",
         "DO $$ BEGIN EXECUTE E'select 1'; END $$;\n", 0),
        ("pair: an apostrophe in an identifier does not swallow the DELETE",
         "999_x_rollback.sql",
         'ALTER TABLE "it\'s" ADD COLUMN x int;\n'
         "DELETE FROM supabase_migrations.schema_migrations;\n", 2),
        ("pair: an identifier containing an apostrophe is not a string",
         "999_x_rollback.sql",
         'ALTER TABLE "it\'s" ADD COLUMN x int;\n', 0),
        ("pair: TRUNCATE with the ledger as a later target",
         "999_x_rollback.sql",
         "TRUNCATE TABLE public.orders, supabase_migrations.schema_migrations;\n", 2),
        ("pair: TRUNCATE of two ordinary tables",
         "999_x_rollback.sql",
         "TRUNCATE TABLE public.orders, public.items;\n", 0),
        ("pair: a comment inside dynamic SQL is whitespace there too",
         "999_x_rollback.sql",
         "DO $$ BEGIN EXECUTE 'delete /*x*/ from supabase_migrations.schema_migrations'; END $$;\n", 2),
        ("pair: dynamic SQL that touches nothing is fine",
         "999_x_rollback.sql",
         "DO $$ BEGIN EXECUTE 'select 1 /* x */'; END $$;\n", 0),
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
        # The registry row is not a rollback's to remove. This guard exists
        # because three places told an operator to delete it and no checker
        # could see an instruction as opposed to a structure.
        ("deleting the version row is refused", "999_x_rollback.sql",
         "DELETE FROM supabase_migrations.schema_migrations WHERE version = '999';\n", 2),
        ("deleting the version row without a schema is refused", "999_x_rollback.sql",
         "DROP TABLE u;\ndelete from schema_migrations where version = '999';\n", 2),
        ("truncating the ledger is refused", "999_x_rollback.sql",
         "TRUNCATE supabase_migrations.schema_migrations;\n", 2),
        ("a delete inside a DO block body is a statement too", "999_x_rollback.sql",
         "DO $b$ BEGIN EXECUTE 'DELETE FROM supabase_migrations.schema_migrations'; END $b$;\n", 2),
        ("the same words in a comment are prose, not a statement",
         "999_x_rollback.sql",
         "-- never run DELETE FROM supabase_migrations.schema_migrations here\n"
         "DROP TABLE u;\n", 0),
        ("the same words in a block comment are prose", "999_x_rollback.sql",
         "/* TRUNCATE supabase_migrations.schema_migrations; */\nDROP TABLE u;\n", 0),
        ("deleting from another table is not the ledger", "999_x_rollback.sql",
         "DELETE FROM public.pos_stock_moves WHERE sale_id = 1;\n", 0),
        ("the same statement inside a quoted notice is prose, not a statement",
         "984_cashier_returns_gap_restore_rollback.sql",
         "DO $b$ BEGIN RAISE NOTICE 'it did NOT touch supabase_migrations."
         "schema_migrations. Remove it: DELETE FROM supabase_migrations."
         "schema_migrations WHERE version = ''984'';'; END $b$;\n", 0),
        ("a statement handed to EXECUTE is the file doing it", "999_x_rollback.sql",
         "DO $b$ BEGIN EXECUTE 'TRUNCATE supabase_migrations.schema_migrations'; END $b$;\n", 2),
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
    if failures:
        print("self-test: %d of %d cases wrong" % (failures, len(cases)))
        return 1
    print("self-test: %d cases ok" % len(cases))
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("file", nargs="?")
    parser.add_argument("--self-test", action="store_true")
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
        print("::error::%d of %d rollback files would defeat the runner's transaction"
              % (failed, len(paths)))
        return 1
    print("%d rollback files checked, none would defeat the runner's transaction" % len(paths))
    return 0


if __name__ == "__main__":
    sys.exit(main())
