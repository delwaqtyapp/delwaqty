#!/usr/bin/env python3
"""Prove that a migration's rollback removes what the migration creates.

check_rollback_sql.py proves a rollback parses. It cannot prove the rollback is
*complete*, and 749 shipped a rollback that left a cron job pointing at a
dropped function and a trigger pointing at a dropped trigger function. After
that rollback the cron errored every ten minutes and every assignment of a
captain to a non-batch cash order failed: the emergency path broke the exact
flow it exists for.

The check is opt-in per migration through ENFORCED, because most of the applied
history predates the rule and a gate over all of it would block every DB
change. Add a migration here when its rollback is written, and this keeps it
honest from then on.

What is compared, per migration:
  - every function it creates (CREATE [OR REPLACE] FUNCTION public.x)
  - every trigger it creates (CREATE TRIGGER t)
  - every table it creates (CREATE TABLE [IF NOT EXISTS] public.t)
  - every cron job it schedules (cron.schedule('name', ...))
Each name must appear in the rollback outside comments. Columns added to
pre-existing tables are deliberately not compared: their rollback is a DROP
COLUMN in a table that stays, and the noise from inherited defaults would hide
the real gaps.

Usage:
    python3 tool/check_rollback_coverage.py [migration...]
Exit 1 on the first migration with a gap.
"""

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MIG = ROOT / 'supabase' / 'migrations'
RB = ROOT / 'supabase' / 'rollback'

# Migrations whose rollback must be complete. Extend as rollbacks are written.
ENFORCED = [
    # 749's line arrives with #611, which carries the same tool; the list is a
    # union, so whichever lands second keeps both entries.
    '784_topup_queue_and_expiry',
    '802_topup_reference_lifecycle',
]

CREATE_FN = re.compile(r'CREATE\s+(?:OR\s+REPLACE\s+)?FUNCTION\s+public\.([a-z0-9_]+)', re.I)
CREATE_TRG = re.compile(r'CREATE\s+TRIGGER\s+([a-z0-9_]+)[\s\S]{0,600}?\bON\s+public\.([a-z0-9_]+)', re.I)
CREATE_TBL = re.compile(r'CREATE\s+TABLE\s+(?:IF\s+NOT\s+EXISTS\s+)?public\.([a-z0-9_]+)', re.I)
CREATE_CRON = re.compile(r"cron\.schedule\(\s*'([a-z0-9_-]+)'", re.I)
UNSCHEDULE = re.compile(r"cron\.unschedule\(\s*'([a-z0-9_-]+)'", re.I)


def strip_comments(sql: str) -> str:
    """Remove -- and /* */ comments, keeping dollar-quoted bodies intact."""
    out = []
    i, n = 0, len(sql)
    while i < n:
        if sql.startswith('--', i):
            j = sql.find('\n', i)
            i = n if j < 0 else j
        elif sql.startswith('/*', i):
            j = sql.find('*/', i + 2)
            i = n if j < 0 else j + 2
        elif sql[i] == '"':
            # A quoted identifier can hold -- or /* */ or an apostrophe, so it
            # has to be consumed as a unit or the comment stripping goes wrong.
            j = i + 1
            while j < n:
                if sql[j] == '"' and j + 1 < n and sql[j + 1] == '"':
                    j += 2
                    continue
                if sql[j] == '"':
                    break
                j += 1
            out.append(sql[i:j + 1])
            i = j + 1
        elif sql[i] == "'":
            # E'...' strings use backslash escapes; a plain '...' does not
            # (standard_conforming_strings is on). Getting this wrong ends the
            # string early and swallows the -- of the next real comment.
            esc = (i > 0 and sql[i - 1] in 'eE'
                   and (i < 2 or not (sql[i - 2].isalnum() or sql[i - 2] == '_')))
            j = i + 1
            while j < n:
                if esc and sql[j] == '\\':
                    j += 2
                    continue
                if sql[j] == "'" and j + 1 < n and sql[j + 1] == "'":
                    j += 2
                    continue
                if sql[j] == "'":
                    break
                j += 1
            out.append(sql[i:j + 1])
            i = j + 1
        elif sql[i] == '$':
            m = re.match(r'\$[A-Za-z_0-9]*\$', sql[i:])
            if not m:
                out.append(sql[i])
                i += 1
                continue
            tag = m.group(0)
            j = sql.find(tag, i + len(tag))
            if j < 0:
                out.append(sql[i:])
                i = n
            else:
                # Recurse into the body: a rollback's unschedule usually sits
                # inside a DO block, and a commented-out one there would
                # otherwise still count as coverage.
                body = strip_comments(sql[i + len(tag):j])
                out.append(tag + body + tag)
                i = j + len(tag)
        else:
            out.append(sql[i])
            i += 1
    return ''.join(out)


def selftest() -> None:
    """The gate must fail on a commented-out statement inside a DO body."""
    commented = """DO $do$
BEGIN
  -- PERFORM cron.unschedule('job-x');
END $do$;"""
    if 'job-x' in strip_comments(commented):
        raise SystemExit('selftest: a commented-out unschedule still counts as coverage')
    real = """DO $do$
BEGIN
  PERFORM cron.unschedule('job-x');
END $do$;"""
    if 'job-x' not in strip_comments(real):
        raise SystemExit('selftest: a real unschedule inside a DO body was not seen')
    plain = "SELECT 1; -- cron.unschedule('job-x')"
    if 'job-x' in strip_comments(plain):
        raise SystemExit('selftest: a line comment was not stripped')
    # An apostrophe inside a double-quoted identifier must not open a string:
    # if it does, the string swallows the -- of the next line and a
    # commented-out unschedule is read as code.
    quoted_ident = 'SELECT set_config("x' + chr(39) + '", ' + chr(39) + 'v' + chr(39) + ', true);\n' \
                   "  -- PERFORM cron.unschedule('job-q');"
    if 'job-q' in strip_comments(quoted_ident):
        raise SystemExit('selftest: a double-quoted identifier swallowed a line comment')
    # Same for an escaped quote in an E-string.
    e_string = "SELECT E'it\\'s';\n  -- PERFORM cron.unschedule('job-e');"
    if 'job-e' in strip_comments(e_string):
        raise SystemExit('selftest: an E-string escape swallowed a line comment')


def check(stem: str) -> list:
    mig_path = MIG / f'{stem}.sql'
    rb_path = RB / f'{stem}_rollback.sql'
    if not mig_path.exists():
        return [f'{stem}: migration file is missing']
    if not rb_path.exists():
        return [f'{stem}: no rollback file at {rb_path.relative_to(ROOT)}']
    mig = strip_comments(mig_path.read_text())
    rb = strip_comments(rb_path.read_text())
    gaps = []
    tables = set(CREATE_TBL.findall(mig))
    for name in sorted(set(CREATE_FN.findall(mig))):
        if not re.search(r'\b' + re.escape(name) + r'\b', rb):
            gaps.append(f'{stem}: function {name} is created and never removed or restored')
    for name, table in sorted(set(CREATE_TRG.findall(mig))):
        # A trigger on a table the rollback drops disappears with the table.
        if re.search(r'\b' + re.escape(name) + r'\b', rb):
            continue
        if table in tables and re.search(r'\b' + re.escape(table) + r'\b', rb):
            continue
        gaps.append(f'{stem}: trigger {name} on {table} is created and never dropped, and its table survives')
    for name in sorted(tables):
        if not re.search(r'\b' + re.escape(name) + r'\b', rb):
            gaps.append(f'{stem}: table {name} is created and never dropped')
    for job in sorted(set(CREATE_CRON.findall(mig))):
        if job not in set(UNSCHEDULE.findall(rb)):
            gaps.append(f'{stem}: cron job {job} is scheduled and never unscheduled')
    return gaps


def main(argv):
    selftest()
    targets = argv[1:] or ENFORCED
    failures = []
    for stem in targets:
        gaps = check(stem)
        if gaps:
            failures.extend(gaps)
        else:
            print(f'{stem}: rollback covers every created object')
    for line in failures:
        print('GAP ' + line, file=sys.stderr)
    return 1 if failures else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
