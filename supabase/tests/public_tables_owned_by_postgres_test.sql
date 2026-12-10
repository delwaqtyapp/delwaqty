-- Chain-level ownership assertion: no table in `public` is owned by `supabase_admin`, with exactly one
-- named exception.
--
-- WHY THIS EXISTS. `supabase_admin` is a role we do not control and cannot revoke from. A table owned
-- by it carries its default ACLs, and a grant that arrives that way is invisible to a migration that
-- looks at the table's own ACL rows. 1309 notices the default changing but says nothing when a new
-- object is created beneath an unchanged default, so the hole is the creation, not the change. This
-- test closes it at build time rather than by a human reading a diff.
--
-- THE ONE EXCEPTION, named with its reason and the date it was measured.
--   spatial_ref_sys - PostGIS. The extension creates it, its owner is whatever role ran CREATE
--   EXTENSION, and nothing we hold can revoke it. Measured on production 2026-12-10: 265 of 266
--   ordinary tables in `public` are postgres-owned and the single supabase_admin-owned one is
--   spatial_ref_sys.
--
-- A NOTE ON WHAT A PASS MEANS HERE. On a database built locally by this repository's chain, the
-- extension is created by the connecting role, so `spatial_ref_sys` is postgres-owned and this test
-- passes with zero offenders and zero exceptions exercised. A pass therefore says "nothing is owned
-- by supabase_admin"; it does not say "the exception was exercised". The exception is exercised on
-- production's shape, not here.
--
-- WHAT A FAILURE AT THE FIRST PRODUCTION RUN WOULD MEAN, written down now so nobody decides it under
-- pressure. On production this test runs against a database where `spatial_ref_sys` IS owned by
-- supabase_admin, so the exception is live for the first time, and there are exactly two readings of a
-- red there:
--   * the offender is `spatial_ref_sys` itself - then the exception stopped matching, most likely
--     because PostGIS was re-created by a different role or the table was renamed; the fix is to
--     re-measure and restate the exception in this header, not to widen the predicate;
--   * the offender is any other table - then a table was created under supabase_admin's default ACLs
--     and its grants are invisible to the migrations that read table-level ACLs. That is the hole this
--     test exists for. Do not baseline it, do not quarantine it, do not drop the table: fix the owner
--     (`ALTER TABLE ... OWNER TO postgres`) and find what created it.
-- A red naming both at once is the second case; the first case can only ever name one table.
--
-- WIRED BY DISCOVERY, NOT BY A LIST. The pgTAP job runs `find supabase/tests -name '*.sql'` minus the
-- vendor and quarantine directories and minus the exclusion table, so this file runs without anyone
-- adding it to a manifest. Nothing to register, and nothing to forget.
BEGIN;
SELECT plan(1);

SELECT is(
  (SELECT coalesce(string_agg(c.relname || ' (' || pg_get_userbyid(c.relowner) || ')', ', '
                              ORDER BY c.relname), '')
     FROM pg_class c
     JOIN pg_namespace n ON n.oid = c.relnamespace
     JOIN pg_roles r ON r.oid = c.relowner
    WHERE n.nspname = 'public'
      AND c.relkind IN ('r', 'p')          -- ordinary and partitioned tables, not views or sequences
      AND r.rolname = 'supabase_admin'
      AND c.relname <> 'spatial_ref_sys'),  -- the named exception; see the header
  '',
  'no table in public is owned by supabase_admin except spatial_ref_sys (PostGIS, unrevokable)'
);

SELECT * FROM finish();
ROLLBACK;
