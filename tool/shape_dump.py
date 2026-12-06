#!/usr/bin/env python3
"""Dump the shape of named tables so a rehearsal database can be built from it.

Why this exists: a rehearsal is only worth running against the shape the target
actually has. Rebuilding that shape from the migration chain rehearses a database
that never had the problem - CI does exactly that, and 910's copy branch, the one
that has to preserve prod's rows, never runs there. So the shape comes from the
target itself: column definitions, constraints, indexes, row-level security and
its policies, views, functions, and the rows.

Read-only. Every query this runs is a catalog or table read; there is no path
here to a write, and the transport it uses refuses one.

  tool/shape_dump.py --target project:<ref> --tables products,product_selling_units \
                     --views products_public --functions get_my_product_units --out /tmp/shape.sql
"""
import argparse
import contextlib
import importlib.util
import json
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent


def _applier():
    spec = importlib.util.spec_from_file_location("apply_migration", HERE / "apply_migration.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


TYPES = """
SELECT t.typname,
       string_agg(quote_literal(e.enumlabel), ', ' ORDER BY e.enumsortorder)
  FROM pg_type t
  JOIN pg_enum e ON e.enumtypid = t.oid
  JOIN pg_namespace n ON n.oid = t.typnamespace
 WHERE n.nspname = %s
 GROUP BY 1
 ORDER BY 1
"""

COMPOSITES = """
SELECT t.typname,
       string_agg(format('%%s %%s', quote_ident(a.attname),
                         format_type(a.atttypid, a.atttypmod)), ', ' ORDER BY a.attnum)
  FROM pg_type t
  JOIN pg_namespace n ON n.oid = t.typnamespace
  JOIN pg_class c ON c.oid = t.typrelid AND c.relkind = 'c'
  JOIN pg_attribute a ON a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped
 WHERE n.nspname = %s
   AND NOT EXISTS (SELECT 1 FROM pg_depend d
                    WHERE d.classid = 'pg_type'::regclass AND d.objid = t.oid
                      AND d.deptype = 'e')
 GROUP BY 1
 ORDER BY 1
"""

DOMAINS = """
SELECT t.typname, format_type(t.typbasetype, t.typtypmod)
  FROM pg_type t
  JOIN pg_namespace n ON n.oid = t.typnamespace
 WHERE n.nspname = %s AND t.typtype = 'd'
 ORDER BY 1
"""

SEQUENCES = """
SELECT sequencename, start_value, increment_by, min_value, max_value, cycle
  FROM pg_sequences
 WHERE schemaname = %s
 ORDER BY 1
"""

COLUMNS = """
SELECT c.relname, a.attname,
       format_type(a.atttypid, a.atttypmod),
       a.attnotnull,
       a.attgenerated,
       pg_get_expr(d.adbin, d.adrelid)
  FROM pg_attribute a
  JOIN pg_class c ON c.oid = a.attrelid
  JOIN pg_namespace n ON n.oid = c.relnamespace
  LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum
 WHERE n.nspname = %s AND c.relname = ANY(%s) AND a.attnum > 0 AND NOT a.attisdropped
 ORDER BY c.relname, a.attnum
"""

CONSTRAINTS = """
SELECT c.relname, con.conname, pg_get_constraintdef(con.oid)
  FROM pg_constraint con
  JOIN pg_class c ON c.oid = con.conrelid
  JOIN pg_namespace n ON n.oid = c.relnamespace
 WHERE n.nspname = %s AND c.relname = ANY(%s)
 ORDER BY c.relname, con.conname
"""

INDEXES = """
SELECT c.relname AS table_name, ic.relname AS index_name,
       pg_get_indexdef(i.indexrelid) AS definition
  FROM pg_index i
  JOIN pg_class c ON c.oid = i.indrelid
  JOIN pg_class ic ON ic.oid = i.indexrelid
  JOIN pg_namespace n ON n.oid = c.relnamespace
 WHERE n.nspname = %s AND c.relname = ANY(%s)
   AND NOT EXISTS (SELECT 1 FROM pg_constraint con WHERE con.conindid = i.indexrelid)
 ORDER BY c.relname, ic.relname
"""

RLS = """
SELECT c.relname, c.relrowsecurity, c.relforcerowsecurity
  FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
 WHERE n.nspname = %s AND c.relname = ANY(%s)
"""

POLICIES = """
SELECT tablename, policyname, permissive, roles, cmd, qual, with_check
  FROM pg_policies
 WHERE schemaname = %s AND tablename = ANY(%s)
 ORDER BY tablename, policyname
"""

VIEWS = """
SELECT c.relname, pg_get_viewdef(c.oid, true)
  FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
 WHERE n.nspname = %s AND c.relname = ANY(%s) AND c.relkind = 'v'
   AND NOT EXISTS (SELECT 1 FROM pg_depend d
                    WHERE d.classid = 'pg_class'::regclass AND d.objid = c.oid
                      AND d.deptype = 'e')
 ORDER BY c.relname
"""

FUNCTIONS = """
SELECT p.proname, pg_get_functiondef(p.oid)
  FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
 WHERE n.nspname = %s AND p.proname = ANY(%s) AND p.prokind = 'f'
   AND NOT EXISTS (SELECT 1 FROM pg_depend d
                    WHERE d.classid = 'pg_proc'::regclass AND d.objid = p.oid
                      AND d.deptype = 'e')
 ORDER BY p.proname
"""


def role_list(roles):
    """The pg_policies roles column, which psql returns as {a,b} and the API as a
    list. Either way the policy names roles, and dropping them would apply the
    policy to PUBLIC."""
    if not roles:
        return []
    if isinstance(roles, list):
        return [str(role) for role in roles]
    text = str(roles).strip()
    if text.startswith("{") and text.endswith("}"):
        text = text[1:-1]
    return [part.strip().strip('"') for part in text.split(",") if part.strip()]


def literal(value):
    """One Python value as a SQL literal. Nothing here is a parameter."""
    if value is None:
        return "NULL"
    if isinstance(value, bool):
        return "TRUE" if value else "FALSE"
    if isinstance(value, (int, float)):
        return repr(value)
    if isinstance(value, dict):
        import json
        return quote(json.dumps(value, sort_keys=True)) + "::jsonb"
    if isinstance(value, list):
        return "ARRAY[" + ", ".join(literal(item) for item in value) + "]"
    return quote(str(value))


def quote(text):
    return "'" + text.replace("'", "''") + "'"


def sql_array(names):
    """A text[] literal. The transport takes no bind parameters, so this is the
    only way a name reaches a query, and it is quoted here."""
    return "ARRAY[" + ", ".join(quote(name) for name in names) + "]::text[]"


def rows_of(transport, schema, table):
    """Every row of one table, as dicts.

    Asked for as JSON rather than as columns because both transports flatten a
    result row to strings and render NULL as an empty string, which cannot be
    told apart from a real empty string. JSON keeps null, true and false, and the
    numbers as numbers, so the rehearsal database gets the same values.
    """
    rows = transport.read_only_rows(
        "SELECT coalesce(json_agg(row_to_json(t)), '[]'::json)::text FROM "
        "(SELECT * FROM %s.%s) t" % (quote_ident(schema), quote_ident(table)))
    if not rows or not rows[0]:
        return []
    return json.loads(rows[0][0])


def quote_ident(name):
    return '"' + name.replace('"', '""') + '"'


def dump(transport, schema, tables, views, functions, out, with_rows=True):
    lines = []
    add = lines.append
    # The machine line is line 1: anything that greps the artifact for the
    # database it came from must find it without skipping a human sentence.
    _proof = transport.read_only_rows(
        "SELECT current_database(), coalesce(inet_server_addr()::text, 'local'), "
        "current_user")
    _db, _server = _proof[0][0], _proof[0][1]
    _types = list(transport.read_only_rows(TYPES % quote(schema)))
    _domains = list(transport.read_only_rows(DOMAINS % quote(schema)))
    _composites = list(transport.read_only_rows(COMPOSITES % quote(schema)))
    add("-- SHAPE_DUMP SOURCE %s DATABASE %s SERVER %s"
        % (transport.target, _db, _server))
    # What this artifact claims to carry, so a restore can be compared with the
    # dump's own promise and not only with production.
    add("-- SHAPE_DUMP OBJECTS tables=%d views=%d functions=%d types=%d domains=%d"
        % (len(tables), len(views), len(functions), len(_types) + len(_composites),
           len(_domains)))
    add("-- Shape dump from %s, schema %s." % (transport.target, schema))
    # Postgres validates a function body when the function is created, and a
    # LANGUAGE sql body names the tables and other functions it calls. The
    # functions are written before the views they read and in name order rather
    # than dependency order, so without this a function whose callee sorts
    # later fails to create, and so does everything that calls it. pg_dump
    # turns the same check off for the same reason. The bodies still have to be
    # valid to run; this only stops creation from being a dependency check.
    add("SET check_function_bodies = false;")
    add("-- Generated by tool/shape_dump.py so a rehearsal can run against the")
    add("-- target's real shape instead of the migration chain's. Review before use:")
    add("-- this recreates tables and copies rows, and it is not a migration.")
    add("")

    # Types come before the tables that use them. A column of an enum type cannot
    # be created until the type exists, so a dump without its types restores a
    # database that is missing every table carrying one - silently, because the
    # table simply is not there. Guarded with duplicate_object so a re-run is safe.
    for type_name, labels in _types:
        add('DO $do$ BEGIN CREATE TYPE %s.%s AS ENUM (%s); '
            'EXCEPTION WHEN duplicate_object THEN NULL; END $do$;'
            % (quote_ident(schema), quote_ident(type_name), labels))
    for type_name, base in _domains:
        add('DO $do$ BEGIN CREATE DOMAIN %s.%s AS %s; '
            'EXCEPTION WHEN duplicate_object THEN NULL; END $do$;'
            % (quote_ident(schema), quote_ident(type_name), base))
    # Composite types (CREATE TYPE ... AS (...)) are not row types of any table,
    # so nothing else in this file creates them. A column of one cannot be
    # created without it: cashier_actor_t is one, and a table carrying it fails.
    for type_name, fields in _composites:
        add('DO $do$ BEGIN CREATE TYPE %s.%s AS (%s); '
            'EXCEPTION WHEN duplicate_object THEN NULL; END $do$;'
            % (quote_ident(schema), quote_ident(type_name), fields))
    add("")
    # Extension functions live in the extensions schema on a hosted project, and a
    # column default that calls one (gen_random_bytes) cannot resolve without it.
    add("SET search_path = %s, extensions, public;" % quote_ident(schema))
    add("")
    # Sequences before tables: a column default that calls nextval on a sequence
    # cannot be created until the sequence exists, and a dump without them loses
    # the table rather than the default.
    for name, start, inc, minv, maxv, cycle in transport.read_only_rows(SEQUENCES % quote(schema)):
        add('CREATE SEQUENCE IF NOT EXISTS %s.%s START WITH %s INCREMENT BY %s '
            'MINVALUE %s MAXVALUE %s %sCYCLE;'
            % (quote_ident(schema), quote_ident(name), start, inc, minv, maxv,
               "" if cycle else "NO "))
    add("")

    # Defaults and generated expressions can call functions that are created
    # later in this file (regions.sort_key calls arabic_sort_key). Inline, they
    # make CREATE TABLE fail and the table is then missing from the restore
    # entirely, along with everything that references it. They are written after
    # the functions instead.
    deferred = []

    columns = transport.read_only_rows(COLUMNS % (quote(schema), sql_array(tables)))
    by_table = {}
    for table, column, type_name, not_null, generated, default in columns:
        by_table.setdefault(table, []).append((column, type_name, not_null, generated, default))
    for table in tables:
        if table not in by_table:
            add("-- %s.%s: NOT FOUND on this target" % (schema, table))
            add("")
            continue
        add("DROP TABLE IF EXISTS %s.%s CASCADE;" % (quote_ident(schema), quote_ident(table)))
        add("CREATE TABLE %s.%s (" % (quote_ident(schema), quote_ident(table)))
        parts = []
        for column, type_name, not_null, generated, default in by_table[table]:
            piece = "  %s %s" % (quote_ident(column), type_name)
            if generated == "s":
                # A generated column's expression lives in pg_attrdef too, and
                # writing it as DEFAULT produces a column reference Postgres
                # refuses. The table is then missing entirely.
                deferred.append(("generated", table, column, type_name, not_null, default))
            elif default:
                deferred.append(("default", table, column, None, None, default))
            if not_null:
                piece += " NOT NULL"
            parts.append(piece)
        add(",\n".join(parts))
        add(");")
        add("")

    for name, definition in transport.read_only_rows(FUNCTIONS % (quote(schema), sql_array(functions))):
        add(definition.strip().rstrip(";") + ";")
        add("")

    for kind, table, column, type_name, not_null, expression in deferred:
        if kind == "default":
            add("ALTER TABLE %s.%s ALTER COLUMN %s SET DEFAULT %s;"
                % (quote_ident(schema), quote_ident(table), quote_ident(column), expression))
            continue
        # Dropping and re-adding is the only way to make an existing column
        # generated, and it moves the column to the end of the table. Two
        # columns in production are generated, so the column order of two
        # tables differs from the source; every other property is preserved.
        add("-- %s.%s is generated: re-added at the end of the column list"
            % (table, column))
        add("ALTER TABLE %s.%s DROP COLUMN %s;"
            % (quote_ident(schema), quote_ident(table), quote_ident(column)))
        add("ALTER TABLE %s.%s ADD COLUMN %s %s GENERATED ALWAYS AS (%s) STORED%s;"
            % (quote_ident(schema), quote_ident(table), quote_ident(column), type_name,
               expression, " NOT NULL" if not_null else ""))
    add("")

    constraints = list(transport.read_only_rows(
        CONSTRAINTS % (quote(schema), sql_array(tables))))

    def constraint_order(item):
        """Keys and unique constraints before the foreign keys that need them.

        The catalog comes back ordered by table name, and product_selling_units
        sorts before products, so its foreign key would be added before the
        primary key it points at.
        """
        definition = item[2].upper()
        return (0 if ("PRIMARY KEY" in definition or "UNIQUE" in definition) else 1,
                item[0], item[1])

    dumped = set(tables)
    for table, name, definition in sorted(constraints, key=constraint_order):
        referenced = re.search(r"REFERENCES\s+([A-Za-z0-9_.\"]+)", definition or "")
        if referenced:
            target = referenced.group(1).split(".")[-1].strip('"')
            if target not in dumped:
                add("-- skipped: %s.%s references %s, which is not in this dump"
                    % (table, name, target))
                continue
        add("ALTER TABLE %s.%s ADD CONSTRAINT %s %s;"
            % (quote_ident(schema), quote_ident(table), quote_ident(name), definition))
    add("")

    for table, name, definition in transport.read_only_rows(INDEXES % (quote(schema), sql_array(tables))):
        add("%s;" % definition)
    add("")

    for table, enabled, forced in transport.read_only_rows(RLS % (quote(schema), sql_array(tables))):
        if enabled:
            add("ALTER TABLE %s.%s ENABLE ROW LEVEL SECURITY;"
                % (quote_ident(schema), quote_ident(table)))
        if forced:
            add("ALTER TABLE %s.%s FORCE ROW LEVEL SECURITY;"
                % (quote_ident(schema), quote_ident(table)))
    add("")

    for table, name, permissive, roles, command, using, check in \
            transport.read_only_rows(POLICIES % (quote(schema), sql_array(tables))):
        statement = "CREATE POLICY %s ON %s.%s AS %s FOR %s" % (
            quote_ident(name), quote_ident(schema), quote_ident(table),
            "PERMISSIVE" if permissive == "PERMISSIVE" else "RESTRICTIVE", command)
        for role in role_list(roles):
            statement += " TO %s" % quote_ident(role)
        if using:
            statement += " USING (%s)" % using
        if check:
            statement += " WITH CHECK (%s)" % check
        add(statement + ";")
    add("")

    # Extensions are a prerequisite of the restore, not part of it: creating them
    # needs rights the replay role does not have, and some extensions can only be
    # created in the postgres database. The dump names them so the restore
    # environment can create them first, and a restore that skipped one fails
    # loudly on the first object that uses its types.
    _extensions = [row[0] for row in transport.read_only_rows(EXTENSIONS)
                   if row[0] != "plpgsql"]
    add("-- requires extensions, created by the restore environment first: %s"
        % ", ".join(_extensions))
    add("")

    # A view can read another view, and the catalog returns them by name, so
    # service_providers_with_effective_pricing would be created before the
    # view it selects from. Emit them in dependency order instead.
    view_bodies = list(transport.read_only_rows(
        VIEWS % (quote(schema), sql_array(views))))
    deps = {}
    for view_name, dep_name in transport.read_only_rows(VIEW_DEPS % quote(schema)):
        if view_name in views and dep_name in views:
            deps.setdefault(view_name, set()).add(dep_name)
    ordered_views = []
    pending = list(views)
    while pending:
        ready = [v for v in pending if not (deps.get(v, set()) & set(pending))]
        if not ready:
            # A cycle between views cannot be created in any order; keep the
            # rest in name order and let the restore report it.
            ordered_views.extend(pending)
            break
        for v in ready:
            ordered_views.append(v)
            pending.remove(v)
    bodies = dict(view_bodies)
    views = ordered_views
    for name in views:
        definition = bodies[name]
        add("DROP VIEW IF EXISTS %s.%s CASCADE;" % (quote_ident(schema), quote_ident(name)))
        add("CREATE VIEW %s.%s AS\n%s;" % (quote_ident(schema), quote_ident(name),
                                           definition.strip()))
        add("")

    # Privileges. Without these a restore has every object and no access: the
    # policies come back but the grants that decide whether a policy is ever
    # consulted do not, so a client role reads and writes nothing. Production's
    # default ACLs give authenticated only SELECT/REFERENCES/TRIGGER on a new
    # table, so the write grants exist only as explicit statements like these.
    _grants = 0
    for name, grantee, priv, grantable in transport.read_only_rows(REL_ACLS % quote(schema)):
        add('GRANT %s ON %s.%s TO %s%s;'
            % (priv, quote_ident(schema), quote_ident(name), quote_ident(grantee),
               " WITH GRANT OPTION" if grantable else ""))
        _grants += 1
    for name, grantee, priv, grantable in transport.read_only_rows(PROC_ACLS % quote(schema)):
        add('GRANT %s ON FUNCTION %s.%s TO %s%s;'
            % (priv, quote_ident(schema), quote_ident(name), quote_ident(grantee),
               " WITH GRANT OPTION" if grantable else ""))
        _grants += 1
    for name, grantee, priv, grantable in transport.read_only_rows(SCHEMA_ACLS % quote(schema)):
        add('GRANT %s ON SCHEMA %s TO %s%s;'
            % (priv, quote_ident(name), quote_ident(grantee),
               " WITH GRANT OPTION" if grantable else ""))
        _grants += 1
    print("grant statements: %d" % _grants, file=sys.stderr)

    # Triggers after views: an INSTEAD OF trigger lives on a view, and a trigger
    # written before its view fails and takes the rest of the file with it.
    # Only triggers on objects this dump creates: production carries guard
    # triggers on spatial_ref_sys, which belongs to postgis and is not ours to
    # touch, and the trigger fails on a table the replay role does not own.
    for table, name, definition in transport.read_only_rows(
            TRIGGERS % (quote(schema), sql_array(list(tables) + list(views)))):
        add("%s;" % definition)
    add("")

    if not with_rows:
        add("-- rows are not copied in a full schema dump; this is structure only")
        text = "\n".join(lines) + "\n"
        if out:
            Path(out).write_text(text, encoding="utf-8")
            print("wrote %s (%d bytes)" % (out, len(text)))
        else:
            print(text)
        return 0

    for table in tables:
        if table not in by_table:
            continue
        # Generated columns cannot be written to; Postgres computes them.
        names = [column for column, _, _, generated, _ in by_table[table]
                 if generated != "s"]
        count = 0
        for row in rows_of(transport, schema, table):
            values = ", ".join(literal(row.get(name)) for name in names)
            add("INSERT INTO %s.%s (%s) VALUES (%s);"
                % (quote_ident(schema), quote_ident(table),
                   ", ".join(quote_ident(name) for name in names), values))
            count += 1
        add("-- %s.%s: %d row(s)" % (schema, table, count))
        add("")

    text = "\n".join(lines) + "\n"
    if out:
        Path(out).write_text(text, encoding="utf-8")
        print("wrote %s (%d bytes, %d statement(s))" % (out, len(text), text.count(";")))
    else:
        print(text)
    return 0


ALL_TABLES = """
SELECT c.relname FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
 WHERE n.nspname = %s AND c.relkind = 'r'
   AND NOT EXISTS (SELECT 1 FROM pg_depend d
                    WHERE d.classid = 'pg_class'::regclass AND d.objid = c.oid
                      AND d.deptype = 'e')
 ORDER BY c.relname
"""

ALL_VIEWS = """
SELECT c.relname FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
 WHERE n.nspname = %s AND c.relkind = 'v'
   AND NOT EXISTS (SELECT 1 FROM pg_depend d
                    WHERE d.classid = 'pg_class'::regclass AND d.objid = c.oid
                      AND d.deptype = 'e')
 ORDER BY c.relname
"""

ALL_FUNCTIONS = """
SELECT DISTINCT p.proname FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace
  JOIN pg_language l ON l.oid = p.prolang
 WHERE n.nspname = %s AND p.prokind = 'f' AND l.lanname <> 'c'
   AND NOT EXISTS (SELECT 1 FROM pg_depend d
                    WHERE d.classid = 'pg_proc'::regclass AND d.objid = p.oid
                      AND d.deptype = 'e')
 ORDER BY p.proname
"""

EXTENSIONS = """
SELECT extname, extversion FROM pg_extension ORDER BY extname
"""

REL_ACLS = """
SELECT c.relname, g.grantee::regrole::text, g.privilege_type, g.is_grantable
  FROM pg_class c
  JOIN pg_namespace n ON n.oid = c.relnamespace,
       LATERAL aclexplode(c.relacl) g
 WHERE n.nspname = %s AND c.relkind IN ('r', 'v', 'S', 'm')
   AND c.relacl IS NOT NULL AND g.grantee <> c.relowner
 ORDER BY 1, 2, 3
"""

PROC_ACLS = """
SELECT p.proname, g.grantee::regrole::text, g.privilege_type, g.is_grantable
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace,
       LATERAL aclexplode(p.proacl) g
 WHERE n.nspname = %s AND p.proacl IS NOT NULL AND g.grantee <> p.proowner
 ORDER BY 1, 2, 3
"""

SCHEMA_ACLS = """
SELECT n.nspname, g.grantee::regrole::text, g.privilege_type, g.is_grantable
  FROM pg_namespace n, LATERAL aclexplode(n.nspacl) g
 WHERE n.nspname = %s AND g.grantee <> n.nspowner
 ORDER BY 2, 3
"""

VIEW_DEPS = """
SELECT DISTINCT v.relname AS view_name, d.relname AS dep_name
  FROM pg_depend dep
  JOIN pg_rewrite r ON r.oid = dep.objid
  JOIN pg_class v ON v.oid = r.ev_class AND v.relkind = 'v'
  JOIN pg_class d ON d.oid = dep.refobjid
  JOIN pg_namespace n ON n.oid = v.relnamespace
 WHERE n.nspname = %s AND dep.refclassid = 'pg_class'::regclass AND v.oid <> d.oid
"""

TRIGGERS = """
SELECT c.relname, t.tgname, pg_get_triggerdef(t.oid)
  FROM pg_trigger t JOIN pg_class c ON c.oid = t.tgrelid
  JOIN pg_namespace n ON n.oid = c.relnamespace
 WHERE n.nspname = %s AND c.relname = ANY(%s) AND NOT t.tgisinternal
 ORDER BY c.relname, t.tgname
"""


def main(argv):
    applier = _applier()
    parser = argparse.ArgumentParser(
        description="Dump the shape and rows of named tables, read-only, for a rehearsal.")
    parser.add_argument("--target", required=True,
                        help="postgresql://user@host:5432/db or project:<ref>")
    parser.add_argument("--schema", default="public")
    parser.add_argument("--tables", default="", help="comma-separated")
    parser.add_argument("--views", default="", help="comma-separated")
    parser.add_argument("--functions", default="", help="comma-separated")
    parser.add_argument("--out", help="write here instead of stdout")
    parser.add_argument("--all", action="store_true",
                        help="every table, view and function in the schema, no rows")
    args = parser.parse_args(argv)

    def names(text):
        return [part.strip() for part in text.split(",") if part.strip()]

    try:
        transport = applier.transport_for(args.target)
        # The proof line is a diagnostic. When the dump itself goes to stdout,
        # a print here would be the first line of the artifact.
        with contextlib.redirect_stdout(sys.stderr):
            applier.prove_target(transport)
        if args.all:
            tables = [row[0] for row in transport.read_only_rows(ALL_TABLES % quote(args.schema))]
            views = [row[0] for row in transport.read_only_rows(ALL_VIEWS % quote(args.schema))]
            functions = [row[0] for row in transport.read_only_rows(ALL_FUNCTIONS % quote(args.schema))]
            print("dumping %d table(s), %d view(s), %d function(s) from %s"
                  % (len(tables), len(views), len(functions), args.schema), file=sys.stderr)
            return dump(transport, args.schema, tables, views, functions, args.out,
                        with_rows=False)
        return dump(transport, args.schema, names(args.tables), names(args.views),
                    names(args.functions), args.out)
    except applier.Refused as exc:
        print("refused: %s" % exc, file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
