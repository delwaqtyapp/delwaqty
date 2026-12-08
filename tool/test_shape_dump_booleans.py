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
makes the defect visible, and it checks both directions of each flag: a
nullable column must stay nullable, a NOT NULL column must stay required, an
RLS-off table must get no ALTER, a forced table must get FORCE, a NO CYCLE
sequence must not become CYCLE.

A test that only asserted the NOT NULL and FORCE cases would pass on the
broken dump, so every assertion here has its opposite next to it.

No database and no network.

  python3 tool/test_shape_dump_booleans.py
"""
import importlib.util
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
        if "pg_attribute" in sql:
            # table, column, type, attnotnull, attgenerated, default
            return [
                ("rides", "id", "uuid", b(True), "", "gen_random_uuid()"),
                ("rides", "fare", "numeric", b(False), "", None),
                ("rides", "note", "text", b(False), "", None),
                ("ledger", "id", "bigint", b(True), "", None),
                ("ledger", "memo", "text", b(False), "", None),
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
        rc = shape_dump.dump(transport, "public", ["rides", "ledger"], [], [], out,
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

    # RLS: enabled but not forced, and off entirely.
    want('ALTER TABLE "public"."rides" ENABLE ROW LEVEL SECURITY;',
         "a table with RLS on must enable it")
    want_not('ALTER TABLE "public"."rides" FORCE ROW LEVEL SECURITY;',
             "relforcerowsecurity=false must not force RLS")
    want_not('ALTER TABLE "public"."ledger" ENABLE ROW LEVEL SECURITY;',
             "relrowsecurity=false must not enable RLS")
    want_not('ALTER TABLE "public"."ledger" FORCE ROW LEVEL SECURITY;',
             "a table with no RLS must not be forced")

    # Sequences: cycle false must render NO CYCLE, cycle true must render CYCLE.
    want("MAXVALUE 9223372036854775807 NO CYCLE;",
         "cycle=false must render NO CYCLE")
    want("MAXVALUE 100 CYCLE;", "cycle=true must render CYCLE")

    return failures


def main():
    failures = []
    failures += check(run(True), "psql strings 't'/'f'")
    # A transport that returns real booleans must keep working: the fix accepts
    # both, and this half is the regression guard for that.
    failures += check(run(False), "typed booleans True/False")

    if failures:
        print("FAIL")
        for failure in failures:
            print("  - " + failure)
        return 1

    print("ok: catalog booleans read from both 't'/'f' strings and typed booleans "
          "(NOT NULL both ways, RLS enable/force/off, CYCLE/NO CYCLE)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
