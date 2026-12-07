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

The other direction is checked too, because the guards above and the coverage
checker between them could not see it. A migration states in its header which
rollback undoes it, as `-- ROLLBACK: supabase/rollback/....sql`, and nothing read
that claim: a header naming a file that does not exist went green, because this
checker never opens a migration and the coverage checker keys by migration
number rather than by the path the header claims. So a rename that moved the
rollback file and left the header behind was invisible until the incident.

What each direction costs is not the same, so they do not all fail the same way.
A migration naming a rollback that is not there is refused: that file is what
someone reaches for at 3am, and finding nothing is worse than finding a file
they have to read. A rollback file whose number names no migration is refused
too, because it is the residue of a rename or a delete, and either the migration
now points somewhere else, which is refused above, or the tree cannot answer
what undoes that number at all; it is zero today, so the rule costs nothing
until the first one appears, and then it forces a decision rather than leaving
debris that looks like coverage. A rollback file that a migration with the same
number simply does not name is a note, not a refusal: 201 migrations are in that
state today, the header is a convention still spreading, and refusing them would
refuse the tree for its history rather than for a defect. Its count is printed
on every run, so it can be seen to fall.

With no argument it checks every file under `supabase/rollback`, which is how CI
runs it. Until that was added, CI only ever ran `--self-test`: the scanner was
proven and no file in this repository was ever read by it, so a rollback with a
top-level BEGIN went green and the runner refused it at apply time instead.
"""

import argparse
import re
import sys
import tempfile
from collections import Counter
from pathlib import Path

BEGIN_EXCEPTIONS = {}
ROLLBACK_DIR = Path(__file__).resolve().parent.parent / "supabase" / "rollback"
MIGRATIONS_DIR = Path(__file__).resolve().parent.parent / "supabase" / "migrations"
ROLLBACK_CLAIM = re.compile(r"^--\s*ROLLBACK:\s*(\S+)\s*$", re.M)
LEADING_NUMBER = re.compile(r"^(\d+)")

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


def header_block(text):
    """The leading comment block, which is where a migration states its rollback.

    Only the block above the first statement counts. A `-- ROLLBACK:` line in a
    body comment is prose about something else, and reading it as a claim would
    refuse a file over a sentence.
    """
    kept = []
    for line in text.splitlines():
        if line.strip().startswith("--") or not line.strip():
            kept.append(line)
        else:
            break
    return "\n".join(kept)


def claimed_rollbacks(migrations_dir):
    """Map each migration file name to the rollback path its header claims."""
    claims = {}
    for path in sorted(Path(migrations_dir).glob("*.sql")):
        text = path.read_text(encoding="utf-8", errors="replace")
        match = ROLLBACK_CLAIM.search(header_block(text))
        if match:
            claims[path.name] = match.group(1)
    return claims


def header_report(migrations_dir=MIGRATIONS_DIR, rollback_dir=ROLLBACK_DIR,
                  out=sys.stdout):
    """Follow every claim a header makes about its rollback, and count both ways.

    The module docstring says which direction is refused and which is a note.
    """
    migrations = sorted(Path(migrations_dir).glob("*.sql"))
    rollbacks = sorted(Path(rollback_dir).glob("*.sql"))
    root = Path(migrations_dir).resolve().parent.parent
    claims = claimed_rollbacks(migrations_dir)
    problems = []
    missing = 0
    shared = 0
    unowned = 0

    for name, claim in sorted(claims.items()):
        if not (root / claim).is_file():
            missing += 1
            problems.append(
                "%s: its header names %s as its rollback, and that file does not "
                "exist. A rename that moves the rollback file has to move the "
                "header with it" % (name, claim))

    named = Counter(Path(claim).name for claim in claims.values())
    for rollback, how_many in sorted(named.items()):
        if how_many > 1:
            shared += 1
            problems.append(
                "%s is named as the rollback by %d migrations. Undoing one would "
                "undo the others, so one of them is naming the wrong file"
                % (rollback, how_many))

    numbers = set()
    for path in migrations:
        match = LEADING_NUMBER.match(path.name)
        if match:
            numbers.add(match.group(1))
    for path in rollbacks:
        match = LEADING_NUMBER.match(path.name)
        if match and match.group(1) not in numbers:
            unowned += 1
            problems.append(
                "%s: its number names no migration, so nothing in the tree says "
                "what it undoes. Delete it with the migration it belonged to, or "
                "move it out of supabase/rollback" % path.name)

    unnamed = sum(1 for path in rollbacks if path.name not in named)

    if migrations and not claims:
        problems.append(
            "no migration states which rollback undoes it, so this direction "
            "proved nothing. If the header is being retired, remove this check in "
            "a commit that says why")

    for problem in problems:
        print("::error::%s" % problem, file=out)
    print("%d migrations scanned, %d state their rollback, %d name a file that is "
          "missing, %d rollback files, %d name a number with no migration, %d are "
          "named by no migration (a note, not a failure)"
          % (len(migrations), len(claims), missing, len(rollbacks), unowned,
             unnamed), file=out)
    return problems


def header_self_test():
    baseline = {
        "1001_base.sql": "-- 1001: base\n-- ROLLBACK: supabase/rollback/"
                         "1001_base_rollback.sql\nSELECT 1;\n"
    }
    baseline_rb = ["1001_base_rollback.sql"]
    cases = [
        ("a header that names an existing rollback is fine",
         baseline, baseline_rb, 0),
        ("a header naming a rollback that is not there is refused",
         dict(baseline, **{"1005_x.sql": "-- ROLLBACK: supabase/rollback/"
                                          "1005_no_reject_rollback.sql\n"}),
         baseline_rb + ["1005_x_rollback.sql"], 1),
        ("two migrations naming one rollback are refused",
         dict(baseline, **{"1005_x.sql": "-- ROLLBACK: supabase/rollback/shared_rollback.sql\n",
                           "1006_y.sql": "-- ROLLBACK: supabase/rollback/shared_rollback.sql\n"}),
         baseline_rb + ["shared_rollback.sql"], 1),
        ("a rollback whose number names no migration is refused",
         baseline, baseline_rb + ["999_gone_rollback.sql"], 1),
        ("a rollback a same-numbered migration does not name is a note, not a refusal",
         dict(baseline, **{"1005_x.sql": "SELECT 1;\n"}),
         baseline_rb + ["1005_x_rollback.sql"], 0),
        ("no migration stating a rollback is refused: the check proved nothing",
         {"1005_x.sql": "SELECT 1;\n"}, [], 1),
        ("a ROLLBACK line below the first statement is not a claim",
         dict(baseline, **{"1005_x.sql": "SELECT 1;\n-- ROLLBACK: supabase/rollback/"
                                          "gone_rollback.sql\n"}),
         baseline_rb + ["1005_x_rollback.sql"], 0),
    ]
    failures = 0
    for label, migrations, rollbacks, expected in cases:
        with tempfile.TemporaryDirectory() as tmp:
            mig = Path(tmp) / "supabase" / "migrations"
            rb = Path(tmp) / "supabase" / "rollback"
            mig.mkdir(parents=True)
            rb.mkdir(parents=True)
            for name, text in migrations.items():
                (mig / name).write_text(text, encoding="utf-8")
            for name in rollbacks:
                (rb / name).write_text("DROP TABLE u;\n", encoding="utf-8")
            got = len(header_report(mig, rb, out=open("/dev/null", "w")))
        if got != expected:
            failures += 1
        print("header self-test %s: %s (expected %d, got %d)"
              % ("ok" if got == expected else "FAIL", label, expected, got))
    if failures:
        print("header self-test: %d of %d cases wrong" % (failures, len(cases)))
        return 1
    print("header self-test: %d cases ok" % len(cases))
    return 0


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
        failed = self_test()
        failed += header_self_test()
        return 1 if failed else 0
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
    if header_report(out=sys.stdout):
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
