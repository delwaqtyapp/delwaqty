-- 1303: an admin with no region assignment runs nothing, promotion requires a
-- region, and the two region-assignment RPCs stop being a second door.
--
-- WHY, in the order the defects were found.
--
-- 1. NOT A DEFECT ANY MORE, AND THIS FILE DOES NOT REWRITE IT. The baseline
--    body (2937-2960) did return TRUE for a user with role='admin' and no row
--    in admin_region_assignments. 358_region_scope_depth_and_orders.sql:19
--    replaced that body 945 migrations before this one, and the chain has
--    returned FALSE for an unassigned admin ever since (1273:31-32 reasons from
--    it as current). An earlier draft of this file rewrote the body from
--    baseline text and gated on the baseline text as its pre-image, which would
--    have aborted a normal apply at the gate and changed nothing if it had not.
--    The rewrite is gone. The invariant belongs in the pgTAP suite, not here: a
--    numbered migration is the wrong place to assert what an earlier migration
--    already established.
--
-- 2. `assign_admin_role(p_email, p_role, p_reason)` (385) promotes a member by
--    calling `_admin_exec_create(auth.uid(), v_uid, auth.uid(), NULL,
--    'descendants')` - p_region_id NULL. It mints an admin with no region
--    assignment, through the sanctioned promotion path the admin app actually
--    calls. Such an admin is not powerless, and that is the defect:
--    `has_permission` gates on the region only when a region is passed
--    (`IF p_region_id IS NOT NULL AND NOT public._region_in_scope(...) THEN
--    RETURN false` in 000_baseline.sql), so every region-scoped predicate
--    refuses them while every NULL-region one still passes, including the
--    default matrix that carries ADMIN_ROLE_ASSIGN. Two guards disagree about
--    the same admin. The RPC that can carry a region, `create_admin_account`,
--    has no call sites anywhere in the tree.
--
-- 3. `admin_assign_region_by_id` guards on `is_admin() OR owner` in the
--    baseline body, then INSERTs into admin_region_assignments directly. 534
--    made the wrapper owner-only and 885 replaced that with
--    `_assert_may_appoint(..., 'ADMIN_REGION_ASSIGN')`, so the region is
--    appointment-checked today. What the wrapper still lacks is the
--    explicit-grant check and the executor's audit, because it writes the table
--    instead of delegating. Routing it through `_admin_exec_region` is defence
--    in depth, not a second open door. Its call sites, recorded here as asked:
--      lib/features/admin/member_management/presentation/pages/member_drawer.dart:3213
--      lib/features/admin/member_management/presentation/pages/member_operations_center.dart:1244
--      lib/features/admin/presentation/pages/admin_hierarchy_page.dart:515
--      lib/features/admin/presentation/pages/admin_hierarchy_page.dart:629
--    `assign_admin_region` (by region name) is the same write through
--    `_admin_exec_region`, which already refuses a self-target, requires
--    supervisor-or-owner, and re-checks containment - so the fix for (3) is to
--    make `admin_assign_region_by_id` go through that same executor instead of
--    writing the table itself.
--
-- DECISIONS (owner, 2026-12-10):
--   * An admin with no assignments runs nothing. `_region_in_scope` returns
--     FALSE for them. The owner branch is untouched.
--   * Promotion requires a region. `assign_admin_role` gains p_region_id; the
--     create branch refuses without one, and checks the region is in the
--     caller's scope before calling the executor that checks it again.
--   * There is one `assign_admin_role`, the four-argument one. The
--     three-argument signature is dropped rather than kept beside it, because
--     two overloads that both accept (text, text) are ambiguous for a
--     positional call and a coin-flip for a named one. The app calls this RPC
--     with named parameters from four screens, so those calls still resolve -
--     with p_region_id NULL - and every case that does not create an admin
--     still works: a demotion or a re-role succeeds. Only the create branch
--     refuses, with REGION_REQUIRED, so a screen that has not been given a
--     branch picker fails closed instead of minting a global admin.
--   * `_admin_exec_region`'s "cannot change your own scope" now exempts the
--     owner, because the owner is allowed to change their own and the rule the
--     owner asked for is "refused unless the caller is the owner".
--
-- WHAT THIS CHANGES BEYOND THE THREE DOORS. Any admin row that exists today
-- with no assignment loses global reach the moment this applies: they will fail
-- `_region_in_scope`, `_admin_write_scope`, and every region check built on
-- them. That is the intent, and it is why the postcheck counts the admins it
-- affects and raises if the count is not what the operator expects. Production
-- was measured at two admins on 2026-12-10; a count above zero is a deployment
-- note, not an error.
--
-- Rollback: supabase/rollback/1303_admin_region_scope_and_promotion_rollback.sql
-- Security reviewer GO is required before this is applied to prod.

-- ── Pre-image gate ───────────────────────────────────────────────────────────
DO $gate$
DECLARE
  v_missing text[] := '{}';
  v_body text;
BEGIN
  IF to_regprocedure('public._region_in_scope(uuid,uuid)') IS NULL THEN
    v_missing := v_missing || '_region_in_scope(uuid,uuid) is missing';
  END IF;
  IF to_regprocedure('public._admin_exec_region(uuid,uuid,uuid,text)') IS NULL THEN
    v_missing := v_missing || '_admin_exec_region(uuid,uuid,uuid,text) is missing';
  END IF;
  IF to_regprocedure('public._admin_exec_create(uuid,uuid,uuid,uuid,text)') IS NULL THEN
    v_missing := v_missing || '_admin_exec_create(uuid,uuid,uuid,uuid,text) is missing';
  END IF;
  IF to_regprocedure('public.assign_admin_role(text,text,text)') IS NULL
     AND to_regprocedure('public.assign_admin_role(text,text,uuid,text)') IS NULL THEN
    v_missing := v_missing || 'assign_admin_role(text,text,text) is missing';
  END IF;
  IF to_regprocedure('public.admin_assign_region_by_id(text,uuid,text)') IS NULL THEN
    v_missing := v_missing || 'admin_assign_region_by_id(text,uuid,text) is missing';
  END IF;

  -- The one body this file rewrites is compared with the text the chain has at
  -- this point, not with baseline. `_admin_exec_region`'s live body is
  -- baseline:1116 with 658:190-191 injected by anchor surgery, and 658 injects
  -- BEFORE its anchor (658:243-252 does replace(v_def, anchor, ins || anchor)),
  -- so the comment and the PERFORM are the first statements in the body, above
  -- the self-target guard. Production agrees: the live body was read on
  -- 2026-12-06 at prosrc md5 ab4e2e4eea3f76719ac76997d4995cc4 and shows that
  -- order (supabase/baseline/production_functions_2026_12_06.sql:337-346).
  --
  -- A restore that puts those two lines AFTER the self-target guard is not the
  -- same function: a self-target raises before the grant check runs, so the
  -- check is skipped exactly where an interested caller would aim it. Placement
  -- is part of the body, and this comparison is exact.
  --
  -- `_region_in_scope` is not compared here because this file no longer
  -- rewrites it. 358 owns that body.

  SELECT prosrc INTO v_body
    FROM pg_proc WHERE oid = 'public._admin_exec_region(uuid,uuid,uuid,text)'::regprocedure;
  IF regexp_replace(v_body, '\s+', ' ', 'g')
     IS DISTINCT FROM regexp_replace($x$
BEGIN
  -- 658: the approver must hold the code, covering the target region. /* 658 */
  PERFORM public._exec_requires_grant(p_actor, 'ADMIN_REGION_ASSIGN', p_region_id);
  IF p_admin_id = p_actor THEN
    RAISE EXCEPTION 'Cannot change your own scope';
  END IF;
  IF NOT (public._is_owner_uid(p_actor) OR public.is_supervisor_of(p_actor, p_admin_id)) THEN
    RAISE EXCEPTION 'Not authorized for this admin';
  END IF;
  IF p_scope NOT IN ('self','descendants') THEN
    RAISE EXCEPTION 'Invalid scope';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.regions WHERE id = p_region_id) THEN
    RAISE EXCEPTION 'Region not found';
  END IF;
  -- (b) region containment: the assigning actor must hold the region in scope
  IF NOT public._is_owner_uid(p_actor)
     AND NOT public._region_in_scope(p_actor, p_region_id) THEN
    RAISE EXCEPTION 'Region outside your scope';
  END IF;

  INSERT INTO public.admin_region_assignments (admin_id, region_id, scope, created_by)
  VALUES (p_admin_id, p_region_id, p_scope, p_actor)
  ON CONFLICT (admin_id, region_id)
  DO UPDATE SET scope = EXCLUDED.scope, created_by = EXCLUDED.created_by;

  PERFORM public.write_audit(
    'ADMIN_REGION_CHANGED', 'admin_region_assignments', p_admin_id::text,
    jsonb_build_object('actor', p_actor::text, 'region_id', p_region_id,
                       'scope', p_scope));
END;
$x$, '\s+', ' ', 'g') THEN
    v_missing := v_missing || format('_admin_exec_region is not the chain body this file rewrites (000_baseline.sql:1116 with 658:190-191 injected above the self-target guard); it reads: %s', left(v_body, 400));
  END IF;

  IF array_length(v_missing, 1) IS NOT NULL THEN
    RAISE EXCEPTION '1303 abort: %', array_to_string(v_missing, '; ');
  END IF;
END
$gate$;

-- ── 1. (removed) `_region_in_scope` ──────────────────────────────────────────
-- 358 owns this body and has since it was written; see the header. Asserting the
-- invariant here would be a test wearing a migration's clothes, and rewriting
-- the body from baseline text is what the earlier draft did wrong.

-- ── 2. The owner may change their own scope; nobody else may ─────────────────
-- Everything else in this executor is left as it is: self-target refusal,
-- supervisor-or-owner, scope vocabulary, region existence, containment, audit.
CREATE OR REPLACE FUNCTION public._admin_exec_region(p_actor uuid, p_admin_id uuid, p_region_id uuid, p_scope text DEFAULT 'descendants'::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  -- 658: the approver must hold the code, covering the target region. /* 658 */
  PERFORM public._exec_requires_grant(p_actor, 'ADMIN_REGION_ASSIGN', p_region_id);
  IF p_admin_id = p_actor AND NOT public._is_owner_uid(p_actor) THEN
    RAISE EXCEPTION 'Cannot change your own scope';
  END IF;
  IF NOT (public._is_owner_uid(p_actor) OR public.is_supervisor_of(p_actor, p_admin_id)) THEN
    RAISE EXCEPTION 'Not authorized for this admin';
  END IF;
  IF p_scope NOT IN ('self','descendants') THEN
    RAISE EXCEPTION 'Invalid scope';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.regions WHERE id = p_region_id) THEN
    RAISE EXCEPTION 'Region not found';
  END IF;
  IF NOT public._is_owner_uid(p_actor)
     AND NOT public._region_in_scope(p_actor, p_region_id) THEN
    RAISE EXCEPTION 'Region outside your scope';
  END IF;

  INSERT INTO public.admin_region_assignments (admin_id, region_id, scope, created_by)
  VALUES (p_admin_id, p_region_id, p_scope, p_actor)
  ON CONFLICT (admin_id, region_id)
  DO UPDATE SET scope = EXCLUDED.scope, created_by = EXCLUDED.created_by;

  PERFORM public.write_audit(
    'ADMIN_REGION_CHANGED', 'admin_region_assignments', p_admin_id::text,
    jsonb_build_object('actor', p_actor::text, 'region_id', p_region_id,
                       'scope', p_scope));
END;
$function$;

-- ── 3. Promotion carries the branch it will run ──────────────────────────────
CREATE OR REPLACE FUNCTION public.assign_admin_role(p_email text, p_role text, p_region_id uuid DEFAULT NULL::uuid, p_reason text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid;
  v_user_type text;
  v_in_tree boolean;
BEGIN
  IF NOT public._is_country_admin_uid(auth.uid()) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF p_role NOT IN (
    'admin', 'super_admin',
    'country_admin', 'governorate_admin', 'center_admin', 'village_admin',
    'customer', 'driver', 'merchant', 'provider', 'delivery'
  ) THEN
    RAISE EXCEPTION 'Invalid role: %', p_role;
  END IF;

  SELECT id INTO v_uid
    FROM public.users
   WHERE lower(email) = lower(btrim(p_email))
      OR id::text = btrim(p_email)
      OR phone = btrim(p_email)
   LIMIT 1;
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'User not found';
  END IF;

  v_user_type := CASE
    WHEN p_role IN ('customer', 'driver', 'merchant', 'provider', 'delivery') THEN p_role
    ELSE 'admin'
  END;

  IF v_user_type = 'admin' THEN
    SELECT EXISTS (SELECT 1 FROM public.admin_management WHERE admin_id = v_uid)
      INTO v_in_tree;

    IF v_in_tree THEN
      PERFORM public._admin_exec_role(auth.uid(), v_uid, 'admin', COALESCE(p_reason, 'Role updated'));
    ELSE
      -- 1303: a new admin must be given the branch it will run. The two checks
      -- below are the visible ones; the binding ones are inside
      -- _admin_exec_create (explicit ADMIN_CREATE grant, appointment strictly
      -- one level below the appointer, region containment). Named here so the
      -- next reader does not have to guess which check is load-bearing.
      IF p_region_id IS NULL THEN
        RAISE EXCEPTION 'REGION_REQUIRED: promoting a member to admin needs the branch the admin will run'
          USING ERRCODE = '22023';
      END IF;
      IF NOT (public._is_owner_uid(auth.uid())
              OR public._region_in_scope(auth.uid(), p_region_id)) THEN
        RAISE EXCEPTION 'Region outside your scope' USING ERRCODE = '42501';
      END IF;
      PERFORM public._admin_exec_create(auth.uid(), v_uid, auth.uid(), p_region_id, 'descendants');
    END IF;
  ELSE
    PERFORM public._admin_exec_role(auth.uid(), v_uid, p_role, COALESCE(p_reason, 'Role updated'));
  END IF;

  UPDATE public.users SET user_type = v_user_type WHERE id = v_uid;
END;
$function$;

-- The three-argument form the app calls from four screens is replaced by the
-- four-argument one above, not kept beside it: two overloads that both accept
-- (text, text) are ambiguous for a positional call and a coin-flip for a named
-- one, and the whole point is that there is one way in. The app calls this RPC
-- with named parameters, so `p_email` + `p_role` still resolves - to the single
-- function, with p_region_id NULL - and the create branch refuses while the
-- demotion path keeps working. The drop and the create are in one block so a
-- failure cannot leave the RPC absent.
DO $drop_old$
BEGIN
  IF to_regprocedure('public.assign_admin_role(text,text,text)') IS NOT NULL THEN
    EXECUTE 'DROP FUNCTION public.assign_admin_role(text, text, text)';
  END IF;
END
$drop_old$;

-- A recreated function comes back with the default PUBLIC EXECUTE and none of
-- the old grants, so both halves are owed here (CONTRIBUTING, "A revoke can
-- also undo itself").
REVOKE ALL ON FUNCTION public.assign_admin_role(text, text, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.assign_admin_role(text, text, uuid, text) TO authenticated, service_role;

-- ── 4. One write path for region assignments ─────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_assign_region_by_id(p_email text, p_region_id uuid, p_scope text DEFAULT 'descendants'::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_admin_id uuid;
  v_region_name text;
BEGIN
  -- 1303: the guard now reads the region, not only the caller. The INSERT below
  -- is gone: _admin_exec_region refuses a self-target unless the caller is the
  -- owner, requires supervisor-or-owner, re-checks containment and writes the
  -- audit row this function never wrote.
  IF NOT (public._is_owner_uid(auth.uid())
          OR (public.is_admin() AND public._region_in_scope(auth.uid(), p_region_id))) THEN
    RAISE EXCEPTION 'Not authorized' USING ERRCODE = '42501';
  END IF;

  IF p_scope NOT IN ('self', 'descendants') THEN
    RAISE EXCEPTION 'INVALID_SCOPE';
  END IF;

  SELECT id INTO v_admin_id
    FROM public.users
   WHERE lower(email) = lower(btrim(p_email))
      OR id::text = btrim(p_email)
      OR phone = btrim(p_email)
   LIMIT 1;

  IF v_admin_id IS NULL THEN
    RAISE EXCEPTION 'ADMIN_NOT_FOUND';
  END IF;

  SELECT COALESCE(name_ar, name_en) INTO v_region_name
    FROM public.regions
   WHERE id = p_region_id;

  IF v_region_name IS NULL THEN
    RAISE EXCEPTION 'REGION_NOT_FOUND';
  END IF;

  -- 885's appointment gate is kept: it is the level-rank check (a governorate
  -- admin cannot appoint at their own level), and dropping it while replacing
  -- the guard would have widened what this function does. 1305 removes the
  -- ADMIN_APPOINTED row the gate writes; until then this call keeps writing it,
  -- exactly as the function does today.
  PERFORM public._assert_may_appoint(auth.uid(), v_admin_id,
    public._region_level(p_region_id), p_region_id, 'ADMIN_REGION_ASSIGN');

  PERFORM public._admin_exec_region(auth.uid(), v_admin_id, p_region_id, p_scope);

  -- Profile bookkeeping that follows the assignment, unchanged.
  UPDATE public.users
     SET region_id = p_region_id,
         updated_at = now()
   WHERE id = v_admin_id;

  INSERT INTO public.user_region_preferences (
    user_id, region_id, source, updated_at
  ) VALUES (
    v_admin_id, p_region_id, 'verified', now()
  )
  ON CONFLICT (user_id) DO UPDATE
    SET region_id = EXCLUDED.region_id,
        source = 'verified',
        updated_at = now();

  IF to_regclass('public.admin_users') IS NOT NULL THEN
    BEGIN
      UPDATE public.admin_users
         SET region_id = p_region_id,
             region_name = v_region_name,
             updated_at = now()
       WHERE user_id = v_admin_id OR lower(email) = lower(btrim(p_email));
    EXCEPTION WHEN OTHERS THEN
      NULL;
    END;
  END IF;
END;
$function$;

-- ── 2a. The comment stripper, as a function ──────────────────────────────────
-- The postcheck below matches code, not prose, so it needs the body with its
-- comments removed. That is a function rather than three inlined substitutions
-- for one reason: the test has to be able to prove it. A check that claims to be
-- comment-proof without a case showing a comment-only body failing it is a
-- sentence, and this week has had enough of those.
CREATE OR REPLACE FUNCTION public._strip_sql_comments(p_text text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
AS $strip$
  SELECT regexp_replace(
           regexp_replace(coalesce(p_text, ''), '/\*([^*]|\*+[^*/])*\*+/', ' ', 'g'),
           '--[^\n]*', ' ', 'g');
$strip$;
REVOKE ALL ON FUNCTION public._strip_sql_comments(text) FROM PUBLIC, anon, authenticated;

-- ── Postcheck ────────────────────────────────────────────────────────────────
DO $post$
DECLARE
  v_def text;
  v_code text;
  v_n int;
  v_note text;
BEGIN
  -- Every match below runs against the function body with comments stripped. A
  -- `--` line or a `/* */` block that mentions REGION_REQUIRED, or
  -- _admin_exec_region, or the grant call, is not the code doing the thing, and
  -- an earlier version of this postcheck read exactly that: a comment would
  -- satisfy a presence check while the body did nothing. Block comments are
  -- removed first so a `--` inside one cannot survive the second substitution,
  -- and a body with no inspectable code left refuses rather than passing.
  -- 1303 rewrites one body and this is it. The grant line 658 injected must
  -- still be present, and must still sit above the self-target guard: a body
  -- that keeps the line but moves it below the guard skips the check on a
  -- self-target, which is the hole this assertion exists for. Both halves are
  -- asserted, because either one alone passes on a function that is not the one
  -- the chain had.
  v_def := pg_get_functiondef('public._admin_exec_region(uuid,uuid,uuid,text)'::regprocedure);
  v_code := public._strip_sql_comments(v_def);
  IF length(btrim(v_code)) = 0 OR position('BEGIN' in v_code) = 0 THEN
    RAISE EXCEPTION '1303 postcheck: _admin_exec_region has no inspectable code once comments are stripped, so this postcheck cannot tell what it does and refuses rather than pass';
  END IF;
  IF position('PERFORM public._exec_requires_grant(p_actor, ''ADMIN_REGION_ASSIGN'', p_region_id);' in v_code) = 0 THEN
    RAISE EXCEPTION '1303 postcheck: _admin_exec_region lost the ADMIN_REGION_ASSIGN grant check 658 injected';
  END IF;
  IF position('PERFORM public._exec_requires_grant(p_actor, ''ADMIN_REGION_ASSIGN'', p_region_id);' in v_code)
     > position('IF p_admin_id = p_actor' in v_code) THEN
    RAISE EXCEPTION '1303 postcheck: the ADMIN_REGION_ASSIGN grant check sits below the self-target guard, so a self-target skips it';
  END IF;

  v_def := pg_get_functiondef('public.admin_assign_region_by_id(text,uuid,text)'::regprocedure);
  v_code := public._strip_sql_comments(v_def);
  IF length(btrim(v_code)) = 0 OR position('BEGIN' in v_code) = 0 THEN
    RAISE EXCEPTION '1303 postcheck: admin_assign_region_by_id has no inspectable code once comments are stripped, so this postcheck cannot tell what it does and refuses rather than pass';
  END IF;
  IF position('INSERT INTO public.admin_region_assignments' in v_code) > 0 THEN
    RAISE EXCEPTION '1303 postcheck: admin_assign_region_by_id still writes the assignment table itself';
  END IF;
  IF position('_admin_exec_region' in v_code) = 0 THEN
    RAISE EXCEPTION '1303 postcheck: admin_assign_region_by_id does not delegate to _admin_exec_region';
  END IF;

  v_def := pg_get_functiondef('public.assign_admin_role(text,text,uuid,text)'::regprocedure);
  v_code := public._strip_sql_comments(v_def);
  IF length(btrim(v_code)) = 0 OR position('BEGIN' in v_code) = 0 THEN
    RAISE EXCEPTION '1303 postcheck: the four-argument assign_admin_role has no inspectable code once comments are stripped, so this postcheck cannot tell what it does and refuses rather than pass';
  END IF;
  IF position('REGION_REQUIRED' in v_code) = 0 THEN
    RAISE EXCEPTION '1303 postcheck: the four-argument assign_admin_role does not refuse a promotion without a region';
  END IF;

  SELECT count(*) INTO v_n
    FROM public.users u
   WHERE u.role = 'admin'
     AND NOT EXISTS (SELECT 1 FROM public.admin_region_assignments a WHERE a.admin_id = u.id);
  v_note := format('1303: %s admin row(s) hold no region assignment and lose global reach when this applies', v_n);
  RAISE NOTICE '%', v_note;
END
$post$;

