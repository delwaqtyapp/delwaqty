#!/usr/bin/env python3
"""Repair a shape-dump load that lost tables to the dump's own ordering.

The shape dump is a declaration list sorted by object type, not an application order: tables
come before the functions their column defaults call. A table whose default names a function
defined later in the file therefore fails to create, and every statement that references it -
constraints, indexes, policies, triggers - fails with it. That is why a load can report 981 of
981 functions and still be missing public.regions.

This tool re-emits, for the tables a database does not have, exactly the statements the dump
carries for them: CREATE TABLE, then ALTER TABLE ... ADD CONSTRAINT, CREATE INDEX, CREATE POLICY
and CREATE TRIGGER in the dump's own order. Nothing is invented and nothing is reordered beyond
grouping by object type, which is what the dump already does.

Two tables cannot be repaired this way on a harness without pgcrypto and PostGIS: the ones whose
columns are extension types (geometry, geography) or whose defaults call extensions functions.
The tool reports them by name and reason rather than failing silently, so the boundary of the
instrument is visible in its output.

Usage:
    python3 tool/repair_shape_dump_load.py --dump <dump.sql> --db <psql url> --out repair.sql
    python3 tool/repair_shape_dump_load.py --dump <dump.sql> --db <psql url> --report
    python3 tool/repair_shape_dump_load.py --self-test
"""

from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys

TABLE_RE = re.compile(r'^CREATE TABLE (?:IF NOT EXISTS )?"public"\."([A-Za-z_0-9]+)" \(', re.I)
ALTER_RE = re.compile(r'^ALTER TABLE (?:ONLY )?"public"\."([A-Za-z_0-9]+)"', re.I)
INDEX_RE = re.compile(r'^CREATE (?:UNIQUE )?INDEX [^;]*? ON "public"\."([A-Za-z_0-9]+)"', re.I)
POLICY_RE = re.compile(r'^CREATE POLICY .*? ON "public"\."([A-Za-z_0-9]+)"', re.I)
TRIGGER_RE = re.compile(r'^CREATE TRIGGER [^;]*? ON "public"\."([A-Za-z_0-9]+)"', re.I)

# why a table cannot be created on a harness that lacks the extension
EXTENSION_MARKERS = (
    ('geometry', 'PostGIS: the column type geometry is not available'),
    ('geography', 'PostGIS: the column type geography is not available'),
    ('extensions.gen_random_bytes', 'pgcrypto: the column default calls extensions.gen_random_bytes'),
    ('extensions.digest', 'pgcrypto: the column default calls extensions.digest'),
)


def split_statements(lines):
    """Yield (first_line_index, text) for each statement, joining until a line ends with ';'."""
    i = 0
    while i < len(lines):
        start = i
        j = i
        while j < len(lines) and not lines[j].rstrip().endswith(';'):
            j += 1
        yield start, '\n'.join(lines[start:j + 1])
        i = j + 1


def parse_dump(text):
    lines = text.split('\n')
    tables = {}          # name -> statement text
    dependents = []      # (kind, table, statement text, order)
    for start, stmt in split_statements(lines):
        # the chunk may begin with blank or comment lines after the previous statement's ';'
        body = stmt.lstrip('\n')
        while body.startswith('--'):
            body = body.split('\n', 1)[1] if '\n' in body else ''
        first = body.split('\n', 1)[0]
        m = TABLE_RE.match(first)
        if m:
            tables[m.group(1)] = stmt
            continue
        for kind, rx in (('constraint', ALTER_RE), ('index', INDEX_RE),
                         ('policy', POLICY_RE), ('trigger', TRIGGER_RE)):
            m = rx.match(first)
            if m:
                dependents.append((kind, m.group(1), stmt, start))
                break
    return tables, dependents


def absent_tables(db, names):
    """The subset of `names` that the database does not have, in the order given."""
    sql = ("select string_agg(n, ',' order by n) from unnest(array[%s]::text[]) n "
           "where to_regclass('public.' || quote_ident(n)) is null"
           % ','.join("'%s'" % n.replace("'", "''") for n in names))
    out = subprocess.run(['psql', db, '-X', '-q', '-tA', '-c', sql],
                         capture_output=True, text=True)
    if out.returncode != 0:
        raise SystemExit('psql failed: %s' % out.stderr.strip())
    got = out.stdout.strip()
    return [n for n in names if n in set(got.split(','))] if got else []


def classify(name, stmt):
    for marker, why in EXTENSION_MARKERS:
        if marker in stmt:
            return why
    return None


def emit(tables, dependents, wanted):
    blocks = []
    for name in wanted:
        blocks.append(tables[name])
    for kind in ('constraint', 'index', 'policy', 'trigger'):
        for k, table, stmt, _order in dependents:
            if k == kind and table in wanted:
                blocks.append(stmt)
    return '\n\n'.join(blocks) + '\n'


def self_test():
    fixture = '\n'.join([
        'CREATE TABLE "public"."a" (',
        '  "id" uuid NOT NULL,',
        '  "ref" text DEFAULT next_thing() NOT NULL',
        ');',
        'CREATE TABLE "public"."b" (',
        '  "geom" geometry',
        ');',
        'ALTER TABLE "public"."a" ADD CONSTRAINT "a_pkey" PRIMARY KEY (id);',
        'CREATE INDEX "a_ref_idx" ON "public"."a" USING btree (ref);',
        'CREATE POLICY "a_read" ON "public"."a" AS PERMISSIVE FOR SELECT TO "authenticated" USING (true);',
        'CREATE TRIGGER "a_trg" BEFORE UPDATE ON "public"."a" FOR EACH ROW EXECUTE FUNCTION touch();',
        'ALTER TABLE "public"."b" ADD CONSTRAINT "b_pkey" PRIMARY KEY (id);',
    ])
    tables, dependents = parse_dump(fixture)
    assert set(tables) == {'a', 'b'}, tables
    sql = emit(tables, dependents, ['a'])
    for needle in ('CREATE TABLE "public"."a"', 'a_pkey', 'a_ref_idx', 'a_read', 'a_trg'):
        assert needle in sql, needle
    assert 'public"."b' not in sql, 'b leaked into the repair'
    assert classify('b', tables['b']) and 'PostGIS' in classify('b', tables['b'])
    assert classify('a', tables['a']) is None
    print('self-test: ok (%d tables, %d dependent statements parsed)' % (len(tables), len(dependents)))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--dump')
    ap.add_argument('--db')
    ap.add_argument('--out')
    ap.add_argument('--report', action='store_true')
    ap.add_argument('--self-test', action='store_true')
    args = ap.parse_args()

    if args.self_test:
        self_test()
        return

    if not args.dump or not args.db:
        raise SystemExit('--dump and --db are required (or --self-test)')

    text = open(args.dump, encoding='utf-8', errors='replace').read()
    tables, dependents = parse_dump(text)
    missing = absent_tables(args.db, list(tables))
    repairable, blocked = [], []
    for name in missing:
        why = classify(name, tables[name])
        (blocked if why else repairable).append((name, why))

    report = {
        'declared_tables': len(tables),
        'absent': len(missing),
        'repairable': [n for n, _ in repairable],
        'not_repairable_on_this_harness': [{'table': n, 'reason': w} for n, w in blocked],
    }
    if args.report:
        print(json.dumps(report, indent=2))

    if repairable and args.out:
        open(args.out, 'w', encoding='utf-8').write(
            emit(tables, dependents, [n for n, _ in repairable]))
        report['written'] = args.out
        if not args.report:
            print(json.dumps(report, indent=2))

    if not repairable:
        print('nothing to repair: every declared table is present', file=sys.stderr)


if __name__ == '__main__':
    main()
