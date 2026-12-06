#!/usr/bin/env python3
"""Prove that a migration's rollback removes what the migration creates.

check_rollback_sql.py proves a rollback parses. It cannot prove the rollback is
*complete*, and 749 shipped a rollback that left a cron job pointing at a
dropped function and a trigger pointing at a dropped trigger function. After
that rollback the cron errored every ten minutes and every assignment of a
captain to a non-batch cash order failed: the emergency path broke the exact
flow it exists for.

Every migration under supabase/migrations is gated by default. This file used to
hold an opt-in ENFORCED list of three, which meant a green run reported "these
three are covered" while reading like "rollbacks are covered": the check could
only tell you about the files someone had remembered to add. A migration now
leaves the gate only through PRE_RULE or an entry in EXEMPT, and each entry
carries its reason, so what is not covered is named rather than silent.

What is compared, per migration:
  - every function it creates (CREATE [OR REPLACE] FUNCTION public.x)
  - every trigger it creates (CREATE TRIGGER t)
  - every table it creates (CREATE TABLE [IF NOT EXISTS] public.t)
  - every cron job it schedules (cron.schedule('name', ...))
A function or trigger counts as covered when the rollback names it outside
comments. A table is stricter: it counts only when the rollback drops it
(DROP TABLE) or renames it, because naming a table in another statement - a
DROP TRIGGER ... ON it, a GRANT, an ALTER ... DROP COLUMN - leaves the table and
its rows in place, and reading that as coverage is how a check stops meaning
what it says. Columns added to pre-existing tables are deliberately not
compared: their rollback is a DROP COLUMN in a table that stays, and the noise
from inherited defaults would hide the real gaps.

A cron job counts as unscheduled whether the rollback names it
(cron.unschedule('name')) or unschedules it by job id
(cron.unschedule(jobid) FROM cron.job WHERE jobname = 'name'): 521, 525 and 530
use the second form, and the literal-only rule used to call them gaps.

Usage:
    python3 tool/check_rollback_coverage.py [migration...]
Exit 1 on the first migration with a gap that is neither exempt nor before the
convention.
"""

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MIG = ROOT / 'supabase' / 'migrations'
RB = ROOT / 'supabase' / 'rollback'

# ── what leaves the gate ──────────────────────────────────────────────────────

# No rollback file, and numbered below this: the convention was not in force when
# these were written, and ci.yml records 613-615 as the first rollbacks it lints.
# A migration below the line that does have a rollback file is still checked, so
# this only skips the ones with nothing to check.
PRE_RULE = 613
PRE_RULE_REASON = 'no rollback file, written before the convention'

# One entry per migration that must not be gated, with the reason. Every entry
# here is a gap that stands: it is named so a green run cannot be read as
# coverage, not so it can be forgotten.
EXEMPT = {
    '533_merchant_commission_wallet':
        'rollback keeps the merchant wallet tables and their rows on purpose ("money history stays")',
    '537_delivery_proof_hardening':
        'rollback keeps delivery_proof_access_log and its rows on purpose ("audit evidence is never dropped")',
    '604_platform_top_vulns':
        'rollback is scoped to the section 6b DROP by design, and its header says what it does not reverse',
    '606_egp_only_sweep':
        'the currency backup table only exists when SAR rows did; prod had none and the rollback says no backup table is created',
    '504_regions_names_sortkey':
        'rollback keeps the name-fix backup table as the record of what the fix changed',
    '609_platform_review_residuals':
        'rollback keeps the pre-609 balance backup table',
    '616_commission_silent_rates':
        'no rollback file: the gap stands',
    '640_number_sharing_opt_in':
        'no rollback file: the gap stands',
    '617_platform_discovery_8_25':
        'rollback keeps commission_rate_missing_events on purpose: its own comment says dropping it would lose the alert history',
    '641_product_images':
        'real gap: _product_image_storage_prefix is created and never dropped',
    '855_insurance_owner_adjust':
        'rollback keeps public.insurance_adjustments on purpose: it is the only record binding a posted correction to its request key',
    '788_delivery_recipient_contact':
        'rollback keeps order_recipient_phones on purpose: it holds real recipient details written while 788 was live',
    '880_acl_tightening':
        'rollback keeps the captured pre-880 ACL snapshot table',
    '894_handoff_settlement':
        'no rollback file: the gap stands (money chain)',
    '896_delivery_code_settlement':
        'no rollback file: the gap stands (money chain)',
}

# The exemption list only shrinks. Raising this needs the repo owner's word in the
# PR body, the same rule ci.yml sets for its quarantine table.
EXEMPT_CEILING = 15

CREATE_FN = re.compile(r'CREATE\s+(?:OR\s+REPLACE\s+)?FUNCTION\s+public\.([a-z0-9_]+)', re.I)
CREATE_TRG = re.compile(r'CREATE\s+TRIGGER\s+([a-z0-9_]+)[\s\S]{0,600}?\bON\s+public\.([a-z0-9_]+)', re.I)
CREATE_TBL = re.compile(r'CREATE\s+TABLE\s+(?:IF\s+NOT\s+EXISTS\s+)?public\.([a-z0-9_]+)', re.I)
CREATE_CRON = re.compile(r"cron\.schedule\(\s*'([a-z0-9_-]+)'", re.I)
# Two shapes in this tree: cron.unschedule('name') and
# cron.unschedule(jobid) FROM cron.job WHERE jobname = 'name'.
UNSCHEDULE = re.compile(r"cron\.unschedule\(\s*'([a-z0-9_-]+)'", re.I)
UNSCHEDULE_BY_ID = re.compile(r"cron\.unschedule\(\s*jobid\s*\)[\s\S]{0,300}?jobname\s*=\s*'([a-z0-9_-]+)'", re.I)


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


def table_removed(name: str, rb: str) -> bool:
    """A table is gone only when the rollback drops or renames it."""
    if re.search(r'DROP\s+TABLE\s+(?:IF\s+EXISTS\s+)?public\.' + re.escape(name) + r'\b', rb, re.I):
        return True
    return bool(re.search(r'ALTER\s+TABLE\s+(?:IF\s+EXISTS\s+)?public\.' + re.escape(name) + r'\s+RENAME', rb, re.I))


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
        if table in tables and table_removed(table, rb):
            continue
        gaps.append(f'{stem}: trigger {name} on {table} is created and never dropped, and its table survives')
    for name in sorted(tables):
        if not table_removed(name, rb):
            gaps.append(f'{stem}: table {name} is created and never dropped')
    unscheduled = set(UNSCHEDULE.findall(rb)) | set(UNSCHEDULE_BY_ID.findall(rb))
    for job in sorted(set(CREATE_CRON.findall(mig))):
        if job not in unscheduled:
            gaps.append(f'{stem}: cron job {job} is scheduled and never unscheduled')
    return gaps


def stem_number(stem: str):
    m = re.match(r'(\d+)', stem)
    return int(m.group(1)) if m else None


def main(argv):
    explicit = argv[1:]
    targets = explicit or sorted(p.stem for p in MIG.glob('*.sql'))
    clean = exempted = before_convention = 0
    failures = []
    for stem in targets:
        gaps = check(stem)
        if not gaps:
            clean += 1
            if explicit:
                print(f'{stem}: rollback covers every created object')
            continue
        reason = EXEMPT.get(stem)
        if reason:
            exempted += 1
            print(f'EXEMPT {stem}: {reason}')
            for gap in gaps:
                print(f'       not gated: {gap}')
            continue
        number = stem_number(stem)
        if (number is not None and number < PRE_RULE
                and all('no rollback file' in gap for gap in gaps)):
            before_convention += 1
            continue
        failures.extend(gaps)
    print(f'checked {len(targets)} migration(s): {clean} complete, {exempted} exempt, '
          f'{before_convention} below {PRE_RULE} with no rollback file ({PRE_RULE_REASON}), '
          f'{len(failures)} gap line(s) failing')
    if len(EXEMPT) > EXEMPT_CEILING:
        print(f'the exemption list has {len(EXEMPT)} entries but EXEMPT_CEILING is '
              f'{EXEMPT_CEILING}; delete a fixed entry and lower the ceiling in the '
              f'same commit', file=sys.stderr)
        return 1
    for line in failures:
        print('GAP ' + line, file=sys.stderr)
    return 1 if failures else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
