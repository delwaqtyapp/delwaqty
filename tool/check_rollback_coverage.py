#!/usr/bin/env python3
"""Prove that a migration's rollback removes what the migration creates.

check_rollback_sql.py proves a rollback parses. It cannot prove the rollback is
*complete*, and 749 shipped a rollback that left a cron job pointing at a
dropped function and a trigger pointing at a dropped trigger function. After
that rollback the cron errored every ten minutes and every assignment of a
captain to a non-batch cash order failed: the emergency path broke the exact
flow it exists for.

Every migration numbered 613 or above is gated. There is no opt-in list, and that
is the whole point: this check used to enforce three names somebody had remembered,
while 894 and 896 - two migrations in the settlement chain - reached master with no
rollback file at all. Nothing went red, because neither had ever joined the list. A
gate that can only catch what someone thought about is not a gate. PRE_RULE is one
named line covering the history that predates the convention; everything above it
needs its own reason to be excused.

A migration leaves the gate only through an EXEMPT entry, which carries a reason and
the exact objects it covers, one entry per object. Two kinds, because they mean
different things: `retained` says the rollback leaves the object on purpose and
dropping it would be the defect; `debt` says the gap is real and names the lane that
owns it. Both are printed on every run. Both go stale: an entry naming an object
that no longer has a gap fails the run, and so does an entry for a migration that is
not in this tree or is below PRE_RULE. A record of decisions that cannot notice a
decision being reversed is a list of lies that keeps the gate quiet.

An EXECUTE this file cannot read is classified by what it could still reach, not
excused by a shape somebody anticipated. 910 runs
`EXECUTE format('ALTER TABLE public.%I DROP COLUMN IF EXISTS %I', ...)` in a loop;
the table name is a placeholder, so the statement cannot be read as text - and it
cannot drop a table, create a function or touch a trigger, because that is not what
ALTER TABLE ... DROP COLUMN does. So it is named on the output as column-only and
counted against nothing. A closed list of unreadable kinds would have needed a code
change before an honest exemption could be written for it, which is the same defect
as the opt-in list one level down. When a statement genuinely could hide a removal,
the gap carries it, and an exemption for that statement has to carry its text and a
reason rather than a classification.

What is compared, per migration:
  - every function it creates (CREATE [OR REPLACE] FUNCTION public.x)
  - every trigger it creates (CREATE TRIGGER t)
  - every table it creates (CREATE TABLE [IF NOT EXISTS] public.t)
  - every cron job it schedules (cron.schedule('name', ...))

Coverage is a statement, not a mention. A function counts as covered when the
rollback drops, renames or re-creates it, and not when its name merely appears:
a precondition - IF to_regprocedure('public.f(...)') IS NULL THEN RAISE - mentions
the name and changes nothing, so a rollback that only checked for the function
used to pass. The same holds for tables, triggers and cron jobs: the rollback has
to remove them.

A body restored by reading and executing it is a restore, and it is followed
rather than trusted:

    v_def := pg_get_functiondef('public.f(uuid)'::regprocedure);
    EXECUTE v_def;

The name-anywhere rule passed that by accident, because the name is in the
literal, so it would have passed just as happily if the EXECUTE did nothing.
This resolves the variable from the pg_get_functiondef call in the same block,
carries it through replace(), and reads the EXECUTE. Inside an IF the condition
decides: a precondition (to_regprocedure(...), IF EXISTS) is the rollback asking
whether there is anything to restore, and counts; any other condition is a
restore that happens sometimes, which is reported as a gap.

Three readings that look like coverage and are not, each of them a mistake this
file made before it was corrected here:

  * A trigger is not a function. DROP TRIGGER is not a function removal, so the
    function-only removal view never contains it; a trigger is read from the
    rollback directly, by name.
  * A DROP TABLE inside a single-literal EXECUTE is a drop. 876 removes both of
    its tables that way, and reading only plain SQL reported them as gaps.
  * A capture table is not an orphan. 880 writes its pre-state into a table
    before it revokes anything, its rollback reads that table to know what to put
    back, and it refuses to run without it. Such a table is left for the migration
    to manage, and only when all three of these hold: this migration creates it,
    the rollback reads rows from it rather than mentioning its name, and the run
    prints the table and the statement it was read from.

The check prints what each conclusion rests on - which statement removed or
restored the object, or that nothing did - so a pass can be read, not just
believed. Columns added to pre-existing tables are deliberately not compared:
their rollback is a DROP COLUMN in a table that stays, and the noise from
inherited defaults would hide the real gaps.

Usage:
    python3 tool/check_rollback_coverage.py [migration...]
Exit 1 on the first migration with a gap.
"""

import hashlib
import os
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MIG = ROOT / 'supabase' / 'migrations'
RB = ROOT / 'supabase' / 'rollback'

# ---- the policy -----------------------------------------------------------
#
# Everything at or above PRE_RULE is gated. There is no opt-in list, because an
# opt-in list only ever checks the migrations somebody remembered to add: three
# names were enforced while 894 and 896 - two migrations in the settlement chain -
# reached master with no rollback file at all, and nothing went red, because
# neither had ever joined the list. A gate that can only catch what someone
# thought about is not a gate.
#
# So the default is closed, and the exceptions are named. A migration leaves the
# gate only through an EXEMPT entry, which carries a reason and the exact objects
# it covers. Nothing is excused by silence, and nothing is excused by being old.
PRE_RULE = 613
PRE_RULE_REASON = ('written before the rollback convention existed: there is no '
                   'supabase/rollback file for it to check. One named line covers the '
                   'history; every migration from here up needs its own reason.')

# One entry per migration that must not fail the gate, and the exact objects whose
# gap that entry covers. Two kinds, because they mean different things and a reader
# has to be able to tell them apart at a glance:
#
#   retained - the rollback leaves the object on purpose, and the reason is the
#              decision. The object is not a defect; dropping it would be.
#   debt     - a real gap that nobody has closed yet, with the lane that owns it.
#
# Both are printed on every run, and both go stale: an entry naming an object that
# no longer has a gap fails the run, and so does an entry naming a migration that
# is not in this tree. A record of decisions that cannot notice a decision being
# reversed is a list of lies that keeps the gate quiet - the same rot as an
# allowlist, only slower and better dressed.
EXEMPT = {
    '616_commission_silent_rates': {
        'kind': 'debt', 'owner': 'unowned',
        'reason': 'no rollback file at all: the gap stands, and the entry is here so the '
                  'gap is named on every run instead of being invisible',
        'objects': ['rollback file'],
    },
    '617_platform_discovery_8_25': {
        'kind': 'retained',
        'reason': 'the rollback keeps commission_rate_missing_events on purpose: its own '
                  'comment says dropping it would lose the alert history it exists to keep',
        'objects': ['table commission_rate_missing_events'],
    },
    '640_number_sharing_opt_in': {
        'kind': 'debt', 'owner': 'unowned',
        'reason': 'no rollback file at all: the gap stands',
        'objects': ['rollback file'],
    },
    '641_product_images': {
        'kind': 'debt', 'owner': 'merchant team',
        'reason': 'the rollback drops the bucket policies and leaves '
                  '_product_image_storage_prefix() behind: a real gap, not a retention',
        'objects': ['function _product_image_storage_prefix()'],
    },
    '788_delivery_recipient_contact': {
        'kind': 'retained',
        'reason': 'the rollback keeps order_recipient_phones on purpose: it holds real '
                  'recipient details written while 788 was live, and dropping it would '
                  'destroy the only record of them',
        'objects': ['table order_recipient_phones'],
    },
    '894_handoff_settlement': {
        'kind': 'debt', 'owner': 'money chain',
        'reason': 'no rollback file at all. This is one of the two settlement-chain '
                  'migrations that reached master while the gate was opt-in, which is the '
                  'case for the default being closed',
        'objects': ['rollback file'],
    },
    '896_delivery_code_settlement': {
        'kind': 'debt', 'owner': 'money chain',
        'reason': 'no rollback file at all: the second of the two',
        'objects': ['rollback file'],
    },
    '910_704_repair_align_prod': {
        'kind': 'retained',
        'reason': "the rollback's own header says it does not drop "
                  'product_selling_units_910_backup or products_910_unit_columns_backup: '
                  'they are the only recovery copy of the values the repair destroyed, so '
                  'dropping them to satisfy this check would delete the thing the rollback '
                  'exists to protect',
        'objects': ['table product_selling_units_910_backup',
                    'table products_910_unit_columns_backup'],
    },
}


def stem_number(stem: str):
    m = re.match(r'^(\d+)', stem)
    return int(m.group(1)) if m else None


def gated(stem: str) -> bool:
    n = stem_number(stem)
    return n is not None and n >= PRE_RULE


def gap_object(gap: str):
    """The object a gap line is about, in the form an EXEMPT entry names it.

    Derived from the gap rather than re-parsed from the migration, so an entry and
    the verdict it answers cannot describe different things.
    """
    text = gap.split(': ', 1)[1] if ': ' in gap else gap
    m = re.match(r'^table (\S+) (?:is created and never dropped|is renamed to)', text)
    if m:
        return f'table {m.group(1)}'
    m = re.match(r'^function (\S+) is (?:created and never removed or restored|restored only under)', text)
    if m:
        return f'function {m.group(1)}'
    m = re.match(r'^trigger (\S+) on (\S+) ', text)
    if m:
        return f'trigger {m.group(1)} on {m.group(2)}'
    m = re.match(r'^cron job (\S+) is scheduled', text)
    if m:
        return f'cron job {m.group(1)}'
    if 'no rollback file' in text:
        return 'rollback file'
    if 'migration file is missing' in text:
        return 'migration file'
    return None


def exempt_problems(stem: str, entry, gaps) -> list:
    """What is wrong with an EXEMPT entry; empty when it holds.

    An entry answers exactly the objects it names. An object it names that no
    longer has a gap is a decision that has been reversed, and the entry has to go
    with it - that is what stops this table from becoming a place where a fixed
    gap stays excused forever.
    """
    problems = []
    if not isinstance(entry, dict):
        return [f'{stem}: EXEMPT entry must be a dict, got {type(entry).__name__}']
    if entry.get('kind') not in ('retained', 'debt'):
        problems.append(f"{stem}: EXEMPT kind must be 'retained' or 'debt', got "
                        f"{entry.get('kind')!r}")
    if not str(entry.get('reason') or '').strip():
        problems.append(f'{stem}: EXEMPT entry has no reason')
    if entry.get('kind') == 'debt' and not str(entry.get('owner') or '').strip():
        problems.append(f'{stem}: a debt entry has to name the lane that owns it')
    named = entry.get('objects') or []
    if not isinstance(named, list) or not all(isinstance(x, str) for x in named):
        return problems + [f'{stem}: EXEMPT objects must be a list of strings']
    actual = {gap_object(g) for g in gaps}
    for obj in named:
        if obj not in actual:
            problems.append(
                f'{stem}: EXEMPT names `{obj}`, which is not a gap in this tree any more. '
                f'A decision that has been reversed has to leave this table, or the table '
                f'stops describing reality')
    return problems


# A name is not a signature: a rollback that drops another overload of the same
# name leaves the function the migration created callable.
# A function declaration, up to its opening parenthesis. The argument list is
# read by _balanced(), not by a regex: `(p_at timestamptz DEFAULT now())` ends at
# the closing parenthesis of now() if a regex reads it, and the checker then
# records f(timestamptz) - a signature that does not exist - and reports a
# rollback that drops f(timestamptz, uuid) as missing.
DECL = re.compile(
    r'\b(CREATE\s+(?:OR\s+REPLACE\s+)?FUNCTION|DROP\s+FUNCTION|ALTER\s+FUNCTION)'
    r'\s+(?:IF\s+EXISTS\s+)?public\.([a-z0-9_]+)\s*\(', re.I)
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



def _balanced(text: str, open_idx: int):
    """The text inside the parentheses that start at open_idx, and the close index.

    Quoted literals are skipped, including '' escapes and "identifiers", so a
    parenthesis inside a DEFAULT or a body string does not close the list.
    """
    depth = 0
    i = open_idx
    while i < len(text):
        ch = text[i]
        if ch == "'":
            i += 1
            while i < len(text):
                if text[i] == "'":
                    if i + 1 < len(text) and text[i + 1] == "'":
                        i += 2
                        continue
                    break
                i += 1
        elif ch == '"':
            i += 1
            while i < len(text) and text[i] != '"':
                i += 1
        elif ch == '(':
            depth += 1
        elif ch == ')':
            depth -= 1
            if depth == 0:
                return text[open_idx + 1:i], i
        i += 1
    return None, None


def function_decls(text: str, kinds=("create", "drop", "alter"), with_tail=False):
    """Every public function declaration in the text, with its full argument list.

    kinds selects what is returned: "create" for CREATE [OR REPLACE], "drop" for
    DROP, "alter" for ALTER. Creation and removal are read the same way, because
    a signature has to compare against a signature.

    with_tail also returns what follows the argument list up to the statement's
    semicolon, because ALTER FUNCTION is not one thing: `RENAME TO` and
    `SET SCHEMA` take the old signature away, and `SET search_path = public` does
    not touch it at all.
    """
    out = []
    for m in DECL.finditer(text):
        verb = m.group(1).upper()
        kind = "create" if verb.startswith("CREATE") else ("drop" if verb.startswith("DROP") else "alter")
        if kind not in kinds:
            continue
        inner, end = _balanced(text, m.end() - 1)
        if inner is None:
            continue
        if with_tail:
            stop = _statement_end(text, end) if end is not None else len(text)
            out.append((m.group(2).lower(), inner, text[end + 1:stop]))
        else:
            out.append((m.group(2).lower(), inner))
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


# A DROP TABLE ends at the next ';' or at the end of the text: the body of a
# single-literal EXECUTE arrives here without its terminator. CASCADE and RESTRICT
# are drop behavior, not relations, so they come off before the list is split;
# reading them as names is how DROP TABLE public.a CASCADE reported CASCADE.
# VIEW as well as TABLE: 653 puts an INSTEAD OF UPDATE trigger on the deliveries
# view, and its rollback removes that trigger by dropping the view. A DROP TABLE
# reader does not see it, so the trigger read as left behind when it was gone.
DROP_TABLE = re.compile(
    r'DROP\s+(?:TABLE|VIEW|MATERIALIZED\s+VIEW)\s+(?:IF\s+EXISTS\s+)?([^;]+?)'
    r'(?:\s+(?:CASCADE|RESTRICT))?\s*(?:;|$)', re.I)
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


def _literal_spans(text: str):
    """(start, end) for every single-quoted literal, quotes included."""
    spans, i, n = [], 0, len(text)
    while i < n:
        if text[i] != "'":
            i += 1
            continue
        j = i + 1
        while j < n:
            if text[j] == "'" and j + 1 < n and text[j + 1] == "'":
                j += 2
                continue
            if text[j] == "'":
                break
            j += 1
        end = min(j + 1, n)
        spans.append((i, end))
        i = end
    return spans


def code_view(sql: str) -> str:
    """The text with quoted literals blanked, except where a literal is executed.

    A DROP FUNCTION inside a string is a message, a comment, or a row of data; it
    removes nothing. The mirror of the ALTER FUNCTION hole: there a mention counted
    as an action, here text that never runs counts as one. So a literal's contents
    are blanked before any statement is scanned - except a literal that is the
    argument of an EXECUTE, because that one is the statement that runs.

    Newlines inside a blanked literal are kept so every reported line number still
    points at the same place. Dollar-quoted bodies are left alone: a DO $b$ ... $b$
    body is code.
    """
    spans = _literal_spans(sql)
    # Ranges of EXECUTE statements, found outside literals.
    executes, i, n = [], 0, len(sql)
    while i < n:
        span = next((sp for sp in spans if sp[0] <= i < sp[1]), None)
        if span:
            i = span[1]
            continue
        m = re.compile(r'\bEXECUTE\b', re.I).match(sql, i)
        if m:
            executes.append((m.start(), _statement_end(sql, m.end())))
            i = m.end()
            continue
        i += 1
    out = list(sql)
    for start, end in spans:
        if any(a <= start < b for a, b in executes):
            # The statement that runs: keep its text, drop the quotes around it, so
            # a scan sees the DDL and not the punctuation. The inner quotes of an
            # escaped '' stay, because there they are data.
            if out[start] != '\n':
                out[start] = ' '
            if end - 1 > start and out[end - 1] != '\n':
                out[end - 1] = ' '
            continue
        for k in range(start, end):
            if out[k] != '\n':
                out[k] = ' '
    return ''.join(out)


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
    for statement in DROP_TABLE.findall(code_view(rb)):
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


# The two ALTER FUNCTION forms that take the old signature away. Everything else
# under ALTER - SET search_path, SET SECURITY DEFINER, OWNER TO, RESET - leaves the
# function callable under the same signature, so counting those as removals let a
# rollback pass coverage for a function it never removed: a migration creating
# public.f(uuid) was "covered" by a rollback that only re-set its search_path.
ALTER_REMOVES = re.compile(r'^\s*(?:RENAME\s+TO|SET\s+SCHEMA)\b', re.I)


def removal_signatures(rb: str) -> set:
    """Every (name, argument types) the rollback drops, renames or re-creates."""
    code = code_view(rb)
    found = set()
    for name, args in function_decls(code, ("drop", "create")):
        found.add((name.lower(), signature(args)))
    for name, args, tail in function_decls(code, ("alter",), with_tail=True):
        if ALTER_REMOVES.match(tail or ""):
            found.add((name.lower(), signature(args)))
    for name in NOARG_DROP.findall(code):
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
    code = code_view(rb)
    return ';\n'.join(st for st in statements(code) if REMOVAL_STATEMENT.search(st))


RENAME_TABLE = re.compile(
    r'ALTER\s+TABLE\s+(?:IF\s+EXISTS\s+)?(?:public\.)?([a-z0-9_]+)\s+RENAME\s+TO\s+(?:public\.)?([a-z0-9_]+)',
    re.I)


def table_renames(rb: str) -> dict:
    """{old name: new name} for every table this rollback renames.

    A rename is not a removal, and this is the difference the check used to miss.
    The relation keeps its rows, its indexes, its triggers and its grants, under
    another name. Counting a rename as "gone" credited a rollback for removing
    something that is still there - and a trigger on that table is still there too,
    bound to the new name, so a verdict of "removed" has to say what it was removed
    from and be right about it.
    """
    return {m.group(1).lower(): m.group(2).lower()
            for m in RENAME_TABLE.finditer(code_view(rb))}


def table_removed(name: str, rb: str, dropped=None, seen=None) -> bool:
    """A table is gone only when the rollback DROPs that table.

    The comparison is on (schema, name): a drop of another schema's table with the
    same name leaves this one in place. A rename moves the relation rather than
    removing it, so it is not a removal here - see table_renames().
    """
    if dropped is None:
        dropped = dropped_tables(rb)
    if ('public', name.lower()) in dropped:
        return True
    # A rename moves the relation, and a drop of the new name removes it. Reading
    # only the original name reported a valid rollback as leaving the table behind:
    # `ALTER TABLE public.a RENAME TO public.a_old; DROP TABLE public.a_old;` is a
    # removal, and it is the shape a rollback uses when it wants the rows gone but
    # the name free for the next create.
    seen = seen or set()
    key = name.lower()
    if key in seen:
        return False
    seen.add(key)
    renamed = table_renames(rb)
    if key in renamed:
        return table_removed(renamed[key], rb, dropped, seen)
    return False



DO_BLOCK = re.compile(r'\bDO\s+\$([A-Za-z_0-9]*)\$([\s\S]*?)\$\1\$', re.I)
FN_DEF_READ = re.compile(
    r'([A-Za-z_0-9]+)\s*:=\s*pg_get_functiondef\(\s*\'public\.([a-z0-9_]+)\(([^\']*)\)\'::regprocedure\s*\)',
    re.I)
FN_DEF_COPY = re.compile(r'([A-Za-z_0-9]+)\s*:=\s*replace\(\s*([A-Za-z_0-9]+)\s*,', re.I)
# A replace() that edits the parameter list changes which function the body
# creates. ', p_expected_driver_id uuid)' -> ')' turns the five-argument body
# into the four-argument one, so the EXECUTE that follows restores the
# four-argument function, not the one the body was read from.
ARG_EDIT = re.compile(
    r"replace\(\s*([A-Za-z_0-9]+)\s*,\s*'(\s*,\s*[A-Za-z_0-9]+\s+[^']*?\))\s*'\s*,\s*'(\s*\))\s*'\)", re.I)
EXEC_VAR = re.compile(r'\bEXECUTE\s+(?:replace\(\s*)?([A-Za-z_0-9]+)', re.I)
PRECONDITION = re.compile(r'to_reg(?:procedure|class|type|role)\s*\(|IF\s+EXISTS', re.I)


def _enclosing_if(body: str, idx: int):
    """The condition of the IF block that contains idx, or None.

    Counted rather than parsed: IF opens a block at its THEN, END IF closes one.
    Good enough for the shape these rollbacks use, and it is only asked about the
    statement directly under an IF.
    """
    depth = 0
    last_open = None
    for m in re.finditer(r'\bIF\b|\bEND\s+IF\b', body[:idx], re.I):
        if m.group(0).upper().startswith('END'):
            depth = max(0, depth - 1)
            if depth == 0:
                last_open = None
        else:
            depth += 1
            if depth == 1:
                last_open = m.end()
    if depth == 0 or last_open is None:
        return None
    then = re.search(r'\bTHEN\b', body[last_open:], re.I)
    cond = body[last_open:last_open + then.start()] if then else body[last_open:last_open + 200]
    return ' '.join(cond.split())


def execute_restores(rb: str):
    """Functions a rollback writes back through EXECUTE, and the statement that does it.

    A body restored by reading it first and executing it afterwards is a restore:

        v_def := pg_get_functiondef('public.f(uuid)'::regprocedure);
        v_def := replace(v_def, ', p_extra uuid)', ')');
        EXECUTE v_def;

    The name-anywhere rule passed that by accident, because the function's name
    appears in the pg_get_functiondef literal - it never read the EXECUTE, so it
    would have passed just as happily if the statement did nothing. This follows
    it instead.

    Every read, copy, edit and EXECUTE is walked in source order, and each
    EXECUTE is resolved against the binding that exists at that position. A block
    that reads f into v, executes v, reads g into v and executes v again restores
    both; resolving every EXECUTE against the last read would credit g twice and
    lose f.

    A restore is only counted when it always happens. Inside an IF the condition
    decides: a precondition - `to_regprocedure(...) IS NOT NULL`, `IF EXISTS` - is
    the rollback asking whether there is anything to restore, and that counts. Any
    other condition is a rollback that restores sometimes, which is a gap and not
    coverage. An unconditional restore is never downgraded by a later conditional
    one for the same signature.

    A replace() that edits the parameter list names a different function only when
    the pre-edit signature is dropped in the same block: that is the evidence that
    the edit renames the function rather than editing its body. Without the drop,
    the signature that was read is the signature that is restored.

    Returns {(name, sig): (line, statement, condition-or-None)}.
    """
    found = {}
    for block in DO_BLOCK.finditer(rb):
        body = block.group(2)
        base = block.start(2)
        bindings = {}
        drops = set()
        for name, args in function_decls(body, ("drop",)):
            drops.add((name, signature(args)))
        steps = []
        for m in FN_DEF_READ.finditer(body):
            steps.append((m.start(), "read", m))
        for m in FN_DEF_COPY.finditer(body):
            steps.append((m.start(), "copy", m))
        for m in EXEC_VAR.finditer(body):
            steps.append((m.start(), "exec", m))
        for _pos, kind, m in sorted(steps, key=lambda x: x[0]):
            if kind == "read":
                read_cond = _enclosing_if(body, m.start())
                if read_cond is not None and PRECONDITION.search(read_cond):
                    read_cond = None
                bindings[m.group(1).lower()] = (
                    m.group(2).lower(), signature(m.group(3)), "", read_cond)
                continue
            if kind == "copy":
                src = m.group(2).lower()
                if src in bindings:
                    bindings[m.group(1).lower()] = bindings[src]
                continue
            var = m.group(1).lower()
            if var not in bindings:
                continue
            name, sig, note, read_cond = bindings[var]
            end = _statement_end(body, m.end())
            statement = ' '.join(body[m.start():end].split())
            line = rb.count('\n', 0, base + m.start()) + 1
            cond = _enclosing_if(body, m.start())
            if cond is not None and PRECONDITION.search(cond):
                cond = None
            # The read decides too. `IF <anything else> THEN v := pg_get_functiondef(...)
            # END IF; EXECUTE v;` executes a variable that may never have been set -
            # an unconditional-looking restore that only happens sometimes.
            if cond is None and read_cond is not None:
                cond = read_cond
                statement += f" (read only when: {read_cond})"
            # A restore that always happens is not made conditional by a later one
            # that does not: `EXECUTE v; ... IF x THEN EXECUTE v; END IF;` restores
            # on every path, and letting the second record overwrite the first
            # reported the rollback as conditional - a gap invented by the order the
            # statements happen to be written in.
            prior = found.get((name, sig))
            if prior is not None and prior[2] is None and cond is not None:
                continue
            found[(name, sig)] = (line, statement + (f" {note}" if note else ""), cond)
        # A parameter list edited by replace() names a different function, and
        # only the drop of the pre-edit signature proves that is what happened.
        for m in ARG_EDIT.finditer(body):
            var = m.group(1).lower()
            if var not in bindings:
                continue
            name, sig, _note, _read_cond = bindings[var]
            if (name, sig) not in drops:
                continue
            parts = [a for a in (x.strip() for x in sig.split(',')) if a]
            edited_sig = ', '.join(parts[:-1])
            line = rb.count('\n', 0, base + m.start()) + 1
            for (n2, s2), (l2, st2, c2) in list(found.items()):
                if n2 != name or s2 != sig:
                    continue
                found.pop((n2, s2))
                found[(name, edited_sig)] = (
                    l2,
                    f"{st2} after its parameter list was cut at line {line}",
                    c2,
                )
    return found


def capture_read(name: str, rb: str):
    """The statement that restores from the table, or None.

    A name is not a read, and a read is not a restore. `WHERE c.relname =
    'admin_permission_denials'` mentions the table and knows nothing about it; a
    `SELECT count(*) FROM public.x` reads it and decides nothing; a rollback can
    leave an ordinary table full of rows behind and still report coverage if any
    mention counts.

    What makes a table a capture table is the rollback walking the rows it saved
    and acting on each one: `FOR r IN SELECT ... FROM public.x LOOP`, where the
    loop body is the restore. That is the shape 880 has, and it is the shape that
    means dropping the table would destroy the only record of what to put back.
    Anything less is a gap.
    """
    loop_re = re.compile(r'\bFOR\s+[A-Za-z_0-9]+\s+IN\b([\s\S]{0,3000}?)\bLOOP\b', re.I)
    for m in loop_re.finditer(rb):
        if re.search(r'\bFROM\s+(?:ONLY\s+)?public\.' + re.escape(name) + r'\b', m.group(1), re.I):
            line = rb.count('\n', 0, m.start()) + 1
            return line, ' '.join(m.group(0).split())
    return None


COLUMN_LEVEL = re.compile(r'\b(?:ADD|DROP|ALTER)\s+COLUMN\b', re.I)


def unreadable_reach(statement: str) -> set:
    """What kinds of object an EXECUTE this file cannot read could still affect.

    Unreadable is not the same as unknowable. 910 runs

        EXECUTE format('ALTER TABLE public.%I DROP COLUMN IF EXISTS %I', ...)

    inside a loop over a catalogue query. The table name is a placeholder, so the
    statement cannot be read as text - and it still cannot drop a table, create a
    function or touch a trigger, because that is not what ALTER TABLE ... DROP
    COLUMN does. Treating it as unreadable made every question this file asks about
    that rollback unanswerable, which forced an exemption for a statement that
    answers all of them.

    That is the structural answer, and it is the one that lasts: a closed list of
    shapes the author anticipated needs a code change for every shape nobody
    anticipated. The skeleton of the statement is enough to say what it can reach.
    """
    m = re.search(r"'((?:[^']|'')*)'", statement)
    skeleton = m.group(1).replace("''", "'").upper() if m else ''
    if not skeleton.strip():
        return {'unknown'}
    if (re.match(r'\s*ALTER\s+(?:TABLE|VIEW)\b', skeleton) and COLUMN_LEVEL.search(skeleton)
            and not re.search(r'\bRENAME\b|\bDROP\s+TABLE\b', skeleton)):
        return {'columns'}
    reach = set()
    if re.search(r'\b(?:DROP|CREATE|ALTER)\s+(?:TABLE|VIEW|MATERIALIZED\s+VIEW)\b', skeleton):
        reach.add('relations')
    if re.search(r'\bFUNCTION\b|\bPROCEDURE\b', skeleton):
        reach.add('functions')
    if re.search(r'\bTRIGGER\b', skeleton):
        reach.add('triggers')
    if re.search(r'\bCRON\.', skeleton):
        reach.add('cron')
    return reach or {'unknown'}


def _unreadable_for(unreadable, kind):
    """The unreadable EXECUTEs that could still affect a gap of this kind."""
    out = []
    for entry in unreadable:
        reach = unreadable_reach(entry[1])
        if 'unknown' in reach or kind in reach:
            out.append(entry)
    return out


def unreadable_executes(rb: str):
    """EXECUTE statements whose effect this file cannot follow, with their line."""
    _readable, unreadable = dynamic_ddl(rb)
    return unreadable


def _unreadable_note(entries):
    """The tail a gap carries when an EXECUTE could still be hiding the removal."""
    if not entries:
        return ''
    return (' - and the rollback runs %d EXECUTE statement(s) this file cannot follow '
            '(%s), so whether it removes this is not established'
            % (len(entries), '; '.join(f'line {l}: {_short(s)}' for l, s, _d in entries)))


def coverage(stem: str):
    """(gaps, notes) for one migration. Notes say what each covered object rests on."""
    mig_path = MIG / f'{stem}.sql'
    rb_path = RB / f'{stem}_rollback.sql'
    if not mig_path.exists():
        return [f'{stem}: migration file is missing'], []
    if not rb_path.exists():
        return [f'{stem}: no rollback file at {rb_path.relative_to(ROOT)}'], []
    mig = strip_comments(mig_path.read_text())
    rb = strip_comments(rb_path.read_text())
    removed = removal_signatures(rb)
    loops = catalogue_drop_loops(rb)
    restored = execute_restores(rb)
    readable, unreadable = dynamic_ddl(rb)
    # dynamic_ddl reports every EXECUTE it cannot read on its own; the ones
    # execute_restores followed are read, so they are not unreadable any more.
    followed = {entry[0] for entry in restored.values()}
    unreadable = [u for u in unreadable if u[0] not in followed]
    dropped = dropped_tables(rb) | dropped_tables(readable)
    renames = table_renames(rb)
    gaps, notes = [], []
    # Statements that were unreadable and cannot reach anything this file asks
    # about. Said out loud on every run rather than dropped in silence: a
    # classification that hides a statement is an exemption with a nicer name.
    column_only = [u for u in unreadable if unreadable_reach(u[1]) == {'columns'}]
    if column_only:
        notes.append('CLASSIFIED %d EXECUTE statement(s) are unreadable as text and can '
                     'only touch columns, so they cannot remove a table, a function, a '
                     'trigger or a cron job: %s'
                     % (len(column_only),
                        '; '.join(f'line {l}: {_short(s)}' for l, s, _d in column_only)))
    tables = set(CREATE_TBL.findall(mig))

    for name, args in sorted(set(function_decls(mig, ("create",)))):
        name = name.lower()
        sig = signature(args)
        label = f'{name}({sig})'
        if (name, sig) in removed:
            notes.append(f'{label} removed or re-created by a removal statement')
            continue
        loop_hit = next((l for l in loops if name in l[1]), None)
        if loop_hit:
            notes.append(f'{label} dropped by the catalogue loop at line {loop_hit[0]} '
                         f'(names it iterates: {", ".join(sorted(loop_hit[1]))})')
            continue
        if (name, sig) in restored:
            line, statement, cond = restored[(name, sig)]
            if cond:
                gaps.append(f'{stem}: function {label} is restored only under `{cond}` '
                            f'(line {line}: {statement}) - a restore that happens sometimes '
                            f'is a gap, not coverage')
            else:
                notes.append(f'{label} restored by `{statement}` at line {line}')
            continue
        detail = _unreadable_note(_unreadable_for(unreadable, 'functions'))
        gaps.append(f'{stem}: function {label} is created and never removed or restored{detail}')

    for name, table in sorted(set(CREATE_TRG.findall(mig))):
        # DROP TRIGGER is not a function removal, so it is not in the removal
        # view; a trigger is gone when the rollback drops it by name.
        if re.search(r'\bDROP\s+TRIGGER\s+(?:IF\s+EXISTS\s+)?' + re.escape(name) + r'\b', rb, re.I):
            notes.append(f'trigger {name} on {table} dropped by the rollback')
            continue
        # The trigger goes with its relation, and it does not matter who created
        # that relation: 653 puts a trigger on the deliveries view, which 577
        # created, and its rollback removes the trigger by dropping the view.
        # Requiring the migration to have created the relation reported a removed
        # trigger as left behind.
        if table_removed(table, rb, dropped):
            notes.append(f'trigger {name} goes with {table}, which the rollback drops')
            continue
        # The verdict has to be bound to the relation the trigger lives on. A
        # rollback that renames the table does not remove the trigger: PostgreSQL
        # keeps it, on the new name, still firing. Crediting that as a removal is a
        # check that any rename can satisfy.
        if table in renames:
            gaps.append(f'{stem}: trigger {name} on {table} survives - the rollback renames '
                        f'{table} to {renames[table]}, and a rename keeps the trigger on the '
                        f'new relation')
            continue
        gaps.append(f'{stem}: trigger {name} on {table} is created and never dropped, '
                    f'and its table survives'
                    + _unreadable_note(_unreadable_for(unreadable, 'triggers')))
    for name in sorted(tables):
        if table_removed(name, rb, dropped):
            notes.append(f'table {name} dropped by the rollback')
            continue
        if name in renames:
            gaps.append(f'{stem}: table {name} is renamed to {renames[name]} and still exists - '
                        f'a rename keeps the rows, the indexes, the triggers and the grants, '
                        f'so nothing was removed')
            continue
        # A capture table is one the rollback reads as its restore source: 880
        # writes the pre-state into one before it revokes anything, and its
        # rollback refuses to run without it, on purpose and twice - it refuses
        # when the table is absent, and it is re-runnable because the table is
        # still there. Dropping it to satisfy this check would delete the only
        # record of what to put back and break the second run.
        #
        # Three conditions, all of them checked here and printed on every run:
        #   1. this migration creates the table. True by construction - this loop
        #      walks CREATE TABLE statements out of the migration and nothing else,
        #      so a table another migration created never reaches this branch.
        #   2. the rollback reads rows from it, rather than mentioning the name.
        #      A read is a statement that selects from the table or writes to it;
        #      a name inside a catalogue predicate or a string is not a read.
        #   3. the run says which table and which statement. A carve-out nobody
        #      can see on the output is an exemption with a nicer name.
        read = capture_read(name, rb)
        if read:
            line, statement = read
            notes.append(f'table {name} is a capture table this migration creates: the '
                         f'rollback reads it at line {line} as its restore source '
                         f'(`{_short(statement)}`), so it is left for the migration to manage')
            continue
        gaps.append(f'{stem}: table {name} is created and never dropped, and the rollback '
                    f'does not read it as a restore source'
                    + _unreadable_note(_unreadable_for(unreadable, 'relations')))
    unscheduled = set(UNSCHEDULE.findall(rb)) | set(UNSCHEDULE_BY_ID.findall(rb))
    for job in sorted(set(CREATE_CRON.findall(mig))):
        if job in unscheduled:
            notes.append(f'cron job {job} unscheduled')
        else:
            gaps.append(f'{stem}: cron job {job} is scheduled and never unscheduled'
                        + _unreadable_note(_unreadable_for(unreadable, 'cron')))
    return gaps, notes


def check(stem: str) -> list:
    return coverage(stem)[0]


def new_against(ref: str):
    """Migration stems that are new in this tree relative to ref's merge base.

    The merge base, not the tip: a long-lived branch is judged by what it adds,
    not by everything that moved on master while it was open.

    A rename is a removal plus an addition - the new path is new - so a migration
    that was renumbered at merge time is enforced here under the number it landed
    with, whatever it was called when its pull request was checked. That is why
    this rule does not care about the numbering scheme at all: a file that is new
    is new.

    Returns None when the answer cannot be computed, which the caller must not
    read as "nothing is new".
    """
    try:
        mb = subprocess.run(["git", "merge-base", "HEAD", ref],
                            capture_output=True, text=True, check=False)
        if mb.returncode != 0 or not mb.stdout.strip():
            return None
        sha = mb.stdout.strip()
        ls = subprocess.run(["git", "ls-tree", "--name-only", "-r", "--full-tree", sha,
                             "--", "supabase/migrations"],
                            capture_output=True, text=True, check=False)
        if ls.returncode != 0:
            return None
        there = {Path(line).stem for line in ls.stdout.splitlines() if line.endswith(".sql")}
        here = {path.stem for path in MIG.glob("*.sql")}
        return here - there
    except OSError:
        return None


def not_gated_with_objects():
    """Migrations below PRE_RULE that create something, so the exclusion has a size."""
    out = []
    for path in sorted(MIG.glob('*.sql')):
        stem = path.stem
        if gated(stem):
            continue
        sql = strip_comments(path.read_text())
        if (function_decls(sql, ("create",)) or CREATE_TRG.search(sql)
                or CREATE_TBL.search(sql) or CREATE_CRON.search(sql)):
            out.append(stem)
    return out


def main(argv):
    args = [a for a in argv[1:] if not a.startswith("--")]
    base = None
    for a in argv[1:]:
        if a.startswith("--base="):
            base = a.split("=", 1)[1]
    explicit = args
    fresh = set()
    if base:
        found = new_against(base)
        if found is None:
            # Not "nothing is new". A rule that could not run must not look like
            # a rule that found nothing, so in CI this is a failure.
            print(f"could not compare this tree against {base}: the new-file rule did not run",
                  file=sys.stderr)
            if os.environ.get("GITHUB_ACTIONS"):
                return 1
        else:
            fresh = found
            if fresh:
                print(f"{len(fresh)} migration(s) are new against {base}'s merge base "
                      f"(oldest {sorted(fresh)[0]}, newest {sorted(fresh)[-1]})")
    # Everything gated, plus anything new whatever its number: a file that is new
    # is new, and a migration renumbered below the line on merge is still a
    # migration somebody wrote today.
    targets = explicit or sorted({p.stem for p in MIG.glob('*.sql') if gated(p.stem)} | fresh)
    failures = []
    for stem in targets:
        if not (MIG / f'{stem}.sql').exists():
            failures.append(f'{stem}: named but not in this tree; the entry names nothing')
            continue
        gaps, notes = coverage(stem)
        entry = EXEMPT.get(stem)
        # A classification decision is printed whether or not the stem has a gap: it
        # is the record of why an unreadable statement did not count, and a decision
        # nobody can see on the output is an exemption with a nicer name.
        for note in notes:
            if note.startswith('CLASSIFIED'):
                print(f'{stem}: {note}')
        if entry:
            problems = exempt_problems(stem, entry, gaps)
            failures.extend(problems)
            if not problems:
                excused = set(entry.get('objects') or [])
                remaining = [g for g in gaps if gap_object(g) not in excused]
                label = 'retained' if entry['kind'] == 'retained' else 'DEBT'
                who = f", owner {entry['owner']}" if entry.get('owner') else ''
                print(f'{stem}: {label}{who} - {len(excused)} object(s) not covered by its '
                      f'rollback, on purpose or by debt, each named: '
                      f'{", ".join(sorted(excused))}')
                print(f'  reason: {entry["reason"]}')
                if remaining:
                    failures.extend(remaining)
                continue
            if gaps:
                failures.extend(gaps)
            continue
        if gaps:
            failures.extend(gaps)
        else:
            print(f'{stem}: rollback covers every created object')
            for note in notes:
                print(f'  {note}')
    # An entry for a migration that is not gated is an entry that does nothing.
    for stem in EXEMPT:
        if not (MIG / f'{stem}.sql').exists():
            failures.append(f'{stem}: EXEMPT names a migration that is not in this tree')
        elif not gated(stem):
            failures.append(f'{stem}: EXEMPT names a migration below PRE_RULE ({PRE_RULE}), '
                            f'so it is not gated and the entry excuses nothing')
    if not explicit:
        below = not_gated_with_objects()
        if below:
            # Not a failure and not silence: the size of the exclusion is printed on
            # every run, with the one line that explains it.
            print(f'not gated, below {PRE_RULE}, so no rollback to check: {len(below)} '
                  f'migration(s) that create something (oldest {below[0]}, newest '
                  f'{below[-1]}) - {PRE_RULE_REASON}')
    for line in failures:
        print('GAP ' + line, file=sys.stderr)
    return 1 if failures else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
