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

DOMAINS = """
SELECT t.typname, format_type(t.typbasetype, t.typtypmod)
  FROM pg_type t
  JOIN pg_namespace n ON n.oid = t.typnamespace
 WHERE n.nspname = %s AND t.typtype = 'd'
 ORDER BY 1
"""

COMPOSITE_TYPES = """
SELECT t.typname,
       string_agg(quote_ident(a.attname) || ' ' || format_type(a.atttypid, a.atttypmod),
                  ', ' ORDER BY a.attnum)
  FROM pg_type t
  JOIN pg_namespace n ON n.oid = t.typnamespace
  JOIN pg_class c ON c.oid = t.typrelid
  JOIN pg_attribute a ON a.attrelid = t.typrelid AND a.attnum > 0 AND NOT a.attisdropped
 WHERE n.nspname = %s AND t.typtype = 'c' AND c.relkind = 'c'
   AND NOT EXISTS (SELECT 1 FROM pg_depend d WHERE d.objid = t.oid AND d.deptype = 'e')
 GROUP BY 1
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
       a.attidentity,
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
 ORDER BY c.relname
"""

VIEW_DEPS = """
SELECT DISTINCT v.relname AS view_name, rc.relname AS depends_on
  FROM pg_rewrite rw
  JOIN pg_class v ON v.oid = rw.ev_class
  JOIN pg_namespace n ON n.oid = v.relnamespace
  JOIN pg_depend d ON d.objid = rw.oid AND d.refclassid = 'pg_class'::regclass
  JOIN pg_class rc ON rc.oid = d.refobjid
  JOIN pg_namespace rn ON rn.oid = rc.relnamespace
 WHERE n.nspname = %s AND rn.nspname = %s
   AND v.relkind = 'v' AND rc.relkind = 'v' AND rc.oid <> v.oid
"""

# reloptions is where the settings that decide who can read what actually live:
# a view is security_invoker or it runs as its owner, and the difference is every
# row in the table under it. reloptions is in no object's ACL and in no CREATE
# statement pg_get_viewdef returns, so a dump that omits it reports 15 views and
# hands back 15 views that read differently. Found on 2026-12-07 by the parent,
# from the artifact: public.deliveries is security_invoker=true on production and
# carried nothing, and he read that as "any signed-in user can read every
# customer's address through this view" - a conclusion the artifact supported and
# production did not.
RELOPTIONS = """
SELECT c.relkind, c.relname, o AS option
  FROM pg_class c
  JOIN pg_namespace n ON n.oid = c.relnamespace
  CROSS JOIN LATERAL unnest(c.reloptions) AS o
 WHERE n.nspname = %s AND c.reloptions IS NOT NULL
   AND c.relkind IN ('r', 'p', 'v', 'm', 'f', 'i')
 ORDER BY c.relname, o
"""

# Column privileges are not a subset of the table's ACL: a column with an entry in
# attacl is granted separately, and a table-level REVOKE does not touch it. 38
# columns on production carry one, and the dump carried none of them, so a restore
# left those columns readable or writable by whoever the table grants allowed.
# A publication is how a write reaches a client. Supabase's realtime path reads
# from `supabase_realtime`, and the membership is rows in pg_publication_rel, not
# part of any table's definition - so a dump without it restores every table and
# tells nobody anything. Silent: writes land, no client hears about them. 19 tables
# are members on production. The publication itself belongs to the platform and
# exists on any hosted project, so the emission creates it only if it is absent and
# then adds each member that is missing, which converges on either target.
PUBLICATIONS = """
SELECT p.pubname, p.pubinsert, p.pubupdate, p.pubdelete, p.pubtruncate,
       c.relname
  FROM pg_publication p
  JOIN pg_publication_rel pr ON pr.prpubid = p.oid
  JOIN pg_class c ON c.oid = pr.prrelid
  JOIN pg_namespace n ON n.oid = c.relnamespace
 WHERE n.nspname = %s
 ORDER BY p.pubname, c.relname
"""

# Scheduled work is rows in cron.job, not shape: 11 jobs on production, and a restore
# without them comes back with every table and every function and nothing that runs.
# The consequences are not cosmetic - member sanctions stop expiring, stuck dispatches
# are never retried, and retention never runs, so the restored database keeps
# everything forever. Emitted with the three-argument cron.schedule, which is
# convergent by job name, and guarded: where pg_cron is absent the block says which
# jobs were skipped instead of failing or dropping them silently.
CRON_JOBS = """
SELECT j.jobname, j.schedule, j.command, j.active
  FROM cron.job j
 ORDER BY j.jobid
"""

COLUMN_ACLS = """
SELECT c.relname,
       a.attname,
       coalesce(r.rolname, 'PUBLIC') AS grantee,
       x.privilege_type,
       x.is_grantable
  FROM pg_class c
  JOIN pg_namespace n ON n.oid = c.relnamespace
  JOIN pg_attribute a ON a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped
  CROSS JOIN LATERAL aclexplode(a.attacl) x
  LEFT JOIN pg_roles r ON r.oid = x.grantee
 WHERE n.nspname = %s AND a.attacl IS NOT NULL
 ORDER BY c.relname, a.attname, 3, 4
"""

DEFAULT_ACLS = """
SELECT pg_get_userbyid(d.defaclrole) AS owner,
       coalesce(n.nspname, '') AS sch,
       d.defaclobjtype AS objtype,
       CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE pg_get_userbyid(a.grantee) END AS grantee,
       a.privilege_type AS privilege,
       a.is_grantable AS grantable
  FROM pg_default_acl d
  LEFT JOIN pg_namespace n ON n.oid = d.defaclnamespace
 CROSS JOIN LATERAL aclexplode(d.defaclacl) a
 WHERE d.defaclnamespace = (SELECT oid FROM pg_namespace WHERE nspname = %s)
 ORDER BY 1, 2, 3, 4, 5
"""

FUNCTIONS = """
SELECT p.proname, pg_get_functiondef(p.oid)
  FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
 WHERE n.nspname = %s AND p.proname = ANY(%s) AND p.prokind = 'f'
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
    add("-- SHAPE_DUMP SOURCE %s DATABASE %s SERVER %s"
        % (transport.target, _db, _server))
    # What this artifact claims to carry, so a restore can be compared with the
    # dump's own promise and not only with production.
    add("-- SHAPE_DUMP OBJECTS tables=%d views=%d functions=%d types=%d domains=%d"
        % (len(tables), len(views), len(functions), len(_types), len(_domains)))
    add("-- Shape dump from %s, schema %s." % (transport.target, schema))
    if schema != "auth":
        add("-- auth.* helpers are NOT in this dump. They belong to the platform, not to a")
        add("-- migration, and they are what every claim-driven check reads: a database")
        add("-- restored without them has policies that cannot be created and functions")
        add("-- that see no caller. Restore the auth schema first (see")
        add("-- prod-auth-shape-*.sql); without it every claim reads as unauthenticated.")
    add("-- Generated by tool/shape_dump.py so a rehearsal can run against the")
    add("-- target's real shape instead of the migration chain's. Review before use:")
    add("-- this recreates tables and copies rows, and it is not a migration.")
    add("")

    # Extensions come first: a column default that calls an extension function
    # (gen_random_bytes from pgcrypto) cannot be created until the extension is
    # installed, and pgcrypto lives in the extensions schema on a hosted project.
    # pg_cron is the known exception - it can only be created in a database named
    # postgres, so it fails here and is a named ceiling, not a silent loss.
    _extensions = list(transport.read_only_rows(EXTENSIONS))
    # The schema an extension lives in has to exist before the extension does. A
    # database created inside a project starts with almost no schemas, so without
    # this the extensions fail, and with them every table whose default calls one
    # (pgcrypto's gen_random_bytes) - a missing table, not a missing default.
    # The dumped schema itself is created first. A dump of any schema but public
    # restores into a database where that schema does not exist, and every
    # statement in it then fails on "schema does not exist" - the auth companion
    # script failed exactly this way.
    add("CREATE SCHEMA IF NOT EXISTS %s;" % quote_ident(schema))
    for ext_schema in sorted({row[2] for row in _extensions}):
        # plpgsql lives in pg_catalog, and a schema named pg_* cannot be created.
        if ext_schema != schema and not ext_schema.startswith("pg_"):
            add("CREATE SCHEMA IF NOT EXISTS %s;" % quote_ident(ext_schema))
    for name, version, ext_schema in _extensions:
        if ext_schema.startswith("pg_"):
            add("CREATE EXTENSION IF NOT EXISTS %s;" % quote_ident(name))
        else:
            add("CREATE EXTENSION IF NOT EXISTS %s WITH SCHEMA %s;"
                % (quote_ident(name), quote_ident(ext_schema)))
    add("")

    # Types come before the tables that use them. A column of an enum type cannot
    # be created until the type exists, so a dump without its types restores a
    # database that is missing every table carrying one - silently, because the
    # table simply is not there. Guarded with duplicate_object so a re-run is safe.
    for type_name, labels in _types:
        add('DO $do$ BEGIN CREATE TYPE %s.%s AS ENUM (%s); '
            'EXCEPTION WHEN duplicate_object THEN NULL; END $do$;'
            % (quote_ident(schema), quote_ident(type_name), labels))
    # Composite types are the third kind a function signature can name.
    for type_name, columns in transport.read_only_rows(COMPOSITE_TYPES % quote(schema)):
        add('DO $do$ BEGIN CREATE TYPE %s.%s AS (%s); '
            'EXCEPTION WHEN duplicate_object THEN NULL; END $do$;'
            % (quote_ident(schema), quote_ident(type_name), columns))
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
    _sequences = list(transport.read_only_rows(SEQUENCES % quote(schema)))
    for name, start, inc, minv, maxv, cycle in _sequences:
        add('CREATE SEQUENCE IF NOT EXISTS %s.%s START WITH %s INCREMENT BY %s '
            'MINVALUE %s MAXVALUE %s %sCYCLE;'
            % (quote_ident(schema), quote_ident(name), start, inc, minv, maxv,
               "" if cycle else "NO "))
    sequence_names = [row[0] for row in _sequences]
    add("")

    # Functions come before the tables whose column defaults, generated columns,
    # policies, triggers and views call them. Until this moved, every such object
    # failed on a first pass, and the dump was only correct after being run twice:
    # 170 tables defaulted a column to next_chat_reference(), and 353 policies
    # called _admin_write_scope() or _admin_member_scope(). The failed policy is
    # the quiet one - the table is still there, still looks normal, and carries no
    # access control, which is the one thing a restore must not return silently.
    #
    # A function BODY does not need the tables: the runner creates functions with
    # check_function_bodies off. Only a signature that names a table's rowtype
    # needs the table first, so those few are deferred to a second function block
    # after the tables. The file is still run once, start to finish - one pass
    # means one execution, not one block per object type.
    _function_rows = list(transport.read_only_rows(
        FUNCTIONS % (quote(schema), sql_array(functions))))

    def _signature_needs_a_table(definition):
        # The signature is on the FIRST line of pg_get_functiondef, and it is the
        # line that names a rowtype argument (`p_request approval_requests`). It
        # was skipped here once, and _approval_apply was emitted before the table
        # it takes, so the function, its three grants and its revoke all failed.
        head = []
        for line in definition.splitlines():
            if line.strip().upper().startswith("LANGUAGE "):
                break
            head.append(line)
        text = "\n".join(head)
        # Drop the function's own name: a function may be named after a table.
        text = re.sub(r'^\s*CREATE\s+OR\s+REPLACE\s+FUNCTION\s+\S+?\s*(?=\()', '', text, flags=re.I)
        for table in tables:
            if re.search(r'(?<![\w"])%s(?![\w"])' % re.escape(table), text):
                return True
        return False

    _early_functions = [(n, d) for n, d in _function_rows if not _signature_needs_a_table(d)]
    _late_functions = [(n, d) for n, d in _function_rows if _signature_needs_a_table(d)]
    for name, definition in _early_functions:
        add(definition.strip().rstrip(";") + ";")
        add("")

    columns = transport.read_only_rows(COLUMNS % (quote(schema), sql_array(tables)))
    by_table = {}
    for table, column, type_name, not_null, generated, identity, default in columns:
        by_table.setdefault(table, []).append(
            (column, type_name, not_null, generated, identity, default))
    for table in tables:
        if table not in by_table:
            add("-- %s.%s: NOT FOUND on this target" % (schema, table))
            add("")
            continue
        add("CREATE TABLE %s.%s (" % (quote_ident(schema), quote_ident(table)))
        parts = []
        for column, type_name, not_null, generated, identity, default in by_table[table]:
            piece = "  %s %s" % (quote_ident(column), type_name)
            if identity in ("a", "d"):
                # An identity column carries no pg_attrdef row: its value comes
                # from a sequence Postgres manages, and `attidentity` is the only
                # record of it. Dropped, the column restores as a plain integer
                # with no way to fill it, and every insert into the table fails -
                # 27 columns on production's shape, all of them named `id`.
                piece += (" GENERATED ALWAYS AS IDENTITY" if identity == "a"
                          else " GENERATED BY DEFAULT AS IDENTITY")
            elif generated == "s":
                # A generated column's expression lives in pg_attrdef too, and
                # writing it as DEFAULT produces a column reference Postgres
                # refuses. The table is then missing entirely.
                piece += " GENERATED ALWAYS AS (%s) STORED" % default
            elif default:
                piece += " DEFAULT %s" % default
            if _truth(not_null):
                piece += " NOT NULL"
            parts.append(piece)
        add(",\n".join(parts))
        add(");")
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
    # The functions whose signature names a table rowtype, now that the tables
    # exist and before the constraints that may call them.
    for name, definition in _late_functions:
        add(definition.strip().rstrip(";") + ";")
        add("")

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
        # _truth, not truthiness: see its docstring. Read as truthiness, every
        # table came out as both enabled and forced.
        enabled = _truth(enabled)
        forced = _truth(forced)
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

    # Views are ordered by what they select from, not by name: product_images_public
    # reads products_public, and by name it was emitted first and failed.
    _view_rows = {name: definition for name, definition in
                  transport.read_only_rows(VIEWS % (quote(schema), sql_array(views)))}
    _view_deps = {}
    for name, depends_on in transport.read_only_rows(
            VIEW_DEPS % (quote(schema), quote(schema))):
        _view_deps.setdefault(name, set()).add(depends_on)
    _ordered, _done = [], set()
    while len(_ordered) < len(_view_rows):
        progress = False
        for name in list(views):
            if name in _done or name not in _view_rows:
                continue
            if _view_deps.get(name, set()) - _done:
                continue
            _ordered.append(name)
            _done.add(name)
            progress = True
        if not progress:
            # A cycle, or a dependency outside the dumped set: emit the rest in
            # name order rather than drop them silently.
            for name in list(views):
                if name not in _done and name in _view_rows:
                    _ordered.append(name)
                    _done.add(name)
            break
    for name in _ordered:
        add("CREATE VIEW %s.%s AS\n%s;" % (quote_ident(schema), quote_ident(name),
                                           _view_rows[name].strip()))
        add("")

    # Publications, after every member table exists. One guarded statement per
    # publication: create it only if the target does not already have it (a hosted
    # project does), then add the members it is missing, so re-running the artifact
    # converges instead of failing on an existing membership.
    _pubs = {}
    for pubname, ins, upd, dele, trunc, relname in \
            transport.read_only_rows(PUBLICATIONS % quote(schema)):
        _pubs.setdefault((pubname, _truth(ins), _truth(upd), _truth(dele),
                          _truth(trunc)), []).append(relname)
    for (pubname, ins, upd, dele, trunc), members in sorted(_pubs.items()):
        publish = ", ".join(name for name, on in
                            (("insert", ins), ("update", upd), ("delete", dele),
                             ("truncate", trunc)) if on) or "insert"
        add("DO $pub$ DECLARE m text; BEGIN")
        add("  IF NOT EXISTS (SELECT 1 FROM pg_publication WHERE pubname = %s) THEN"
            % quote(pubname))
        add("    CREATE PUBLICATION %s WITH (publish = %s);"
            % (quote_ident(pubname), quote(publish)))
        add("  END IF;")
        add("  FOREACH m IN ARRAY ARRAY[%s]::text[] LOOP"
            % ", ".join(quote(name) for name in sorted(members)))
        add("    IF NOT EXISTS (SELECT 1 FROM pg_publication_tables")
        add("                    WHERE pubname = %s AND schemaname = %s AND tablename = m) THEN"
            % (quote(pubname), quote(schema)))
        add("      EXECUTE format('ALTER PUBLICATION %%I ADD TABLE %s.%%I',"
            % quote_ident(schema))
        add("                     %s, m);" % quote(pubname))
        add("    END IF;")
        add("  END LOOP;")
        add("END $pub$;")
        add("")

    # Scheduled work last: cron.schedule resolves its command at run time, so the
    # functions it names only have to exist by then, and the block is guarded so a
    # target without pg_cron reports the skip rather than failing the restore.
    _jobs = [row for row in transport.read_only_rows(CRON_JOBS) if _truth(row[3])]
    if _jobs:
        add("DO $cron$ DECLARE skipped text[] := ARRAY[%s]::text[]; BEGIN"
            % ", ".join(quote(str(name)) for name, _, _, _ in _jobs))
        add("  IF NOT EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN")
        add("    RAISE NOTICE 'pg_cron is not installed: % scheduled job(s) not restored: %',")
        add("      array_length(skipped, 1), array_to_string(skipped, ', ');")
        add("    RETURN;")
        add("  END IF;")
        for name, schedule, command, _ in _jobs:
            add("  PERFORM cron.schedule(%s, %s, %s);"
                % (quote(str(name)), quote(str(schedule)), quote(str(command))))
        add("END $cron$;")
        add("")

    # Reloptions go on after the object they belong to exists, and they are the
    # only carrier of security_invoker, security_barrier and the storage settings.
    for relkind, name, option in transport.read_only_rows(RELOPTIONS % quote(schema)):
        add("ALTER %s %s.%s SET (%s);"
            % (RELOPTION_KEYWORD.get(relkind, "TABLE"), quote_ident(schema),
               quote_ident(name), _reloption(option)))
    add("")


    for table, name, definition in transport.read_only_rows(TRIGGERS % quote(schema)):
        add("%s;" % definition)
    add("")

    # Privileges last, after every object they name exists. Each object with an
    # explicit ACL is stripped back to nothing for PUBLIC first, because the
    # restoring session's own default privileges (EXECUTE to PUBLIC on every
    # function) would otherwise survive and read as a grant the source does not
    # have.
    acl_lines = {}
    for relkind, name, grantee, privilege, grantable in \
            transport.read_only_rows(ACLS % (quote(schema),
                                            sql_array(tables + views + sequence_names))):
        keyword = RELKIND_KEYWORD.get(relkind, "TABLE")
        key = (keyword, name, grantee, grantable in (True, "t", "true"))
        acl_lines.setdefault(key, []).append(privilege)
    for (keyword, name, grantee, grantable), privileges in sorted(acl_lines.items()):
        if grantee == "PUBLIC":
            continue
        add("GRANT %s ON %s %s.%s TO %s%s;"
            % (", ".join(sorted(set(privileges))), keyword, quote_ident(schema),
               quote_ident(name), quote_ident(grantee),
               " WITH GRANT OPTION" if grantable else ""))
    if acl_lines:
        for name in sorted({k[1] for k in acl_lines}):
            keyword = next(k[0] for k in acl_lines if k[1] == name)
            add("REVOKE ALL ON %s %s.%s FROM PUBLIC;"
                % (keyword, quote_ident(schema), quote_ident(name)))
    add("")

    # Column grants, grouped per table and grantee so the statement is one grant
    # per role per privilege rather than one per column.
    col_acl_lines = {}
    for table, column, grantee, privilege, grantable in \
            transport.read_only_rows(COLUMN_ACLS % quote(schema)):
        col_acl_lines.setdefault((table, grantee, privilege,
                                  grantable in (True, "t", "true")), []).append(column)
    for (table, grantee, privilege, grantable), columns in sorted(col_acl_lines.items()):
        if grantee == "PUBLIC":
            add("REVOKE %s (%s) ON TABLE %s.%s FROM PUBLIC;"
                % (privilege, ", ".join(quote_ident(c) for c in sorted(set(columns))),
                   quote_ident(schema), quote_ident(table)))
            continue
        add("GRANT %s (%s) ON TABLE %s.%s TO %s%s;"
            % (privilege, ", ".join(quote_ident(c) for c in sorted(set(columns))),
               quote_ident(schema), quote_ident(table), quote_ident(grantee),
               " WITH GRANT OPTION" if grantable else ""))
    add("")

    func_acl_lines = {}
    for signature, grantee, privilege, grantable in \
            transport.read_only_rows(FUNC_ACLS % (quote(schema), sql_array(functions))):
        func_acl_lines.setdefault((signature, grantee, grantable in (True, "t", "true")), []).append(privilege)
    for (signature, grantee, grantable), privileges in sorted(func_acl_lines.items()):
        if grantee == "PUBLIC":
            continue
        add("GRANT %s ON FUNCTION %s.%s TO %s%s;"
            % (", ".join(sorted(set(privileges))), quote_ident(schema), signature,
               quote_ident(grantee), " WITH GRANT OPTION" if grantable else ""))
    if func_acl_lines:
        for signature in sorted({k[0] for k in func_acl_lines}):
            add("REVOKE ALL ON FUNCTION %s.%s FROM PUBLIC;"
                % (quote_ident(schema), signature))
    add("")

    # Default privileges decide what a table created AFTER the restore is
    # granted. They live in pg_default_acl, in no object's ACL, so a dump that
    # carries object grants and not these restores the objects and not the rules
    # about them - and reports success, because every table is present. On
    # production the rewrite in migration 667 leaves a new table in public
    # readable by authenticated and writable by service_role with no anon at
    # all; a database without it hands the platform default out instead.
    #
    # An entry owned by a role the restoring role is not a member of cannot be
    # set, and fails by name rather than silently: supabase_admin owns 21 of
    # production's 30.
    def_acl = {}
    for owner, sch, objtype, grantee, privilege, grantable in \
            transport.read_only_rows(DEFAULT_ACLS % quote(schema)):
        keyword = DEFACL_KEYWORD.get(objtype, "TABLES")
        def_acl.setdefault((owner, sch, keyword, grantee,
                            grantable in (True, "t", "true")), []).append(privilege)
    for owner, sch, keyword in sorted({(k[0], k[1], k[2]) for k in def_acl}):
        scope = (" IN SCHEMA %s" % quote_ident(sch)) if sch else ""
        add("ALTER DEFAULT PRIVILEGES FOR ROLE %s%s REVOKE ALL ON %s "
            "FROM PUBLIC, anon, authenticated, service_role;"
            % (quote_ident(owner), scope, keyword))
    for (owner, sch, keyword, grantee, grantable), privileges in sorted(def_acl.items()):
        scope = (" IN SCHEMA %s" % quote_ident(sch)) if sch else ""
        add("ALTER DEFAULT PRIVILEGES FOR ROLE %s%s GRANT %s ON %s TO %s%s;"
            % (quote_ident(owner), scope, ", ".join(sorted(set(privileges))), keyword,
               quote_ident(grantee), " WITH GRANT OPTION" if grantable else ""))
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
        names = [column for column, _, _, generated, _, _ in by_table[table]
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


# Extension-owned objects are not the dump's to recreate: postgis's spatial_ref_sys
# and pg_trgm's C functions come from CREATE EXTENSION, and a dump that names them
# fails on a non-superuser restore with 850 statements of "permission denied for
# language c" and "must be superuser to specify a support function". They are
# excluded here, and the extension is installed first.
EXTENSION_OWNED = """NOT EXISTS (SELECT 1 FROM pg_depend d
                              WHERE d.objid = %s AND d.deptype = 'e')"""

ALL_TABLES = """
SELECT c.relname FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
 WHERE n.nspname = %s AND c.relkind = 'r'
   AND NOT EXISTS (SELECT 1 FROM pg_depend d WHERE d.objid = c.oid AND d.deptype = 'e')
 ORDER BY c.relname
"""

ALL_VIEWS = """
SELECT c.relname FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
 WHERE n.nspname = %s AND c.relkind = 'v'
   AND NOT EXISTS (SELECT 1 FROM pg_depend d WHERE d.objid = c.oid AND d.deptype = 'e')
 ORDER BY c.relname
"""

ALL_FUNCTIONS = """
SELECT DISTINCT p.proname FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
 WHERE n.nspname = %s AND p.prokind = 'f'
   AND NOT EXISTS (SELECT 1 FROM pg_depend d WHERE d.objid = p.oid AND d.deptype = 'e')
 ORDER BY p.proname
"""

EXTENSIONS = """
SELECT e.extname, e.extversion, n.nspname
  FROM pg_extension e JOIN pg_namespace n ON n.oid = e.extnamespace
 ORDER BY e.extname
"""

TRIGGERS = """
SELECT c.relname, t.tgname, pg_get_triggerdef(t.oid)
  FROM pg_trigger t JOIN pg_class c ON c.oid = t.tgrelid
  JOIN pg_namespace n ON n.oid = c.relnamespace
 WHERE n.nspname = %s AND NOT t.tgisinternal
 ORDER BY c.relname, t.tgname
"""

# Privileges are dumped as they are, not re-derived from a template. A restore
# that recreates "what the grants should be" cannot prove what they were: the
# 2026-12-06 dump carried no GRANT at all, and the database restored from it had
# explicit ACLs on 3 relations and 0 functions against production's 281 and
# 1,756. Every grant-changing migration run against that restore would have been
# testing a database with no grants.
ACLS = """
SELECT c.relkind,
       c.relname,
       coalesce(r.rolname, 'PUBLIC') AS grantee,
       x.privilege_type,
       x.is_grantable
  FROM pg_class c
  JOIN pg_namespace n ON n.oid = c.relnamespace
  CROSS JOIN LATERAL aclexplode(c.relacl) x
  LEFT JOIN pg_roles r ON r.oid = x.grantee
 WHERE n.nspname = %s AND c.relname = ANY(%s) AND c.relacl IS NOT NULL
 ORDER BY c.relname, 3, 4
"""

FUNC_ACLS = """
SELECT quote_ident(p.proname) || '(' || pg_get_function_identity_arguments(p.oid) || ')',
       coalesce(r.rolname, 'PUBLIC') AS grantee,
       x.privilege_type,
       x.is_grantable
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace
  CROSS JOIN LATERAL aclexplode(p.proacl) x
  LEFT JOIN pg_roles r ON r.oid = x.grantee
 WHERE n.nspname = %s AND p.proname = ANY(%s) AND p.proacl IS NOT NULL
 ORDER BY 1, 2, 3
"""

DEFACL_KEYWORD = {"r": "TABLES", "S": "SEQUENCES", "f": "FUNCTIONS",
                 "T": "TYPES", "n": "SCHEMAS"}

RELKIND_KEYWORD = {"r": "TABLE", "p": "TABLE", "v": "TABLE", "m": "TABLE",
                   "S": "SEQUENCE", "f": "FOREIGN TABLE"}

# ALTER TABLE does not accept a view's options and ALTER VIEW does not accept a
# table's, so the keyword follows the relkind rather than defaulting to TABLE.
RELOPTION_KEYWORD = {"r": "TABLE", "p": "TABLE", "f": "FOREIGN TABLE",
                     "v": "VIEW", "m": "MATERIALIZED VIEW", "i": "INDEX"}


def _reloption(option):
    """One reloptions entry as ALTER ... SET expects it: name=value, with the
    value quoted when it is not a bare identifier, number or boolean."""
    name, _, value = str(option).partition("=")
    if not value:
        return name
    if all(ch.isalnum() or ch in "_.-" for ch in value):
        return "%s=%s" % (name, value)
    return "%s=%s" % (name, quote(value))


def _truth(value):
    """A boolean flag, as the transports actually deliver it.

    psql returns booleans as the text 't'/'f'; the Management API transport
    stringifies every cell, so a JSON false arrives as 'False'. Both strings
    are truthy in Python, so a flag read as truthiness is always true. That is
    not theoretical: the 2026-12-06 dump emitted FORCE ROW LEVEL SECURITY on
    236 tables for a database that has it on 7, and the 2026-12-07 dump marked
    all 2,367 columns NOT NULL for a database where 1,068 are nullable. The
    flags are compared here, once, so a new flag cannot reintroduce it.
    """
    return value in (True, "t", "true", "True", "1")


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
