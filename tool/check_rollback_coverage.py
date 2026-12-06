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
A function counts as covered when the rollback drops it or re-creates it with the
same input-argument types (the identity PostgreSQL itself uses), or when a
catalogue drop loop this file reads removes every function of that name. A
trigger counts as covered when the rollback names it outside comments. A table is stricter: it counts only when the rollback drops it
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

Some rollbacks run without ON_ERROR_STOP and so have to build their DDL
dynamically; 876 drops its two tables with
EXECUTE 'DROP TABLE IF EXISTS public.admin_permission_denials'. A single-literal
EXECUTE is a statement this file can read, so the text inside it is compared like
any other SQL. An EXECUTE built from a variable, a concatenation or
format()/replace() output is not: the statement only exists at run time, so this
file has found nothing about it. That is a gap with its own message naming the
line. A check that cannot read a statement and a check that read it and found it
missing must not look the same.

An EXEMPT entry answers that gap only through unreadable_execute: a claim from a
closed set of kinds (UNREADABLE_KINDS), each naming the statements it covers by
the hash of their whitespace-collapsed text, one entry per construct found:
{'count_read': ['a28aa71a85']}. The claim is keyed on the statement, not its line,
so adding a comment above it does not turn a migration red, and reformatting it
does not either. A statement that was not there when the claim was written is a
hash the claim does not name, so it cannot be covered by it; an edited statement
is a different hash for the same reason. A kind outside the set is not a reason.
The line numbers print in the message only as a locator.

A catalogue drop loop is read rather than claimed. 749 drops its 85 functions
with EXECUTE format('DROP FUNCTION %s', r.oid::regprocedure) inside a DO block
that iterates pg_proc WHERE n.nspname = 'public' AND p.proname = ANY (v_names),
v_names being a literal ARRAY in the same block. That statement cannot be
resolved to a signature list without running it, but the names it iterates can
be, so the gate treats every function of each named function in public as covered
and reports a function the migration creates whose name is not in the list. A
hash claim would have accepted a function added to the migration without its name
being added to the array; reading the list does not.

What this does not do: the unreadable note attaches to a gap, so a rollback with
no other gaps says nothing about an unreadable EXECUTE it contains. A statement
that could leave something behind is therefore unaccounted for unless the same
file has another gap to carry the note. Closing that means every unreadable
EXECUTE carries a claim of its own, which turns each one into a registry entry
and raises EXEMPT_CEILING by a number nobody has chosen yet. That is a deliberate
change with its own budget, tracked separately, not something to fold into a fix.

Usage:
    python3 tool/check_rollback_coverage.py [migration...]
Exit 1 on the first migration with a gap that is neither exempt nor before the
convention.
"""

import hashlib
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

# One entry per migration that must not be gated: the reason, and the exact gaps
# it excuses. Excusing a whole migration would let a second, unrelated gap in the
# same file pass under the first one's reason - 533 keeps nine objects on purpose
# and would also hide anything else it forgot - so each entry names the gaps it
# covers and everything else still fails. A declared gap that no longer matches is
# reported too, so an entry has to go when the gap it excused is fixed.
EXEMPT = {
    '504_regions_names_sortkey': {
        'reason': 'rollback keeps the name-fix backup table as the record of what the fix changed',
        'unreadable_execute': {'count_read': ['a28aa71a85']},
        'gaps': [
            'table regions_name_fix_backup is created and never dropped',
        ],
    },
    '533_merchant_commission_wallet': {
        'reason': 'rollback keeps the merchant wallet tables and their rows on purpose ("money history stays"), and their append-only guards stay with them',
        'gaps': [
            'function _mwallet_append_only() is created and never removed or restored',
            'trigger mcl_append_only on merchant_commission_ledger is created and never dropped, and its table survives',
            'trigger mcl_no_truncate on merchant_commission_ledger is created and never dropped, and its table survives',
            'trigger mwc_append_only on merchant_wallet_changes is created and never dropped, and its table survives',
            'trigger mwc_no_truncate on merchant_wallet_changes is created and never dropped, and its table survives',
            'table direct_handoffs is created and never dropped',
            'table merchant_commission_accounts is created and never dropped',
            'table merchant_commission_ledger is created and never dropped',
            'table merchant_commission_topups is created and never dropped',
            'table merchant_wallet_changes is created and never dropped',
            'table merchant_wallet_limits is created and never dropped',
            'table merchant_wallet_notices is created and never dropped',
            'table merchant_wallet_settings is created and never dropped',
        ],
    },
    '537_delivery_proof_hardening': {
        'reason': 'rollback keeps delivery_proof_access_log and its rows on purpose ("audit evidence is never dropped"), and its guards stay with it',
        'gaps': [
            'function _delivery_proof_log_append_only() is created and never removed or restored',
            'trigger dpal_no_truncate on delivery_proof_access_log is created and never dropped, and its table survives',
            'trigger dpal_no_update_delete on delivery_proof_access_log is created and never dropped, and its table survives',
            'table delivery_proof_access_log is created and never dropped',
        ],
    },
    '604_platform_top_vulns': {
        'reason': 'rollback is scoped to the section 6b DROP by design, and its header says what it does not reverse',
        'gaps': [
            'function _direct_commission_post(uuid) is created and never removed or restored',
            'function create_reservation(uuid, timestamptz, integer, text, uuid, text) is created and never removed or restored',
            'function create_service_booking(uuid, date, text, text, text, double precision, double precision, text, text, text) is created and never removed or restored',
            'function deliveries_view_update() is created and never removed or restored',
            'function verify_whatsapp_otp(text, text) is created and never removed or restored',
        ],
    },
    '606_egp_only_sweep': {
        'reason': 'the currency backup table only exists when SAR rows did; prod had none and the rollback says no backup table is created',
        'gaps': [
            'table currency_606_backup is created and never dropped',
        ],
    },
    '609_platform_review_residuals': {
        'reason': 'rollback keeps the pre-609 balance backup table',
        'unreadable_execute': {'function_definition_replay': ['039b01e55f']},
        'gaps': [
            'table drivers_earnings_balance_609_backup is created and never dropped',
        ],
    },
    '616_commission_silent_rates': {
        'reason': 'no rollback file: the gap stands',
        'gaps': [
            'no rollback file at supabase/rollback/616_commission_silent_rates_rollback.sql',
        ],
    },
    '617_platform_discovery_8_25': {
        'reason': 'rollback keeps commission_rate_missing_events on purpose: its own comment says dropping it would lose the alert history',
        'gaps': [
            'table commission_rate_missing_events is created and never dropped',
        ],
    },
    '640_number_sharing_opt_in': {
        'reason': 'no rollback file: the gap stands',
        'gaps': [
            'no rollback file at supabase/rollback/640_number_sharing_opt_in_rollback.sql',
        ],
    },
    '641_product_images': {
        'reason': 'real gap: _product_image_storage_prefix is created and never dropped',
        'gaps': [
            'function _product_image_storage_prefix() is created and never removed or restored',
        ],
    },
    '788_delivery_recipient_contact': {
        'reason': 'rollback keeps order_recipient_phones on purpose: it holds real recipient details written while 788 was live',
        'unreadable_execute': {'function_definition_replay': ['e53d5d0a40']},
        'gaps': [
            'table order_recipient_phones is created and never dropped',
        ],
    },
    '855_insurance_owner_adjust': {
        'reason': 'rollback removes the three RPCs and keeps the request-key table, its append-only trigger and the ceiling column with the owner-set value, because each one protects money records that must outlive an uninstall',
        'gaps': [
            'function _trg_insurance_adjustments_append_only() is created and never removed or restored',
            'function _trg_insurance_adjustments_no_truncate() is created and never removed or restored',
            'function _trg_insurance_ceiling_owner_only() is created and never removed or restored',
            'trigger ia_append_only on insurance_adjustments is created and never dropped, and its table survives',
            'trigger ia_no_truncate on insurance_adjustments is created and never dropped, and its table survives',
            'trigger ps_insurance_ceiling_owner_only on platform_settings is created and never dropped, and its table survives',
            'table insurance_adjustments is created and never dropped',
        ],
    },
    '880_acl_tightening': {
        'reason': 'rollback keeps the captured pre-880 ACL snapshot table',
        'unreadable_execute': {'privilege_loop': ['173c35f8c0', '76e010123f', '690978ab66', 'c669853594']},
        'gaps': [
            'table _acl_tightening_880_prestate is created and never dropped',
        ],
    },
    '894_handoff_settlement': {
        'reason': 'no rollback file: the gap stands (money chain)',
        'gaps': [
            'no rollback file at supabase/rollback/894_handoff_settlement_rollback.sql',
        ],
    },
    '896_delivery_code_settlement': {
        'reason': 'no rollback file: the gap stands (money chain)',
        'gaps': [
            'no rollback file at supabase/rollback/896_delivery_code_settlement_rollback.sql',
        ],
    },
}

# The exemption list only shrinks. Raising this needs the repo owner's word in the
# PR body, the same rule ci.yml sets for its quarantine table.
EXEMPT_CEILING = 15

# A name is not a signature: a rollback that drops another overload of the same
# name leaves the function the migration created callable.
CREATE_FN = re.compile(
    r'CREATE\s+(?:OR\s+REPLACE\s+)?FUNCTION\s+public\.([a-z0-9_]+)\s*\(([^)]*)\)', re.I)
FUNCTION_REF = re.compile(
    r'(?:DROP|ALTER)\s+FUNCTION(?:\s+IF\s+EXISTS)?\s+public\.([a-z0-9_]+)\s*\(([^)]*)\)', re.I)
REPLACED_FN = re.compile(
    r'CREATE\s+OR\s+REPLACE\s+FUNCTION\s+public\.([a-z0-9_]+)\s*\(([^)]*)\)', re.I)
# Type words that can start an argument with no parameter name in front of it.
TYPE_WORDS = {
    'text', 'uuid', 'numeric', 'boolean', 'bool', 'integer', 'int', 'int2', 'int4',
    'int8', 'bigint', 'smallint', 'jsonb', 'json', 'timestamptz', 'timestamp', 'date',
    'time', 'interval', 'double', 'real', 'varchar', 'character', 'bytea', 'bit',
    'money', 'inet', 'citext', 'tsvector', 'serial', 'bigserial',
}
CREATE_TRG = re.compile(r'CREATE\s+TRIGGER\s+([a-z0-9_]+)[\s\S]{0,600}?\bON\s+public\.([a-z0-9_]+)', re.I)
CREATE_TBL = re.compile(r'CREATE\s+TABLE\s+(?:IF\s+NOT\s+EXISTS\s+)?public\.([a-z0-9_]+)', re.I)
CREATE_CRON = re.compile(r"cron\.schedule\(\s*'([a-z0-9_-]+)'", re.I)
# Two shapes in this tree: cron.unschedule('name') and
# cron.unschedule(jobid) FROM cron.job WHERE jobname = 'name'.
UNSCHEDULE = re.compile(r"cron\.unschedule\(\s*'([a-z0-9_-]+)'", re.I)
# [^;] and not [\s\S]: the jobname predicate has to belong to the statement that
# unschedules by id. Crossing a semicolon read another statement's predicate as
# this one's and marked a job unscheduled that nothing removed.
UNSCHEDULE_BY_ID = re.compile(r"cron\.unschedule\(\s*jobid\s*\)[^;]{0,300}?jobname\s*=\s*'([a-z0-9_-]+)'", re.I)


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


# A DROP TABLE ends at the next ';' or at the end of the text: the body of a
# single-literal EXECUTE arrives here without its terminator. CASCADE and RESTRICT
# are drop behavior, not relations, so they come off before the list is split;
# reading them as names is how DROP TABLE public.a CASCADE reported CASCADE.
DROP_TABLE = re.compile(
    r'DROP\s+TABLE\s+(?:IF\s+EXISTS\s+)?([^;]+?)(?:\s+(?:CASCADE|RESTRICT))?\s*(?:;|$)', re.I)
RELATION = re.compile(r'(?:([A-Za-z_][A-Za-z0-9_]*)\s*\.\s*)?([A-Za-z_][A-Za-z0-9_]*)\s*$')


UNREADABLE_MARK = 'EXECUTE statement(s) this file cannot read'


def _quoted_mask(text: str):
    """True for every position inside a single-quoted literal.

    Needed because the word EXECUTE also appears inside arguments
    (has_function_privilege('anon', oid, 'EXECUTE')) and in those it is a
    privilege name, not a statement. A dollar-quoted block is deliberately not
    masked: a DO $b$ ... $b$ body is code, and the EXECUTE statements this file
    has to read live inside those bodies.
    """
    mask = [False] * len(text)
    i, n = 0, len(text)
    while i < n:
        c = text[i]
        if c == "'":
            j = i + 1
            while j < n:
                if text[j] == "'" and j + 1 < n and text[j + 1] == "'":
                    j += 2
                    continue
                if text[j] == "'":
                    break
                j += 1
            end = min(j + 1, n)
            for k in range(i, end):
                mask[k] = True
            i = end
            continue
        i += 1
    return mask


def _statement_end(text: str, i: int) -> int:
    """Index of the ';' ending the statement that starts at i, or len(text)."""
    n = len(text)
    while i < n:
        c = text[i]
        if c == "'":
            i += 1
            while i < n:
                if text[i] == "'" and i + 1 < n and text[i + 1] == "'":
                    i += 2
                    continue
                if text[i] == "'":
                    break
                i += 1
            i += 1
            continue
        if c == '$':
            m = re.match(r'\$[A-Za-z_0-9]*\$', text[i:])
            if m:
                tag = m.group(0)
                j = text.find(tag, i + len(tag))
                i = n if j < 0 else j + len(tag)
                continue
        if c == ';':
            return i
        i += 1
    return n


def _leading_literal(text: str, i: int):
    """(inner text, index after it) for one literal at i, else (None, i)."""
    m = re.match(r"\s*'", text[i:])
    if m:
        j = i + m.end()
        out = []
        while j < len(text):
            if text[j] == "'" and j + 1 < len(text) and text[j + 1] == "'":
                out.append("'")
                j += 2
                continue
            if text[j] == "'":
                return ''.join(out), j + 1
            out.append(text[j])
            j += 1
        return None, i
    m = re.match(r'\s*(\$[A-Za-z_0-9]*\$)', text[i:])
    if m:
        tag = m.group(1)
        j = text.find(tag, i + m.end())
        if j >= 0:
            return text[i + m.end():j], j + len(tag)
    return None, i


def _digest(statement: str) -> str:
    """A stable name for one statement: whitespace collapsed, then hashed.

    Whitespace is collapsed so reformatting a statement is not a change. The text
    is what a claim names, so an edited statement is a different statement and a
    claim written about the old one no longer covers it.
    """
    return hashlib.sha1(' '.join(statement.split()).encode('utf-8')).hexdigest()[:10]


def _short(statement: str, limit: int = 90) -> str:
    return statement if len(statement) <= limit else statement[:limit - 3] + '...'


CATALOGUE_LOOP = re.compile(r'\bDO\s+\$([A-Za-z_0-9]*)\$([\s\S]*?)\$\1\$', re.I)
LOOP_DROP_EXECUTE = re.compile(
    r"\bEXECUTE\s+format\(\s*'DROP\s+FUNCTION\s+%s'\s*,\s*([A-Za-z_0-9.]+)\s*"
    r"::\s*regprocedure\s*\)", re.I)


def catalogue_drop_loops(rb: str):
    """DO-block loops that drop every function of a name list out of the catalogue.

    Returns (line, names, predicate, digests) per loop. The shape is a FOR over
    pg_proc filtered by schema and ``proname = ANY (v_names)`` whose body runs
    ``EXECUTE format('DROP FUNCTION %s', r.oid::regprocedure)``, with ``v_names``
    a literal ARRAY in the same block.

    That statement cannot be resolved to a signature list without running it, but
    the list of names it iterates is right there as a literal, so coverage is
    readable rather than assumed: every function of every named function in
    public is dropped, whatever its signature, and a function this migration
    creates whose name is not in the list is still a gap. The digests are the
    EXECUTE statements this loop accounts for, so they are not also reported as
    unreadable.
    """
    found = []
    for m in CATALOGUE_LOOP.finditer(rb):
        body = m.group(2)
        if not re.search(r'\bFROM\s+pg_proc\b', body, re.I):
            continue
        if not re.search(r"nspname\s*=\s*'public'", body, re.I):
            continue
        dm = LOOP_DROP_EXECUTE.search(body)
        if not dm:
            continue
        am = re.search(r'proname\s*=\s*ANY\s*\(\s*([A-Za-z_0-9]+)\s*\)', body, re.I)
        if not am:
            continue
        var = am.group(1)
        lm = re.search(r'\b' + re.escape(var) + r'\b\s*(?:constant\s+)?text\s*\[\s*\]\s*'
                       r':?=\s*ARRAY\s*\[([\s\S]*?)\]', body, re.I)
        if not lm:
            continue
        names = {n.lower() for n in re.findall(r"'([A-Za-z0-9_]+)'", lm.group(1))}
        if not names:
            continue
        pm = re.search(r'\bWHERE\b([\s\S]*?)\bLOOP\b', body, re.I)
        predicate = ' '.join(pm.group(1).split()) if pm else 'the query it iterates'
        ex_start = m.start(2) + dm.start()
        end = _statement_end(rb, ex_start + len('EXECUTE'))
        digests = {_digest(' '.join(rb[ex_start:end].split()))}
        line = rb.count('\n', 0, m.start()) + 1
        found.append((line, names, predicate, digests))
    return found


def dynamic_ddl(rb: str):
    """Split the rollback's EXECUTE statements into readable DDL and unreadable ones.

    Returns (readable_sql, unreadable) where unreadable is a list of
    (line, statement text, digest). readable_sql is the text inside every
    single-literal EXECUTE, so a table dropped that way is compared like a table
    dropped by a plain DROP TABLE. Anything else - EXECUTE v_sql, EXECUTE '...'
    || name, EXECUTE format(...), EXECUTE replace(...) - is returned as
    unreadable, because what it runs is only known when it runs.
    """
    readable = []
    unreadable = []
    mask = _quoted_mask(rb)
    for m in re.finditer(r'\bEXECUTE\b', rb, re.I):
        if mask[m.start()]:
            continue
        before = re.findall(r'[A-Za-z_]+', rb[max(0, m.start() - 40):m.start()])
        if before and before[-1].upper() in ('GRANT', 'REVOKE'):
            continue
        if re.match(r'\s*(?:FUNCTION|PROCEDURE)\b', rb[m.end():], re.I):
            continue
        end = _statement_end(rb, m.end())
        inner, after = _leading_literal(rb, m.end())
        if inner is not None and rb[after:end].strip() == '':
            readable.append(inner)
            continue
        line = rb.count('\n', 0, m.start()) + 1
        statement = ' '.join(rb[m.start():end].split())
        unreadable.append((line, statement, _digest(statement)))
    # A catalogue drop loop's EXECUTE is read by catalogue_drop_loops, which knows
    # the names it iterates. Leaving it here would report the same statement as
    # unreadable and excuse it with a claim, when it was in fact read.
    loop_digests = set()
    for _line, _names, _pred, digests in catalogue_drop_loops(rb):
        loop_digests |= digests
    unreadable = [u for u in unreadable if u[2] not in loop_digests]
    # Each EXECUTE body is one statement, so give it a terminator: the DROP TABLE
    # reader ends a statement at ';' or at the end of the text, and without
    # this every body after the first would run together into one.
    return ';\n'.join(readable), unreadable


def dropped_tables(rb: str) -> set:
    """Every relation a DROP TABLE statement removes, as (schema, name).

    DROP TABLE public.a, public.b; drops both, and reading only the first one
    reported the second as never dropped. The schema is kept because a rollback
    that drops archive.a does not remove a table created as public.a, and reading
    the bare name accepted it. An unqualified name is public: that is where this
    tree's migrations create their tables and what search_path resolves to. The
    same holds for a DROP TABLE inside a single-literal EXECUTE, whose text the
    caller appends here.
    """
    found = set()
    for statement in DROP_TABLE.findall(rb):
        for part in statement.split(','):
            m = RELATION.search(part.strip())
            if m:
                found.add(((m.group(1) or 'public').lower(), m.group(2).lower()))
    return found


REMOVAL_STATEMENT = re.compile(
    r'(?:DROP\s+FUNCTION|ALTER\s+FUNCTION\b[\s\S]*?\bRENAME\b|CREATE\s+OR\s+REPLACE\s+FUNCTION)',
    re.I)


MODE_WORDS = {'in', 'out', 'inout', 'variadic'}

# PostgreSQL treats these as the same type, so a DROP that names integer covers a
# function created as int. Without this, a real removal reads as a missing one.
TYPE_ALIASES = {
    'int': 'integer', 'int4': 'integer', 'integer': 'integer',
    'int2': 'smallint', 'smallint': 'smallint',
    'int8': 'bigint', 'bigint': 'bigint',
    'bool': 'boolean', 'boolean': 'boolean',
    'float8': 'double precision', 'double precision': 'double precision',
    'float4': 'real', 'real': 'real',
    'decimal': 'numeric', 'numeric': 'numeric',
    'varchar': 'character varying', 'character varying': 'character varying',
    'char': 'character', 'character': 'character',
    'timestamp with time zone': 'timestamptz', 'timestamptz': 'timestamptz',
    'timestamp without time zone': 'timestamp', 'timestamp': 'timestamp',
    'time with time zone': 'timetz', 'timetz': 'timetz',
    'time without time zone': 'time', 'time': 'time',
    'serial': 'integer', 'bigserial': 'bigint',
}


def signature(args: str) -> str:
    """Input-argument types of a function, the identity PostgreSQL itself uses.

    Parameter names, DEFAULT clauses, IN/OUT/VARIADIC markers and type modifiers
    are dropped: none of them distinguish one function from another. OUT-only
    parameters are not part of the identity either, so a DROP that names only the
    input types still covers the function it removes.
    """
    parts, current, depth = [], [], 0
    for ch in args:
        if ch in '([':
            depth += 1
        elif ch in ')]':
            depth -= 1
        if ch == ',' and depth == 0:
            parts.append(''.join(current))
            current = []
        else:
            current.append(ch)
    if ''.join(current).strip():
        parts.append(''.join(current))
    out = []
    for part in parts:
        text = re.split(r'\s+default\s+|\s*=\s*', part.strip(), maxsplit=1, flags=re.I)[0].strip()
        tokens = text.split()
        out_only = False
        while tokens and tokens[0].lower() in MODE_WORDS:
            mode = tokens[0].lower()
            if mode == 'out':
                out_only = True
            elif mode == 'inout':
                out_only = False
            tokens = tokens[1:]
        if len(tokens) > 1 and tokens[0].lower() not in TYPE_WORDS:
            tokens = tokens[1:]
        if not tokens or out_only:
            continue
        typ = re.sub(r'\s*\([^()]*\)', '', ' '.join(tokens)).strip().lower()
        out.append(TYPE_ALIASES.get(typ, typ))
    return ', '.join(out)

def statements(text: str):
    """Every statement in the text, split at top-level semicolons."""
    start = 0
    while start < len(text):
        end = _statement_end(text, start)
        chunk = text[start:end].strip()
        if chunk:
            yield chunk
        start = end + 1


NOARG_DROP = re.compile(
    r'\bdrop\s+function\s+(?:if\s+exists\s+)?(?:"?[\w$]+"?\.)?"?([\w$]+)"?\s*(?:;|\n|$)', re.I)


def removal_signatures(rb: str) -> set:
    """Every (name, argument types) the rollback drops, renames or re-creates."""
    found = set()
    for name, args in FUNCTION_REF.findall(rb) + REPLACED_FN.findall(rb):
        found.add((name.lower(), signature(args)))
    for name in NOARG_DROP.findall(rb):
        found.add((name.lower(), ''))
    return found


def removal_view(rb: str) -> str:
    """Only the statements that remove or restore a function.

    A function used to count as covered when its name appeared anywhere in the
    rollback. That counted a precondition - IF to_regprocedure('public.f(...)') IS
    NULL THEN RAISE - as the cleanup, so a rollback that checked for the function
    and never dropped it passed. Coverage is now a statement that drops, renames
    or re-creates the function, which is the only thing that changes it.
    """
    return ';\n'.join(st for st in statements(rb) if REMOVAL_STATEMENT.search(st))


def table_removed(name: str, rb: str, dropped=None) -> bool:
    """A table is gone only when the rollback drops or renames that table.

    The comparison is on (schema, name): a drop of another schema's table with the
    same name leaves this one in place.
    """
    if dropped is None:
        dropped = dropped_tables(rb)
    if ('public', name.lower()) in dropped:
        return True
    return bool(re.search(r'ALTER\s+TABLE\s+(?:IF\s+EXISTS\s+)?public\.' + re.escape(name) + r'\s+RENAME', rb, re.I))


def scope_key(text: str) -> str:
    """A gap name without its argument list, for comparing one branch with another.

    An entry's own keys carry the signature the excusal needs. The base comparison
    drops it, because a key written before signatures were compared would read as
    a widening on every branch that adopted them.
    """
    return re.sub(r'\s*\([^()]*\)', '', text)


def exemption_scope() -> dict:
    """Per migration, exactly what its entry excuses, as the base comparison reads it.

    The set holds a key per excused gap and one per claimed unreadable statement,
    so adding a gap to an existing entry - the way an exemption widens without the
    gated set changing - shows up as a key the base does not have.
    """
    scope = {}
    for stem, entry in EXEMPT.items():
        keys = {scope_key(text) for text in entry.get('gaps', ())}
        for kind, digests in (entry.get('unreadable_execute') or {}).items():
            for digest in digests:
                keys.add(f'{kind}:{digest}')
        scope[stem] = keys
    return scope


def check(stem: str) -> list:
    mig_path = MIG / f'{stem}.sql'
    rb_path = RB / f'{stem}_rollback.sql'
    if not mig_path.exists():
        return [f'{stem}: migration file is missing']
    if not rb_path.exists():
        return [f'{stem}: no rollback file at {rb_path.relative_to(ROOT)}']
    mig = strip_comments(mig_path.read_text())
    rb = strip_comments(rb_path.read_text())
    readable, unreadable = dynamic_ddl(rb)
    # The text inside a single-literal EXECUTE is real SQL, so compare it with
    # the rest. What cannot be read becomes a note on every gap this file finds,
    # because it may be the statement that would have removed the object.
    rb_view = rb + ('\n' + readable if readable else '')
    note = ''
    if unreadable:
        where = '; '.join(f'line {line}: {_short(statement)} [{digest}]'
                          for line, statement, digest in unreadable)
        note = (f' - and the rollback runs {len(unreadable)} {UNREADABLE_MARK} '
                f'({where}), so whether it removes this is not established')
    gaps = []
    tables = set(CREATE_TBL.findall(mig))
    dropped = dropped_tables(rb_view)
    removed = removal_signatures(removal_view(rb_view))
    by_loop = {n for _line, names, _pred, _digests in catalogue_loops_for(stem) for n in names}
    for name, args in sorted(set(CREATE_FN.findall(mig))):
        if name.lower() in by_loop:
            continue
        if (name.lower(), signature(args)) not in removed:
            gaps.append(f'{stem}: function {name}({signature(args)}) is created and never '
                        f'removed or restored{note}')
    for name, table in sorted(set(CREATE_TRG.findall(mig))):
        # A trigger on a table the rollback drops disappears with the table.
        if re.search(r'\b' + re.escape(name) + r'\b', rb_view):
            continue
        if table in tables and table_removed(table, rb_view, dropped):
            continue
        gaps.append(f'{stem}: trigger {name} on {table} is created and never dropped, and its table survives{note}')
    for name in sorted(tables):
        if not table_removed(name, rb_view, dropped):
            gaps.append(f'{stem}: table {name} is created and never dropped{note}')
    unscheduled = set(UNSCHEDULE.findall(rb_view)) | set(UNSCHEDULE_BY_ID.findall(rb_view))
    for job in sorted(set(CREATE_CRON.findall(mig))):
        if job not in unscheduled:
            gaps.append(f'{stem}: cron job {job} is scheduled and never unscheduled')
    return gaps


def gated_stems() -> set:
    """Every migration this gate covers, i.e. every one that can still fail.

    That is every migration except two kinds: a migration below PRE_RULE with no
    rollback file, and a migration whose every gap is named by its EXEMPT entry.
    A partially exempt migration is still gated, because a gap it does not name
    fails. tool/check_ci_lists.py reads this to prove a migration that was gated
    on the base branch is still gated here.
    """
    gated = set()
    for path in MIG.glob('*.sql'):
        stem = path.stem
        number = stem_number(stem)
        if (number is not None and number < PRE_RULE
                and not (RB / f'{stem}_rollback.sql').exists()):
            continue
        gaps = check(stem)
        entry = EXEMPT.get(stem, {})
        if entry_problems(stem, entry):
            gated.add(stem)
            continue
        if gaps and not [gap for gap in gaps if not excused_gap(stem, gap, entry)]:
            continue
        gated.add(stem)
    return gated


# The closed set of unreadable EXECUTE shapes an EXEMPT entry may name. Each one
# is a construct that has been read and cannot be parsed here, so an entry says
# which construct it is and on which lines. A kind that is not in this table is
# not a reason: free text would let a statement nobody looked at hide behind a
# sentence written months earlier.
UNREADABLE_KINDS = {
    'count_read': 'format(...) INTO a variable: a read that cannot change a table',
    'function_definition_replay': 'a body from pg_get_functiondef edited with replace(), re-applied to a function',
    'privilege_loop': 'format(...) REVOKE/GRANT over function privileges',
}

_UNREADABLE_CACHE = {}


def unreadable_statements(stem: str) -> dict:
    """digest -> the lines it sits on, for a rollback's unreadable EXECUTE statements."""
    if stem not in _UNREADABLE_CACHE:
        rb_path = RB / f'{stem}_rollback.sql'
        found = {}
        if rb_path.exists():
            _, unreadable = dynamic_ddl(strip_comments(rb_path.read_text()))
            for line, _statement, digest in unreadable:
                found.setdefault(digest, []).append(line)
        _UNREADABLE_CACHE[stem] = {d: sorted(lines) for d, lines in found.items()}
    return _UNREADABLE_CACHE[stem]


_LOOP_CACHE = {}


def catalogue_loops_for(stem: str):
    """The catalogue drop loops in this migration's rollback, read once."""
    if stem not in _LOOP_CACHE:
        rb_path = RB / f'{stem}_rollback.sql'
        _LOOP_CACHE[stem] = (catalogue_drop_loops(strip_comments(rb_path.read_text()))
                             if rb_path.exists() else [])
    return _LOOP_CACHE[stem]


def entry_problems(stem: str, entry) -> list:
    """What is wrong with an entry's unreadable_execute claim; empty when it holds.

    The claim has to name exactly the lines that are unreadable. A statement added
    on a line the claim does not name makes the two sets differ and the migration
    fails with both sets printed, so a new statement cannot hide behind an old
    reason. A line named but no longer unreadable fails the same way.
    """
    claim = entry.get('unreadable_execute')
    if claim is None:
        return []
    if not isinstance(claim, dict):
        return [f'{stem}: unreadable_execute must map a kind to line numbers, got '
                f'{type(claim).__name__}; kinds are ' + ', '.join(sorted(UNREADABLE_KINDS))]
    problems = []
    named = set()
    for kind, digests in claim.items():
        if kind not in UNREADABLE_KINDS:
            problems.append(f'{stem}: unknown unreadable_execute kind {kind!r}; kinds are '
                            + ', '.join(sorted(UNREADABLE_KINDS)))
            continue
        if (not isinstance(digests, list)
                or not all(isinstance(d, str) and re.fullmatch(r'[0-9a-f]{10}', d)
                           for d in digests)):
            problems.append(f'{stem}: unreadable_execute[{kind!r}] must be a list of '
                            f'10-character statement hashes')
            continue
        named.update(digests)
    actual = unreadable_statements(stem)

    def where(digests):
        if not digests:
            return 'nothing'
        parts = []
        for d in sorted(digests):
            if d in actual:
                parts.append(f'{d} (line {", ".join(str(n) for n in actual[d])})')
            else:
                parts.append(f'{d} (not in this rollback)')
        return ', '.join(parts)

    if named != set(actual):
        problems.append(
            f'{stem}: the unreadable_execute claim names {where(named)} but the rollback '
            f'runs unreadable EXECUTE statements {where(set(actual))}; name each one with '
            f'its kind, or make the statement readable')
    return problems


def excused_gap(stem: str, gap: str, entry) -> bool:
    """Is this gap answered by the migration's EXEMPT entry?

    A gap carrying the unreadable-EXECUTE note is answered only by a claim that
    holds for this file. Without one, the note stands: an exemption written for a
    different gap must not quietly cover a statement this file could not read.
    """
    if UNREADABLE_MARK in gap and ('unreadable_execute' not in entry
                                   or entry_problems(stem, entry)):
        return False
    return gap_text(stem, gap) in set(entry.get('gaps', ()))


def gap_text(stem: str, gap: str) -> str:
    """A gap line without its migration prefix or its unreadable-EXECUTE note.

    The note names the EXECUTE statements this file could not read, so it moves
    with every line number and every edit above it. An EXEMPT entry names the gap
    it answers, not where those statements sit in the file, so the note is
    stripped for the comparison. It still prints with the gap, so the unread
    statements stay named in the run output.
    """
    prefix = f'{stem}: '
    if gap.startswith(prefix):
        gap = gap[len(prefix):]
    cut = gap.find(' - and the rollback runs ')
    if cut >= 0 and UNREADABLE_MARK in gap[cut:]:
        gap = gap[:cut]
    return gap


def stem_number(stem: str):
    m = re.match(r'(\d+)', stem)
    return int(m.group(1)) if m else None


def main(argv):
    explicit = argv[1:]
    targets = explicit or sorted(p.stem for p in MIG.glob('*.sql'))
    clean = exempted = before_convention = 0
    failures = []
    used_exemptions = set()
    for stem in targets:
        for line, names, predicate, _digests in catalogue_loops_for(stem):
            print(f'{stem}: {len(names)} name(s) dropped by the catalogue loop at line {line} '
                  f'over pg_proc WHERE {predicate} - it drops every function of each named '
                  f'function in public, whatever its signature, so a reader checks that list '
                  f'covers every function this migration creates; a created name that is not '
                  f'in it is still a gap')
        gaps = check(stem)
        if not gaps:
            clean += 1
            if explicit:
                print(f'{stem}: rollback covers every created object')
            continue
        entry = EXEMPT.get(stem)
        if entry:
            used_exemptions.add(stem)
            problems = entry_problems(stem, entry)
            failures.extend(problems)
            remaining = [gap for gap in gaps if not excused_gap(stem, gap, entry)]
            if remaining:
                failures.extend(remaining)
            else:
                exempted += 1
            print(f'EXEMPT {stem}: {entry["reason"]}')
            for problem in problems:
                print(f'       FAILING: {problem}')
            for gap in gaps:
                text = gap_text(stem, gap)
                if excused_gap(stem, gap, entry):
                    mark = 'excused'
                elif UNREADABLE_MARK in gap:
                    mark = ("FAILING (add unreadable_execute to this entry with the "
                            "reason, or make the statement readable)")
                else:
                    mark = 'FAILING'
                print(f'       {mark}: {gap[len(stem) + 2:]}')
            continue
        number = stem_number(stem)
        if (number is not None and number < PRE_RULE
                and all('no rollback file' in gap for gap in gaps)):
            before_convention += 1
            continue
        failures.extend(gaps)
    # An exemption whose gap is gone has been fixed: the entry must go with it,
    # or the next real gap in that file inherits the reason.
    for stem, entry in sorted(EXEMPT.items()):
        if explicit and stem not in targets:
            continue
        actual = {gap_text(stem, gap) for gap in check(stem)}
        for text in sorted(set(entry.get('gaps', ())) - actual):
            print(f'STALE EXEMPT {stem}: no gap matches {text!r} any more; delete the entry',
                  file=sys.stderr)
            failures.append(f'{stem}: stale exemption for {text!r}')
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
