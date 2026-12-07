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


def record_problems(name, text):
    """What a rollback file must carry so that it records that it ran.

    A rollback keeps its migration's registry row, because deleting the row would
    not make the file applicable again and would discard the record that it ran.
    So the registry cannot say a fix is gone, and supabase_migrations.rollback_records
    is the only place that can. The record has to be written by the rollback
    itself: an operator step is the advice this replaces.

    Required, and each requirement is here because of a way it can be wrong:
      * an INSERT into the table, or the rollback is invisible;
      * guarded by to_regclass(), or the rollback fails on a database that
        predates the table, which is every database until 1038 is applied;
      * naming this file's own version, or a copy from another rollback records
        the wrong migration as rolled back.
    """
    body = without_comments(text)
    lowered = body.lower()
    match = re.match(r"^(\d+[A-Za-z]*)", name)
    if not match:
        return ["the file name carries no version, so a rollback record cannot "
                "name it"]
    version = match.group(1)
    at = lowered.find("insert into %s" % RECORD_TABLE)
    if at < 0:
        return ["no rollback record: there is no INSERT INTO %s. The registry row "
                "stays after a rollback, so this table is the only place that says "
                "the fix is gone" % RECORD_TABLE]
    # Both checks are scoped to the INSERT and to the guard around it, not to the
    # file. A file that records the wrong version but mentions the right one
    # somewhere else - in a notice, in a string, in another statement - passed a
    # file-wide check, and the version is the one thing the record exists to carry.
    end = lowered.find(";", at)
    statement = body[at:] if end < 0 else body[at:end + 1]
    # The guard has to be the IF that wraps this INSERT, so it must be in the same
    # statement block: everything after the last semicolon before the INSERT. A
    # to_regclass() in an earlier statement guards nothing.
    before = body[max(0, at - 400):at]
    guard = before[before.rfind(";") + 1:].lower()
    problems = []
    if ("to_regclass('%s')" % RECORD_TABLE not in guard or "then" not in guard):
        problems.append("the INSERT INTO %s is not guarded by to_regclass('%s'), so "
                        "the rollback fails on a database that predates the table"
                        % (RECORD_TABLE, RECORD_TABLE))
    if "'%s'" % version not in statement:
        problems.append("the record does not name this file's version '%s', so it "
                        "would record a different migration as rolled back" % version)
    return problems


def drops_record_table(text):
    """Whether this rollback drops the record table, which is its own exception."""
    return ("drop table" in without_comments(text).lower()
            and RECORD_TABLE in without_comments(text).lower())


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
    text = p.read_text(encoding="utf-8")
    problems = problems_for(p.name, text)
    if require_record:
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
        ("a rollback with a guarded record naming its own version is fine",
         "892_x_rollback.sql",
         "DO $r$ BEGIN IF to_regclass('supabase_migrations.rollback_records') IS NOT "
         "NULL THEN INSERT INTO supabase_migrations.rollback_records (version, reason) "
         "VALUES ('892', 'why'); END IF; END $r$;\n", 0),
        ("no record at all is a problem", "892_x_rollback.sql", "DROP TABLE u;\n", 1),
        ("an unguarded record is a problem", "892_x_rollback.sql",
         "INSERT INTO supabase_migrations.rollback_records (version) VALUES ('892');\n", 1),
        ("a record naming another version is a problem", "892_x_rollback.sql",
         "DO $r$ BEGIN IF to_regclass('supabase_migrations.rollback_records') IS NOT "
         "NULL THEN INSERT INTO supabase_migrations.rollback_records (version) VALUES "
         "('984'); END IF; END $r$;\n", 1),
        ("a right version mentioned elsewhere does not cover a wrong one",
         "892_x_rollback.sql",
         "DO $r$ BEGIN IF to_regclass('supabase_migrations.rollback_records') IS NOT "
         "NULL THEN INSERT INTO supabase_migrations.rollback_records (version) VALUES "
         "('984'); END IF; END $r$;\n-- 892 was rolled back here\n"
         "RAISE NOTICE '892 rolled back';\n", 1),
        ("a guard elsewhere in the file does not guard the INSERT",
         "892_x_rollback.sql",
         "SELECT to_regclass('supabase_migrations.rollback_records');\n"
         "DO $r$ BEGIN INSERT INTO supabase_migrations.rollback_records (version) "
         "VALUES ('892'); END $r$;\n", 1),
        ("a record mentioned only in a comment does not count", "892_x_rollback.sql",
         "-- INSERT INTO supabase_migrations.rollback_records VALUES ('892');\n"
         "DROP TABLE u;\n", 1),
        ("the file that drops the record table is its own exception",
         "1038_x_rollback.sql",
         "DO $r$ BEGIN DROP TABLE supabase_migrations.rollback_records; END $r$;\n", 0),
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
        print("self-test: %d of %d cases wrong" % (failures, len(cases) + len(record_cases)))
        return 1
    print("self-test: %d cases ok" % (len(cases) + len(record_cases)))
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("file", nargs="?")
    parser.add_argument("--require-record", action="store_true",
                        help="also require the rollback to write its own record "
                             "into supabase_migrations.rollback_records. This is "
                             "the CI mode; it is not the run-time check, because "
                             "the 205 rollbacks written before the table existed "
                             "would all be refused and a refused rollback during "
                             "an incident is worse than an unrecorded one")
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
        print("::error::%d of %d rollback files would defeat the runner's transaction"
              % (failed, len(paths)))
        return 1
    print("%d rollback files checked, none would defeat the runner's transaction" % len(paths))
    return 0


if __name__ == "__main__":
    sys.exit(main())
