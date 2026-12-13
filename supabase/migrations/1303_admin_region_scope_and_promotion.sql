-- 1303: an admin with no region assignment runs nothing, promotion requires a
-- region, and the two region-assignment RPCs stop being a second door.
--
-- WHY, in the order the defects were found.
--
-- 1. `_region_in_scope` (baseline 2937-2954) returns TRUE for any user with
--    role='admin' and no row in admin_region_assignments - "unassigned admins
--    have no regional footprint, so there is nothing to scope-check against".
--    Every predicate built on it therefore treats such an admin as global:
--    `_admin_write_scope`, `has_permission` with a region, and the region
--    containment checks inside `_admin_exec_create` and `_admin_exec_region`.
--    An admin with no assignments runs everything.
--
-- 2. `assign_admin_role(p_email, p_role, p_reason)` (385) promotes a member by
--    calling `_admin_exec_create(auth.uid(), v_uid, auth.uid(), NULL,
--    'descendants')` - p_region_id NULL. It therefore mints admins with no
--    region assignment at all, which is defect 1's input, produced by the
--    sanctioned promotion path the admin app actually calls. The RPC that can
--    carry a region, `create_admin_account`, has no call sites anywhere in the
--    tree.
--
-- 3. `admin_assign_region_by_id` guards on `is_admin() OR owner` and then
--    INSERTs into admin_region_assignments directly, with no check that the
--    region is inside the caller's scope and no bar on the caller being the
--    target. That is the same widening path 1302 closed on the table, still
--    open through a definer function. Its call sites, recorded here as asked:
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

  -- The two bodies this file rewrites are compared with the text they are
  -- expected to have, not probed for substrings. The pre-image for
  -- `_admin_exec_region` is the baseline body PLUS the 658 insert (658's
  -- anchor surgery, which puts the ADMIN_REGION_ASSIGN guard first): a live
  -- body without that line is a body this file would silently strip of a
  -- working control, so the gate refuses it instead of rewriting it. The
  -- previous version of this
  -- gate accepted a body if it contained 'RETURN true;' and
  -- 'admin_region_assignments', so a body carrying both and something extra
  -- passed - the same proxy a substring check always is. `prosrc` is the text
  -- between the dollar tags, so the comparison does not depend on how the catalog
  -- renders a definition.
  --
  -- This is stricter than it was, deliberately: the file replaces both bodies
  -- wholesale, so a pre-image that has drifted - even by a comment - is a body
  -- this file would silently discard. It refuses and prints the actual body
  -- instead.
  SELECT prosrc INTO v_body
    FROM pg_proc WHERE oid = 'public._region_in_scope(uuid,uuid)'::regprocedure;
  IF regexp_replace(v_body, '\s+', ' ', 'g')
     IS DISTINCT FROM regexp_replace($x$
BEGIN
  IF EXISTS (SELECT 1 FROM public.users u WHERE u.id = p_uid AND u.role = 'owner') THEN
    RETURN true;
  END IF;
  IF p_uid IS NOT NULL
     AND EXISTS (SELECT 1 FROM public.users u WHERE u.id = p_uid AND u.role = 'admin')
     AND NOT EXISTS (
       SELECT 1 FROM public.admin_region_assignments
       WHERE admin_id = p_uid
     ) THEN
    RETURN true;
  END IF;
  RETURN EXISTS (
    SELECT 1 FROM public.admin_region_assignments a
    WHERE a.admin_id = p_uid
      AND (
        (a.scope = 'self' AND a.region_id = p_region_id)
        OR (a.scope = 'descendants' AND p_region_id IN (
          WITH RECURSIVE covered AS (
            SELECT id FROM public.regions WHERE id = a.region_id
            UNION ALL
            SELECT r.id FROM public.regions r
            JOIN covered c ON r.parent_region_id = c.id
          )
          SELECT id FROM covered
        ))
      )
  );
END;
$x$, '\s+', ' ', 'g') THEN
    v_missing := v_missing || format('_region_in_scope is not the body 1303 rewrites (000_baseline.sql:2937); it reads: %s', left(v_body, 400));
  END IF;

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
    v_missing := v_missing || format('_admin_exec_region is not the body 1303 rewrites (000_baseline.sql:1116 + 658); it reads: %s', left(v_body, 400));
  END IF;

  IF array_length(v_missing, 1) IS NOT NULL THEN
    RAISE EXCEPTION '1303 abort: %', array_to_string(v_missing, '; ');
  END IF;
END
$gate$;

-- ── 1. An admin with no assignments is scoped to nothing ─────────────────────
CREATE OR REPLACE FUNCTION public._region_in_scope(p_uid uuid, p_region_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  -- The owner is unconditional and stays that way.
  IF EXISTS (SELECT 1 FROM public.users u WHERE u.id = p_uid AND u.role = 'owner') THEN
    RETURN true;
  END IF;
  -- 1303: an admin with no assignment used to return TRUE here, on the theory
  -- that there was nothing to scope-check against. There is: the absence of an
  -- assignment. An admin who runs no branch runs nothing.
  RETURN EXISTS (
    SELECT 1 FROM public.admin_region_assignments a
    WHERE a.admin_id = p_uid
      AND (
        (a.scope = 'self' AND a.region_id = p_region_id)
        OR (a.scope = 'descendants' AND p_region_id IN (
          WITH RECURSIVE covered AS (
            SELECT id FROM public.regions WHERE id = a.region_id
            UNION ALL
            SELECT r.id FROM public.regions r
            JOIN covered c ON r.parent_region_id = c.id
          )
          SELECT id FROM covered
        ))
      )
  );
END;
$function$;

-- ── 2. The owner may change their own scope; nobody else may ─────────────────
-- Everything else in this executor is left as it is: self-target refusal,
-- supervisor-or-owner, scope vocabulary, region existence, containment, audit.
-- The 658 line is re-stated here, first, in 658's own place (before the
-- self-target check): a rewrite from the baseline does not inherit anchor
-- injections, so a control that only lived in the old body would be wiped by
-- this CREATE OR REPLACE. Restating it is what keeps it.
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

-- ── Postcheck ────────────────────────────────────────────────────────────────
DO $post$
DECLARE
  v_def text;
  v_n int;
  v_note text;
BEGIN
  v_def := pg_get_functiondef('public._region_in_scope(uuid,uuid)'::regprocedure);
  IF position('u.role = ''admin''' in v_def) > 0 THEN
    RAISE EXCEPTION '1303 postcheck: _region_in_scope still carries the unassigned-admin branch';
  END IF;
  IF position('u.role = ''owner''' in v_def) = 0 THEN
    RAISE EXCEPTION '1303 postcheck: _region_in_scope lost its owner branch';
  END IF;

  v_def := pg_get_functiondef('public._admin_exec_region(uuid,uuid,uuid,text)'::regprocedure);
  IF position('/* 658 */' in v_def) = 0 THEN
    RAISE EXCEPTION '1303 postcheck: _admin_exec_region lost the 658 ADMIN_REGION_ASSIGN guard in the rewrite';
  END IF;
  IF position('_exec_requires_grant' in v_def) = 0
     OR position('ADMIN_REGION_ASSIGN' in v_def) = 0 THEN
    RAISE EXCEPTION '1303 postcheck: _admin_exec_region does not require the ADMIN_REGION_ASSIGN code for the target region';
  END IF;

  v_def := pg_get_functiondef('public.admin_assign_region_by_id(text,uuid,text)'::regprocedure);
  IF position('INSERT INTO public.admin_region_assignments' in v_def) > 0 THEN
    RAISE EXCEPTION '1303 postcheck: admin_assign_region_by_id still writes the assignment table itself';
  END IF;
  IF position('_admin_exec_region' in v_def) = 0 THEN
    RAISE EXCEPTION '1303 postcheck: admin_assign_region_by_id does not delegate to _admin_exec_region';
  END IF;

  v_def := pg_get_functiondef('public.assign_admin_role(text,text,uuid,text)'::regprocedure);
  IF position('REGION_REQUIRED' in v_def) = 0 THEN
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


