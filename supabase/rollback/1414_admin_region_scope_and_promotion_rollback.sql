-- Rollback for 1414: put the four function bodies back and drop the
-- four-argument promotion RPC.
--
-- This restores three known holes on purpose - an unassigned admin is global
-- again, a promotion can mint one, and admin_assign_region_by_id writes the
-- assignment table itself with `is_admin()` as its only guard - because a
-- rollback's job is the pre-state, not the desired state. Re-applying 1414 is
-- the way back.
--
-- Pre-state, per body:
--   _region_in_scope        baseline 2937-2954, including the unassigned-admin
--                           branch that returns TRUE
--   _admin_exec_region      baseline 1116 + 658, self-target refused for
--                           everyone. The 658 ADMIN_REGION_ASSIGN guard is
--                           part of the pre-state: it was working before 1414,
--                           and a rollback that rewrote the body from the bare
--                           baseline would wipe it, so the restored body
--                           re-states the line in 658's own place, first.
--   assign_admin_role       (text,text,text) as 385 wrote it, calling
--                           _admin_exec_create with p_region_id NULL
--   admin_assign_region_by_id  baseline 3837, INSERTing into
--                           admin_region_assignments directly
--
-- Postcheck proves the pre-state came back, not that some desired end state is
-- present.

CREATE OR REPLACE FUNCTION public._region_in_scope(p_uid uuid, p_region_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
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
$function$;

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
DECLARE
  v_admin_id uuid;
  v_region_name text;
BEGIN
  IF NOT (public.is_admin() OR public._is_owner_uid(auth.uid())) THEN
    RAISE EXCEPTION 'FORBIDDEN';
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

  INSERT INTO public.admin_region_assignments (
    admin_id, region_id, scope, created_by
  ) VALUES (
    v_admin_id, p_region_id, p_scope, auth.uid()
  )
  ON CONFLICT (admin_id, region_id) DO UPDATE
    SET scope = EXCLUDED.scope,
        created_by = EXCLUDED.created_by;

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

DO $drop_new$
BEGIN
  IF to_regprocedure('public.assign_admin_role(text,text,uuid,text)') IS NOT NULL THEN
    EXECUTE 'DROP FUNCTION public.assign_admin_role(text, text, uuid, text)';
  END IF;
END
$drop_new$;

-- 1414 creates public._strip_sql_comments(text) as an internal helper and revokes it from
-- every client role. The rollback has to take it away again: an object that outlives the
-- migration that introduced it is the gap the rollback-coverage check reports, and it is the
-- same omission as a test that calls a function nobody accounts for on the way out.
DO $drop_strip$
BEGIN
  IF to_regprocedure('public._strip_sql_comments(text)') IS NOT NULL THEN
    EXECUTE 'DROP FUNCTION public._strip_sql_comments(text)';
  END IF;
END
$drop_strip$;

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
    RAISE EXCEPTION 'ROLLBACK_1414_WRONG_BODY: assign_admin_role is not 385:9-63. It reads: %', v_body;
  END IF;
END
$post_assign$;

-- ── The promotion RPC's caller goes back to the three-argument call ──────────
--
-- The forward file patches `_legacy_admin_promote_and_configure_member` in
-- place to call the four-argument `assign_admin_role`, and this file drops that
-- signature, so the wrapper has to go back with it: a rollback that leaves the
-- four-argument call behind restores a function that cannot resolve, which is
-- the same defect in the other direction.
--
-- It goes back in place, for the same reason the forward file does not re-emit
-- 554's text: the live body also carries 603 H6's region scoping of the grant
-- block, and writing 554's text here would roll 603 back as a side effect of
-- rolling 1414 back. A rollback that quietly drops a control that predates the
-- file it is undoing is worse than no rollback. So this replaces the one call
-- and refuses if the scoping is not there before or after.
DO $r1414_named_call$
DECLARE
  v_oid oid := to_regprocedure('public._legacy_admin_promote_and_configure_member(uuid,text,uuid,text[])');
  v_def text;
  v_clean text;
  v_before text;
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION 'ROLLBACK_1414: _legacy_admin_promote_and_configure_member is missing';
  END IF;
  v_def := pg_get_functiondef(v_oid);
  v_clean := regexp_replace(regexp_replace(v_def, '--[^' || chr(10) || ']*', '', 'g'), '\s+', ' ', 'g');

  IF position('region_id IS NOT DISTINCT FROM p_region_id' in v_clean) = 0
     OR position('granted_by, region_id' in v_clean) = 0 THEN
    RAISE EXCEPTION 'ROLLBACK_1414: the live promote body does not carry 603 H6''s region scoping, so rewriting it would carry the loss forward: %', left(v_clean, 400);
  END IF;

  IF position('p_region_id => p_region_id' in v_clean) = 0 THEN
    RAISE NOTICE 'ROLLBACK_1414: the promote body already calls the three-argument form';
    RETURN;
  END IF;

  v_before := v_def;
  v_def := regexp_replace(v_def,
    'public\.assign_admin_role\(\s*p_email\s*=>[^)]*\)',
    'public.assign_admin_role(p_member_id::text, p_role, ''Configured from Member Operations Center'')');
  IF v_def = v_before THEN
    RAISE EXCEPTION 'ROLLBACK_1414: the named assign_admin_role call was not found in the promote body';
  END IF;

  EXECUTE v_def;

  v_def := pg_get_functiondef(v_oid);
  v_clean := regexp_replace(regexp_replace(v_def, '--[^' || chr(10) || ']*', '', 'g'), '\s+', ' ', 'g');
  IF position('region_id IS NOT DISTINCT FROM p_region_id' in v_clean) = 0 THEN
    RAISE EXCEPTION 'ROLLBACK_1414: 603 H6''s region scoping is gone from the promote body after the rollback';
  END IF;
END
$r1414_named_call$;
REVOKE ALL ON FUNCTION public._legacy_admin_promote_and_configure_member(uuid, text, uuid, text[]) FROM PUBLIC, anon, authenticated;

DO $post$
DECLARE
  v_def text;
BEGIN
  v_def := pg_get_functiondef('public._admin_exec_region(uuid,uuid,uuid,text)'::regprocedure);
  IF position('/* 658 */' in v_def) = 0 THEN
    RAISE EXCEPTION '1414 rollback postcheck: _admin_exec_region lost the 658 ADMIN_REGION_ASSIGN guard in the restore';
  END IF;
  IF position('_exec_requires_grant' in v_def) = 0
     OR position('ADMIN_REGION_ASSIGN' in v_def) = 0 THEN
    RAISE EXCEPTION '1414 rollback postcheck: _admin_exec_region does not require the ADMIN_REGION_ASSIGN code for the target region';
  END IF;

  v_def := pg_get_functiondef('public._region_in_scope(uuid,uuid)'::regprocedure);
  IF position('u.role = ''admin''' in v_def) = 0 THEN
    RAISE EXCEPTION '1414 rollback postcheck: _region_in_scope did not get its unassigned-admin branch back';
  END IF;

  v_def := pg_get_functiondef('public.admin_assign_region_by_id(text,uuid,text)'::regprocedure);
  IF position('INSERT INTO public.admin_region_assignments' in v_def) = 0 THEN
    RAISE EXCEPTION '1414 rollback postcheck: admin_assign_region_by_id did not get its direct insert back';
  END IF;

  v_def := pg_get_functiondef('public._legacy_admin_promote_and_configure_member(uuid,text,uuid,text[])'::regprocedure);
  -- Comments out before matching, for the reason the forward file gives: a
  -- presence check over raw text passes on a body whose code was deleted and
  -- whose comment still quotes it.
  v_def := regexp_replace(regexp_replace(v_def, '--[^' || chr(10) || ']*', '', 'g'), '\s+', ' ', 'g');
  IF position('assign_admin_role(p_member_id::text, p_role, ''Configured from Member Operations Center'')' in v_def) = 0 THEN
    RAISE EXCEPTION '1414 rollback postcheck: _legacy_admin_promote_and_configure_member did not get its positional three-argument call back, so the promotion RPC now calls a signature this rollback dropped';
  END IF;
  IF position('assign_admin_role(p_member_id::text, p_role, p_region_id,' in v_def) > 0 THEN
    RAISE EXCEPTION '1414 rollback postcheck: _legacy_admin_promote_and_configure_member still calls the four-argument assign_admin_role';
  END IF;

  IF to_regprocedure('public.assign_admin_role(text,text,text)') IS NULL THEN
    RAISE EXCEPTION '1414 rollback postcheck: the three-argument assign_admin_role was not restored';
  END IF;
  IF to_regprocedure('public.assign_admin_role(text,text,uuid,text)') IS NOT NULL THEN
    RAISE EXCEPTION '1414 rollback postcheck: the four-argument assign_admin_role is still present';
  END IF;
END
$post$;


