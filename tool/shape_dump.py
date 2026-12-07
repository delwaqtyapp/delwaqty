#!/usr/bin/env python3
"""Dump the shape of named tables so a rehearsal database can be built from it.

Why this exists: a rehearsal is only worth running against the shape the target
actually has. Rebuilding that shape from the migration chain rehearses a database
that never had the problem - CI does exactly that, and 910's copy branch, the one
that has to preserve prod's rows, never runs there. So the shape comes from the
target itself: column definitions, constraints, indexes, row-level security and
its policies, reloptions (the storage and security settings that decide whether
RLS applies to a view at all), views, functions, and the rows.

WHAT THE ACL SECTION COVERS, AND WHAT IT DOES NOT. Every relation-level grant on
every table and view this dump names is emitted, including the owner's own row
and the roles that hold no grant, because a dump that lists only what
`authenticated` can do cannot show that a later migration took something away.
Column grants (pg_attribute.attacl) are emitted as well, and counted in the
artifact's own `-- SHAPE_DUMP COLUMN ACLS` line, because a grant that names a
column is not in relacl and is not an object in any count a rehearsal makes.
Function grants (pg_proc.proacl) are emitted too, and every function gets an
explicit `REVOKE ALL ... FROM PUBLIC` before its grants, because a function
created without an ACL is granted EXECUTE to PUBLIC by default: without that
line a restore hands PUBLIC execute on every function in the schema, the
SECURITY DEFINER ones included. A function whose ACL is that default is written
out as an explicit `GRANT EXECUTE ... TO PUBLIC`, so the artifact states the ACL
instead of relying on a default that a later change could move.

This paragraph used to say "every grant on every table and view", and that was
false. A grant that names a column lives in pg_attribute.attacl, not in relacl,
and on the relations where `authenticated` holds no table-level SELECT those
column grants are its only read path to the rows. The artifact that exists to
rebuild a target's shape produced a database where the cashier app could not
read either of the two tables it depends on, and a rehearsal built from it would
have shown a failure the target does not have and would have been believed,
because the artifact is the thing the rehearsal is checked against. The count is
not written here: the artifact prints it, in its own `-- SHAPE_DUMP COLUMN ACLS`
line, and a number in this paragraph would go stale the first time the schema
moved. The list below was written by someone who knew four categories they had
left out, and there were five:
check this paragraph against the catalog, not against memory.

Coverage stops at relation, column and function grants on the tables, views and
functions named on the command line. Not dumped: grants on sequences, types and
domains, schemas, databases, languages, foreign servers, large objects,
tablespaces and parameters (pg_parameter_acl); ownership; default privileges
(pg_default_acl); and nothing outside the schema passed on the command line -
auth and storage are out of scope. Not dumped either, as object classes: composite types (only enums
and domains are), aggregates, window functions and procedures (only plain
functions), domain constraints, partitioned and foreign tables (only relkind
'r'), identity columns, column collation and storage, sequence current values
(no setval is emitted, so a restored sequence restarts at its start),
publications (Supabase realtime is driven by one), extended statistics,
comments, and trigger enable state. An artifact silent about a category reads as
an artifact where that category is empty - and a category missing from this list
reads as covered, which is the same error one level up.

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
SELECT c.relname, pg_get_viewdef(c.oid, true),
       coalesce(array_to_string(c.reloptions, ', '), '')
  FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
 WHERE n.nspname = %s AND c.relname = ANY(%s) AND c.relkind = 'v'
 ORDER BY c.relname
"""

# A view's reloptions decide whether it runs as its owner or as the caller, and
# a table's decide how it is stored. pg_get_viewdef and the column list carry
# neither, so a dump without this row is a dump that cannot answer "does RLS
# apply to this view" - and an empty grep for security_invoker then reads as
# "no view is security_invoker" when it means "this file never recorded it".
RELOPTIONS = """
SELECT c.relname, coalesce(array_to_string(c.reloptions, ', '), '')
  FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
 WHERE n.nspname = %s AND c.relname = ANY(%s)
 ORDER BY c.relname
"""

# The ACL, in two reads: one row per relation that says whether the relation has
# an explicit ACL at all, and one row per grant. A NULL relacl means "no explicit
# grants", which is not the same as "no grants" - the owner's privileges are
# implicit and the object may have inherited default privileges when it was
# created. Both are stated in the artifact instead of being left as silence.
ACL_SUMMARY = """
SELECT c.relname, c.relkind::text, coalesce(c.relacl::text, '')
  FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
 WHERE n.nspname = %s AND c.relname = ANY(%s) AND c.relkind IN ('r', 'v', 'p', 'm')
 ORDER BY c.relname
"""

ACL_ROWS = """
SELECT c.relname,
       CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE pg_get_userbyid(a.grantee) END,
       a.privilege_type,
       a.is_grantable
  FROM pg_class c
  JOIN pg_namespace n ON n.oid = c.relnamespace
  CROSS JOIN LATERAL aclexplode(c.relacl) a
 WHERE n.nspname = %s AND c.relname = ANY(%s) AND c.relkind IN ('r', 'v', 'p', 'm')
 ORDER BY c.relname, 2, 3
"""

# A grant that names a column lives in pg_attribute.attacl, not in relacl, and
# the two are not redundant: production holds column grants on relations where
# `authenticated` has NO table-level SELECT at all, so on those relations the
# column grants are its only read path.
# A dump that reads only relacl restores a database where those reads fail, and
# every object count in the rehearsal still matches, because a column grant is
# not an object. aclexplode(NULL) returns no rows, so a column with no explicit
# grant simply does not appear.
COLUMN_ACLS = """
SELECT c.relname, a.attname,
       CASE WHEN x.grantee = 0 THEN 'PUBLIC' ELSE pg_get_userbyid(x.grantee) END,
       x.privilege_type,
       x.is_grantable
  FROM pg_attribute a
  JOIN pg_class c ON c.oid = a.attrelid
  JOIN pg_namespace n ON n.oid = c.relnamespace
  CROSS JOIN LATERAL aclexplode(a.attacl) x
 WHERE n.nspname = %s AND c.relname = ANY(%s)
   AND a.attnum > 0 AND NOT a.attisdropped
 ORDER BY c.relname, a.attname, 3, 4
"""

FUNCTIONS = """
SELECT p.proname, p.oid::regprocedure::text,
       CASE WHEN p.proacl IS NULL THEN 'default' ELSE 'explicit' END,
       pg_get_functiondef(p.oid)
  FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
 WHERE n.nspname = %s AND p.proname = ANY(%s) AND p.prokind = 'f'
 ORDER BY p.proname, p.oid::regprocedure::text
"""

# The grants on those functions. pg_get_functiondef carries none of them, and a
# function created without an explicit ACL is granted EXECUTE to PUBLIC by
# default - so a dump that emitted only the definitions would hand PUBLIC
# execute on every function in the schema, including the SECURITY DEFINER ones.
# That is the wrong direction for a restore to be wrong in: a missing grant
# makes a screen fail and someone fixes it, a widened one makes everything work
# while the surface is open. Production holds an explicit ACL on some functions
# and the default on the rest, and the artifact writes out which is which.
FUNCTION_ACLS = """
SELECT p.oid::regprocedure::text,
       CASE WHEN x.grantee = 0 THEN 'PUBLIC' ELSE pg_get_userbyid(x.grantee) END,
       x.privilege_type,
       x.is_grantable
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace
  CROSS JOIN LATERAL aclexplode(p.proacl) x
 WHERE n.nspname = %s AND p.proname = ANY(%s) AND p.prokind = 'f'
 ORDER BY 1, 2, 3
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
    add("-- SHAPE_DUMP SOURCE %s DATABASE %s SERVER %s"
        % (transport.target, _db, _server))
    # What this artifact claims to carry, so a restore can be compared with the
    # dump's own promise and not only with production.
    add("-- SHAPE_DUMP OBJECTS tables=%d views=%d functions=%d types=%d domains=%d"
        % (len(tables), len(views), len(functions), len(_types), len(_domains)))
    add("-- Shape dump from %s, schema %s." % (transport.target, schema))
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

    reloptions = dict(transport.read_only_rows(
        RELOPTIONS % (quote(schema), sql_array(tables)))) if tables else {}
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
                piece += " GENERATED ALWAYS AS (%s) STORED" % default
            elif default:
                piece += " DEFAULT %s" % default
            if not_null:
                piece += " NOT NULL"
            parts.append(piece)
        add(",\n".join(parts))
        add(");")
        if reloptions.get(table):
            add("ALTER TABLE %s.%s SET (%s);"
                % (quote_ident(schema), quote_ident(table), reloptions[table]))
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

    for name, version in transport.read_only_rows(EXTENSIONS):
        add("CREATE EXTENSION IF NOT EXISTS %s;" % quote_ident(name))
    add("")

    for table, name, definition in transport.read_only_rows(TRIGGERS % quote(schema)):
        add("%s;" % definition)
    add("")

    for name, definition, options in \
            transport.read_only_rows(VIEWS % (quote(schema), sql_array(views))):
        add("DROP VIEW IF EXISTS %s.%s CASCADE;" % (quote_ident(schema), quote_ident(name)))
        add("CREATE VIEW %s.%s%s AS\n%s;" % (
            quote_ident(schema), quote_ident(name),
            " WITH (%s)" % options if options else "",
            definition.strip()))
        add("")

    # Who may read or write what. Every grant on the named tables and views is
    # emitted, unfiltered: the roles that hold nothing and the privileges a later
    # migration revoked are exactly what a reader needs in order to see that a
    # revoke did not survive a rebuild.
    relations = list(tables) + list(views)
    acl_summary = list(transport.read_only_rows(
        ACL_SUMMARY % (quote(schema), sql_array(relations)))) if relations else []
    acl_rows = list(transport.read_only_rows(
        ACL_ROWS % (quote(schema), sql_array(relations)))) if relations else []
    grants_by_relation = {}
    for relname, grantee, privilege, grantable in acl_rows:
        grants_by_relation.setdefault(relname, []).append((grantee, privilege, grantable))
    for relname, relkind, acl_text in acl_summary:
        grants = sorted(grants_by_relation.get(relname, []))
        # Grouped by role, so the line reads the way the question is asked:
        # "what does authenticated hold on this view".
        by_grantee = {}
        for grantee, privilege, grantable in grants:
            by_grantee.setdefault(grantee, []).append(privilege + ("*" if grantable else ""))
        add("-- ACL %s.%s (%s): %s" % (
            schema, relname, "view" if relkind == "v" else "table",
            "; ".join("%s=%s" % (grantee, ",".join(sorted(privileges)))
                      for grantee, privileges in sorted(by_grantee.items()))
            if grants else "no explicit grants (relacl NULL: owner only, plus any default privileges at creation time)"))
        for grantee, privilege, grantable in grants:
            add("GRANT %s ON TABLE %s.%s TO %s%s;" % (
                privilege, quote_ident(schema), quote_ident(relname),
                "PUBLIC" if grantee == "PUBLIC" else quote_ident(grantee),
                " WITH GRANT OPTION" if grantable else ""))
    add("")

    # Column grants, which relacl does not contain and an object count cannot
    # see. The count line is the artifact's own promise, so a rehearsal can
    # compare production's count against the restore's instead of comparing
    # nothing and calling it equal.
    column_acls = list(transport.read_only_rows(
        COLUMN_ACLS % (quote(schema), sql_array(relations)))) if relations else []
    column_grants = {}
    for relname, column, grantee, privilege, grantable in column_acls:
        column_grants.setdefault(relname, []).append((column, grantee, privilege, grantable))
    add("-- SHAPE_DUMP COLUMN ACLS grants=%d relations=%d"
        % (len(column_acls), len(column_grants)))
    for relname in sorted(column_grants):
        by_grantee = {}
        for column, grantee, privilege, grantable in column_grants[relname]:
            by_grantee.setdefault(grantee, {}).setdefault(
                privilege + ("*" if grantable else ""), []).append(column)
        add("-- COLUMN ACL %s.%s: %s" % (
            schema, relname,
            "; ".join("%s=%s" % (grantee, ",".join(
                "%s(%s)" % (privilege, ",".join(sorted(columns)))
                for privilege, columns in sorted(privileges.items())))
                for grantee, privileges in sorted(by_grantee.items()))))
    for relname, column, grantee, privilege, grantable in sorted(column_acls):
        add("GRANT %s (%s) ON TABLE %s.%s TO %s%s;" % (
            privilege, quote_ident(column), quote_ident(schema), quote_ident(relname),
            "PUBLIC" if grantee == "PUBLIC" else quote_ident(grantee),
            " WITH GRANT OPTION" if grantable else ""))
    add("")

    # Every function gets an explicit REVOKE from PUBLIC before any grant,
    # because the default a bare CREATE leaves behind is PUBLIC execute. A
    # function whose proacl is NULL is the default case, and it is written out
    # rather than left implicit: a dump that carried only the explicit ACLs would
    # reproduce the default silently on the functions nobody had hardened, and
    # say nothing at all about them.
    function_acl_rows = list(transport.read_only_rows(
        FUNCTION_ACLS % (quote(schema), sql_array(functions)))) if functions else []
    grants_by_signature = {}
    for signature, grantee, privilege, grantable in function_acl_rows:
        grants_by_signature.setdefault(signature, []).append((grantee, privilege, grantable))
    function_rows = list(transport.read_only_rows(
        FUNCTIONS % (quote(schema), sql_array(functions))))
    add("-- SHAPE_DUMP FUNCTION ACLS functions=%d explicit=%d default_public=%d granted=%d"
        % (len(function_rows),
           sum(1 for row in function_rows if row[2] == "explicit"),
           sum(1 for row in function_rows if row[2] == "default"),
           len(function_acl_rows)))
    for name, signature, acl_state, definition in function_rows:
        add(definition.strip().rstrip(";") + ";")
        add("REVOKE ALL ON FUNCTION %s FROM PUBLIC;" % signature)
        if acl_state == "default":
            add("GRANT EXECUTE ON FUNCTION %s TO PUBLIC;" % signature)
        else:
            for grantee, privilege, grantable in sorted(grants_by_signature.get(signature, [])):
                add("GRANT %s ON FUNCTION %s TO %s%s;" % (
                    privilege, signature,
                    "PUBLIC" if grantee == "PUBLIC" else quote_ident(grantee),
                    " WITH GRANT OPTION" if grantable else ""))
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
 WHERE n.nspname = %s AND c.relkind = 'r' ORDER BY c.relname
"""

ALL_VIEWS = """
SELECT c.relname FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
 WHERE n.nspname = %s AND c.relkind = 'v' ORDER BY c.relname
"""

ALL_FUNCTIONS = """
SELECT DISTINCT p.proname FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
 WHERE n.nspname = %s AND p.prokind = 'f' ORDER BY p.proname
"""

EXTENSIONS = """
SELECT extname, extversion FROM pg_extension ORDER BY extname
"""

TRIGGERS = """
SELECT c.relname, t.tgname, pg_get_triggerdef(t.oid)
  FROM pg_trigger t JOIN pg_class c ON c.oid = t.tgrelid
  JOIN pg_namespace n ON n.oid = c.relnamespace
 WHERE n.nspname = %s AND NOT t.tgisinternal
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
