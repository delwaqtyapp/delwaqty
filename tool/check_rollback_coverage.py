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

Why the identity rule is scoped to overloads, and not to every function. The strict form of it was
run over the whole tree as a read-only sweep on 2026-12-10: 87 functions that BASELINE does not
already excuse. They are not 87 incomplete rollbacks. Three files list their names in a string array
and drop them in a dynamic loop, which no argument-list comparison can read: 749_settlement_fix
(lines 229 and 1085), 1168_coupon_remittance_bases (line 461, whose header says in capitals that
_order_platform_coupon stays on purpose), and 604_platform_top_vulns (whose header states it restores
the 11-parameter version and drops the 10-parameter one). The rest of the 87 are the same idiom.
A name-based check also cannot prove a file ran. The DB keeper measured that production's registry
holds no row for 851 and 856, which ran, and none for 1190, which did not: the absence of a row is
not evidence either way. That is why this file compares what a rollback names, and why the loose
rule is kept where identity cannot be read.

What is compared, per migration:
  - every function it creates, by name and identity arguments: CREATE [OR REPLACE]
    FUNCTION public.x(args) is compared as x(type, type), the shape
    pg_get_function_identity_arguments reports, so two overloads of one name are two objects.
    The name alone was the old key, and it collapsed them: a migration creating f(uuid) and
    f(text) with a rollback that restores only f(uuid) reported no gap, because the name was
    present. A single overload keeps the older, looser rule (any mention of the name in the
    rollback is coverage), so this cannot invent gaps in migrations that were already correct.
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
    # EVERY ENTRY NAMES THE EXACT GAPS IT EXCUSES, one object per line, and nothing else in that
    # migration is excused. A new gap in a listed migration - a table it starts creating that its
    # rollback does not drop - is not covered by the entry and fails the gate. That is the
    # difference between a debt register and a place where a defect goes to be forgotten.
    #
    # TWO KINDS:
    #   'deliberate' - the rollback is complete for its purpose; the named objects are meant to
    #                  outlive an uninstall. The reason is the one written in the rollback's own
    #                  header. Read that header before changing the entry.
    #   'open'       - a real, unfixed gap, listed so the gate does not block every PR in the
    #                  repository while it waits for its own fix, NOT because it is accepted.
    #                  Every run prints these by name.
    '533_merchant_commission_wallet': ('deliberate',
        'the rollback header says it "keeps the new tables and rows (money history stays)"; the seven tables and append-only triggers it creates are that money history',
        {
            'function:_mwallet_append_only',
            'table:direct_handoffs',
            'table:merchant_commission_accounts',
            'table:merchant_commission_ledger',
            'table:merchant_commission_topups',
            'table:merchant_wallet_changes',
            'table:merchant_wallet_limits',
            'table:merchant_wallet_notices',
            'table:merchant_wallet_settings',
            'trigger:mcl_append_only',
            'trigger:mcl_no_truncate',
            'trigger:mwc_append_only',
            'trigger:mwc_no_truncate',
        }),
    '537_delivery_proof_hardening': ('deliberate',
        'the rollback restores the 531 bodies and keeps the access log because "audit evidence is never dropped", so its append-only function and triggers stay with it',
        {
            'function:_delivery_proof_log_append_only',
            'table:delivery_proof_access_log',
            'trigger:dpal_no_truncate',
            'trigger:dpal_no_update_delete',
        }),
    '604_platform_top_vulns': ('open',
        'REAL GAP, not an exception: the rollback reverses only 604 section 6b and the section 7 index re-keying, and says so in its own header - four functions 604 creates are left behind. Tracker: OPEN-604-ROLLBACK',
        {
            'function:_direct_commission_post',
            'function:create_reservation',
            'function:deliveries_view_update',
            'function:verify_whatsapp_otp',
        }),
    '606_egp_only_sweep': ('deliberate',
        'currency_606_backup is a one-time audit backup written before the currency relabel; the rollback restores the defaults and checks and neither creates nor drops a backup',
        {
            'table:currency_606_backup',
        }),
    '855_insurance_owner_adjust': ('deliberate',
        'the rollback header keeps insurance_adjustments and its append-only guards on purpose, because the table is the only record binding a posted correction to its request key and dropping it would reopen double posting after a reinstall',
        {
            'function:_trg_insurance_adjustments_append_only',
            'function:_trg_insurance_adjustments_no_truncate',
            'function:_trg_insurance_ceiling_owner_only',
            'table:insurance_adjustments',
            'trigger:ia_append_only',
            'trigger:ia_no_truncate',
            'trigger:ps_insurance_ceiling_owner_only',
        }),
    '1244_pos_stock_drop_product_inventory': ('deliberate',
        "the rollback cannot restore the purge function 1244 replaces: 726's original deletes from "
        "product_inventory, which 1244 drops and no rollback can recreate, so restoring that body "
        "would make the first demo purge raise 42P01 and leave it raising",
        {
            'function:admin_purge_demo_merchant',
        }),
    '910_704_repair_align_prod': ('deliberate',
        'the rollback says in capitals that it does not drop the two 910 snapshot tables, because they hold the only copy of the pre-repair column values',
        {
            'table:product_selling_units_910_backup',
            'table:products_910_unit_columns_backup',
        }),
}


def sweep_targets() -> list:
    """Every migration that ships a rollback. A migration with no rollback file is out of
    scope: this checker answers "is the rollback complete", not "is there one"."""
    return sorted(p.stem for p in MIG.glob('*.sql') if (RB / f'{p.stem}_rollback.sql').exists())


CREATE_FN = re.compile(r'CREATE\s+(?:OR\s+REPLACE\s+)?FUNCTION\s+public\.([a-z0-9_]+)\s*\(', re.I)
DROP_FN = re.compile(r'DROP\s+FUNCTION\s+(?:IF\s+EXISTS\s+)?public\.([a-z0-9_]+)\s*(\(|;|$)', re.I)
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


# Spellings PostgreSQL's format_type prints differently from how a migration writes them. The
# keeper's pg_get_function_identity_arguments reports format_type output, so both sides are folded
# to that spelling before comparison: `int` and `integer` are one identity, and so are
# `timestamptz` and `timestamp with time zone`. Without the fold the Python key would differ from
# the keeper's by a spelling and the checker would be true-red on a clean file.
TYPE_CANON = {
    'int': 'integer', 'int4': 'integer', 'integer': 'integer',
    'int2': 'smallint', 'smallint': 'smallint', 'int8': 'bigint', 'bigint': 'bigint',
    'bool': 'boolean', 'boolean': 'boolean',
    'timestamptz': 'timestamp with time zone',
    'timestamp': 'timestamp without time zone',
    'varchar': 'character varying', 'character varying': 'character varying',
    'float8': 'double precision', 'double precision': 'double precision',
    'float4': 'real', 'real': 'real', 'decimal': 'numeric', 'numeric': 'numeric',
}
MODE_WORDS = ('in', 'out', 'inout', 'variadic')
# The first token of a parameter is its name unless it is one of these, which is how an unnamed
# parameter (`f(uuid, text)`) keeps its type instead of losing it to the name stripper.
TYPE_START = set(TYPE_CANON) | {
    'uuid', 'jsonb', 'json', 'text', 'date', 'time', 'timetz', 'bytea', 'oid', 'interval',
    'inet', 'cidr', 'macaddr', 'citext', 'record', 'void', 'money', 'point', 'trigger',
    'anyelement', 'anyarray', 'regclass', 'regproc', 'regprocedure', 'serial', 'bigserial',
}


def _balanced(sql, i):
    """The text inside the parentheses that start at sql[i]."""
    depth = 0
    for j in range(i, len(sql)):
        if sql[j] == '(':
            depth += 1
        elif sql[j] == ')':
            depth -= 1
            if depth == 0:
                return sql[i + 1:j]
    return sql[i + 1:]


def _split_args(text):
    out, depth, cur = [], 0, []
    for c in text:
        if c == '(':
            depth += 1
        elif c == ')':
            depth -= 1
        if c == ',' and depth == 0:
            out.append(''.join(cur))
            cur = []
        else:
            cur.append(c)
    if ''.join(cur).strip():
        out.append(''.join(cur))
    return out


def identity_args(argtext):
    """The argument list in the shape pg_get_function_identity_arguments reports it: types only,
    no parameter names, no defaults, no OUT parameters, the mode word kept for INOUT and
    VARIADIC."""
    out = []
    for part in _split_args(argtext):
        a = ' '.join(part.split())
        if not a:
            continue
        a = re.split(r'\bDEFAULT\b', a, flags=re.I)[0].strip()
        toks = a.split(' ')
        mode = ''
        if toks and toks[0].lower() in MODE_WORDS:
            mode = toks[0].lower()
            toks = toks[1:]
        if mode == 'out':
            continue
        if len(toks) >= 2:
            first = toks[0].lower().strip('"')
            if first not in TYPE_START and not first.endswith('[]'):
                toks = toks[1:]
        typ = ' '.join(toks).lower()
        base = TYPE_CANON.get(typ, typ)
        if mode in ('inout', 'variadic'):
            base = mode + ' ' + base
        out.append(base)
    return ', '.join(out)


def created_functions(sql):
    """[(name, 'name(args)')] for every CREATE [OR REPLACE] FUNCTION public.x(...) in sql."""
    out = []
    for m in CREATE_FN.finditer(sql):
        name = m.group(1).lower()
        args = _balanced(sql, m.end() - 1)
        out.append((name, '%s(%s)' % (name, identity_args(args))))
    return out


def dropped_functions(sql):
    """(names dropped with no argument list, {(name, identity)} dropped with one). A DROP with no
    argument list removes every overload, so it covers them all."""
    every, exact = set(), set()
    for m in DROP_FN.finditer(sql):
        name = m.group(1).lower()
        if m.group(2) == '(':
            args = _balanced(sql, m.end() - 1)
            exact.add((name, '%s(%s)' % (name, identity_args(args))))
        else:
            every.add(name)
    return every, exact


def function_gaps(mig, rb):
    """The function gaps in one migration/rollback pair, as messages without the stem.

    One overload keeps the historical rule, so a rollback that names the function in any form is
    still coverage and this change cannot invent a wave of false gaps in migrations that were
    correct. Two or more overloads of one name must each be restored or dropped by identity."""
    by_name = {}
    for name, ident in created_functions(mig):
        by_name.setdefault(name, []).append(ident)
    dropped_every, dropped_exact = dropped_functions(rb)
    restored = {ident for _, ident in created_functions(rb)}
    gaps = []
    for name in sorted(by_name):
        idents = by_name[name]
        if name in dropped_every:
            continue
        if len(idents) == 1:
            if not re.search(r'\b' + re.escape(name) + r'\b', rb):
                gaps.append('function %s is created and never removed or restored' % name)
            continue
        for ident in idents:
            if ident in restored or (name, ident) in dropped_exact:
                continue
            gaps.append('function %s is created and never removed or restored' % ident)
    return gaps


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
    for gap in function_gaps(mig, rb):
        gaps.append(f'{stem}: {gap}')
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


def gap_key(line: str) -> str:
    """The identity of one gap: what kind of object, and its name. The baseline excuses exact
    identities, so a migration that starts leaking a new object cannot hide behind an entry."""
    msg = line.split(': ', 1)[1] if ': ' in line else line
    if msg.startswith('function '):
        # The identity is in the message for a reader; the baseline excuses a function by name.
        return 'function:' + msg.split()[1].split('(')[0]
    if msg.startswith('trigger '):
        return 'trigger:' + msg.split()[1]
    if msg.startswith('table '):
        return 'table:' + msg.split()[1]
    if msg.startswith('cron job '):
        return 'cron:' + msg.split()[2]
    return 'other:' + msg


def vanished_rollbacks(base_ref: str) -> list:
    """Rollbacks present at base_ref and absent here, whose migration is still here.

    This is the one thing a sweep loses that a hand-kept list caught by accident: delete a
    rollback, keep its migration, and the sweep simply stops checking that migration while the
    job stays green. The information needed to catch it is in the diff, not in a list, so the
    check is a diff and it cannot go stale."""
    import subprocess
    try:
        out = subprocess.run(['git', 'ls-tree', '--name-only', base_ref, 'supabase/rollback/'],
                             capture_output=True, text=True, check=True).stdout
    except (OSError, subprocess.CalledProcessError):
        return [f'{base_ref}: could not list supabase/rollback at the base ref. That is not a pass - '
                f'the rollback-presence check did not run; check the checkout and the ref.']
    problems = []
    for path in out.split():
        name = Path(path).name
        if not name.endswith('_rollback.sql'):
            continue
        if (RB / name).exists():
            continue
        stem = name[:-len('_rollback.sql')]
        if (MIG / f'{stem}.sql').exists():
            problems.append(
                f'{path} existed at {base_ref} and is gone here, while supabase/migrations/{stem}.sql '
                f'is still in the tree. Deleting a rollback does not retire the migration it undoes - '
                f'delete the migration too, or restore the rollback.'
            )
    return problems


def self_test() -> int:
    """The two properties that are easy to get wrong, tested rather than argued."""
    failures = 0
    cases = [
        # A bare cron.unschedule(jobid) with no jobname predicate unschedules every job in the
        # database. It must NOT count as coverage for any named job.
        ('bare unschedule is not coverage',
         "DO $$ BEGIN PERFORM cron.unschedule(jobid) FROM cron.job; END $$;", set()),
        ('predicate form is coverage',
         "PERFORM cron.unschedule(jobid) FROM cron.job WHERE jobname = 'x-sweep';", {'x-sweep'}),
        ('literal form is coverage', "SELECT cron.unschedule('x-sweep');", {'x-sweep'}),
    ]
    for label, sql, want in cases:
        got = unscheduled_names(sql)
        ok = got == want
        failures += 0 if ok else 1
        print('self-test %s: %s (want %r, got %r)' % ('ok' if ok else 'FAIL', label, want, got))
    key_cases = [
        ('function _f is created and never removed or restored', 'function:_f'),
        ('trigger t on public.x is created and never dropped, and its table survives', 'trigger:t'),
        ('table x is created and never dropped', 'table:x'),
        ('cron job j is scheduled and never unscheduled', 'cron:j'),
    ]
    for line, want in key_cases:
        got = gap_key('stem: ' + line)
        ok = got == want
        failures += 0 if ok else 1
        print('self-test %s: gap key %r -> %s' % ('ok' if ok else 'FAIL', line[:40], got))
    Q = chr(36) + chr(36)
    fn_cases = [
        # The false negative this change exists to close: two overloads of one name, the rollback
        # restores one. The name is present, so the name-only rule reported no gap at all.
        ('two overloads, rollback restores one',
         'CREATE OR REPLACE FUNCTION public.f(p_a uuid) RETURNS int LANGUAGE sql AS $$ SELECT 1 $$;'
         'CREATE OR REPLACE FUNCTION public.f(p_b text) RETURNS int LANGUAGE sql AS $$ SELECT 2 $$;',
         'CREATE OR REPLACE FUNCTION public.f(p_a uuid) RETURNS int LANGUAGE sql AS $$ SELECT 1 $$;',
         ['function f(text) is created and never removed or restored']),
        ('two overloads, rollback restores both',
         'CREATE OR REPLACE FUNCTION public.f(p_a uuid) RETURNS int LANGUAGE sql AS $$ SELECT 1 $$;'
         'CREATE OR REPLACE FUNCTION public.f(p_b text) RETURNS int LANGUAGE sql AS $$ SELECT 2 $$;',
         'CREATE OR REPLACE FUNCTION public.f(p_a uuid) RETURNS int LANGUAGE sql AS $$ SELECT 1 $$;'
         'CREATE OR REPLACE FUNCTION public.f(p_b text) RETURNS int LANGUAGE sql AS $$ SELECT 2 $$;',
         []),
        ('two overloads, rollback drops both by identity',
         'CREATE OR REPLACE FUNCTION public.f(p_a uuid) RETURNS int LANGUAGE sql AS $$ SELECT 1 $$;'
         'CREATE OR REPLACE FUNCTION public.f(p_b text) RETURNS int LANGUAGE sql AS $$ SELECT 2 $$;',
         'DROP FUNCTION IF EXISTS public.f(uuid); DROP FUNCTION IF EXISTS public.f(text);',
         []),
        ('a drop with no argument list covers every overload',
         'CREATE OR REPLACE FUNCTION public.f(p_a uuid) RETURNS int LANGUAGE sql AS $$ SELECT 1 $$;'
         'CREATE OR REPLACE FUNCTION public.f(p_b text) RETURNS int LANGUAGE sql AS $$ SELECT 2 $$;',
         'DROP FUNCTION IF EXISTS public.f;',
         []),
        # The spelling fold: the keeper reports format_type output, so these must be one identity.
        ('int and integer are one identity',
         'CREATE OR REPLACE FUNCTION public.f(p_a int) RETURNS int LANGUAGE sql AS $$ SELECT 1 $$;'
         'CREATE OR REPLACE FUNCTION public.f(p_b text) RETURNS int LANGUAGE sql AS $$ SELECT 2 $$;',
         'CREATE OR REPLACE FUNCTION public.f(p_a integer) RETURNS int LANGUAGE sql AS $$ SELECT 1 $$;'
         'CREATE OR REPLACE FUNCTION public.f(p_b text) RETURNS int LANGUAGE sql AS $$ SELECT 2 $$;',
         []),
        ('timestamptz and timestamp with time zone are one identity',
         'CREATE OR REPLACE FUNCTION public.f(p_a timestamptz) RETURNS int LANGUAGE sql AS $$ SELECT 1 $$;'
         'CREATE OR REPLACE FUNCTION public.f(p_b text) RETURNS int LANGUAGE sql AS $$ SELECT 2 $$;',
         'CREATE OR REPLACE FUNCTION public.f(p_a timestamp with time zone) RETURNS int LANGUAGE sql AS $$ SELECT 1 $$;'
         'CREATE OR REPLACE FUNCTION public.f(p_b text) RETURNS int LANGUAGE sql AS $$ SELECT 2 $$;',
         []),
        ('one overload named anywhere in the rollback is still coverage',
         'CREATE OR REPLACE FUNCTION public.f(p_a uuid) RETURNS int LANGUAGE sql AS $$ SELECT 1 $$;',
         'DROP FUNCTION IF EXISTS public.f(uuid);',
         []),
        # The keeper shape: names and defaults stripped, spellings folded, on both sides.
        ('parameter names, defaults and type spellings all fold to one identity',
         'CREATE OR REPLACE FUNCTION public.f(p_a uuid, p_b text DEFAULT NULL) RETURNS int LANGUAGE sql AS ' + Q + ' SELECT 1 ' + Q + ';'
         'CREATE OR REPLACE FUNCTION public.f(p_c int) RETURNS int LANGUAGE sql AS ' + Q + ' SELECT 2 ' + Q + ';',
         'CREATE OR REPLACE FUNCTION public.f(x uuid, y text) RETURNS int LANGUAGE sql AS ' + Q + ' SELECT 1 ' + Q + ';'
         'CREATE OR REPLACE FUNCTION public.f(z integer) RETURNS int LANGUAGE sql AS ' + Q + ' SELECT 2 ' + Q + ';',
         []),
    ]
    for label, mig_sql, rb_sql, want in fn_cases:
        got = function_gaps(mig_sql, rb_sql)
        ok = got == want
        failures += 0 if ok else 1
        print('self-test %s: %s (want %r, got %r)' % ('ok' if ok else 'FAIL', label, want, got))
    total = len(cases) + len(key_cases) + len(fn_cases)
    print('self-test: %d of %d cases ok' % (total - failures, total))
    return 1 if failures else 0


def main(argv):
    import argparse
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('migration', nargs='*')
    ap.add_argument('--base-ref', default=None,
                    help='also fail when a rollback present at this ref is gone while its migration is not')
    ap.add_argument('--self-test', action='store_true')
    args = ap.parse_args(argv[1:])
    if args.self_test:
        return self_test()

    targets = args.migration or sweep_targets()
    failures = []
    deliberate = []
    open_gaps = []
    for stem in targets:
        gaps = check(stem)
        if not gaps:
            print(f'{stem}: rollback covers every created object')
            continue
        entry = BASELINE.get(stem)
        if entry:
            kind, reason, excused = entry
            new_gaps = [g for g in gaps if gap_key(g) not in excused]
            if not new_gaps:
                (open_gaps if kind == 'open' else deliberate).append((stem, reason, len(gaps)))
                print(f'{stem}: {kind.upper()} - {reason} ({len(gaps)} named gap(s), no new ones)')
                continue
            failures.extend(new_gaps)
            print(f'{stem}: {kind.upper()} entry does not cover {len(new_gaps)} new gap(s) - '
                  f'the entry excuses {len(gaps) - len(new_gaps)} named object(s) and this is not one of them')
            continue
        failures.extend(gaps)

    if args.base_ref:
        failures.extend(vanished_rollbacks(args.base_ref))

    for line in failures:
        print('GAP ' + line, file=sys.stderr)
    checked = len(targets)
    summary = (f'rollback coverage: {checked - len(deliberate) - len(open_gaps)} complete, '
               f'{len(deliberate)} deliberate, {len(open_gaps)} open gap(s)')
    if open_gaps:
        summary += ' - open: ' + ', '.join(stem for stem, _, _ in open_gaps)
    print(summary, file=sys.stderr)
    if failures:
        print(f'{len(failures)} unexplained gap(s) - these are not covered by BASELINE and fail the gate',
              file=sys.stderr)
    return 1 if failures else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
