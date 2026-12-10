-- 1343: anon holds table privileges on admin_users and driver_obligations on staging. Shut them.
--
-- NUMBER. 1343, allocated by the DB keeper on 2026-12-10. The change was written as 1261 and parked
-- as supabase/holdout/1261-anon-admin-users-shut.patch on branch pr1261-rebased while it had no
-- number; that patch is the source of this file. Measured at
-- df6c4a83c4ebdfb51dc424ad1953957c72a972ab on 2026-12-10, the highest number in the chain other than
-- this file is 1324 (1324_queue_cannot_settle_a_carry.sql), so 1343 applies after everything the
-- chain contains and needs no ordering of its own.
--
-- WHAT WAS FOUND (security review lane, read of 2026-12-09; not re-measured by this file). A read of
-- the staging REST surface with the anon key (GET limit=1 over 276 objects) answered 200 for
-- admin_users and driver_obligations, both with zero rows, where production answers 401 on both. The
-- 200 is unexplained and nothing here rests on it: admin_users has exactly one policy, it is
-- permissive and TO public, and its predicate calls _is_country_admin_uid, so a predicate that errors
-- makes the query error rather than return an empty set. The grant is the fact that matters, and it
-- is measured directly below rather than inferred from a REST answer.
--
-- WHAT PRODUCTION ACTUALLY HOLDS (read-only, role backup_ro, 2026-12-10, catalog reads rather than
-- REST). has_table_privilege('anon','public.admin_users','SELECT') is true; the exploded relacl shows
-- that SELECT granted to anon directly and no other privilege on that table, and nothing at all on
-- driver_obligations; neither relacl has a PUBLIC row. So this file is not a no-op on production. It
-- removes exactly one privilege there, SELECT on admin_users. The 401 above does not mean anon lacks
-- the grant: the read dies one layer in, inside the policy, at the function privilege named below.
--
-- WHAT THE CHAIN ALREADY DOES, read in the files at the same sha. 000_baseline.sql grants anon
-- SELECT, REFERENCES, TRIGGER, TRUNCATE and MAINTAIN on both tables, and INSERT, UPDATE, DELETE on
-- admin_users. 448:687 and 448:704 revoke INSERT, UPDATE, DELETE, TRUNCATE and TRIGGER from anon on
-- each. 879:42 revokes SELECT from authenticated and anon on driver_obligations. 667 revokes anon's
-- writes on every ordinary public relation and, on PG17 and above only, MAINTAIN. Nothing in the
-- chain revokes SELECT on admin_users from anon, and nothing revokes REFERENCES on either table, so
-- this file revokes both itself rather than leaning on 879.
--
-- STAGING IS BEHIND, NOT DIVERGED. The restore lane read staging's registry on 2026-12-09: it stops
-- at 877 (263 rows, none at or above 878), about 146 numbers behind production. So 879 was never
-- applied there, and anon's baseline SELECT on driver_obligations is expected to still be in place;
-- that is the registry's answer, not a privilege measurement of staging. The production figures in
-- this header come from the production read named above.
--
-- WHAT THIS DOES. REVOKE ALL on both tables from anon, then a postcheck that walks the two tables
-- against the seven privileges this chain's Postgres has and RAISEs if any of them is left, so a
-- partial revoke fails here instead of looking done. Neither client uses the anon role on either
-- table. The admin policy is `_is_country_admin_uid(auth.uid())` (367:33), and anon cannot execute
-- that function: 356:90 grants EXECUTE to authenticated only, 000_baseline.sql:15 removes the PUBLIC
-- default on functions in this schema, and 880 leaves the authenticated-only grant in place on
-- purpose (880:49, asserted at 880:157). So an anon read of admin_users dies at the function
-- privilege as well as at the table grant; this file closes the second door, not the first.
-- driver_obligations has no anon path at all: 879:42 revokes SELECT from anon, and its only read
-- function, get_my_obligations(), takes EXECUTE to authenticated only (879:71-72). 879's own comment
-- records that no app calls that function. Idempotent.
--
-- NO ROLLBACK FILE, DELIBERATELY. Rollback coverage treats a migration without a rollback as out of
-- scope, so nothing fails on its absence, which is why the decision is written here rather than left
-- to be discovered. The pre-image differs by environment, so one file cannot be the reverse of both:
-- on production anon holds exactly one privilege on these tables, SELECT on admin_users, whose
-- reverse is a single GRANT SELECT ON public.admin_users TO anon; on staging, whose registry stops at
-- 877, anon also holds the baseline SELECT on driver_obligations because 879 never ran there. A
-- GRANT ALL wide enough to cover every environment would also restore the INSERT, UPDATE, DELETE,
-- TRUNCATE and TRIGGER that 448:687 and 448:704 removed, a rollback that re-opens more than this
-- file closed.
--
-- WHAT THE POSTCHECK CANNOT SEE. MAINTAIN is a PG17 privilege and has_table_privilege refuses the
-- name on PG16, so it is not in the list. REVOKE ALL removes it where it exists, and 667 already
-- sweeps it on PG17, but a residual MAINTAIN would not fail this postcheck. Named here rather than
-- left for someone to find out from a passing run.

DO $door$
DECLARE
  v_left text;
BEGIN
  EXECUTE 'REVOKE ALL ON TABLE public.admin_users FROM anon';
  EXECUTE 'REVOKE ALL ON TABLE public.driver_obligations FROM anon';

  SELECT string_agg(t || ' ' || p, ', ') INTO v_left
    FROM unnest(ARRAY['public.admin_users','public.driver_obligations']) AS t,
         unnest(ARRAY['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER']) AS p
   WHERE has_table_privilege('anon', t, p);

  IF v_left IS NOT NULL THEN
    RAISE EXCEPTION '1343: anon still holds a privilege after the revoke: %', v_left;
  END IF;

  RAISE NOTICE '1343: anon holds no privilege on admin_users or driver_obligations';
END
$door$;
