#!/usr/bin/env python3
"""Known-answer test for how tool/shape_dump.py reads catalog booleans.

Why this exists: psql renders a boolean as the one-character string 't' or 'f',
and `if not_null:` is true for both, because 'f' is a non-empty string. Read
that way, the December bundle's shape marked every column NOT NULL (2,462 of
2,462 in the public schema) and forced RLS on every table (246 of 246, against
7 in production). That shape cannot load its own rows, and it still passes an
object count: 246 tables, 17 views, 315 foreign keys all matched.

The test that existed could not catch it. Its fake transport answers with real
booleans, so `if not_null:` behaved and the dump looked correct. This test
answers with the strings psql actually emits, which is the only thing that
makes the defect visible, and it asserts each flag in both directions: a
nullable column stays nullable and a NOT NULL column stays required, an RLS-off
table gets no ALTER and an RLS-on table gets ENABLE, a forced table gets FORCE
and an unforced one does not, a NO CYCLE sequence stays NO CYCLE and a cycling
one stays CYCLE.

A test that only asserted the NOT NULL and FORCE cases would pass on the broken
dump, so every flag here has its opposite next to it. Generated columns are
covered too, including one that is generated and NOT NULL at once - that pair is
where two branches can each be right and the column still render wrong. What the
fixtures do not cover, said here rather than implied otherwise: a table forced
without being enabled, and a generated column whose expression is a bare column
reference.

No database and no network.

  python3 tool/test_shape_dump_booleans.py
"""
import importlib.util
import os
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent


def _shape_dump():
    spec = importlib.util.spec_from_file_location("shape_dump", HERE / "shape_dump.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class FakeTransport:
    """Answers the dump's catalog reads with the strings psql returns."""

    target = "project:test"

    def __init__(self, booleans_as_strings=True):
        self.seen = []
        self.strings = booleans_as_strings

    def _b(self, value):
        if self.strings:
            return "t" if value else "f"
        return value

    def read_only_rows(self, sql, *params):
        self.seen.append(sql)
        b = self._b
        if "current_database" in sql:
            return [("testdb", "127.0.0.1", "tester")]
        if "pg_enum" in sql or "typtype = 'd'" in sql:
            return []
        if "pg_get_viewdef" in sql:
            return []
        if "typtype = 'c'" in sql:
            # The composites read. Without this branch the query falls through to the
            # pg_attribute answer below, which is seven columns wide, so the dump
            # unpacks it into two names and raises instead of asserting anything.
            return [("cashier_actor_t", "actor_kind text, user_id uuid")]
        if "pg_attribute" in sql:
            # table, column, type, attnotnull, attgenerated, default
            return [
                ("rides", "id", "uuid", b(True), "", "gen_random_uuid()"),
                ("rides", "fare", "numeric", b(False), "", None),
                ("rides", "note", "text", b(False), "", None),
                # generated AND NOT NULL: the two flags interact, and each branch
                # can be right on its own while the pair renders wrong.
                ("rides", "fare_with_tax", "numeric", b(True), "s",
                 "(fare * (1 + 0.14))"),
                ("ledger", "id", "bigint", b(True), "", None),
                ("ledger", "memo", "text", b(False), "", None),
                ("holds", "id", "bigint", b(True), "", None),
            ]
        if "pg_sequences" in sql:
            # name, start, inc, min, max, cycle
            return [
                ("rides_id_seq", 1, 1, 1, 9223372036854775807, b(False)),
                ("wrap_seq", 1, 1, 1, 100, b(True)),
            ]
        if "relrowsecurity" in sql:
            # table, relrowsecurity, relforcerowsecurity
            return [
                ("rides", b(True), b(False)),   # RLS on, not forced
                ("ledger", b(False), b(False)),  # no RLS at all
                ("holds", b(True), b(True)),     # RLS on and forced
            ]
        if "aclexplode" in sql:
            return []
        if "relacl::text" in sql:
            return []
        if "reloptions" in sql:
            return []
        return []


def run(booleans_as_strings):
    shape_dump = _shape_dump()
    transport = FakeTransport(booleans_as_strings)
    with tempfile.TemporaryDirectory() as tmp:
        out = str(Path(tmp) / "shape.sql")
        rc = shape_dump.dump(transport, "public", ["rides", "ledger", "holds"], [], [], out,
                             with_rows=False)
        assert rc == 0, "dump returned %r" % (rc,)
        return Path(out).read_text(encoding="utf-8")


def check(text, label):
    failures = []

    def want(needle, why):
        if needle not in text:
            failures.append("%s: %s\n    wanted: %s" % (label, why, needle))

    def want_not(needle, why):
        if needle in text:
            failures.append("%s: %s\n    did not want: %s" % (label, why, needle))

    # NOT NULL, both directions on the same table.
    want('"id" uuid DEFAULT gen_random_uuid() NOT NULL',
         "a NOT NULL column must stay required")
    want('"fare" numeric,', "a nullable column with no default must stay nullable")
    want_not('"fare" numeric NOT NULL', "a nullable column must not be made required")
    want_not('"note" text NOT NULL', "a nullable text column must not be made required")

    # RLS: enabled but not forced, off entirely, and on-and-forced. The forced
    # row is not decoration: with no fixture carrying relforcerowsecurity=true,
    # every FORCE assertion is a want_not, so a regression that always writes
    # forced=False passes both halves and silently drops FORCE from the 7 tables
    # production actually forces.
    want('ALTER TABLE "public"."rides" ENABLE ROW LEVEL SECURITY;',
         "a table with RLS on must enable it")
    want_not('ALTER TABLE "public"."rides" FORCE ROW LEVEL SECURITY;',
             "relforcerowsecurity=false must not force RLS")
    want('ALTER TABLE "public"."holds" FORCE ROW LEVEL SECURITY;',
         "relforcerowsecurity=true must force RLS")
    want('ALTER TABLE "public"."holds" ENABLE ROW LEVEL SECURITY;',
         "a forced table is enabled too")
    want_not('ALTER TABLE "public"."ledger" ENABLE ROW LEVEL SECURITY;',
             "relrowsecurity=false must not enable RLS")
    want_not('ALTER TABLE "public"."ledger" FORCE ROW LEVEL SECURITY;',
             "a table with no RLS must not be forced")

    # Generated columns: rendered as generated, the ordinary column beside it
    # rendered as ordinary, and the generated one that is also NOT NULL carrying
    # both. shape_dump's own comment says a generated column written as DEFAULT
    # takes the whole table with it, so this is the guard that has never existed.
    want('"fare_with_tax" numeric GENERATED ALWAYS AS ((fare * (1 + 0.14))) STORED NOT NULL',
         "a generated NOT NULL column must render GENERATED ALWAYS AS ... STORED "
         "and keep NOT NULL")
    want_not('"fare_with_tax" numeric DEFAULT',
             "a generated column must not be written as DEFAULT; that loses the table")
    want_not('"fare" numeric GENERATED',
             "an ordinary column must not be rendered generated")

    # The composite type reaches the dump. This half is about the dump carrying what
    # the transport gives it; the order of name and type inside the SQL is checked
    # separately below, because a fake cannot see it.
    want('CREATE TYPE "public"."cashier_actor_t" AS (actor_kind text, user_id uuid)',
         "a standalone composite type must reach the dump with its attributes")

    # Sequences: cycle false must render NO CYCLE, cycle true must render CYCLE.
    want("MAXVALUE 9223372036854775807 NO CYCLE;",
         "cycle=false must render NO CYCLE")
    want("MAXVALUE 100 CYCLE;", "cycle=true must render CYCLE")

    return failures


def check_query_order():
    """The one thing a fake transport cannot test: the order inside the SQL.

    Every fixture in this repo answers the composites read with attribute text that is
    already formatted, so none of them can tell
    `format_type(...) || ' ' || quote_ident(attname)` from the reverse: the dump would
    copy the fake's string into a correct CREATE TYPE either way. The expression that
    builds that string runs in SQL, so the query text is the only unit-level place the
    ordering can be pinned.

    It is worth pinning because the wrong order is not a cosmetic defect. Composite
    attributes are written name then type; with type first the statement is
    `CREATE TYPE ... AS (text actor_kind, ...)`, and PostgreSQL answers
    `ERROR: type "actor_kind" does not exist`. The dump's wrapper catches only
    duplicate_object, so the error is not swallowed there: the restore carries on past
    it, which is why the object count still read complete while every function that uses
    the type failed to install - what happened to the 2026-12-08T030500Z backup.

    Verifying this by hand means flipping that order back and re-running in the same
    checkout. Delete tool/__pycache__ first: the two spellings are the same length, so an
    edit landing inside the same second leaves the cached .pyc valid and the run reports
    "ok" from the module Python already imported. A procedure that can silently verify
    the old code is worse than no procedure.
    """
    sql = " ".join(_shape_dump().COMPOSITES.split())
    failures = []
    if "quote_ident(a.attname) || ' ' || format_type(" not in sql:
        failures.append("COMPOSITES must write the attribute name before its type; "
                        "composite attributes are name then type")
    if "format_type(a.atttypid, a.atttypmod) || ' ' || quote_ident(" in sql:
        failures.append("COMPOSITES puts the attribute type before its name, which "
                        "produces a CREATE TYPE that PostgreSQL refuses")
    return failures


def live_failures(dsn):
    """Run the dump's own CREATE TYPE on a real server and read the result back.

    The fixture and the query check above are both statements about the string the dump
    builds. This is the only check that proves PostgreSQL accepts that string and that
    the attribute pairs come back in the order the dump meant: written type first, the
    statement is refused with `ERROR: type "actor_kind" does not exist`, and the type is
    then absent because the restore carries on past the refusal - the wrapper does not
    swallow it, it catches only duplicate_object.

    It needs psql and a database, so it does not run by default. Name one:

      SHAPE_DUMP_TEST_DSN=postgres://... python3 tool/test_shape_dump_booleans.py --live

    Everything happens in a scratch schema that is dropped afterwards.
    """
    import subprocess

    sd = _shape_dump()
    schema = "shape_dump_proof"

    def psql(sql):
        cmd = ["psql", dsn, "-v", "ON_ERROR_STOP=0", "-X", "-At", "-c", sql]
        done = subprocess.run(cmd, capture_output=True, text=True)
        return (done.stdout + done.stderr).strip()

    failures = []
    psql("DROP SCHEMA IF EXISTS %s CASCADE;" % sd.quote_ident(schema))
    psql("CREATE SCHEMA %s;" % sd.quote_ident(schema))
    try:
        psql("CREATE TYPE %s.%s AS (actor_kind text, user_id uuid, amount numeric);"
             % (sd.quote_ident(schema), sd.quote_ident("cashier_actor_t")))
        row = psql(sd.COMPOSITES % sd.quote(schema))
        if "|" not in row:
            return ["the composites read returned no typname|attributes row: %r" % row[:200]]
        typname, attributes = row.split("|", 1)
        psql("DROP TYPE %s.%s;" % (sd.quote_ident(schema), sd.quote_ident(typname)))
        out = psql("DO $do$ BEGIN CREATE TYPE %s.%s AS (%s); EXCEPTION WHEN duplicate_object "
                   "THEN NULL; END $do$;"
                   % (sd.quote_ident(schema), sd.quote_ident(typname), attributes))
        if "ERROR" in out:
            failures.append("the dump's own CREATE TYPE does not execute: %s"
                            % out.splitlines()[0])
            return failures
        present = psql("SELECT count(*) FROM pg_type t JOIN pg_namespace n "
                       "ON n.oid = t.typnamespace WHERE n.nspname = '%s' AND t.typname = '%s';"
                       % (schema, typname))
        if present != "1":
            failures.append("the type is absent after executing the dump's statement")
        # By schema as well as name. public.cashier_actor_t exists
        # (471_cashier_actor_foundation.sql:389, eight attributes), so a read keyed on
        # typname alone returns this scratch type's three rows and public's eight,
        # interleaved by attnum: eleven lines where three are expected.
        pairs = psql("SELECT a.attname || ' ' || format_type(a.atttypid, a.atttypmod) "
                     "FROM pg_type t JOIN pg_namespace n ON n.oid = t.typnamespace "
                     "JOIN pg_attribute a ON a.attrelid = t.typrelid "
                     "WHERE n.nspname = '%s' AND t.typname = '%s' AND a.attnum > 0 "
                     "ORDER BY a.attnum;" % (schema, typname))
        want = "actor_kind text\nuser_id uuid\namount numeric"
        if pairs != want:
            failures.append("attributes read back through pg_type.typrelid are %r, expected %r"
                            % (pairs, want))
    finally:
        psql("DROP SCHEMA IF EXISTS %s CASCADE;" % sd.quote_ident(schema))
    return failures


def main():
    failures = []
    failures += check(run(True), "psql strings 't'/'f'")
    # A transport that returns real booleans must keep working: the fix accepts
    # both, and this half is the regression guard for that.
    failures += check(run(False), "typed booleans True/False")
    failures += check_query_order()

    if "--live" in sys.argv[1:]:
        dsn = os.environ.get("SHAPE_DUMP_TEST_DSN")
        if not dsn:
            print("FAIL")
            print("  - --live was asked for and no database was named; set SHAPE_DUMP_TEST_DSN")
            return 2
        failures += live_failures(dsn)

    if failures:
        print("FAIL")
        for failure in failures:
            print("  - " + failure)
        return 1

    print("ok: catalog booleans read from both 't'/'f' strings and typed booleans "
          "(NOT NULL both ways, RLS enable/force/off, CYCLE/NO CYCLE); composite "
          "attributes written name then type%s"
          % (", executed on a live server" if "--live" in sys.argv[1:] else ""))
    return 0


if __name__ == "__main__":
    sys.exit(main())
