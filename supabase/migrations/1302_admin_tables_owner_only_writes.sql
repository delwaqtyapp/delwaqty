-- 1302: writes on the three admin tables are owner-only, and a country
-- admin's SELECT is scoped by the row it reads.
--
-- WHY. 367:29-32 replaced the baseline's `is_admin()` on admin_management,
-- admin_permission_grants and admin_region_assignments with
-- `_is_country_admin_uid(auth.uid())` in USING *and* WITH CHECK. That predicate
-- is a fact about the caller and never reads the row, so a policy that names a
-- table it does not look at granted every row of it. The sharp end is
-- admin_region_assignments: the table that produces the predicate is the table
-- the predicate guards, so a country admin of one root can INSERT a
-- `descendants` assignment on a second root and widen their own scope by
-- writing to the table that defines it. Measured on production 2026-12-10:
-- fourteen policies over the three tables, every write gated on the caller and
-- none on the row.
--
-- DECISION (owner, 2026-12-10). Writes on all three tables are owner-only. No
-- INSERT, UPDATE or DELETE for a non-owner, on any of the three. A country
-- admin keeps SELECT, and that SELECT is scoped by the row: on
-- admin_region_assignments and admin_permission_grants the row's region_id must
-- sit under one of the caller's assigned roots. admin_management has no region
-- column, so there is nothing on the row to scope it by: its SELECT stays
-- owner-only plus the 370 self-read, and a country admin has no business
-- reading the roster of a country they do not run. An unscoped
-- admin_permission_grants row (region_id NULL) is not under any root, so a
-- country admin does not see it.
--
-- Narrower in one respect and wider in none, against the set production runs
-- today. Every write reachable through these policies is refused, and no read
-- that any policy allows today is newly allowed: the scoped SELECT replaces
-- "every row" with "the rows under my roots", which is a subset.
--
-- TWO THINGS THIS FILE STATES AND DOES NOT FIX, both decisions rather than
-- details:
--
--   1. Only a root-region `descendants` admin passes `_is_country_admin_uid`
--      (356:38-47). An admin assigned to a non-root region passes nothing, so
--      with this file they see no rows of the two scoped tables at all beyond
--      their own 370 self-read. That asymmetry is real and it is
--      all-or-nothing. Stated here; not fixed in this pass.
--   2. The fourteen policies production runs were written outside the migration
--      chain. That they can be written again is its own finding. This file
--      replaces the three policies the chain knows by name; it does not remove
--      a policy it cannot name, and it does not address how the others got
--      there. Removing those is a production step that follows this file.
--
-- WHAT THIS FILE DOES NOT BOUND, and a reader should not take it for more. The
-- admin lifecycle RPCs (_admin_exec_create, _admin_exec_role,
-- _admin_exec_deactivate, _admin_exec_reactivate) and the two grant RPCs
-- (admin_assign_region_by_id, grant_admin_permission) are SECURITY DEFINER and
-- owned by a role that bypasses RLS, so they are not subject to these policies
-- before this file or after it. Their own guards are the only thing bounding
-- them. `admin_assign_region_by_id` has no guard beyond `is_admin()`: it takes
-- an email and a region id and inserts the assignment with no check that the
-- region is inside the caller's scope and no bar on the caller being the
-- target, so the widening path is still open through that RPC after this file
-- closes the direct one. That is a separate change with its own test, and it
-- has been reported as such rather than smuggled in here.
--
-- Rollback: supabase/rollback/1302_admin_tables_owner_only_writes_rollback.sql
-- Security reviewer GO is required before this is applied to prod.

BEGIN;

-- ── Pre-image gate ───────────────────────────────────────────────────────────
-- Everything this file assumes is checked before it changes anything, so a
-- drifted database aborts with a sentence instead of applying half a policy
-- set. The RPC-owner check is the one that matters most: if the SECURITY
-- DEFINER lifecycle functions are owned by a role that does NOT bypass RLS,
-- then these policies apply to them and every non-owner admin lifecycle RPC
-- starts raising 42501 the moment this file commits.
DO $gate$
DECLARE
  t text;
  v_missing text[] := '{}';
  v_owner text;
  v_bypass boolean;
BEGIN
  FOREACH t IN ARRAY ARRAY['admin_management','admin_permission_grants','admin_region_assignments'] LOOP
    IF NOT EXISTS (
      SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
       WHERE n.nspname = 'public' AND c.relname = t
         AND c.relrowsecurity AND c.relforcerowsecurity
    ) THEN
      v_missing := v_missing || format('%s is not RLS-enabled and forced', t);
    END IF;
    IF NOT EXISTS (
      SELECT 1 FROM pg_policies p
       WHERE p.schemaname = 'public' AND p.tablename = t
         AND p.policyname = t || ' admin all'
    ) THEN
      v_missing := v_missing || format('%s has no policy named "%s admin all"', t, t);
    END IF;
  END LOOP;

  IF array_length(v_missing, 1) IS NOT NULL THEN
    RAISE EXCEPTION '1302 abort: %', array_to_string(v_missing, '; ');
  END IF;

  SELECT pg_get_userbyid(p.proowner), (r.rolsuper OR r.rolbypassrls)
    INTO v_owner, v_bypass
    FROM pg_proc p
    JOIN pg_roles r ON r.rolname = pg_get_userbyid(p.proowner)
   WHERE p.oid = 'public._admin_exec_create(uuid,uuid,uuid,uuid,text)'::regprocedure;

  IF v_bypass IS NOT TRUE THEN
    RAISE EXCEPTION '1302 abort: the SECURITY DEFINER lifecycle functions are owned by %, which does not bypass RLS. These policies would then apply to them and every non-owner admin lifecycle RPC would start raising 42501. Fix the RPC guards first (see the header) or apply as an owner that bypasses RLS.', coalesce(v_owner, '<unknown>');
  END IF;
END
$gate$;

-- ── 1. The three permissive ALL policies go ──────────────────────────────────
-- Named policies the migration chain created (baseline 19637/19638/19640,
-- re-predicated by 367:29-32). A policy this file cannot name is left alone and
-- is called out in the header.
DROP POLICY IF EXISTS "admin_management admin all" ON public.admin_management;
DROP POLICY IF EXISTS "admin_permission_grants admin all" ON public.admin_permission_grants;
DROP POLICY IF EXISTS "admin_region_assignments admin all" ON public.admin_region_assignments;

-- ── 2. Owner-only writes on all three ────────────────────────────────────────
-- TO authenticated, not TO public: the definer functions run as their owner and
-- are not bound by these policies either way, and `anon` should match no policy
-- here at all rather than match one whose predicate happens to be false.
CREATE POLICY "admin_management owner all" ON public.admin_management
  FOR ALL TO authenticated
  USING (public._is_owner_uid(auth.uid()))
  WITH CHECK (public._is_owner_uid(auth.uid()));

CREATE POLICY "admin_permission_grants owner all" ON public.admin_permission_grants
  FOR ALL TO authenticated
  USING (public._is_owner_uid(auth.uid()))
  WITH CHECK (public._is_owner_uid(auth.uid()));

CREATE POLICY "admin_region_assignments owner all" ON public.admin_region_assignments
  FOR ALL TO authenticated
  USING (public._is_owner_uid(auth.uid()))
  WITH CHECK (public._is_owner_uid(auth.uid()));

-- ── 3. A country admin's SELECT is scoped by the row ─────────────────────────
-- The predicate is the row's own region_id, not a fact about the caller. The
-- `_is_country_admin_uid` term is what keeps an admin with no assignments out:
-- `_region_in_scope` returns TRUE for an admin that has none (baseline
-- 2947-2954), so on its own it would be the same hole in a new coat.
-- Both helpers are SECURITY DEFINER, which is what keeps this from recursing
-- into the policy on the table it reads.
CREATE POLICY "admin_region_assignments country admin select" ON public.admin_region_assignments
  FOR SELECT TO authenticated
  USING (
    public._is_owner_uid(auth.uid())
    OR (
      region_id IS NOT NULL
      AND public._is_country_admin_uid(auth.uid())
      AND public._region_in_scope(auth.uid(), region_id)
    )
  );

CREATE POLICY "admin_permission_grants country admin select" ON public.admin_permission_grants
  FOR SELECT TO authenticated
  USING (
    public._is_owner_uid(auth.uid())
    OR (
      region_id IS NOT NULL
      AND public._is_country_admin_uid(auth.uid())
      AND public._region_in_scope(auth.uid(), region_id)
    )
  );

-- ── Postcheck ────────────────────────────────────────────────────────────────
-- Read back what was written, from the catalog, rather than trusting the
-- statements above. A write policy on any of the three tables that does not
-- read the owner is the defect this file exists to remove, so it is the thing
-- asserted last.
DO $post$
DECLARE
  v_bad text;
  v_owner_policies int;
  v_scoped int;
BEGIN
  SELECT string_agg(format('%s.%s (%s)', p.tablename, p.policyname, p.cmd), ', ')
    INTO v_bad
    FROM pg_policies p
   WHERE p.schemaname = 'public'
     AND p.tablename IN ('admin_management','admin_permission_grants','admin_region_assignments')
     AND p.cmd IN ('ALL','INSERT','UPDATE','DELETE')
     AND (
       (p.qual IS NOT NULL AND p.qual NOT LIKE '%_is_owner_uid%')
       OR (p.with_check IS NOT NULL AND p.with_check NOT LIKE '%_is_owner_uid%')
     );
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '1302 postcheck: a write policy on an admin table does not read the owner: %', v_bad;
  END IF;

  SELECT count(*) INTO v_owner_policies
    FROM pg_policies p
   WHERE p.schemaname = 'public'
     AND p.tablename IN ('admin_management','admin_permission_grants','admin_region_assignments')
     AND p.policyname = p.tablename || ' owner all';
  IF v_owner_policies <> 3 THEN
    RAISE EXCEPTION '1302 postcheck: expected 3 owner policies, found %', v_owner_policies;
  END IF;

  SELECT count(*) INTO v_scoped
    FROM pg_policies p
   WHERE p.schemaname = 'public'
     AND p.policyname IN ('admin_region_assignments country admin select',
                          'admin_permission_grants country admin select');
  IF v_scoped <> 2 THEN
    RAISE EXCEPTION '1302 postcheck: expected 2 scoped SELECT policies, found %', v_scoped;
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_policies p
     WHERE p.schemaname = 'public'
       AND p.tablename IN ('admin_management','admin_permission_grants','admin_region_assignments')
       AND p.cmd = 'ALL'
       AND p.policyname <> p.tablename || ' owner all'
  ) THEN
    RAISE EXCEPTION '1302 postcheck: a permissive ALL policy survived on an admin table';
  END IF;
END
$post$;

COMMIT;
