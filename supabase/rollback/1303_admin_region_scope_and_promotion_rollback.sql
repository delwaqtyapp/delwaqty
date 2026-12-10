-- Rollback for 1303: put the four function bodies back and drop the
-- four-argument promotion RPC.
--
-- This restores two known holes on purpose - a promotion can mint an admin with
-- no region assignment, and admin_assign_region_by_id writes the assignment
-- table itself instead of delegating to the executor - because a rollback's job
-- is the pre-state, not the desired state. Re-applying 1303 is the way back.
--
-- It does NOT restore `_region_in_scope`. 1303 no longer rewrites that body:
-- 358 owns it and has since it was written. Putting the pre-358 text back here
-- would reintroduce the unassigned-admin branch the chain removed 945 migrations
-- ago, and a rollback that restores a state older than the chain is how a
-- control gets lost.
--
-- On the 658 lines below, because placement is the whole point: 658:243-252 does
-- replace(v_def, anchor, ins || anchor), so its injection lands BEFORE the
-- anchor and the grant check is the first statement in the body, above the
-- self-target guard. A restore that puts it AFTER the guard skips the grant
-- check on a self-target, and it looks correct while doing it. The body below is
-- the one production ran on 2026-12-06 at prosrc md5
-- ab4e2e4eea3f76719ac76997d4995cc4
-- (supabase/baseline/production_functions_2026_12_06.sql:337-346).
--
-- Pre-state, per body:
--   _admin_exec_region      the chain body at 1303: baseline 1116 with
--                           658:190-191 injected above the self-target guard
--   assign_admin_role       (text,text,text) as 385 wrote it, calling
--                           _admin_exec_create with p_region_id NULL
--   admin_assign_region_by_id  the post-885 body: 534's delegating wrapper with
--                           885's replacement of the owner-only guard
--                           (885:200-206)
--
-- Postcheck proves the pre-state came back, not that some desired end state is
-- present.

-- `_region_in_scope` is deliberately not restored here; see the header. 358 owns
-- that body.

CREATE OR REPLACE FUNCTION public._admin_exec_region(p_actor uuid, p_admin_id uuid, p_region_id uuid, p_scope text DEFAULT 'descendants'::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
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

CREATE OR REPLACE FUNCTION public.admin_assign_region_by_id(p_email text, p_region_id uuid, p_scope text DEFAULT 'descendants'::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'APPOINT_NO_PERMISSION' USING ERRCODE = '42501';
  END IF;
  PERFORM public._assert_may_appoint(auth.uid(), NULL,
    public._region_level(p_region_id), p_region_id, 'ADMIN_REGION_ASSIGN');
  PERFORM public._legacy_admin_assign_region_by_id(p_email => p_email, p_region_id => p_region_id, p_scope => p_scope);
END;
$function$;

DO $drop_new$
BEGIN
  IF to_regprocedure('public.assign_admin_role(text,text,uuid,text)') IS NOT NULL THEN
    EXECUTE 'DROP FUNCTION public.assign_admin_role(text, text, uuid, text)';
  END IF;
END
$drop_new$;

CREATE OR REPLACE FUNCTION public.assign_admin_role(p_email text, p_role text, p_reason text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid;
  v_user_type text;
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

  -- #35: 126 lookup contract - email, member uuid (member drawer fallback),
  -- or phone.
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
    -- Admin-scope role names map onto the tree model: users.role stays
    -- 'admin', scope comes from the tree row + region assignments.
    IF EXISTS (SELECT 1 FROM public.admin_management WHERE admin_id = v_uid) THEN
      PERFORM public._admin_exec_role(auth.uid(), v_uid, 'admin', COALESCE(p_reason, 'Role updated'));
    ELSE
      PERFORM public._admin_exec_create(auth.uid(), v_uid, auth.uid(), NULL, 'descendants');
    END IF;
  ELSE
    -- Demotion to a member role: _admin_exec_role removes the tree row,
    -- guards the owner, and audits.
    PERFORM public._admin_exec_role(auth.uid(), v_uid, p_role, COALESCE(p_reason, 'Role updated'));
  END IF;

  UPDATE public.users SET user_type = v_user_type WHERE id = v_uid;
END;
$function$;

REVOKE ALL ON FUNCTION public.assign_admin_role(text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.assign_admin_role(text, text, text) TO authenticated, service_role;

-- The restored body is compared with 385's text, not probed for substrings.
-- `prosrc` is the text between the dollar tags, so this does not depend on how the
-- catalog renders a definition, and it catches a body that carries the expected
-- statements and something else. The six comment lines 385 carries are part of
-- the body: a rollback that drops them leaves the same behaviour in a different
-- stored text, and the comment saying why the user lookup has three arms - email,
-- member uuid, phone - is then gone from the only copy on that database.
DO $post_assign$
DECLARE
  v_body text;
  v_expect text;
BEGIN
  SELECT prosrc INTO v_body
    FROM pg_proc WHERE oid = 'public.assign_admin_role(text,text,text)'::regprocedure;
  v_expect := $x$
DECLARE
  v_uid uuid;
  v_user_type text;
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

  -- #35: 126 lookup contract - email, member uuid (member drawer fallback),
  -- or phone.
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
    -- Admin-scope role names map onto the tree model: users.role stays
    -- 'admin', scope comes from the tree row + region assignments.
    IF EXISTS (SELECT 1 FROM public.admin_management WHERE admin_id = v_uid) THEN
      PERFORM public._admin_exec_role(auth.uid(), v_uid, 'admin', COALESCE(p_reason, 'Role updated'));
    ELSE
      PERFORM public._admin_exec_create(auth.uid(), v_uid, auth.uid(), NULL, 'descendants');
    END IF;
  ELSE
    -- Demotion to a member role: _admin_exec_role removes the tree row,
    -- guards the owner, and audits.
    PERFORM public._admin_exec_role(auth.uid(), v_uid, p_role, COALESCE(p_reason, 'Role updated'));
  END IF;

  UPDATE public.users SET user_type = v_user_type WHERE id = v_uid;
END;
$x$;
  IF regexp_replace(v_body, '\s+', ' ', 'g') IS DISTINCT FROM regexp_replace(v_expect, '\s+', ' ', 'g') THEN
    RAISE EXCEPTION 'ROLLBACK_1303_WRONG_BODY: assign_admin_role is not 385:9-63. It reads: %', v_body;
  END IF;
END
$post_assign$;

DO $post$
DECLARE
  v_def text;
BEGIN
  -- The pre-state body must carry 658's grant check AND carry it above the
  -- self-target guard. Either half alone passes on a function that is not the
  -- one the chain had, and the second half is the one that matters: below the
  -- guard, a self-target raises before the check runs.
  v_def := pg_get_functiondef('public._admin_exec_region(uuid,uuid,uuid,text)'::regprocedure);
  IF position('PERFORM public._exec_requires_grant(p_actor, ''ADMIN_REGION_ASSIGN'', p_region_id);' in v_def) = 0 THEN
    RAISE EXCEPTION '1303 rollback postcheck: _admin_exec_region did not get 658''s ADMIN_REGION_ASSIGN grant check back';
  END IF;
  IF position('PERFORM public._exec_requires_grant(p_actor, ''ADMIN_REGION_ASSIGN'', p_region_id);' in v_def)
     > position('IF p_admin_id = p_actor' in v_def) THEN
    RAISE EXCEPTION '1303 rollback postcheck: the restored grant check sits below the self-target guard, so a self-target skips it';
  END IF;

  v_def := pg_get_functiondef('public.admin_assign_region_by_id(text,uuid,text)'::regprocedure);
  IF position('_legacy_admin_assign_region_by_id' in v_def) = 0
     OR position('_assert_may_appoint' in v_def) = 0 THEN
    RAISE EXCEPTION '1303 rollback postcheck: admin_assign_region_by_id is not the post-885 wrapper (534 delegation with 885 gate)';
  END IF;
  IF position('INSERT INTO public.admin_region_assignments' in v_def) > 0 THEN
    RAISE EXCEPTION '1303 rollback postcheck: admin_assign_region_by_id still writes the assignment table itself';
  END IF;

  IF to_regprocedure('public.assign_admin_role(text,text,text)') IS NULL THEN
    RAISE EXCEPTION '1303 rollback postcheck: the three-argument assign_admin_role was not restored';
  END IF;
  IF to_regprocedure('public.assign_admin_role(text,text,uuid,text)') IS NOT NULL THEN
    RAISE EXCEPTION '1303 rollback postcheck: the four-argument assign_admin_role is still present';
  END IF;
END
$post$;

-- 1303 defines _strip_sql_comments() so its postcheck can be proved comment-proof
-- by a test rather than asserted to be. A rollback that leaves it behind leaves a
-- callable helper the file it belonged to no longer explains.
DROP FUNCTION IF EXISTS public._strip_sql_comments(text);
