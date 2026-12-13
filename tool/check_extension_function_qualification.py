#!/usr/bin/env python3
"""A DDL expression must not call an extension function that lives in another schema.

THE DEFECT THIS EXISTS FOR, measured on 2026-12-09. `supabase/migrations/340_cashier_core.sql:156`
creates a column with

    license_hmac_key text NOT NULL DEFAULT encode(gen_random_bytes(32), 'hex')

and `000_baseline.sql:22` installs pgcrypto `WITH SCHEMA extensions`. On a database whose
search_path is `public`, that statement fails at CREATE TABLE:

    ERROR:  function gen_random_bytes(integer) does not exist

Measured on PostgreSQL 16.2 with pgcrypto-equivalent installed into `extensions`: the same
statement text is refused with search_path `public` and accepted with `public, extensions`,
and the accepted one stores the default as `encode(extensions.gen_random_bytes(32), 'hex')`,
fully qualified. So the schema object ends up correct either way; what breaks is the build.

WHY IT MATTERS AND WHY IT IS INVISIBLE. The applier sets no search_path
(`tool/apply_migration.py`, `tool/apply_migration_chain.py`, `tool/start_local_db.sh` have no
occurrence of it), and CI builds on the local Supabase image, whose role carries `extensions`
in its path. So the chain builds because of an environment fact nobody declared, and it stops
building the moment someone builds a database without that help. A chain that can only build
where the environment happens to help is not a chain that builds from scratch.

WHAT IT CHECKS. For every DDL statement in `supabase/migrations/*.sql` - CREATE/ALTER TABLE,
CREATE INDEX, CREATE VIEW, CREATE MATERIALIZED VIEW, CREATE DOMAIN, CREATE TYPE, CREATE POLICY -
it looks at the expressions that PostgreSQL resolves at DDL time, and reports an unqualified
call to a function belonging to an extension that this tree installs into a schema other than
`public` or `pg_catalog`. Those are the calls that break a build with no search_path help.

WHAT IT DOES NOT CHECK, stated so nobody reads a pass as more than it is:
  * Function bodies. A `plpgsql` body resolves names when it runs, not when it is created, so an
    unqualified call inside one is a runtime question, not a build question. Dollar-quoted
    segments are removed before scanning. A `LANGUAGE sql` function with a `BEGIN ATOMIC` body is
    resolved at creation and is NOT covered here; no file in this tree uses that form today.
  * Runtime expressions in triggers, policies and RLS checks that PostgreSQL defers. It reports
    them when they sit in DDL text, which is stricter than required, and never less.
  * Whether the extension is installed at all on a given database.

EVERY RUN SAYS WHAT IT LOOKED AT. The first line counts the files and the DDL statements
examined and the references found, and a pass repeats the counts on its `ok` line.

Usage:
    python3 tool/check_extension_function_qualification.py [--root DIR]
    python3 tool/check_extension_function_qualification.py --self-test

Exit codes:
    0  no unqualified extension-schema function call in any DDL expression
    1  at least one, each named with file, line and the statement text
    2  the check could not answer: no migrations directory, or no files to examine
"""
import argparse
import os
import re
import shutil
import sys
import tempfile

# Functions each extension provides, from the extension's own SQL. Kept explicit rather
# than discovered, because the point is to know the set before the database exists.
EXTENSION_FUNCTIONS = {
    # gen_random_uuid is NOT here on purpose: it is a core function in pg_catalog from
    # PostgreSQL 13 onward (measured on 16.2: `select pronamespace from pg_proc where
    # proname='gen_random_uuid'` returns pg_catalog), so an unqualified call resolves with
    # no search_path help and pgcrypto never gets asked. Listing it would have reported 138
    # unqualified calls in this tree that cannot fail, and buried the one that can. On a
    # target older than 13 it belongs in this list; the pin is the PostgreSQL major version.
    'pgcrypto': ['gen_random_bytes', 'digest', 'hmac', 'crypt', 'gen_salt',
                 'encrypt', 'decrypt', 'encrypt_iv', 'decrypt_iv', 'pgp_sym_encrypt',
                 'pgp_sym_decrypt', 'pgp_pub_encrypt', 'pgp_pub_decrypt', 'armor', 'dearmor',
                 'pgp_key_id', 'pgp_armor_headers'],
    'uuid-ossp': ['uuid_generate_v1', 'uuid_generate_v1mc', 'uuid_generate_v3', 'uuid_generate_v4',
                  'uuid_generate_v5', 'uuid_nil', 'uuid_ns_dns', 'uuid_ns_oid', 'uuid_ns_url',
                  'uuid_ns_x500'],
    'pg_net': ['net_http_get', 'net_http_post'],
    'supabase_vault': ['vault_create_secret', 'vault_update_secret', 'vault_read_secret'],
}
NAME_TO_EXT = {fn: ext for ext, fns in EXTENSION_FUNCTIONS.items() for fn in fns}
SAFE_SCHEMAS = ('public', 'pg_catalog')
FN_RE = re.compile(r'(?<![.\w"])([a-z_][a-z0-9_]*)\s*\(')
DDL_RE = re.compile(r'\b(create|alter)\s+(or\s+replace\s+)?(unique\s+)?'
                    r'(table|index|view|materialized\s+view|domain|type|policy)\b', re.I)
EXT_SCHEMA_RE = re.compile(r'create\s+extension\s+(if\s+not\s+exists\s+)?'
                           r'["\']?([a-z0-9_-]+)["\']?\s+with\s+schema\s+["\']?([a-z0-9_]+)["\']?', re.I)


def split_statements(text):
    """(start_line, statement_text) for each top-level statement."""
    res = []
    cur = ''
    line = 1
    start = 1
    i = 0
    n = len(text)
    dollar = None
    while i < n:
        ch = text[i]
        if dollar:
            if text.startswith(dollar, i):
                cur += dollar
                i += len(dollar)
                dollar = None
                continue
            if ch == '\n':
                line += 1
            cur += ch
            i += 1
            continue
        if ch == "'":
            j = i + 1
            while j < n:
                if text[j] == "'":
                    if j + 1 < n and text[j + 1] == "'":
                        j += 2
                        continue
                    break
                if text[j] == '\n':
                    line += 1
                j += 1
            cur += text[i:j + 1]
            i = j + 1
            continue
        if ch == '$':
            m = re.match(r'\$[A-Za-z_]*\$', text[i:])
            if m:
                dollar = m.group(0)
                cur += dollar
                i += len(dollar)
                continue
        if ch == ';':
            res.append((start, cur))
            cur = ''
            i += 1
            start = line
            continue
        if ch == '\n':
            line += 1
        cur += ch
        i += 1
    if cur.strip():
        res.append((start, cur))
    return res


def strip_noncode(stmt):
    """Blank out dollar-quoted bodies, single-quoted literals and -- comments, keeping offsets."""
    out = []
    i = 0
    n = len(stmt)
    while i < n:
        ch = stmt[i]
        if ch == '$':
            m = re.match(r'\$[A-Za-z_]*\$', stmt[i:])
            if m:
                close = stmt.find(m.group(0), i + len(m.group(0)))
                j = n if close < 0 else close + len(m.group(0))
                out.append(' ' * (j - i))
                i = j
                continue
        if ch == "'":
            j = i + 1
            while j < n:
                if stmt[j] == "'":
                    if j + 1 < n and stmt[j + 1] == "'":
                        j += 2
                        continue
                    break
                j += 1
            out.append(' ' * (j + 1 - i))
            i = j + 1
            continue
        if ch == '-' and i + 1 < n and stmt[i + 1] == '-':
            j = stmt.find('\n', i)
            j = n if j < 0 else j
            out.append(' ' * (j - i))
            i = j
            continue
        out.append(ch)
        i += 1
    return ''.join(out)


def extension_schemas(text):
    """{extension: schema} from the tree's own CREATE EXTENSION statements."""
    out = {}
    for m in EXT_SCHEMA_RE.finditer(text):
        out[m.group(2).lower()] = m.group(3).lower()
    return out


def scan(root):
    d = os.path.join(root, 'supabase', 'migrations')
    if not os.path.isdir(d):
        return None
    names = sorted(n for n in os.listdir(d) if n.endswith('.sql'))
    if not names:
        return None
    texts = {}
    for name in names:
        with open(os.path.join(d, name), encoding='utf-8', errors='replace') as fh:
            texts[name] = fh.read()
    schemas = {}
    for name in names:
        schemas.update(extension_schemas(texts[name]))
    # An extension this tree never names is treated as living in a non-default schema,
    # because assuming the safe case is how the safe case stops being true.
    unsafe = {fn for fn, ext in NAME_TO_EXT.items()
              if schemas.get(ext, 'extensions') not in SAFE_SCHEMAS}
    refs = []
    ddl = 0
    for name in names:
        for start, stmt in split_statements(texts[name]):
            if not DDL_RE.search(stmt):
                continue
            ddl += 1
            code = strip_noncode(stmt)
            for m in FN_RE.finditer(code):
                fn = m.group(1).lower()
                if fn not in unsafe:
                    continue
                line = start + code.count('\n', 0, m.start())
                frag = ' '.join(code[max(0, m.start() - 70):m.start() + 50].split())
                refs.append({'file': 'supabase/migrations/' + name, 'line': line, 'function': fn,
                             'extension': NAME_TO_EXT[fn],
                             'schema': schemas.get(NAME_TO_EXT[fn], 'extensions'),
                             'statement': frag})
    return {'files': names, 'ddl_statements': ddl, 'references': refs, 'schemas': schemas}


def check(root):
    r = scan(root)
    if r is None:
        return 2, ['check_extension_function_qualification: REFUSED - no supabase/migrations/*.sql under %s' % root]
    refs = r['references']
    head = ('check_extension_function_qualification: %d file(s) and %d DDL statement(s) examined, '
            '%d unqualified extension-schema function reference(s) found'
            % (len(r['files']), r['ddl_statements'], len(refs)))
    out = [head]
    if refs:
        for x in refs:
            out.append('  %s:%d: %s() is installed into schema %s by the %s extension, and this call is '
                       'unqualified, so it fails on a database whose search_path does not include that schema'
                       % (x['file'], x['line'], x['function'], x['schema'], x['extension']))
            out.append('      ... %s' % x['statement'])
        out.append('check_extension_function_qualification: %d reference(s) in %d examined statement(s); '
                   'qualify it as %s.<fn>() or install the extension into a schema on the default path'
                   % (len(refs), r['ddl_statements'], refs[0]['schema']))
        return 1, out
    out.append('check_extension_function_qualification: ok, %d file(s) and %d DDL statement(s) examined, '
               '0 unqualified extension-schema references' % (len(r['files']), r['ddl_statements']))
    return 0, out


def _write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'w', encoding='utf-8') as fh:
        fh.write(text)


def self_test():
    cases = []
    tmp = tempfile.mkdtemp()
    try:
        def tree(tag, body, ext_schema='extensions'):
            d = os.path.join(tmp, tag)
            _write(os.path.join(d, 'supabase', 'migrations', '000_baseline.sql'),
                   'CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA %s;\n' % ext_schema)
            _write(os.path.join(d, 'supabase', 'migrations', '340_x.sql'), body)
            return d

        d = tree('a', "CREATE TABLE public.t (\n  k text NOT NULL DEFAULT encode(gen_random_bytes(32), 'hex')\n);\n")
        code, lines = check(d)
        cases.append(('unqualified gen_random_bytes in a DEFAULT, red', code, 1))
        cases.append(('and the line is the column line, not the statement line',
                      any('340_x.sql:2:' in l for l in lines), True))

        d = tree('b', "CREATE TABLE public.t (\n  k text NOT NULL DEFAULT encode(extensions.gen_random_bytes(32), 'hex')\n);\n")
        cases.append(('qualified, green', check(d)[0], 0))

        d = tree('c', "CREATE TABLE public.t (\n  k text NOT NULL DEFAULT 'gen_random_bytes(32)'\n);\n")
        cases.append(('the name inside a string literal, green', check(d)[0], 0))

        d = tree('d', "-- gen_random_bytes(32) in a comment\nCREATE TABLE public.t (k text);\n")
        cases.append(('the name inside a comment, green', check(d)[0], 0))

        d = tree('e', "CREATE OR REPLACE FUNCTION public.f() RETURNS text LANGUAGE plpgsql AS $b$\n"
                      "BEGIN RETURN encode(gen_random_bytes(4), 'hex'); END $b$;\n")
        cases.append(('inside a plpgsql body, green because it resolves at run time', check(d)[0], 0))

        d = tree('f', "CREATE INDEX i ON public.t (encode(gen_random_bytes(4), 'hex'));\n")
        cases.append(('unqualified in an index expression, red', check(d)[0], 1))

        d = tree('g', "ALTER TABLE public.t ADD CONSTRAINT c CHECK (length(encode(gen_random_bytes(4), 'hex')) > 0);\n")
        cases.append(('unqualified in a CHECK constraint, red', check(d)[0], 1))

        d = tree('h', "CREATE TABLE public.t (k text NOT NULL DEFAULT encode(gen_random_bytes(32), 'hex'));\n",
                 ext_schema='public')
        cases.append(('the extension installed into public, green', check(d)[0], 0))

        d = tree('i', "CREATE TABLE public.t (id uuid DEFAULT gen_random_uuid(), n timestamptz DEFAULT now());\n")
        cases.append(('gen_random_uuid is core on PG13+, so unqualified is green', check(d)[0], 0))
        d = tree('i2', "CREATE TABLE public.t (k text DEFAULT digest('x', 'sha256'));\n")
        cases.append(('another pgcrypto function unqualified, still red', check(d)[0], 1))

        d = tree('j', "CREATE TABLE public.t (k text NOT NULL DEFAULT encode(gen_random_bytes(32), 'hex'));\n")
        code, lines = check(d)
        cases.append(('a failure names the extension and the schema it needs',
                      any('pgcrypto' in l and 'extensions' in l for l in lines), True))

        d = tree('k', "CREATE TABLE public.t (k text);\n")
        code, lines = check(d)
        cases.append(('a pass states the files and statements it examined',
                      any('ok, 2 file(s) and 1 DDL statement(s) examined' in l for l in lines), True))

        d = os.path.join(tmp, 'l')
        os.makedirs(d)
        cases.append(('no migrations directory, refuses', check(d)[0], 2))
    finally:
        shutil.rmtree(tmp, ignore_errors=True)

    failures = [(n, got, want) for n, got, want in cases if got != want]
    for name, got, want in cases:
        print('  %-62s got %-6r want %r' % (name, got, want))
    if failures:
        print('check_extension_function_qualification --self-test: %d of %d cases failed'
              % (len(failures), len(cases)))
        return 1
    print('check_extension_function_qualification --self-test: %d cases, all as expected' % len(cases))
    return 0


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--root', default='.')
    ap.add_argument('--self-test', action='store_true')
    args = ap.parse_args()
    if args.self_test:
        return self_test()
    code, lines = check(args.root)
    for line in lines:
        print(line)
    return code


if __name__ == '__main__':
    sys.exit(main())
