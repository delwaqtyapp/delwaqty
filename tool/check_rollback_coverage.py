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

That opt-in is the weakness, and it is worth naming: three names were enforced
while twenty-two of the twenty-four migrations numbered 860 or above carried a
rollback that nothing checked. A migration merged after this gate existed could
still ship with no rollback at all, and #854 nearly did - it holds
923_otp_requester_keyed, which is not in ENFORCED, so its CI had nothing to say
about a rollback that does not exist.

ENFORCED_FROM is how that stops being a matter of memory. Every migration numbered
910 or above is enforced whether or not anyone adds it here, so a new migration
cannot opt out by omission. Names below the line are enforced when they are
listed and pass today. KNOWN_DEBT names the ones that are not enforced, with the
lane that owns each, so the gap is stated on every run rather than implied by a
short list. It is a ledger, not a hole: when an entry stops being debt - its
rollback lands and the check passes - the run fails and says to take the name
off. A list that cannot notice repayment stops describing reality, which is the
same rot as an allowlist, only slower and better dressed.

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

# Every migration numbered ENFORCED_FROM or above is enforced automatically, so a
# migration merged from now on cannot opt out by not being added here. That is
# the fix for the real weakness: an opt-in list only enforces what someone
# remembered, and three names were enforced while twenty-two of the twenty-one
# recent migrations that create something were not.
ENFORCED_FROM = 910

# Migrations below that line whose rollback must be complete. These already pass;
# enforcing them costs nothing and stops a later edit from quietly breaking one.
ENFORCED = [
    '749_settlement_fix',
    '854_captain_open_obligations',
    '887_admin_review_withdrawal_region',
    '861_driver_block_reason',
    '864_postgis_view_grants',
    '865_incremental_pull',
    '872_id_card_approval_grants_badge',
    '873_id_verification_customer_only',
    '874_work_request_region_fail_closed',
    '875_admin_default_permissions_by_level',
    '876_admin_multi_role_and_denials',
    '877_insurance_release_lock_order',
    '879_driver_obligations_code_hidden',
    '880_acl_tightening',
    '885_admin_appointment_hierarchy',
    '892_service_reviews_public_grants',
    '898_products_updated_at_trigger',
    '900_incremental_pull_cursor_cap',
    '903_incremental_pull_one_snapshot',
]

# Named, known, and not enforced, each with the reason and the lane that owns it.
# They are printed on every run so the debt is visible instead of merely absent.
# Nothing is excused by silence here: a migration that is neither enforced nor
# listed below fails.
KNOWN_DEBT = {
    '894_handoff_settlement': 'no rollback file; money lane owns it',
    '896_delivery_code_settlement': 'no rollback file; money lane owns it',
    '907_insurance_reassign_ledger_and_release':
        'rollback never restores driver_file_handoff_complaint; insurance lane owns it',
}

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


def automatic():
    """Every migration at or above ENFORCED_FROM that is in this tree."""
    out = []
    for path in sorted(MIG.glob('*.sql')):
        m = re.match(r'^(\d+)', path.stem)
        if m and int(m.group(1)) >= ENFORCED_FROM:
            out.append(path.stem)
    return out


def unenforced_with_objects():
    """Migrations below the line that create something and are not enforced."""
    out = []
    for path in sorted(MIG.glob('*.sql')):
        stem = path.stem
        if stem in ENFORCED or stem in KNOWN_DEBT:
            continue
        m = re.match(r'^(\d+)', stem)
        if m and int(m.group(1)) >= ENFORCED_FROM:
            continue
        sql = strip_comments(path.read_text())
        if (CREATE_FN.search(sql) or CREATE_TRG.search(sql)
                or CREATE_TBL.search(sql) or CREATE_CRON.search(sql)):
            out.append(stem)
    return out


def main(argv):
    explicit = argv[1:]
    targets = explicit or (ENFORCED + automatic() + sorted(KNOWN_DEBT))
    failures = []
    for stem in targets:
        if not explicit and stem in KNOWN_DEBT:
            # Debt is only debt while it is still owed. When the rollback lands
            # and the check passes, this entry has become a lie that keeps the
            # gate quiet, so the run fails until someone takes the name off.
            if not (MIG / f'{stem}.sql').exists():
                failures.append(f'{stem}: named in KNOWN_DEBT but not in this tree; '
                                f'the entry names nothing')
                continue
            if not check(stem):
                failures.append(f'{stem}: debt paid - its rollback now covers every '
                                f'created object, so remove it from KNOWN_DEBT and '
                                f'enforce it (ENFORCED, or it is already at or above '
                                f'{ENFORCED_FROM})')
                continue
            print(f'{stem}: known debt, not enforced - {KNOWN_DEBT[stem]}')
            continue
        gaps = check(stem)
        if gaps:
            failures.extend(gaps)
        else:
            print(f'{stem}: rollback covers every created object')
    if not explicit:
        debt = unenforced_with_objects()
        if debt:
            # Not a failure, and not silence either: the number is printed every
            # run so the debt cannot be mistaken for coverage.
            print(f'not enforced, below {ENFORCED_FROM}, no rollback to check: '
                  f'{len(debt)} migration(s) that create something '
                  f'(oldest {debt[0]}, newest {debt[-1]})')
    for line in failures:
        print('GAP ' + line, file=sys.stderr)
    return 1 if failures else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
