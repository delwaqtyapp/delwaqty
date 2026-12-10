-- Rollback for 1302: put the caller-only policies back exactly as 367 left them.
--
-- This restores the widening path on purpose. It exists so the change can be
-- undone without hand-editing a database, not because the old shape was right:
-- re-applying 1302 is the way back.
--
-- Pre-state to restore (baseline 19637/19638/19640 as re-predicated by
-- 367:29-32): three PERMISSIVE FOR ALL TO public policies whose USING and
-- WITH CHECK are `_is_country_admin_uid(auth.uid())`, plus the two 370
-- self-read policies, which 1302 never touched.
--
-- Postcheck proves the pre-state came back, not that some desired end state is
-- present: the two halves are different claims and only the first says the
-- rollback worked.

BEGIN;

DO $gate$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies p
     WHERE p.schemaname = 'public' AND p.tablename = 'admin_management'
       AND p.policyname = 'admin_management owner all'
  ) THEN
    RAISE NOTICE '1302 rollback: the owner policies are not present; nothing to undo';
  END IF;
END
$gate$;

DROP POLICY IF EXISTS "admin_management owner all" ON public.admin_management;
DROP POLICY IF EXISTS "admin_permission_grants owner all" ON public.admin_permission_grants;
DROP POLICY IF EXISTS "admin_region_assignments owner all" ON public.admin_region_assignments;

DROP POLICY IF EXISTS "admin_region_assignments country admin select" ON public.admin_region_assignments;
DROP POLICY IF EXISTS "admin_permission_grants country admin select" ON public.admin_permission_grants;

CREATE POLICY "admin_management admin all" ON public.admin_management
  FOR ALL TO public
  USING (public._is_country_admin_uid(auth.uid()))
  WITH CHECK (public._is_country_admin_uid(auth.uid()));

CREATE POLICY "admin_permission_grants admin all" ON public.admin_permission_grants
  FOR ALL TO public
  USING (public._is_country_admin_uid(auth.uid()))
  WITH CHECK (public._is_country_admin_uid(auth.uid()));

CREATE POLICY "admin_region_assignments admin all" ON public.admin_region_assignments
  FOR ALL TO public
  USING (public._is_country_admin_uid(auth.uid()))
  WITH CHECK (public._is_country_admin_uid(auth.uid()));

DO $post$
DECLARE
  v_bad text;
  v_n int;
BEGIN
  SELECT string_agg(p.tablename, ', ') INTO v_bad
    FROM pg_policies p
   WHERE p.schemaname = 'public'
     AND p.policyname IN ('admin_management admin all',
                          'admin_permission_grants admin all',
                          'admin_region_assignments admin all')
     AND (p.qual IS NULL OR p.qual NOT LIKE '%_is_country_admin_uid%');
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '1302 rollback postcheck: the restored policies do not carry the caller-only predicate: %', v_bad;
  END IF;

  SELECT count(*) INTO v_n
    FROM pg_policies p
   WHERE p.schemaname = 'public'
     AND p.policyname IN ('admin_management admin all',
                          'admin_permission_grants admin all',
                          'admin_region_assignments admin all');
  IF v_n <> 3 THEN
    RAISE EXCEPTION '1302 rollback postcheck: expected 3 restored policies, found %', v_n;
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_policies p
     WHERE p.schemaname = 'public'
       AND (p.policyname LIKE '% owner all' OR p.policyname LIKE '% country admin select')
       AND p.tablename IN ('admin_management','admin_permission_grants','admin_region_assignments')
  ) THEN
    RAISE EXCEPTION '1302 rollback postcheck: a policy added by 1302 is still present';
  END IF;
END
$post$;

COMMIT;
