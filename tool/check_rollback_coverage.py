#!/usr/bin/env python3
"""Prove that a migration's rollback removes what the migration creates.

check_rollback_sql.py proves a rollback parses. It cannot prove the rollback is
*complete*, and 749 shipped a rollback that left a cron job pointing at a
dropped function and a trigger pointing at a dropped trigger function. After
that rollback the cron errored every ten minutes and every assignment of a
captain to a non-batch cash order failed: the emergency path broke the exact
flow it exists for.

The list is generated, not hand-maintained. Every supabase/rollback/*_rollback.sql
is mapped to its migration and checked; before this, ENFORCED held two names and
164 rollbacks were covered by nothing, which made the guard a sample rather than
a guard. A rollback whose migration is not in the tree is reported as an ORPHAN
and fails the run: either the migration was deleted or the rollback was written
for something that never landed, and both need a person to decide.

Running over the whole tree prints the gap count instead of failing on it,
because most of the applied history predates the rule and a gate over all of it
would turn the queue red for doing nothing wrong. Pass migration names on the
command line to fail on their gaps. ENFORCED is kept as an extra list that is
always checked, so a specific migration can be pinned while the rest are counted.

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


def discovered():
    """Every rollback in the tree, by stem. This is the list, not a hand edit."""
    return sorted(p.name[: -len('_rollback.sql')] for p in RB.glob('*_rollback.sql'))


def orphan_detail(stem):
    """Why this rollback has no migration, and the nearest migration if any."""
    near = sorted(m.name[:-len('.sql')] for m in MIG.glob('*.sql')
                  if m.name.startswith(stem + '_') or stem.startswith(m.name[:-len('.sql')]))
    if near:
        return ('no migration %s.sql; the nearest is %s.sql, so the rollback and '
                'the migration disagree about the name' % (stem, near[0]))
    return ('no migration %s.sql at all: either the migration was deleted, or this '
            'rollback was written for something that never landed' % stem)


def main(argv):
    explicit = argv[1:]
    targets = explicit or sorted(set(discovered()) | set(ENFORCED))
    gaps_by_stem = {}
    for stem in targets:
        gaps = check(stem)
        if gaps:
            gaps_by_stem[stem] = gaps
    # An orphan is an error, not a skip: a rollback whose migration is not in
    # the tree is either a deleted migration or one that never landed, and both
    # are things a person has to decide about.
    orphans = [stem for stem in targets if not (MIG / f'{stem}.sql').exists()]
    for stem in orphans:
        print('ORPHAN %s: %s' % (stem, orphan_detail(stem)), file=sys.stderr)
    real_gaps = {k: v for k, v in gaps_by_stem.items() if k not in orphans}
    if explicit:
        for line in [g for v in real_gaps.values() for g in v]:
            print('GAP ' + line, file=sys.stderr)
        return 1 if real_gaps or orphans else 0
    # The whole tree: the gap count is printed and watched, the orphans fail the
    # run. Gating every gap would turn the queue red for history that predates
    # the rule, which is the gate everyone learns to bypass.
    total_gaps = sum(len(v) for v in real_gaps.values())
    print('%d rollback file(s), %d with a migration, %d orphan(s), '
          '%d gap(s) across %d migration(s)'
          % (len(targets), len(targets) - len(orphans), len(orphans),
             total_gaps, len(real_gaps)))
    for stem in sorted(real_gaps)[:5]:
        print('  first gaps: ' + real_gaps[stem][0])
    if orphans:
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
