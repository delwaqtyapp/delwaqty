-- 1261: anon holds table privileges on admin_users and driver_obligations on staging. Shut them.
--
-- DRAFT by the security review lane, not applied, not pushed. The number 1261 is a proposal (1259 is #1376, 1260 is the backup-role sequence grant):
-- confirm against tool/check_migration_numbers.py and the migration directory before use.
--
-- WHAT WAS FOUND. A read of the staging REST surface with the anon key (2026-12-09, GET limit=1
-- over 276 objects) answered 200 for admin_users and driver_obligations, where production answers
-- 401. Both returned zero rows, so RLS is holding today; the grant is one policy edit away from a
-- leak. 000_baseline.sql grants anon SELECT, REFERENCES, TRIGGER, TRUNCATE, MAINTAIN on both (and
-- INSERT, UPDATE, DELETE on admin_users). 448 revokes INSERT/UPDATE/DELETE/TRUNCATE/TRIGGER from
-- anon on both. 879 revokes SELECT from anon on driver_obligations. Nothing in the chain revokes
-- SELECT from anon on admin_users, so this file needs its own revoke for it and does not lean on 879.
--
-- STAGING IS BEHIND, NOT DIVERGED. The restore lane read staging's registry on 2026-12-09: it
-- stops at 877 (263 rows, none at or above 878), about 146 numbers behind production. So 879 was
-- never applied there, and the anon SELECT on driver_obligations is the baseline grant still in
-- place because the revoke never ran. A 200 on staging is therefore NOT a production fact. The
-- production answer (401 on both) comes from the production anon read of the same day, and any
-- conclusion that depends on production behaviour waits for the production read, not staging.
--
-- WHAT THIS DOES. REVOKE ALL on both tables from anon. Neither client uses the anon role on
-- either table: the admin policy is `is_admin()` and anon has no auth.uid(); driver_obligations
-- is read through get_my_obligations() as authenticated. Idempotent; on production it changes
-- nothing. Reversible with GRANT.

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
    RAISE EXCEPTION '1261: anon still holds a privilege after the revoke: %', v_left;
  END IF;

  RAISE NOTICE '1261: anon holds no privilege on admin_users or driver_obligations';
END
$door$;
