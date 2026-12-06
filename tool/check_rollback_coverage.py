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

What opt-in must never mean is silent. Every migration not on ENFORCED is printed
as UNCHECKED, by name, with the reason, so a green run says what it did not look
at instead of implying it looked at everything. A check whose name promises
coverage and whose body covers four files is the same defect as a required check
satisfied by its own absence: the number is green and the world is unmeasured.

The rule to hold when writing any guard here, and the reason the UNCHECKED list
exists: a guard that depends on a function returning NULL to fail is a guard that
can stop failing without anyone noticing. Test the thing you mean to test, and if
you cannot test it, say so in the output rather than counting it as verified.

#867 replaces this opt-in list with automatic enforcement over every migration
that ships a rollback. Once it lands, the entries here are duplicates: delete
945's entry with the rest rather than keeping it as a second source of truth.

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
    '749_settlement_fix',
    '854_captain_open_obligations',
    '887_admin_review_withdrawal_region',
    '945_pos_sale_idempotent_race_lock',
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
        elif sql[i] == "'":
            j = i + 1
            while j < n:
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
                # The body is kept, but its comments are stripped first: a
                # function name that appears only in a -- comment inside a DO
                # block is not coverage. Without this, a rollback whose whole
                # body is a commented-out name passed the gate.
                out.append(tag + strip_comments(sql[i + len(tag):j]) + tag)
                i = j + len(tag)
        else:
            out.append(sql[i])
            i += 1
    return ''.join(out)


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


SHARED = re.compile(r'^(\d+)_(\d+)_.*_rollback\.sql$')


def shared_rollback(stem: str):
    """The rollback that covers this migration by a numeric range, if one does.

    505_geo_boundaries_villages_01 is covered by 505_512_geo_boundaries_villages_rollback.sql.
    A lookup that only tries the exact stem calls that file missing, and "no rollback
    exists" is a different fact from "a shared rollback exists". Try both before
    concluding absence: an empty lookup is a claim, not a finding.
    """
    m = re.match(r'^(\d+)_', stem)
    if not m:
        return None
    number = int(m.group(1))
    for path in sorted(RB.glob('*_rollback.sql')):
        sm = SHARED.match(path.name)
        if sm and int(sm.group(1)) <= number <= int(sm.group(2)):
            return path.name
    return None


def unchecked(stem: str) -> str:
    """Why this migration is not enforced, in words rather than by omission."""
    if (RB / f'{stem}_rollback.sql').exists():
        return 'a rollback ships, but this migration is not on ENFORCED'
    shared = shared_rollback(stem)
    if shared:
        return f'its rollback is the shared file {shared}, and this migration is not on ENFORCED'
    return 'no rollback file in supabase/rollback, so there is nothing to prove complete'


def main(argv):
    targets = argv[1:] or ENFORCED
    failures = []
    for stem in targets:
        gaps = check(stem)
        if gaps:
            failures.extend(gaps)
        else:
            print(f'{stem}: rollback covers every created object')
    if not argv[1:]:
        enforced = set(ENFORCED)
        for path in sorted(MIG.glob('*.sql')):
            if path.stem in enforced:
                continue
            print(f'UNCHECKED {path.stem}: {unchecked(path.stem)}')
    for line in failures:
        print('GAP ' + line, file=sys.stderr)
    return 1 if failures else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
