#!/usr/bin/env python3
"""Find `::regprocedure` casts that do not resolve to a function when they run.

Why this exists: 922 wrote 'public.pos_void_sale(uuid)'::regprocedure. The
function is pos_void_sale(uuid, text) - p_reason carries a DEFAULT - and a
DEFAULT does not change a function's identity, so the cast resolved to nothing
and the migration failed at `supabase db start` with 42883 on the first fresh
database it ever met.

A text scan cannot decide this alone: a signature absent from the tree may be
created by a rename inside a DO block (907 does exactly that), and a signature
present in the tree may be a dead copy of a definition a later migration
replaced. So there are two modes, and only one of them may fail a job:

  --dsn postgresql://...   Ask a database the chain built. Every literal goes
                           through to_regprocedure(); the answer is combined
                           with the migration timeline below. Exit 1 when a
                           literal is a defect. This is the gate.
  --static                 Parse CREATE FUNCTION signatures out of the tree and
                           compare against the literals. It over-reports (an
                           overload created dynamically looks missing) and
                           under-reports (a dead copy looks present), so it is a
                           hint for a pre-database fast path and always exits 0:
                           there is no way to wire it as a gate, because a
                           false red here would earn an exemption list and the
                           real check would be lost behind it.

Three things the first version got wrong, all of them the class of bug it exists
to catch:

  * It collapsed whitespace in the literal it checked, so 'a double precision'
    became 'adoubleprecision' and a correct cast was reported broken. A checker
    that normalises the name it is checking approves casts that fail.
  * It only read public. A cast may name any schema, and identity includes it.
  * It asked today's schema about every literal. A signature is only meaningful
    in the schema state at the moment its migration ran: a routine dropped later
    is not a defect in an early migration, and a routine created later is a
    defect in an early migration even though it resolves today. The migration
    timeline below answers that question; the database answers the other one.

Three sources can supply the connection string - --dsn, --dsn-file, PGDSN - and
exactly one wins: the one stated most explicitly, in that order. When several are
set and they agree, the most explicit is used and the run prints which source
that was. When they disagree the run refuses and prints both, because an operator
who states a target and a tool that checks another one produces evidence about a
system nobody is deploying, and the output looks exactly like success.

The password rule is about the path, not the value: the same password in a file
the process reads is fine, and on a command line it is not, wherever it came
from. A process argument is readable by every user on the box through ps, is kept
in shell history, and is echoed into any log that prints the command. So a
password-bearing --dsn is refused, a password read from --dsn-file or PGDSN is
used, and the string is split into the libpq environment variables - PGHOST,
PGPORT, PGUSER, PGPASSWORD, PGDATABASE, PGSSLMODE - which psql reads.

What it connected to is printed, read back from the server with
current_database() and current_user, never parsed from the string. A run that
cannot name its database inspected nothing it can vouch for, and exits non-zero.

Two spellings, two meanings, and the difference is the whole gate. A hard cast,
'...'::regprocedure, raises 42883 when it does not resolve: that is 922, and it
is a defect. A soft lookup, to_regprocedure('...'), returns NULL by design - the
code that uses it is asking whether a function is there - so an unresolved
lookup is listed and never fails. Conflating them made 90 probes look like
defects.

Usage:
    python3 tool/check_regprocedure_signatures.py --dsn-file /run/secrets/chain-dsn
    PGDSN="postgresql://backup@host/db" PGPASSWORD=... python3 tool/check_regprocedure_signatures.py
    python3 tool/check_regprocedure_signatures.py --static
    python3 tool/check_regprocedure_signatures.py --emit-sql > /tmp/sigcheck.sql
"""

import argparse
import os
import re
import subprocess
import sys
import urllib.parse

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCAN_DIRS = ['supabase/migrations', 'supabase/rollback', 'supabase/tests', 'supabase/harness', 'tool']
SCAN_EXT = ('.sql', '.py', '.sh')
SELF = os.path.abspath(__file__)

# Identity is decided by the argument types, so every alias folds to the one name
# Postgres reports. A DEFAULT on an argument changes nothing here: that is the
# whole defect this file exists for.
TYPE_ALIASES = {
    'int': 'integer', 'int4': 'integer', 'integer': 'integer', 'serial': 'integer', 'serial4': 'integer',
    'int8': 'bigint', 'bigserial': 'bigint', 'bigint': 'bigint',
    'int2': 'smallint', 'smallint': 'smallint',
    'float4': 'real', 'real': 'real',
    'float8': 'double precision', 'double precision': 'double precision', 'float': 'double precision',
    'bool': 'boolean', 'boolean': 'boolean',
    'decimal': 'numeric', 'numeric': 'numeric',
    'varchar': 'character varying', 'character varying': 'character varying',
    'char': 'character', 'bpchar': 'character',
    'timestamptz': 'timestamp with time zone', 'timestamp with time zone': 'timestamp with time zone',
    'timestamp': 'timestamp without time zone', 'timestamp without time zone': 'timestamp without time zone',
    'timetz': 'time with time zone', 'time with time zone': 'time with time zone',
    'time': 'time without time zone', 'time without time zone': 'time without time zone',
}

SCHEMA = r'(?:([a-z0-9_]+)\.)?'
CAST_1 = re.compile(r"'" + SCHEMA + r"([a-z0-9_]+)\s*\(([^']*)\)'\s*::\s*regprocedure", re.I)
CAST_2 = re.compile(r"to_regprocedure\(\s*'" + SCHEMA + r"([a-z0-9_]+)\s*\(([^']*)\)'\s*\)", re.I)
CREATE = re.compile(r'CREATE\s+(?:OR\s+REPLACE\s+)?FUNCTION\s+' + SCHEMA + r'([a-z0-9_]+)\s*\(', re.I)
DROP = re.compile(r'DROP\s+FUNCTION\s+(?:IF\s+EXISTS\s+)?' + SCHEMA + r'([a-z0-9_]+)\s*\(([^)]*)\)', re.I)
MIGRATION_NUMBER = re.compile(r'^(\d+)')


def norm_type(t):
    t = re.sub(r'\s+', ' ', t.strip().lower())
    if t in TYPE_ALIASES:
        return TYPE_ALIASES[t]
    bare = t.split('.')[-1]
    return TYPE_ALIASES.get(bare, t)


def split_args(s):
    out, depth, cur = [], 0, ''
    for ch in s:
        if ch == '(':
            depth += 1
        elif ch == ')':
            depth -= 1
        if ch == ',' and depth == 0:
            out.append(cur)
            cur = ''
        else:
            cur += ch
    if cur.strip():
        out.append(cur)
    return out


def arg_type(a):
    """The type of one argument, or None for a pure OUT parameter.

    A function's identity is its INPUT arguments. `OUT` parameters are not part
    of it, so a function declared (p_merchant uuid, OUT o_grace_hours integer,
    OUT o_debt_cap numeric) has the identity (uuid) - and treating the OUT
    parameters as arguments made every cast to it look broken, including
    _mwallet_limits(uuid), the one signature this tree most needs to be right
    about. INOUT and VARIADIC do count.
    """
    a = a.strip()
    if re.match(r'^out\s+', a, re.I):
        return None
    a = re.sub(r'^(in|inout|variadic)\s+', '', a, flags=re.I)
    a = re.split(r'\s+default\s+', a, flags=re.I)[0]
    a = re.sub(r'=.*$', '', a).strip()
    m = re.match(r'^([a-z_][a-z0-9_]*)\s+(.+)$', a, re.I)
    if m and m.group(1).lower() not in ('timestamp', 'time', 'double', 'character', 'bit', 'interval'):
        a = m.group(2)
    return norm_type(a)


def signature(name, arglist, schema=None):
    types = [t for t in (arg_type(a) for a in split_args(arglist)) if t is not None] if arglist.strip() else []
    return (schema or 'public').lower(), name.split('.')[-1].lower(), tuple(types)


def timeline_number(relpath):
    """Only forward migrations build the timeline. A rollback file describes the
    reverse direction: its DROPs undo what its migration created, and counting
    them in the forward chain marks live functions as gone - which is how the
    first version reported 140 phantom defects."""
    parts = relpath.split(os.sep)
    if 'migrations' not in parts:
        return None
    m = MIGRATION_NUMBER.match(os.path.basename(relpath))
    return int(m.group(1)) if m else None


def migration_number(relpath):
    """The number this file belongs to in the chain, or None for a file that
    runs against the final schema (tests, harness, tool)."""
    parts = relpath.split(os.sep)
    base = os.path.basename(relpath)
    m = MIGRATION_NUMBER.match(base)
    if not m:
        return None
    if 'migrations' in parts or 'rollback' in parts:
        return int(m.group(1))
    return None


def iter_files():
    for d in SCAN_DIRS:
        base = os.path.join(ROOT, d)
        for dirpath, _, names in os.walk(base):
            for n in names:
                if n.endswith(SCAN_EXT):
                    path = os.path.join(dirpath, n)
                    # This file's own docstring and self-test quote signatures;
                    # scanning them would make the tool report its own prose.
                    if os.path.abspath(path) == SELF:
                        continue
                    yield path


def collect():
    casts, events, unreadable, probes = [], {}, 0, 0
    for path in iter_files():
        try:
            text = open(path, encoding='utf-8', errors='replace').read()
        except OSError:
            continue
        rel = os.path.relpath(path, ROOT)
        num = migration_number(rel)
        tl = timeline_number(rel)
        for m in CREATE.finditer(text):
            schema, name = m.group(1), m.group(2)
            i, depth, j = m.end(), 1, m.end()
            while j < len(text) and depth > 0:
                if text[j] == '(':
                    depth += 1
                elif text[j] == ')':
                    depth -= 1
                j += 1
            _, _, types = signature(name, text[i:j - 1], schema)
            if tl is not None:
                events.setdefault((schema or 'public').lower(), {}).setdefault(name.lower(), []).append(
                    (tl, m.start(), 'create', types))
        for m in DROP.finditer(text):
            schema, name = m.group(1), m.group(2)
            _, _, types = signature(name, m.group(3), schema)
            if tl is not None:
                events.setdefault((schema or 'public').lower(), {}).setdefault(name.lower(), []).append(
                    (tl, m.start(), 'drop', types))
        for rx, hard in ((CAST_1, True), (CAST_2, False)):
            for m in rx.finditer(text):
                schema, name, arglist = m.group(1), m.group(2), m.group(3)
                tail = text[m.end():m.end() + 40]
                if hard and re.match(r'\s+is\s+(not\s+)?null', tail, re.I):
                    probes += 1
                    continue
                _, _, types = signature(name, arglist, schema)
                point = ((num if num is not None else 10 ** 9),
                         (m.start() if num is not None else 0))
                casts.append({
                    'file': rel,
                    'line': text[:m.start()].count('\n') + 1,
                    'hard': hard,
                    'schema': (schema or 'public').lower(),
                    'name': name.lower(),
                    'types': types,
                    'migration': num,
                    'offset': m.start(),
                    'point': point,
                    # Spaces are kept: 'double precision' is one type name and
                    # 'doubleprecision' is not a type at all. Collapsing them
                    # here normalised the name being checked.
                    'literal': (schema + '.' if schema else '') + name + '(' + arglist.strip() + ')',
                })
        # A signature assembled at run time cannot be read here; count it so the
        # report never implies the list is complete.
        unreadable += len(re.findall(r"to_regprocedure\(\s*(?!')", text))
    return casts, events, unreadable, probes


def defined_at(events, schema, name, types, upto):
    """Was this exact signature installed at the point `upto` (migration, offset)?

    Position matters inside a migration: a cast on line 59 runs before a DROP on
    line 400 of the same file, and judging it by the file's number alone reported
    the 2-arg grant_admin_permission as gone at the very line that proves it was
    still there.
    """
    evs = events.get(schema, {}).get(name)
    if not evs:
        return None  # created dynamically, or not by a file we can read
    present = False
    for num, pos, kind, t in sorted(evs, key=lambda e: (e[0], e[1])):
        if (num, pos) > upto:
            break
        if t != types:
            continue
        present = (kind == 'create')
    return present


def emit_sql(casts):
    rows = ',\n  '.join("('%s')" % c['literal'].replace("'", "''") for c in casts)
    return (
        '-- Generated by tool/check_regprocedure_signatures.py --emit-sql.\n'
        '-- A literal that does not resolve to a function raises 42883 on the\n'
        '-- database that runs it.\n'
        'WITH casts(sig) AS (VALUES\n  %s\n)\n'
        'SELECT sig, to_regprocedure(sig) IS NULL AS unresolved FROM casts ORDER BY sig;\n' % rows
    )


SOURCE_ARGUMENT = 'argument'
SOURCE_FILE = 'file'
SOURCE_ENVIRONMENT = 'environment'


def dsn_password(dsn):
    """The password a connection string carries, or None. Never printed."""
    if not dsn:
        return None
    if dsn.startswith('postgres://') or dsn.startswith('postgresql://'):
        try:
            parsed = urllib.parse.urlparse(dsn)
        except ValueError:
            return None
        return urllib.parse.unquote(parsed.password) if parsed.password else None
    for part in dsn.split():
        if part.lower().startswith('password='):
            return part.split('=', 1)[1] or None
    return None


def redact(dsn):
    """The connection string with its password replaced, so it can be printed.

    A refusal has to show both targets, and showing a credential to explain that
    it is in the wrong place would put it in a log.
    """
    if not dsn:
        return dsn
    if dsn.startswith('postgres://') or dsn.startswith('postgresql://'):
        try:
            parsed = urllib.parse.urlparse(dsn)
        except ValueError:
            return '<unparseable connection string>'
        if not parsed.password:
            return dsn
        userinfo = ''
        if parsed.username:
            userinfo = urllib.parse.quote(parsed.username) + ':***@'
        netloc = userinfo + (parsed.hostname or '')
        if parsed.port:
            netloc += ':%d' % parsed.port
        return urllib.parse.urlunparse(parsed._replace(netloc=netloc))
    return re.sub(r'(?i)(password\s*=\s*)\S+', r'\1***', dsn)


def dsn_sources(args, environ):
    """Every connection string this invocation supplies, most explicit first.

    Returns [(kind, label, value)]. A --dsn-file that cannot be read is a refusal,
    not a reason to fall through to the next source: an operator who points at a
    file and gets a run against the environment has been answered about a
    different database than the one they named.
    """
    found = []
    if args.dsn is not None:
        found.append((SOURCE_ARGUMENT, '--dsn', args.dsn))
    if args.dsn_file is not None:
        try:
            with open(args.dsn_file, encoding='utf-8') as fh:
                found.append((SOURCE_FILE, '--dsn-file %s' % args.dsn_file, fh.read().strip()))
        except OSError as exc:
            raise SystemExit('regprocedure: cannot read --dsn-file %s: %s. Falling through to '
                             'another source would answer about a different database.'
                             % (args.dsn_file, exc))
    if environ.get('PGDSN'):
        found.append((SOURCE_ENVIRONMENT, 'PGDSN', environ['PGDSN'].strip()))
    return found


def resolve_dsn(sources):
    """One connection string, the source that supplied it, and a refusal if not.

    Exactly one source wins, the one stated most explicitly: --dsn, then
    --dsn-file, then PGDSN. More than one is fine when they agree and a refusal
    when they do not, because an operator who states a target and a tool that
    checks another one produces evidence about a system nobody is deploying - and
    the output looks exactly like success.
    """
    if not sources:
        return None, None, None
    kind, label, winner = sources[0]
    disagreeing = [(k, l, v) for k, l, v in sources[1:] if v != winner]
    if disagreeing:
        lines = ['  %s: %s' % (label, redact(winner))]
        lines += ['  %s: %s' % (l, redact(v)) for _k, l, v in disagreeing]
        return None, None, (
            'more than one connection string is set and they disagree, so this run cannot '
            'say which database it would inspect:\n' + '\n'.join(lines) +
            '\nUnset all but one. The most explicit source wins when they agree; picking one '
            'of two different targets silently is how a checker ends up producing evidence '
            'about the wrong database.')
    return winner, (kind, label), None


def password_on_argv(dsn, argv, source):
    """Why this connection string's password is reachable through the arguments.

    The rule is about the path, not the value: the same password in a file the
    process reads is fine, and on a command line it is not, wherever it came from.
    A process argument is readable by every user on the box through ps, is kept in
    shell history, and is echoed into any log that prints the command.

    So a password-bearing --dsn is refused because the argument is the path, and
    an argument elsewhere that carries this password in credential shape is
    refused too. A bare substring match is not enough: a password of "postgres"
    would match every postgresql:// in sight.
    """
    password = dsn_password(dsn)
    if not password:
        return None
    if source and source[0] == SOURCE_ARGUMENT:
        return 'the connection string on the command line carries a password'
    shapes = [password, urllib.parse.quote(password, safe='')]
    for arg in argv:
        lowered = arg.lower()
        for shape in shapes:
            if not shape:
                continue
            if ('password=' + shape).lower() in lowered or (':' + shape + '@') in arg:
                return 'the password appears in a command-line argument'
    return None


def libpq_env(dsn):
    """Split a connection string into the libpq environment. Never on argv."""
    env = dict(os.environ)
    if not dsn:
        return env
    if dsn.startswith('postgres://') or dsn.startswith('postgresql://'):
        u = urllib.parse.urlparse(dsn)
        if u.username:
            env['PGUSER'] = urllib.parse.unquote(u.username)
        if u.password:
            env['PGPASSWORD'] = urllib.parse.unquote(u.password)
        if u.hostname:
            env['PGHOST'] = u.hostname
        if u.port:
            env['PGPORT'] = str(u.port)
        if u.path.strip('/'):
            env['PGDATABASE'] = u.path.strip('/')
        q = urllib.parse.parse_qs(u.query)
        if 'sslmode' in q:
            env['PGSSLMODE'] = q['sslmode'][0]
        return env
    for part in dsn.split():
        if '=' not in part:
            continue
        k, v = part.split('=', 1)
        env['PG' + k.upper()] = v
    return env


def run_dsn(dsn, casts, events, probes):
    env = libpq_env(dsn)
    # What this run is about, read back from the server rather than parsed from
    # the string. A checker that connects to the wrong database and passes is
    # worse than no checker: it produces evidence about a system nobody is
    # deploying. If the identity cannot be read, nothing below is evidence.
    ident = subprocess.run(
        ['psql', '-At', '-F', '\t', '-v', 'ON_ERROR_STOP=1',
         '-c', 'select current_database(), current_user, coalesce(inet_server_addr()::text, \'local\');'],
        capture_output=True, text=True, env=env,
    )
    if ident.returncode != 0 or not ident.stdout.strip():
        print('regprocedure: FAILED to identify the database it connected to, so it inspected '
              'nothing it can name:', file=sys.stderr)
        print(ident.stderr.strip(), file=sys.stderr)
        return 2
    db_name, db_user, db_addr = (ident.stdout.strip().split('\t') + ['', '', ''])[:3]
    print('regprocedure: connected to database %r as %r at %r (read from the server)'
          % (db_name, db_user, db_addr))

    sql = emit_sql(casts)
    proc = subprocess.run(
        ['psql', '-At', '-F', '\t', '-v', 'ON_ERROR_STOP=1', '-f', '-'],
        input=sql, capture_output=True, text=True, env=env,
    )
    if proc.returncode != 0:
        print(proc.stderr.strip(), file=sys.stderr)
        return 2
    unresolved = set()
    for line in proc.stdout.splitlines():
        if not line.strip():
            continue
        sig, flag = (line.split('\t') + [''])[:2]
        if flag == 't':
            unresolved.add(sig)

    defects, dropped_later, unverifiable, soft_unresolved = [], [], [], []
    for c in casts:
        at = defined_at(events, c['schema'], c['name'], c['types'], c['point'])
        if c['literal'] in unresolved and not c['hard']:
            soft_unresolved.append(c)
            continue
        if c['literal'] in unresolved:
            if at is True:
                dropped_later.append(c)
            else:
                defects.append((c, 'does not resolve, and no migration installs it at this point'))
        elif at is False and c['migration'] is not None:
            defects.append((c, 'resolves today but no migration had installed it when this file ran'))
        elif at is None:
            unverifiable.append(c)

    print('regprocedure: %d literal(s) checked against database %r; %d absence probe(s) skipped'
          % (len(casts), db_name, probes))
    print('  %d hard cast(s) (\'...\'::regprocedure, raises 42883) and %d soft lookup(s) '
          '(to_regprocedure, returns NULL)' % (
              sum(1 for c in casts if c['hard']), sum(1 for c in casts if not c['hard'])))
    if soft_unresolved:
        print('%d to_regprocedure(...) lookup(s) return NULL on this database. A lookup is allowed '
              'to be absent - that is what the idiom is for - so they are listed, not failed:'
              % len(soft_unresolved))
        for c in soft_unresolved:
            print('  %s:%d  %s' % (c['file'], c['line'], c['literal']))
    if dropped_later:
        print('%d literal(s) resolve in the tree at their own point and not in the final schema '
              '(dropped later, not a defect):' % len(dropped_later))
        for c in dropped_later:
            print('  %s:%d  %s' % (c['file'], c['line'], c['literal']))
    if unverifiable:
        print('%d literal(s) name a function no file in the tree installs statically '
              '(created dynamically), so only the database answer applies:' % len(unverifiable))
    if not defects:
        print('regprocedure: every literal resolves to a function at the point it runs '
              '(database %r)' % db_name)
        return 0
    print('regprocedure: %d defect(s) against database %r:' % (len(defects), db_name))
    for c, why in defects:
        print('  %s:%d  %s  - %s' % (c['file'], c['line'], c['literal'], why))
    return 1


def run_static(casts, events, unreadable, probes):
    missing, unknown = [], []
    for c in casts:
        at = defined_at(events, c['schema'], c['name'], c['types'], c['point'])
        if at is False:
            missing.append(c)
        elif at is None:
            unknown.append(c)
    hard_missing = [c for c in missing if c['hard']]
    print('regprocedure (static hint, not a gate): %d literal(s) - %d hard casts, %d soft lookups; '
          '%d name a signature no migration installs by the point this file runs (%d of them hard '
          'casts); %d name a function no file installs statically; %d absence probe(s) skipped; '
          '%d signature(s) built at run time cannot be read here'
          % (len(casts), sum(1 for c in casts if c['hard']), sum(1 for c in casts if not c['hard']),
             len(missing), len(hard_missing), len(unknown), probes, unreadable))
    for c in missing:
        print('  %s:%d  %s' % (c['file'], c['line'], c['literal']))
    for c in unknown:
        print('  %s:%d  %s  (name not installed by any file the scan can read)' % (
            c['file'], c['line'], c['literal']))
    # Never a failure: the static pass over-reports dynamically created overloads
    # and under-reports dead copies, so it cannot decide. Only --dsn can, and only
    # --dsn exits non-zero.
    return 0


def self_test():
    """Prove the things this file exists for, without a database."""
    # A DEFAULT does not change identity: (uuid, text) stays (uuid, text), and
    # the one-argument form of a function with a defaulted second argument
    # resolves to nothing. That is 922's defect.
    assert signature('public.pos_void_sale', 'p_sale_id uuid, p_reason text DEFAULT NULL::text') == (
        'public', 'pos_void_sale', ('uuid', 'text'))
    assert signature('public.pos_void_sale', 'uuid') == ('public', 'pos_void_sale', ('uuid',))
    # Type aliases fold to the identity Postgres reports - for COMPARISON only.
    assert signature('public.f', 'a int, b int8, c timestamptz') == (
        'public', 'f', ('integer', 'bigint', 'timestamp with time zone'))
    # A multi-word type keeps its space, and so does the literal that is checked.
    text = "'public.g(a double precision)'::regprocedure"
    m = CAST_1.search(text)
    assert signature(m.group(2), m.group(3), m.group(1))[2] == ('double precision',)
    literal = 'public.g(' + m.group(3).strip() + ')'
    assert literal == 'public.g(a double precision)', literal
    # Identity includes the schema, and a non-public schema is read.
    m = CAST_2.search("to_regprocedure('billing.charge(uuid)')")
    assert (m.group(1), m.group(2)) == ('billing', 'charge')
    assert signature(m.group(2), m.group(3), m.group(1)) == ('billing', 'charge', ('uuid',))
    # A hard cast is a defect when it does not resolve; a soft lookup is not.
    assert CAST_1.search("'public.gone(uuid)'::regprocedure")
    assert not CAST_1.search("to_regprocedure('public.gone(uuid)')")
    tail = "'public.gone(uuid)'::regprocedure IS NULL"
    m = CAST_1.search(tail)
    assert re.match(r'\s+is\s+(not\s+)?null', tail[m.end():], re.I)
    # OUT parameters are not part of identity; INOUT and VARIADIC are.
    assert signature('public._mwallet_limits',
                     'p_merchant uuid, OUT o_grace_hours integer, OUT o_debt_cap numeric') == (
        'public', '_mwallet_limits', ('uuid',))
    assert signature('public.h', 'INOUT a integer, VARIADIC b text[]') == (
        'public', 'h', ('integer', 'text[]'))
    # The timeline: installed at 830, dropped at 900.
    events = {'public': {'gone': [(830, 10, 'create', ('uuid',)), (900, 10, 'drop', ('uuid',))]}}
    assert defined_at(events, 'public', 'gone', ('uuid',), (850, 0)) is True
    assert defined_at(events, 'public', 'gone', ('uuid',), (950, 0)) is False
    # Position inside one migration counts: created at offset 10, dropped at 500.
    same = {'public': {'f': [(600, 10, 'create', ('uuid',)), (600, 500, 'drop', ('uuid',))]}}
    assert defined_at(same, 'public', 'f', ('uuid',), (600, 100)) is True
    assert defined_at(same, 'public', 'f', ('uuid',), (600, 900)) is False
    # A signature no file installs is undecidable, not a defect.
    assert defined_at(events, 'public', 'dynamic', ('uuid',), (950, 0)) is None
    # One source wins, the most explicit. Two that disagree refuse and show both,
    # without either credential.
    arg = (SOURCE_ARGUMENT, '--dsn', 'postgresql://u@db/x')
    fil = (SOURCE_FILE, '--dsn-file /f', 'postgresql://u@db/x')
    env = (SOURCE_ENVIRONMENT, 'PGDSN', 'postgresql://u@db/x')
    assert resolve_dsn([arg, fil, env])[1][0] == SOURCE_ARGUMENT
    assert resolve_dsn([fil, env])[1][0] == SOURCE_FILE
    assert resolve_dsn([env])[1][0] == SOURCE_ENVIRONMENT
    assert resolve_dsn([arg, fil, env])[0] == 'postgresql://u@db/x'
    differing = [(SOURCE_ARGUMENT, '--dsn', 'postgresql://u@arg/db'),
                 (SOURCE_FILE, '--dsn-file /f', 'postgresql://u@file/db')]
    dsn, source, refusal = resolve_dsn(differing)
    assert dsn is None and source is None and 'arg/db' in refusal and 'file/db' in refusal
    dsn, _source, refusal = resolve_dsn([
        (SOURCE_ARGUMENT, '--dsn', 'postgresql://u:secret@a/db'),
        (SOURCE_FILE, '--dsn-file /f', 'postgresql://u:other@b/db')])
    assert dsn is None and 'secret' not in refusal and 'other' not in refusal
    assert 'a/db' in refusal and 'b/db' in refusal
    # The password rule is about the path: a file password is fine, an argument one
    # is not, and a password that is a common word does not match every DSN in sight.
    assert password_on_argv('postgresql://u:pw@h/db', ['--dsn-file', '/f'],
                            (SOURCE_FILE, '--dsn-file /f')) is None
    assert password_on_argv('postgresql://u:pw@h/db', ['--dsn', 'postgresql://u:pw@h/db'],
                            (SOURCE_ARGUMENT, '--dsn'))
    assert password_on_argv('postgresql://u:pw@h/db', ['--note', 'password=pw'],
                            (SOURCE_FILE, '--dsn-file /f'))
    assert password_on_argv('postgresql://u:postgres@h/db', ['--dsn-file', '/postgres/dsn'],
                            (SOURCE_FILE, '--dsn-file /postgres/dsn')) is None
    assert redact('host=h password=pw dbname=d') == 'host=h password=*** dbname=d'
    assert redact('postgresql://u:pw@h:5432/db') == 'postgresql://u:***@h:5432/db'
    print('self-test: ok')


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--dsn', help='connection string; the most explicit source, and the one '
                                  'that wins when several are set and agree. Split into the PG* '
                                  'environment and never passed on. A password in it is refused, '
                                  'because an argument is readable through ps: use --dsn-file or '
                                  'PGDSN, or leave the password out and set PGPASSWORD')
    ap.add_argument('--dsn-file', help='file holding the connection string, read by this process '
                                       'instead of taking it on the command line')
    ap.add_argument('--static', action='store_true', help='parse the tree; a hint, always exits 0')
    ap.add_argument('--emit-sql', action='store_true', help='print the query instead of running it')
    ap.add_argument('--self-test', action='store_true', help='prove the parser without a database')
    args = ap.parse_args()

    if args.self_test:
        self_test()
        return 0

    casts, events, unreadable, probes = collect()
    if args.emit_sql:
        sys.stdout.write(emit_sql(casts))
        return 0
    dsn, source, refusal = resolve_dsn(dsn_sources(args, os.environ))
    if refusal:
        print('::error::' + refusal, file=sys.stderr)
        return 2
    on_argv = password_on_argv(dsn, sys.argv[1:], source)
    if on_argv:
        print('::error::%s, and a command line is readable through ps, kept in shell history and '
              'echoed into logs. The password came from %s: put it in --dsn-file or PGDSN, or '
              'leave it out of the string and set PGPASSWORD.'
              % (on_argv, source[1] if source else 'the PG* environment'), file=sys.stderr)
        return 2
    if dsn is not None or os.environ.get('PGHOST'):
        print('regprocedure: connection string from %s'
              % (source[1] if source else 'the PG* environment'))
        return run_dsn(dsn, casts, events, probes)
    if args.static:
        return run_static(casts, events, unreadable, probes)
    ap.error('one of --dsn, --dsn-file, PGDSN, --static or --emit-sql is required')


if __name__ == '__main__':
    try:
        sys.exit(main())
    except BrokenPipeError:
        # `| head` closes the pipe; that is not an error worth a traceback.
        os.dup2(os.open(os.devnull, os.O_WRONLY), sys.stdout.fileno())
        sys.exit(0)
