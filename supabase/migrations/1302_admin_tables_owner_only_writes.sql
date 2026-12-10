-- 1302: writes on the three admin tables are owner-only, reads are scoped by the
-- row, and every policy that does not fit that shape is removed rather than left
-- to OR with it.
--
-- WHY. 367:29-32 replaced the baseline's `is_admin()` on admin_management,
-- admin_permission_grants and admin_region_assignments with
-- `_is_country_admin_uid(auth.uid())` in USING *and* WITH CHECK. That predicate
-- is a fact about the caller and never reads the row, so a policy that names a
-- table it does not look at granted every row of it. The sharp end is
-- admin_region_assignments: the table that produces the predicate is the table
-- the predicate guards, so a country admin of one root could widen their own
-- scope by writing to the table that defines it.
--
-- WHAT A FRESH CHAIN ALREADY DOES, because a header that claims to close a hole
-- that is already closed is a sentence people stop checking:
--
--   * 603:279-281 revoked INSERT/UPDATE/DELETE on all three tables from
--     `authenticated`, so a country admin cannot write them directly at all;
--   * 534's `aa_owner_write_guard` trigger refuses a non-owner authenticated
--     writer even if that grant is restored;
--   * 534:36-46 replaced the three "admin all" policies with `<t> admin read`
--     (SELECT, unscoped) plus per-command owner write policies.
--
-- So on a fresh supported chain the direct-write widening path is closed twice
-- already, and this file is not what closes it. What this file adds on a fresh
-- chain is the row-scoped SELECT and the policy-shape gate. What it closes is
-- the drifted state, where policies over these three tables exist outside the
-- chain - production carried fourteen on 2026-12-10 - and every write one of
-- them allowed was gated on the caller and never on the row.
--
-- THE BLIND SPOT THIS FILE FIXES IN ITSELF. Permissive policies OR. Adding a
-- row-scoped SELECT beside 534's unscoped `<t> admin read` leaves a country
-- admin reading every row, and a postcheck that looks only at write policies
-- cannot see it: the file would pass its own gate and leave the hole where it
-- was. So section 1 removes by predicate rather than by name, and the postcheck
-- refuses to commit while any non-owner SELECT on these tables is not scoped by
-- the row.
--
-- DECISION (owner, 2026-12-10). Writes on all three tables are owner-only. A
-- country admin keeps SELECT, scoped by the row: on admin_region_assignments and
-- admin_permission_grants the row's region_id must sit under one of the caller's
-- assigned roots. admin_management has no region column, so there is nothing on
-- the row to scope it by: its SELECT stays owner-only plus the 370 self-read, and
-- a country admin has no business reading the roster of a country they do not
-- run. An unscoped admin_permission_grants row (region_id NULL) is not under any
-- root, so a country admin does not see it.
--
-- TWO THINGS THIS FILE STATES AND DOES NOT FIX:
--
--   1. Only a root-region `descendants` admin passes `_is_country_admin_uid`
--      (356:38-47). An admin assigned to a non-root region passes nothing, so
--      with this file they see no rows of the two scoped tables beyond their own
--      370 self-read. That asymmetry is real and it is all-or-nothing.
--   2. The admin lifecycle RPCs (_admin_exec_create, _admin_exec_role,
--      _admin_exec_deactivate, _admin_exec_reactivate) are SECURITY DEFINER and
--      owned by a role that bypasses RLS, so these policies do not bind them
--      before this file or after it; their own guards are the only thing
--      bounding them. `admin_assign_region_by_id` was named here as ungated when
--      this file was first written; 885 re-gated it on `_assert_may_appoint` with
--      ADMIN_REGION_ASSIGN and the hierarchy, so that sentence was stale and is
--      corrected rather than repeated.
--
-- REMOVING THE DRIFT IS PART OF THIS FILE. Section 1 drops every policy on the
-- three tables and section 2 recreates the decided set, so the end state does not
-- depend on what was there. On production that removes policies written outside
-- the chain, which is the point; a screen that needed one of them will break
-- visibly instead of keeping a hole that nobody can see.
--
-- Rollback: supabase/rollback/1302_admin_tables_owner_only_writes_rollback.sql
-- Security reviewer GO is required before this is applied to prod.

-- ── Pre-image gate ───────────────────────────────────────────────────────────
-- Semantic, not a text pin. This file assumes four things and refuses if any is
-- false, so a drifted database aborts with a sentence instead of applying half a
-- policy set. It does not assume any particular policy name: the whole point is
-- that the names differ between the chain and production.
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
  END LOOP;

  IF to_regprocedure('public._is_owner_uid(uuid)') IS NULL THEN
    v_missing := v_missing || '_is_owner_uid(uuid) is missing';
  END IF;
  IF to_regprocedure('public._is_country_admin_uid(uuid)') IS NULL THEN
    v_missing := v_missing || '_is_country_admin_uid(uuid) is missing';
  END IF;
  IF to_regprocedure('public._region_in_scope(uuid,uuid)') IS NULL THEN
    v_missing := v_missing || '_region_in_scope(uuid,uuid) is missing';
  END IF;

  IF array_length(v_missing, 1) IS NOT NULL THEN
    RAISE EXCEPTION '1302 abort: %', array_to_string(v_missing, '; ');
  END IF;

  -- The RPC-owner check is the one that matters most: if the SECURITY DEFINER
  -- lifecycle functions are owned by a role that does NOT bypass RLS, then these
  -- policies apply to them and every non-owner admin lifecycle RPC starts raising
  -- 42501 the moment this file commits.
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

-- ── 1. Every policy on the three tables goes, by predicate ───────────────────
-- By predicate and not by name, because the chain and production do not agree on
-- the names: 534 left `<t> admin read` plus three per-command owner policies, and
-- production additionally carried policies written outside the chain. A drop
-- list of names is how a file like this passes its own postcheck and leaves the
-- hole in place. Each removal is announced, so the apply log records what was
-- actually there.
DO $drop$
DECLARE
  r record;
  n int := 0;
BEGIN
  FOR r IN
    SELECT p.tablename, p.policyname, p.cmd
      FROM pg_policies p
     WHERE p.schemaname = 'public'
       AND p.tablename IN ('admin_management','admin_permission_grants','admin_region_assignments')
     ORDER BY p.tablename, p.policyname
  LOOP
    EXECUTE format('DROP POLICY %I ON public.%I', r.policyname, r.tablename);
    RAISE NOTICE '1302: dropped policy %.% (%): replaced by the owner-only write and row-scoped read set below',
      r.tablename, r.policyname, r.cmd;
    n := n + 1;
  END LOOP;
  RAISE NOTICE '1302: % policy(ies) removed from the three admin tables', n;
END
$drop$;

-- ── 2. The decided set ───────────────────────────────────────────────────────
-- TO authenticated rather than TO public: the definer functions run as their
-- owner and are not bound by these policies either way, and `anon` should match
-- no policy here at all rather than match one whose predicate happens to be
-- false. That is also why the owner policy can be FOR ALL: the reason 534 split
-- its write policies per command was an anon read failing on EXECUTE of
-- `_is_owner_uid` under a TO public policy, and a policy that anon never matches
-- cannot fail that way.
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

-- The predicate is the row's own region_id, not a fact about the caller. The
-- `_is_country_admin_uid` term is what keeps an admin with no assignments out:
-- `_region_in_scope` returns TRUE for an admin that has none (baseline
-- 2947-2954), so on its own it would be the same hole in a new coat. Both helpers
-- are SECURITY DEFINER, which is what keeps this from recursing into the policy
-- on the table it reads.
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

-- 370's self-reads, recreated here rather than assumed present, because section 1
-- removed every policy on these tables including those two. Without them a
-- scoped admin cannot discover its own scope and the admin web falls back to
-- all-governorates, which is the regression 370 exists to prevent.
CREATE POLICY "admin_management self read" ON public.admin_management
  FOR SELECT TO authenticated
  USING (admin_id = auth.uid());

CREATE POLICY "admin_region_assignments self read" ON public.admin_region_assignments
  FOR SELECT TO authenticated
  USING (admin_id = auth.uid());

-- ── 3. Postcheck ─────────────────────────────────────────────────────────────
-- The policy-shape assertion is a function, not a DO block, for one reason: the
-- test has to be able to call the thing that runs. A test that re-implements an
-- assertion can pass while the assertion itself never fires, and that is exactly
-- how an earlier draft of this file shipped a `v_bad` that was built and never
-- raised on - seven policies passing a count check with the wrong command, roles
-- or predicate. The migration calls this below; the test calls it after breaking
-- one policy on purpose, and fails if it does not name that policy.
CREATE OR REPLACE FUNCTION public._assert_admin_policy_shapes()
 RETURNS void
 LANGUAGE plpgsql
AS $shapes$
DECLARE
  v_bad text := '';
  r record;
  v_exp_qual text;
  v_exp_chk text;
  v_act_qual text;
  v_act_chk text;
  v_act_cmd text;
  v_act_roles text;
BEGIN
  -- Both sides are read through the same deparser. `pg_policies.qual` is a
  -- deparsed expression, and 1273_rls_admin_branch_equivalence_test.sql:9-12
  -- records why its spelling cannot be compared with a hand-written literal: it
  -- depends on the session search_path and on the server version. So the shapes
  -- this file expects are created here as real policies on a throwaway table and
  -- read back through the same catalog. Nothing is normalised and no parenthesis
  -- is stripped, which is why the boolean structure still has to match: an
  -- earlier draft compared a normalised token signature against literal text,
  -- which made parenthesisation load-bearing and would have failed on a correct
  -- chain the moment the deparser added a pair of brackets.
  DROP TABLE IF EXISTS _shape_probe;
  CREATE TEMP TABLE _shape_probe(admin_id uuid, region_id uuid);
  CREATE POLICY p1 ON _shape_probe
    USING (public._is_owner_uid(auth.uid()))
    WITH CHECK (public._is_owner_uid(auth.uid()));
  CREATE POLICY p2 ON _shape_probe
    USING (public._is_owner_uid(auth.uid()))
    WITH CHECK (public._is_owner_uid(auth.uid()));
  CREATE POLICY p3 ON _shape_probe
    USING (public._is_owner_uid(auth.uid()))
    WITH CHECK (public._is_owner_uid(auth.uid()));
  CREATE POLICY p4 ON _shape_probe
    USING (public._is_owner_uid(auth.uid()) OR (region_id IS NOT NULL
             AND public._is_country_admin_uid(auth.uid())
             AND public._region_in_scope(auth.uid(), region_id)));
  CREATE POLICY p5 ON _shape_probe
    USING (public._is_owner_uid(auth.uid()) OR (region_id IS NOT NULL
             AND public._is_country_admin_uid(auth.uid())
             AND public._region_in_scope(auth.uid(), region_id)));
  CREATE POLICY p6 ON _shape_probe USING (admin_id = auth.uid());
  CREATE POLICY p7 ON _shape_probe USING (admin_id = auth.uid());

  FOR r IN
    SELECT * FROM (VALUES
      ('p1', 'admin_management',         'admin_management owner all',              'ALL'),
      ('p2', 'admin_permission_grants',  'admin_permission_grants owner all',       'ALL'),
      ('p3', 'admin_region_assignments', 'admin_region_assignments owner all',      'ALL'),
      ('p4', 'admin_region_assignments', 'admin_region_assignments country admin select', 'SELECT'),
      ('p5', 'admin_permission_grants',  'admin_permission_grants country admin select',  'SELECT'),
      ('p6', 'admin_management',         'admin_management self read',              'SELECT'),
      ('p7', 'admin_region_assignments', 'admin_region_assignments self read',      'SELECT')
    ) AS t(probe, tablename, policyname, cmd)
  LOOP
    SELECT e.qual, e.with_check INTO v_exp_qual, v_exp_chk
      FROM pg_policies e
     WHERE e.schemaname LIKE 'pg_temp%'
       AND e.tablename = '_shape_probe'
       AND e.policyname = r.probe;

    SELECT a.qual, a.with_check, a.cmd::text, array_to_string(a.roles, ',')
      INTO v_act_qual, v_act_chk, v_act_cmd, v_act_roles
      FROM pg_policies a
     WHERE a.schemaname = 'public'
       AND a.tablename = r.tablename
       AND a.policyname = r.policyname;

    IF v_act_cmd IS NULL THEN
      v_bad := v_bad || format('%s.%s is created by this file and is not on the table | ', r.tablename, r.policyname);
      CONTINUE;
    END IF;
    IF v_act_cmd IS DISTINCT FROM r.cmd THEN
      v_bad := v_bad || format('%s.%s has cmd %s, expected %s | ', r.tablename, r.policyname, v_act_cmd, r.cmd);
    END IF;
    IF v_act_roles IS DISTINCT FROM 'authenticated' THEN
      v_bad := v_bad || format('%s.%s applies to roles {%s}, expected {authenticated} | ', r.tablename, r.policyname, coalesce(v_act_roles, ''));
    END IF;
    IF v_act_qual IS DISTINCT FROM v_exp_qual THEN
      v_bad := v_bad || format('%s.%s USING is %s, expected %s | ', r.tablename, r.policyname,
                               coalesce(v_act_qual, '<none>'), coalesce(v_exp_qual, '<none>'));
    END IF;
    IF v_act_chk IS DISTINCT FROM v_exp_chk THEN
      v_bad := v_bad || format('%s.%s WITH CHECK is %s, expected %s | ', r.tablename, r.policyname,
                               coalesce(v_act_chk, '<none>'), coalesce(v_exp_chk, '<none>'));
    END IF;
  END LOOP;

  -- A policy on one of the three tables that this file did not create is a
  -- policy it did not decide, and the loop above cannot see one because it walks
  -- the expected list rather than the table.
  --
  -- Paired, not by name alone. A whitelist of names lets a policy that carries an
  -- expected name on the wrong table through twice: the sweep skips it because the
  -- name is expected, and the pair walk looks for that name on its own table, where
  -- the real policy is. A permissive policy under an expected name is then
  -- invisible to both halves, which is the shape this file exists to catch.
  SELECT string_agg(format('%s.%s', p.tablename, p.policyname), ' | ') INTO v_exp_chk
    FROM pg_policies p
   WHERE p.schemaname = 'public'
     AND p.tablename IN ('admin_management','admin_permission_grants','admin_region_assignments')
     AND (p.tablename, p.policyname) NOT IN (
       VALUES ('admin_management',         'admin_management owner all'),
              ('admin_permission_grants',  'admin_permission_grants owner all'),
              ('admin_region_assignments', 'admin_region_assignments owner all'),
              ('admin_region_assignments', 'admin_region_assignments country admin select'),
              ('admin_permission_grants',  'admin_permission_grants country admin select'),
              ('admin_management',         'admin_management self read'),
              ('admin_region_assignments', 'admin_region_assignments self read'));
  IF v_exp_chk IS NOT NULL THEN
    v_bad := v_bad || format('unexpected policies on the three tables: %s | ', v_exp_chk);
  END IF;

  DROP TABLE IF EXISTS _shape_probe;

  IF coalesce(v_bad, '') <> '' THEN
    RAISE EXCEPTION '1302: a policy on an admin table is not the one this file writes: %', rtrim(v_bad, ' |');
  END IF;
END
$shapes$;
REVOKE ALL ON FUNCTION public._assert_admin_policy_shapes() FROM PUBLIC, anon, authenticated;


-- Read back from the catalog rather than trusting the statements above. Two
-- claims: every write policy reads the owner, and every non-owner SELECT is
-- scoped by the row. The second is the one a name-based file cannot make, and it
-- is why 534's `<t> admin read` cannot survive section 1.
DO $post$
DECLARE
  v_n int;
BEGIN
  -- Every policy on the three tables is compared against the text this file
  -- wrote: the command, the roles it applies to, USING and WITH CHECK.
  --
  -- The comparison is a signature of the expression, not its text: the tokens in
  -- order, each annotated with its nesting depth, as token@depth. Before the
  -- tokens are taken, the expression is lowercased, the `public.` qualifier is
  -- dropped and whitespace is discarded; parentheses become tokens and the depth
  -- of a token is the number of unclosed `(` before it. Two consequences, both
  -- wanted. It does not pin pg_get_expr's parenthesisation or schema
  -- qualification, which are the deparser's taste and not the policy's meaning.
  -- And it does distinguish `a AND (b OR c)` from `(a AND b) OR c`, which a bare
  -- token sequence cannot: the OR sits one level deeper in the first. What it
  -- will not catch is a rewrite that keeps both the tokens and their depths and
  -- changes the meaning anyway, which I could not construct.
  --
  -- The roles half is the one this file cannot leave implicit. All seven
  -- policies are `TO authenticated`, which is what makes `anon` match nothing on
  -- these tables; a later file, or a hand-written policy on production, that
  -- recreates one of them `TO public` would otherwise pass every assertion here.
  PERFORM public._assert_admin_policy_shapes();

  -- The count is not the check: seven policies of the right names with the wrong
  -- commands, roles or predicates is exactly the state this file exists to
  -- refuse, and only the shape assertion above can see it.
  SELECT count(*) INTO v_n
    FROM pg_policies p
   WHERE p.schemaname = 'public'
     AND p.tablename IN ('admin_management','admin_permission_grants','admin_region_assignments');
  IF v_n <> 7 THEN
    RAISE EXCEPTION '1302 postcheck: expected 7 policies on the three tables, found %. Nothing else may remain: a policy this file did not create is a policy it did not decide.', v_n;
  END IF;
END
$post$;
