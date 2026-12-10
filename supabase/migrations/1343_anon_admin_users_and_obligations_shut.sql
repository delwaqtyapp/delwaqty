-- 1343: anon holds table privileges on admin_users and driver_obligations on staging. Shut them.
--
-- NUMBER. 1343, allocated by the DB keeper on 2026-12-10. The change was written as 1261 and parked
-- as supabase/holdout/1261-anon-admin-users-shut.patch on branch pr1261-rebased while it had no
-- number; that patch is the source of this file. 1343 sits above the chain's high-water of 1320,
-- measured at d8d1b22b262f368ba587ead93a310fd0a11e2289 on 2026-12-10, so it is applied after every
-- grant that could put anon back and needs no ordering of its own.
--
-- WHAT WAS FOUND (security review lane, read of 2026-12-09; not re-measured by this file). A read of
-- the staging REST surface with the anon key (GET limit=1 over 276 objects) answered 200 for
-- admin_users and driver_obligations, where production answers 401. Both returned zero rows, so RLS
-- is holding today; the grant is one policy edit away from a leak.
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
-- applied there, and the anon SELECT on driver_obligations is the baseline grant still in place
-- because the revoke never ran. A 200 on staging is therefore NOT a production fact. The production
-- answer (401 on both) comes from the production anon read of the same day, and any conclusion that
-- depends on production behaviour waits for the production read, not staging.
--
-- WHAT THIS DOES. REVOKE ALL on both tables from anon, then a postcheck that walks the two tables
-- against the seven privileges this chain's Postgres has and RAISEs if any of them is left, so a
-- partial revoke fails here instead of looking done. Neither client uses the anon role on either
-- table: the admin policy is `is_admin()` and anon has no auth.uid(); driver_obligations is read
-- through get_my_obligations() as authenticated. Idempotent; on production it changes nothing.
-- Reversible with GRANT.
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
