#!/usr/bin/env python3
"""Find `::regprocedure` casts that do not resolve to a function.

Why this exists: 922 wrote 'public.pos_void_sale(uuid)'::regprocedure. The
function is pos_void_sale(uuid, text) - p_reason carries a DEFAULT - and a
DEFAULT does not change a function's identity, so the cast resolved to nothing
and the migration failed at `supabase db start` with 42883 on the first fresh
database it ever met. That is the state every rollback rehearsal and every new
environment starts from, so the defect is invisible until someone builds a
database, and then it stops the build rather than the test.

A text scan cannot decide this on its own. A signature absent from the tree may
be created by a rename inside a DO block (907 does exactly that), and a
signature present in the tree may be a dead copy of a definition a later
migration replaced. So there are two modes, and only one of them may fail a job:

  --dsn postgresql://...   Ask a database the chain built. Every literal goes
                           through to_regprocedure(); a NULL is a defect. Exit 1
                           when any literal does not resolve. This is the gate.
  --static                 Parse CREATE FUNCTION signatures out of the tree and
                           compare against the literals. It over-reports (an
                           overload created dynamically looks missing) and
                           under-reports (a dead copy looks present), so it is a
                           hint for a pre-database fast path and always exits 0:
                           there is no way to wire it as a gate, because a
                           false red here would earn an exemption list and the
                           real check would be lost behind it.

Usage:
    python3 tool/check_regprocedure_signatures.py --dsn "$DB"
    python3 tool/check_regprocedure_signatures.py --static
    python3 tool/check_regprocedure_signatures.py --emit-sql > /tmp/sigcheck.sql

--emit-sql writes the query instead of running it, for a runner that has psql
but where this script should not hold a connection string.
"""

import argparse
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCAN_DIRS = ['supabase/migrations', 'supabase/rollback', 'supabase/tests', 'supabase/harness', 'tool']
SCAN_EXT = ('.sql', '.py', '.sh')

# Identity is decided by the argument types, so every alias has to fold to the
# one name Postgres reports. A DEFAULT on an argument changes nothing here: that
# is the whole defect this file exists for.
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

CAST_1 = re.compile(r"'((?:public\.)?[a-z0-9_]+)\s*\(([^']*)\)'\s*::\s*regprocedure", re.I)
CAST_2 = re.compile(r"to_regprocedure\(\s*'((?:public\.)?[a-z0-9_]+)\s*\(([^']*)\)'\s*\)", re.I)
CREATE = re.compile(r'CREATE\s+(?:OR\s+REPLACE\s+)?FUNCTION\s+(?:public\.)?([a-z0-9_]+)\s*\(', re.I)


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
    a = a.strip()
    a = re.sub(r'^(in|out|inout|variadic)\s+', '', a, flags=re.I)
    a = re.split(r'\s+default\s+', a, flags=re.I)[0]
    a = re.sub(r'=.*$', '', a).strip()
    m = re.match(r'^([a-z_][a-z0-9_]*)\s+(.+)$', a, re.I)
    if m and m.group(1).lower() not in ('timestamp', 'time', 'double', 'character', 'bit', 'interval'):
        a = m.group(2)
    return norm_type(a)


def signature(name, arglist):
    types = [arg_type(a) for a in split_args(arglist)] if arglist.strip() else []
    return name.split('.')[-1].lower(), tuple(types)


def iter_files():
    for d in SCAN_DIRS:
        base = os.path.join(ROOT, d)
        for dirpath, _, names in os.walk(base):
            for n in names:
                if n.endswith(SCAN_EXT):
                    yield os.path.join(dirpath, n)


def collect():
    casts, defs = [], {}
    unreadable = 0
    for path in iter_files():
        try:
            text = open(path, encoding='utf-8', errors='replace').read()
        except OSError:
            continue
        for m in CREATE.finditer(text):
            name = m.group(1).lower()
            i, depth, j = m.end(), 1, m.end()
            while j < len(text) and depth > 0:
                if text[j] == '(':
                    depth += 1
                elif text[j] == ')':
                    depth -= 1
                j += 1
            _, types = signature(name, text[i:j - 1])
            defs.setdefault(name, set()).add(types)
        for rx in (CAST_1, CAST_2):
            for m in rx.finditer(text):
                name, types = signature(m.group(1), m.group(2))
                casts.append({
                    'file': os.path.relpath(path, ROOT),
                    'line': text[:m.start()].count('\n') + 1,
                    'name': name,
                    'types': types,
                    'literal': m.group(1) + '(' + re.sub(r'\s+', '', m.group(2)) + ')',
                })
        # A signature assembled at run time cannot be read here; count it so the
        # report never implies the list is complete.
        unreadable += len(re.findall(r"to_regprocedure\(\s*(?!')", text))
    return casts, defs, unreadable


def emit_sql(casts):
    rows = ',\n  '.join("('%s')" % c['literal'].replace("'", "''") for c in casts)
    return (
        '-- Generated by tool/check_regprocedure_signatures.py --emit-sql.\n'
        '-- A literal that does not resolve to a function is a defect: the cast\n'
        '-- raises 42883 on the database that runs it.\n'
        'WITH casts(sig) AS (VALUES\n  %s\n)\n'
        'SELECT sig FROM casts WHERE to_regprocedure(sig) IS NULL ORDER BY sig;\n' % rows
    )


def run_dsn(dsn, casts):
    sql = emit_sql(casts)
    proc = subprocess.run(
        ['psql', dsn, '-At', '-v', 'ON_ERROR_STOP=1', '-c', sql],
        capture_output=True, text=True,
    )
    if proc.returncode != 0:
        print(proc.stderr.strip(), file=sys.stderr)
        return 2
    bad = [l for l in proc.stdout.splitlines() if l.strip()]
    if not bad:
        print('regprocedure: all %d cast literal(s) resolve to a function' % len(casts))
        return 0
    print('regprocedure: %d of %d cast literal(s) do not resolve to a function:' % (len(bad), len(casts)))
    for sig in bad:
        where = [c for c in casts if c['literal'] == sig]
        for c in where:
            print('  %s:%d  %s' % (c['file'], c['line'], sig))
    return 1


def run_static(casts, defs, unreadable):
    missing = [c for c in casts if c['name'] in defs and c['types'] not in defs[c['name']]]
    unknown = [c for c in casts if c['name'] not in defs]
    print('regprocedure (static hint, not a gate): %d literal(s); %d name a signature the tree '
          'does not define; %d name a function the tree never defines; %d signature(s) are built '
          'at run time and cannot be read here' % (len(casts), len(missing), len(unknown), unreadable))
    for c in missing:
        print('  %s:%d  %s  (tree has %s)' % (
            c['file'], c['line'], c['literal'],
            ', '.join('(' + ', '.join(t) + ')' for t in sorted(defs[c['name']])) or 'nothing'))
    for c in unknown:
        print('  %s:%d  %s  (name not defined anywhere in the tree)' % (c['file'], c['line'], c['literal']))
    # Never a failure: the static pass over-reports dynamically created
    # overloads and under-reports dead copies, so it cannot decide. Only --dsn
    # can, and only --dsn exits non-zero.
    return 0


def self_test():
    """Prove the two things this file exists for, without a database."""
    # A DEFAULT does not change identity: (uuid, text) stays (uuid, text), and
    # the one-argument form of a function with a defaulted second argument
    # resolves to nothing. That is 922's defect.
    assert signature('public.pos_void_sale', 'p_sale_id uuid, p_reason text DEFAULT NULL::text') == (
        'pos_void_sale', ('uuid', 'text'))
    assert signature('public.pos_void_sale', 'uuid') == ('pos_void_sale', ('uuid',))
    # Type aliases fold to the identity Postgres reports.
    assert signature('public.f', 'a int, b int8, c timestamptz') == (
        'f', ('integer', 'bigint', 'timestamp with time zone'))
    # An untyped argument keeps its name in front of it out of the type.
    assert signature('public.g', 'p_driver uuid, p_hour integer, p_day numeric') == (
        'g', ('uuid', 'integer', 'numeric'))
    # The literal extractor reads both spellings.
    # Built by concatenation so this file's own fixture is not read as a cast
    # when --static scans the tree.
    text = ("'" + 'public.a(uuid)' + "'::regprocedure and to_regprocedure('" + 'public.b(uuid,text)' + "')")
    got = sorted(m.group(1) for rx in (CAST_1, CAST_2) for m in rx.finditer(text))
    assert got == ['public.a', 'public.b'], got
    print('self-test: ok')


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--dsn', help='connection string of a database the chain built; the gate')
    ap.add_argument('--static', action='store_true', help='parse the tree; a hint, always exits 0')
    ap.add_argument('--emit-sql', action='store_true', help='print the query instead of running it')
    ap.add_argument('--self-test', action='store_true', help='prove the parser without a database')
    args = ap.parse_args()

    if args.self_test:
        self_test()
        return 0

    casts, defs, unreadable = collect()
    if args.emit_sql:
        sys.stdout.write(emit_sql(casts))
        return 0
    if args.dsn:
        return run_dsn(args.dsn, casts)
    if args.static:
        return run_static(casts, defs, unreadable)
    ap.error('one of --dsn, --static or --emit-sql is required')


if __name__ == '__main__':
    sys.exit(main())
