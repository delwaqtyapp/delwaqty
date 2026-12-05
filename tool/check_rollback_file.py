#!/usr/bin/env python3
"""Refuse to run a rollback file that would defeat the runner's transaction.

`scripts/run_rollback.sh` applies a rollback with psql in one transaction and
ON_ERROR_STOP set. A guard that raises then aborts the whole file, and nothing
commits. Two things in the file itself can undo that, and this is the check that
refuses them before psql connects:

  * a top-level COMMIT or ROLLBACK. It ends the runner's transaction early, so
    every statement after it runs outside one - including the DDL that follows a
    guard. That is the exact defect the runner exists to end, just moved inside
    the file.
  * a top-level BEGIN, for the same reason: psql already opened a transaction,
    and the file's own COMMIT closes that one.

BEGIN_EXCEPTIONS names the files that open their own transaction on purpose.
They are applied by hand, they were written that way, and the runner still gets
them the ON_ERROR_STOP and the ERROR scan; it just cannot be the thing that
wraps them. Every entry carries its reason, and the check refuses any other file
with a top-level BEGIN rather than skipping it quietly.

It also refuses an empty file: a rollback that does nothing reads exactly like a
rollback that worked.
"""

import argparse
import re
import sys
import tempfile
from pathlib import Path

BEGIN_EXCEPTIONS = {
    "449_customer_surface_hardening": (
        "opens BEGIN/COMMIT itself: written 2026-11-26 to be applied by hand as "
        "one unit, and it replays grants captured before the migration, so it is "
        "run alone"
    ),
    "451_owner_surface_followups": (
        "opens BEGIN/COMMIT itself: applied by hand as one unit for the same "
        "reason as 449"
    ),
    "556_public_table_select_revokes": (
        "opens BEGIN/COMMIT itself: the revokes and the snapshot cleanup only "
        "make sense as one unit"
    ),
    "601_admin_money_fixes": (
        "opens BEGIN/COMMIT itself and NOTIFYs PostgREST after the COMMIT, so it "
        "cannot be wrapped"
    ),
}

ENDING = {"commit", "rollback", "end"}
OPENING = {"begin"}
DOLLAR_TAG = re.compile(r"\$([A-Za-z_][A-Za-z0-9_]*)?\$")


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
            j = text.find("*/", i + 2)
            i = n if j == -1 else j + 2
            out.append(" ")
            continue
        if ch == "'":
            i += 1
            while i < n:
                if text[i] == "'":
                    if text.startswith("''", i):
                        i += 2
                        continue
                    i += 1
                    break
                i += 1
            out.append("''")
            continue
        if ch == '"':
            i += 1
            while i < n:
                if text[i] == '"':
                    if text.startswith('""', i):
                        i += 2
                        continue
                    i += 1
                    break
                i += 1
            out.append('""')
            continue
        if ch == "$":
            m = DOLLAR_TAG.match(text, i)
            if m:
                tag = m.group(0)
                j = text.find(tag, m.end())
                i = n if j == -1 else j + len(tag)
                out.append("''")
                continue
        out.append(ch)
        i += 1
    return "".join(out)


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
        ("a plain rollback is fine", "999_x_rollback.sql",
         "ALTER TABLE t ADD COLUMN c int;\nDROP TABLE u;\n", 0),
        ("top-level COMMIT is refused", "999_x_rollback.sql",
         "DO $$ BEGIN RAISE EXCEPTION 'x'; END $$;\nCOMMIT;\nDROP TABLE u;\n", 2),
        ("top-level ROLLBACK is refused", "999_x_rollback.sql",
         "ROLLBACK;\nDROP TABLE u;\n", 2),
        ("top-level END is refused", "999_x_rollback.sql",
         "END;\nDROP TABLE u;\n", 2),
        ("top-level BEGIN is refused", "999_x_rollback.sql",
         "BEGIN;\nDROP TABLE u;\nCOMMIT;\n", 2),
        ("a named exception may open its own transaction", "449_customer_surface_hardening_rollback.sql",
         "BEGIN;\nDROP TABLE u;\nCOMMIT;\n", 0),
        ("a COMMIT inside a DO block is not top level", "999_x_rollback.sql",
         "DO $$ BEGIN EXECUTE 'COMMIT;'; END $$;\n", 0),
        ("a COMMIT in a comment is not top level", "999_x_rollback.sql",
         "-- COMMIT;\nDROP TABLE u;\n", 0),
        ("a COMMIT in a string is not top level", "999_x_rollback.sql",
         "SELECT 'COMMIT;';\n", 0),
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
        return self_test()
    if not args.file:
        parser.error("a rollback file is required")
    return check(args.file)


if __name__ == "__main__":
    sys.exit(main())
