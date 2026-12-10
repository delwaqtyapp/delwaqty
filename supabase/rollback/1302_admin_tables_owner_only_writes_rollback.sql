-- Rollback for 1302: put the canonical chain state back.
--
-- This restores the caller-only read policy on purpose. It exists so the change
-- can be undone without hand-editing a database, not because the old shape was
-- right: re-applying 1302 is the way back.
--
-- WHAT THE PRE-STATE IS, exactly: 534:36-46 leaves each of the three tables with
-- `<t> admin read` (SELECT TO public USING _is_country_admin_uid(auth.uid())),
-- `<t> owner insert`, `<t> owner update` and `<t> owner delete`, and 370 leaves
-- `admin_management self read` and `admin_region_assignments self read`. That is
-- fourteen policies. The rollback removes everything on the three tables and
-- rebuilds that set, so the end state does not depend on what 1302 found.
--
-- WHAT IT CANNOT RESTORE, stated rather than glossed: if 1302 ran on a database
-- that carried policies written outside the chain - production carried fourteen
-- on 2026-12-10 - those are gone and this file does not know their names. A
-- rollback that claimed to restore them would be claiming a memory it does not
-- have.
--
-- Postcheck proves the pre-state came back, not that some desired end state is
-- present: the two halves are different claims and only the first says the
-- rollback worked.

-- ACTION REQUIRED AFTER A CLEAN RUN. This file does not touch the registry row,
-- the same as every other rollback here: 1207:88-92 states the rule, and a
-- rollback that edits the ledger is a second thing that can be wrong. What that
-- costs is specific and easy to miss on this file: the applier refuses a
-- migration at or below the registry's high-water, so with 1302 still recorded a
-- re-apply is refused, and the scoped-read policies this rollback removes cannot
-- be put back by the normal route until the row is gone. The operator removes it
-- as its own statement before the next deployment:
--     DELETE FROM supabase_migrations.schema_migrations WHERE version = '1302';
-- ACTION REQUIRED: a rollback that leaves the ledger saying "applied" looks like
-- success and behaves like a silent reversal.

-- ── 1. remove everything on the three tables, by predicate ───────────────────
DO $drop$
DECLARE
  r record;
BEGIN
  FOR r IN
    SELECT p.tablename, p.policyname
      FROM pg_policies p
     WHERE p.schemaname = 'public'
       AND p.tablename IN ('admin_management','admin_permission_grants','admin_region_assignments')
  LOOP
    EXECUTE format('DROP POLICY %I ON public.%I', r.policyname, r.tablename);
  END LOOP;
END
$drop$;

-- ── 2. 534's set ─────────────────────────────────────────────────────────────
DO $restore$
DECLARE
  t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['admin_management','admin_permission_grants','admin_region_assignments'] LOOP
    EXECUTE format('CREATE POLICY %I ON public.%I FOR SELECT TO public USING (public._is_country_admin_uid(auth.uid()))',
                   t || ' admin read', t);
    EXECUTE format('CREATE POLICY %I ON public.%I FOR INSERT TO public WITH CHECK (public._is_owner_uid(auth.uid()))',
                   t || ' owner insert', t);
    EXECUTE format('CREATE POLICY %I ON public.%I FOR UPDATE TO public USING (public._is_owner_uid(auth.uid())) WITH CHECK (public._is_owner_uid(auth.uid()))',
                   t || ' owner update', t);
    EXECUTE format('CREATE POLICY %I ON public.%I FOR DELETE TO public USING (public._is_owner_uid(auth.uid()))',
                   t || ' owner delete', t);
  END LOOP;
END
$restore$;

-- ── 3. 370's self-reads ──────────────────────────────────────────────────────
CREATE POLICY "admin_management self read" ON public.admin_management
  FOR SELECT
  USING (admin_id = auth.uid());

CREATE POLICY "admin_region_assignments self read" ON public.admin_region_assignments
  FOR SELECT
  USING (admin_id = auth.uid());

-- ── 4. Postcheck: the pre-state, read back ───────────────────────────────────
DO $post$
DECLARE
  v_bad text;
  v_n int;
BEGIN
  SELECT count(*) INTO v_n
    FROM pg_policies p
   WHERE p.schemaname = 'public'
     AND p.tablename IN ('admin_management','admin_permission_grants','admin_region_assignments');
  IF v_n <> 14 THEN
    RAISE EXCEPTION '1302 rollback postcheck: expected the 14 policies of the pre-state, found %', v_n;
  END IF;

  SELECT string_agg(p.tablename || '.' || p.policyname, ', ') INTO v_bad
    FROM pg_policies p
   WHERE p.schemaname = 'public'
     AND p.tablename IN ('admin_management','admin_permission_grants','admin_region_assignments')
     AND (p.policyname LIKE '% owner all' OR p.policyname LIKE '% country admin select');
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '1302 rollback postcheck: a policy added by 1302 is still present: %', v_bad;
  END IF;

  SELECT count(*) INTO v_n
    FROM pg_policies p
   WHERE p.schemaname = 'public'
     AND p.tablename IN ('admin_management','admin_permission_grants','admin_region_assignments')
     AND p.policyname = p.tablename || ' admin read'
     AND p.cmd = 'SELECT'
     AND p.qual LIKE '%_is_country_admin_uid%';
  IF v_n <> 3 THEN
    RAISE EXCEPTION '1302 rollback postcheck: expected 3 caller-only read policies, found %', v_n;
  END IF;

  SELECT count(*) INTO v_n
    FROM pg_policies p
   WHERE p.schemaname = 'public'
     AND p.tablename IN ('admin_management','admin_permission_grants','admin_region_assignments')
     AND (p.policyname LIKE '% owner insert'
       OR p.policyname LIKE '% owner update'
       OR p.policyname LIKE '% owner delete');
  IF v_n <> 9 THEN
    RAISE EXCEPTION '1302 rollback postcheck: expected 9 per-command owner write policies, found %', v_n;
  END IF;

  SELECT count(*) INTO v_n
    FROM pg_policies p
   WHERE p.schemaname = 'public'
     AND p.policyname IN ('admin_management self read','admin_region_assignments self read')
     AND p.qual LIKE '%admin_id%auth.uid()%';
  IF v_n <> 2 THEN
    RAISE EXCEPTION '1302 rollback postcheck: expected the two 370 self-reads, found %', v_n;
  END IF;
END
$post$;

-- 1302 defines the policy-shape assertion as a function so the test can call the
-- same code the migration runs. A rollback that leaves it behind leaves a
-- callable assertion over tables whose policies it no longer describes.
DROP FUNCTION IF EXISTS public._assert_admin_policy_shapes();
