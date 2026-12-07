#!/usr/bin/env python3
"""Known-answer test for tool/shape_dump.py's reloptions handling.

Why this exists: a shape dump that omits reloptions cannot answer "does RLS
apply to this view". `public.deliveries` is security_invoker=true in production,
but the dump written before this change carried no reloptions at all, so a grep
for security_invoker came back empty and that empty grep was read as "no view is
security_invoker" - an absence in the instrument reported as an absence in the
subject. The fix is one row per relation in the dump; this test is the thing
that notices when it goes away again.

No database and no network: a fake transport answers the catalog queries with
rows chosen here, so the expected output is known before it is produced.

  python3 tool/test_shape_dump.py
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
    """Answers the dump's catalog reads from fixed rows."""

    target = "project:test"

    def __init__(self):
        self.seen = []

    def read_only_rows(self, sql, *params):
        self.seen.append(sql)
        if "current_database" in sql:
            return [("testdb", "127.0.0.1", "tester")]
        if "pg_enum" in sql or "typtype = 'd'" in sql:
            return []
        if "pg_get_viewdef" in sql:
            if "reloptions" not in sql:
                # The pre-fix query: two columns. Answering it with the old shape
                # is what lets this test fail on the assertion rather than on an
                # unpacking error, so the negative control reports why.
                return [("deliveries", " SELECT r.id,\n    r.fare\n   FROM rides r;"),
                        ("v_plain", " SELECT 1 AS one;")]
            return [
                ("deliveries",
                 " SELECT r.id,\n    r.fare\n   FROM rides r;",
                 "security_invoker=true"),
                ("v_plain",
                 " SELECT 1 AS one;",
                 ""),
            ]
        if "pg_proc" in sql and "aclexplode" in sql:
            # Function grants. fn_hardened has an explicit ACL (someone revoked the
            # default and granted two roles); fn_default has none, which is the
            # default case and the one a grant-only dump would leave silent.
            return [
                ("public.fn_hardened(uuid)", "authenticated", "EXECUTE", False),
                ("public.fn_hardened(uuid)", "service_role", "EXECUTE", False),
            ]
        if "pg_get_functiondef" in sql:
            if "regprocedure" not in sql:
                # The pre-fix query: two columns. Answering it with the old shape
                # lets the control fail on the assertions rather than on an
                # unpacking error, so the control reports why it failed.
                return [
                    ("fn_default",
                     "CREATE OR REPLACE FUNCTION public.fn_default()\n RETURNS integer\n"
                     " LANGUAGE sql\nAS $function$SELECT 1$function$"),
                    ("fn_hardened",
                     "CREATE OR REPLACE FUNCTION public.fn_hardened(p uuid)\n RETURNS integer\n"
                     " LANGUAGE sql\nAS $function$SELECT 2$function$"),
                ]
            return [
                ("fn_default", "public.fn_default()", "default",
                 "CREATE OR REPLACE FUNCTION public.fn_default()\n RETURNS integer\n"
                 " LANGUAGE sql\nAS $function$SELECT 1$function$"),
                ("fn_hardened", "public.fn_hardened(uuid)", "explicit",
                 "CREATE OR REPLACE FUNCTION public.fn_hardened(p uuid)\n RETURNS integer\n"
                 " LANGUAGE sql\nAS $function$SELECT 2$function$"),
            ]
        if "attacl" in sql:
            # Column grants, the class relacl cannot carry. Two on a table and one
            # on a view, so the test covers both.
            return [
                ("rides", "id", "authenticated", "SELECT", False),
                ("rides", "fare", "authenticated", "SELECT", False),
                ("deliveries", "fare", "authenticated", "UPDATE", False),
            ]
        if "pg_attribute" in sql:
            return [("rides", "id", "uuid", True, "", None)]
        if "relrowsecurity" in sql:
            return [("rides", True, False)]
        if "aclexplode" in sql:
            return [
                ("rides", "authenticated", "SELECT", False),
                ("deliveries", "authenticated", "SELECT", False),
                ("deliveries", "authenticated", "UPDATE", False),
                ("deliveries", "service_role", "UPDATE", False),
            ]
        if "relacl::text" in sql:
            return [
                ("rides", "r", "{postgres=arwdDxt/postgres,authenticated=r/postgres}"),
                ("deliveries", "v", "{postgres=arwdDxt/postgres,authenticated=r*w/postgres,service_role=w/postgres}"),
                ("v_plain", "v", ""),
            ]
        if "reloptions" in sql:
            return [("rides", "fillfactor=70, autovacuum_enabled=false"),
                    ("deliveries", "security_invoker=true"),
                    ("v_plain", "")]
        # constraints, indexes, policies, extensions, triggers, functions
        return []


def main():
    shape_dump = _shape_dump()
    transport = FakeTransport()
    with tempfile.TemporaryDirectory() as tmp:
        out = str(Path(tmp) / "shape.sql")
        rc = shape_dump.dump(transport, "public", ["rides"], ["deliveries", "v_plain"],
                             ["fn_default", "fn_hardened"], out, with_rows=False)
        assert rc == 0, "dump returned %r" % (rc,)
        text = Path(out).read_text(encoding="utf-8")

    failures = []

    def want(needle, why):
        if needle not in text:
            failures.append("%s\n    wanted: %s" % (why, needle))

    def want_not(needle, why):
        if needle in text:
            failures.append("%s\n    did not want: %s" % (why, needle))

    want('CREATE VIEW "public"."deliveries" WITH (security_invoker=true) AS',
         "a view's reloptions must reach the CREATE VIEW")
    want('CREATE VIEW "public"."v_plain" AS',
         "a view with no reloptions keeps the bare CREATE VIEW")
    want_not('CREATE VIEW "public"."v_plain" WITH ()',
              "an empty reloptions list must not emit WITH ()")
    want('ALTER TABLE "public"."rides" SET (fillfactor=70, autovacuum_enabled=false);',
         "a table's reloptions must reach the dump")
    if not any("array_to_string(c.reloptions" in sql for sql in transport.seen):
        failures.append("the reloptions query must be one of the reads the dump makes")

    # The ACL: every grant, including the one a later migration revoked.
    want('GRANT SELECT ON TABLE "public"."deliveries" TO "authenticated";',
         "authenticated's SELECT on the view must be in the dump")
    want('GRANT UPDATE ON TABLE "public"."deliveries" TO "authenticated";',
         "the UPDATE 966 revoked must still be in the dump - that is how the gap shows")
    want('GRANT UPDATE ON TABLE "public"."deliveries" TO "service_role";',
         "every grantee must be emitted, not only authenticated")
    want("-- ACL public.deliveries (view): authenticated=SELECT,UPDATE; service_role=UPDATE",
         "the one-line ACL summary must name what each role holds")
    want("-- ACL public.v_plain (view): no explicit grants",
         "a relation with a NULL acl must say so instead of staying silent")
    want_not('GRANT SELECT ON TABLE "public"."rides" TO "anon";',
              "a role with no grant must not be granted one")
    if not any("aclexplode" in sql for sql in transport.seen):
        failures.append("the ACL must be read with aclexplode, not assembled by hand")

    # Column grants: a class of grant that relacl does not hold, that no object
    # count sees, and whose absence restores a database that cannot read the
    # tables it was granted on.
    want('GRANT SELECT ("id") ON TABLE "public"."rides" TO "authenticated";',
         "a column grant on a table must be in the dump")
    want('GRANT SELECT ("fare") ON TABLE "public"."rides" TO "authenticated";',
         "every column the role was granted must be named, not just the first")
    want('GRANT UPDATE ("fare") ON TABLE "public"."deliveries" TO "authenticated";',
         "a view carries column grants too, and they must survive the dump")
    want("-- COLUMN ACL public.rides: authenticated=SELECT(fare,id)",
         "the per-relation column summary must name the columns, not only the role")
    want("-- SHAPE_DUMP COLUMN ACLS grants=3 relations=2",
         "the artifact must state how many column grants it carries, so a restore "
         "can be compared with production instead of with silence")
    want_not('GRANT SELECT ("id") ON TABLE "public"."rides" TO "PUBLIC";',
              "a column grant to a named role must not become a grant to PUBLIC")
    if not any("attacl" in sql for sql in transport.seen):
        failures.append("column grants must be read from pg_attribute.attacl, "
                        "which is where they live")

    # A number written into a docstring or a comment is a claim that goes stale
    # the first time the schema moves, and the artifact already prints the live
    # count. Paired with the promise-line assertion above, which is the positive
    # half: the count must be in the artifact, and out of the prose.
    source = Path(shape_dump.__file__).read_text(encoding="utf-8")
    for stale in ("27 column grants", "production's 27", "11 columns of"):
        if stale in source:
            failures.append("a hardcoded count in prose goes stale and the artifact "
                            "prints the live one: %r is still in the source" % stale)

    # Function grants: the class where being wrong widens the surface instead of
    # narrowing it. A function created without an ACL is PUBLIC-executable, so
    # every function needs an explicit REVOKE, and the default case needs the
    # default written out rather than left to a CREATE the dump controls.
    want("-- SHAPE_DUMP FUNCTION ACLS functions=2 explicit=1 default_public=1 granted=2",
         "the artifact must state how many functions it revoked from PUBLIC and how "
         "many ACL rows it carried")
    want("REVOKE ALL ON FUNCTION public.fn_default() FROM PUBLIC;",
         "a function with the default ACL must still be revoked from PUBLIC")
    want("GRANT EXECUTE ON FUNCTION public.fn_default() TO PUBLIC;",
         "the default ACL must be written out, not left implicit - otherwise the "
         "restore is narrower than the target and nothing says so")
    want("REVOKE ALL ON FUNCTION public.fn_hardened(uuid) FROM PUBLIC;",
         "a hardened function must be revoked before its grants are replayed")
    want('GRANT EXECUTE ON FUNCTION public.fn_hardened(uuid) TO "authenticated";',
         "an explicit function grant must be replayed")
    want('GRANT EXECUTE ON FUNCTION public.fn_hardened(uuid) TO "service_role";',
         "every grantee of a function must be replayed, not only the first")
    want_not("GRANT EXECUTE ON FUNCTION public.fn_hardened(uuid) TO PUBLIC;",
              "a function whose ACL was revoked from PUBLIC must not be re-granted to it")
    if not any("aclexplode(p.proacl)" in sql for sql in transport.seen):
        failures.append("function grants must be read from pg_proc.proacl, "
                        "which is where they live")

    # The docstring is part of the artifact's contract. Its own principle is that
    # silence about a category reads as an empty category, so a class the dump
    # does not carry must be named there, and a class it does carry must be named
    # there too. A class missing from that list reads as covered.
    doc = shape_dump.__doc__ or ""
    for needle, why in [
        ("attacl", "the docstring must say column grants are carried"),
        ("pg_parameter_acl", "the docstring must name the ACL classes it omits"),
        ("composite types", "the docstring must name the object classes it omits"),
        ("setval", "the docstring must say sequence current values are not carried"),
        ("publications", "the docstring must say publications are not carried"),
        ("relation-level grant", "the docstring's affirmative claim must be narrowed "
                                 "to relation-level grants"),
        ("against the catalog, not against memory",
         "the docstring must say how the list is to be checked"),
    ]:
        if needle not in doc:
            failures.append("docstring: %s" % why)
    # Paired with the positive check above: the old claim was false, so its exact
    # wording must not come back. An absence check alone would pass on a
    # docstring that said nothing at all, which is why both are here.
    if "Every grant on every table" in doc:
        failures.append("docstring: the unqualified claim \"Every grant on every table "
                        "and view this dump names is emitted\" was false and must not return")

    if failures:
        print("FAIL")
        for failure in failures:
            print("  - " + failure)
        return 1

    print("ok: reloptions, relation ACLs, column ACLs and function ACLs carried "
          "(%d catalog reads; view WITH clause, ALTER TABLE SET, every relation GRANT, "
          "every column GRANT, a REVOKE from PUBLIC on every function, and all three "
          "promise lines present)" % len(transport.seen))
    return 0


if __name__ == "__main__":
    sys.exit(main())
