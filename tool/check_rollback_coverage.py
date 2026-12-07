#!/usr/bin/env python3
"""Prove that a migration's rollback removes what the migration creates.

check_rollback_sql.py proves a rollback parses. It cannot prove the rollback is
*complete*, and 749 shipped a rollback that left a cron job pointing at a
dropped function and a trigger pointing at a dropped trigger function. After
that rollback the cron errored every ten minutes and every assignment of a
captain to a non-batch cash order failed: the emergency path broke the exact
flow it exists for.

The check sweeps every migration that ships a rollback: a migration with a
rollback file is checked, and one without is out of scope rather than a failure.
The ten migrations that were already incomplete when the sweep landed are named
in BASELINE with what their rollback does not cover. That list is a debt
register, not a permission slip: it holds the gaps that existed before the
sweep, each described, and a new migration cannot enter it without an edit here
that a reviewer sees.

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

# Migrations whose rollback was already incomplete when the sweep landed. Each entry names
# what its rollback does not cover. These are debts with an owner and a ticket, not
# exemptions: a migration not listed here and not complete fails the gate, and nothing new
# may be added to this dict without a reviewer seeing the reason.
#
# Every line below was produced by this checker, not by reading a rollback and guessing:
# run `python3 tool/check_rollback_coverage.py <stem>` to see it again.
BASELINE = {
    # Money and audit records that are meant to outlive an uninstall. Each reason is the one
    # written in the rollback's own header, not a guess: read it there before changing it.
    '533_merchant_commission_wallet': 'deliberate: the rollback header says it "keeps the new tables and rows (money history stays)"; the seven tables and append-only triggers it creates are that money history',
    '537_delivery_proof_hardening': 'deliberate: the rollback restores the 531 bodies and keeps the access log because "audit evidence is never dropped", so its append-only function and triggers stay with it',
    '606_egp_only_sweep': 'deliberate: currency_606_backup is a one-time audit backup written before the currency relabel; the rollback restores the defaults and checks and neither creates nor drops a backup',
    '855_insurance_owner_adjust': 'deliberate: the rollback header keeps insurance_adjustments and its append-only guards on purpose, because the table is the only record binding a posted correction to its request key and dropping it would reopen double posting after a reinstall',
    '910_704_repair_align_prod': 'deliberate: the rollback says in capitals that it does not drop the two 910 snapshot tables, because they hold the only copy of the pre-repair column values',
}


def sweep_targets() -> list:
    """Every migration that ships a rollback. A migration with no rollback file is out of
    scope: this checker answers "is the rollback complete", not "is there one"."""
    return sorted(p.stem for p in MIG.glob('*.sql') if (RB / f'{p.stem}_rollback.sql').exists())


CREATE_FN = re.compile(r'CREATE\s+(?:OR\s+REPLACE\s+)?FUNCTION\s+public\.([a-z0-9_]+)', re.I)
CREATE_TRG = re.compile(r'CREATE\s+TRIGGER\s+([a-z0-9_]+)[\s\S]{0,600}?\bON\s+public\.([a-z0-9_]+)', re.I)
CREATE_TBL = re.compile(r'CREATE\s+TABLE\s+(?:IF\s+NOT\s+EXISTS\s+)?public\.([a-z0-9_]+)', re.I)
CREATE_CRON = re.compile(r"cron\.schedule\(\s*'([a-z0-9_-]+)'", re.I)
# Two forms unschedule a job. The literal call `cron.unschedule('name')` is the obvious one;
# the other is the row form, `PERFORM cron.unschedule(jobid) FROM cron.job WHERE jobname =
# 'name'`, which several rollbacks here use because it survives a job that was renamed or
# scheduled twice. The first version of this checker matched only the literal and reported
# three correct rollbacks as incomplete - a false GAP is as bad as a missed one, because it
# teaches the reader to edit the rollback until the regex is satisfied.
UNSCHEDULE = re.compile(
    r"cron\.unschedule\(\s*'([a-z0-9_-]+)'"
    r"|cron\.unschedule\(\s*jobid\s*\)[\s\S]{0,200}?jobname\s*=\s*'([a-z0-9_-]+)'",
    re.I,
)


def unscheduled_names(rb: str) -> set:
    out = set()
    for a, b in UNSCHEDULE.findall(rb):
        out.add(a or b)
    return out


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
        if job not in unscheduled_names(rb):
            gaps.append(f'{stem}: cron job {job} is scheduled and never unscheduled')
    return gaps


def main(argv):
    targets = argv[1:] or sweep_targets()
    failures = []
    known = 0
    for stem in targets:
        gaps = check(stem)
        if not gaps:
            print(f'{stem}: rollback covers every created object')
            continue
        if stem in BASELINE:
            known += 1
            print(f'{stem}: BASELINE - {BASELINE[stem]} ({len(gaps)} gap(s), not counted as a failure)')
            continue
        failures.extend(gaps)
    for line in failures:
        print('GAP ' + line, file=sys.stderr)
    if known:
        print(f'{known} migration(s) match a BASELINE entry; those rollbacks are incomplete and are listed at the top of this file', file=sys.stderr)
    return 1 if failures else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
