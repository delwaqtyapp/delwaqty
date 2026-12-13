-- 1305 rollback: put the gate's ADMIN_APPOINTED row back, and take old_role
-- back out of the role-change payload.
--
-- Restores `_assert_may_appoint` verbatim as 885 left it - the whole body below
-- is copied from 885, not retyped, because a rollback that reimplements the
-- thing it is restoring is a second version of it - and reverses the anchor
-- patch that added `old_role` to `_admin_exec_role`'s ADMIN_ROLE_CHANGED
-- payload.
--
-- One thing is deliberately not reversed. If the migration found
-- `admin_assign_region_by_id` with an ADMIN_REGION_CHANGED row of its own, this
-- rollback leaves that row in place: removing a correct audit row is worse than
-- keeping an extra one. The migration no longer adds one (it asserts that 1303
-- has run instead of patching a pre-1303 body), so on any database this rollback
-- can run against, the row belongs to 1303 or to the function itself.
--
-- Does not touch the four ADMIN_APPOINTED rows production already holds. They
-- are what the code did; see the migration header.
--
-- Order against 885's rollback: run this one FIRST. 885's rollback recreates
-- `admin_set_user_role(uuid,text)` from its stored text, which would leave this
-- file with two forms of the wrapper and a null-reason path back in place.
--
-- Idempotent: each block checks for the state it produces first.

DO $rb$
DECLARE
  v_def text;
  v_ddl text := $ddl$
CREATE OR REPLACE FUNCTION public._assert_may_appoint(
  p_actor uuid, p_target uuid, p_target_level text, p_region uuid, p_permission text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE
  v_actor_level text;
BEGIN
  IF p_actor IS NULL THEN
    RAISE EXCEPTION 'APPOINT_NO_PERMISSION' USING ERRCODE = '42501';
  END IF;
  IF public._is_owner_uid(p_actor) THEN
    PERFORM public.write_audit('ADMIN_APPOINTED', 'users', coalesce(p_target::text, ''),
      jsonb_build_object('actor', p_actor::text, 'target', p_target::text,
                         'level', p_target_level, 'region', p_region::text,
                         'by', 'owner'));
    RETURN;
  END IF;
  -- The action's own code, asked without a region on purpose: has_permission()
  -- applies _region_in_scope itself, so passing the region here would turn every
  -- out-of-region attempt into APPOINT_NO_PERMISSION and APPOINT_OUTSIDE_REGION
  -- could never fire.
  IF NOT public.has_permission(p_permission, NULL) THEN
    RAISE EXCEPTION 'APPOINT_NO_PERMISSION' USING ERRCODE = '42501';
  END IF;
  v_actor_level := public._admin_level_uid(p_actor);
  IF public._admin_level_rank(p_target_level) >= public._admin_level_rank(v_actor_level)
     OR public._admin_level_rank(p_target_level) = 0 THEN
    RAISE EXCEPTION 'APPOINT_NOT_BELOW' USING ERRCODE = 'P0001';
  END IF;
  IF NOT public._region_in_scope(p_actor, p_region) THEN
    RAISE EXCEPTION 'APPOINT_OUTSIDE_REGION' USING ERRCODE = 'P0001';
  END IF;
  PERFORM public.write_audit('ADMIN_APPOINTED', 'users', coalesce(p_target::text, ''),
    jsonb_build_object('actor', p_actor::text, 'target', p_target::text,
                       'level', p_target_level, 'region', p_region::text,
                       'by', 'admin', 'actor_level', v_actor_level));
END
$f$;
$ddl$;
  v_anchor text := $q$'actor', p_actor::text, 'old_role', v_target_role,
                       'new_role', p_new_role, 'reason', p_reason));$q$;
  v_repl text := $q$'actor', p_actor::text, 'new_role', p_new_role,
                       'reason', p_reason));$q$;
BEGIN
  -- ── 1. the gate writes its row again ──────────────────────────────────────
  SELECT pg_get_functiondef(p.oid) INTO v_def
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     AND p.proname = '_assert_may_appoint'
     AND pg_get_function_identity_arguments(p.oid) = 'p_actor uuid, p_target uuid, p_target_level text, p_region uuid, p_permission text';

  IF v_def IS NULL THEN
    RAISE EXCEPTION 'ROLLBACK_1305_GATE_ABSENT: public._assert_may_appoint(uuid, uuid, text, uuid, text) does not exist';
  END IF;

  IF position('ADMIN_APPOINTED' in v_def) = 0 THEN
    EXECUTE v_ddl;
  END IF;

  -- ── 2. old_role comes back out of the role-change payload ────────────────
  SELECT pg_get_functiondef(p.oid) INTO v_def
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     AND p.proname = '_admin_exec_role'
     AND pg_get_function_identity_arguments(p.oid) = 'p_actor uuid, p_admin_id uuid, p_new_role text, p_reason text';

  IF v_def IS NULL THEN
    RAISE EXCEPTION 'ROLLBACK_1305_EXEC_ROLE_ABSENT: public._admin_exec_role(uuid, uuid, text, text) does not exist';
  END IF;

  IF position('old_role' in v_def) > 0 THEN
    IF position(v_anchor in v_def) = 0 THEN
      RAISE EXCEPTION 'ROLLBACK_1305_EXEC_ROLE_UNRECOGNISED: old_role is present but not in the shape 1305 wrote';
    END IF;
    -- The whole payload line comes back, not just the key: removing the key alone
    -- leaves the line breaks where the forward patch put them, so the forward
    -- anchor no longer matches and re-applying 1305 aborts. A rollback that leaves
    -- the migration unable to run again is not an inverse.
    EXECUTE replace(v_def, v_anchor, v_repl);
  END IF;

  -- ── postcheck ────────────────────────────────────────────────────────────
  SELECT pg_get_functiondef(p.oid) INTO v_def
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     AND p.proname = '_assert_may_appoint'
     AND pg_get_function_identity_arguments(p.oid) = 'p_actor uuid, p_target uuid, p_target_level text, p_region uuid, p_permission text';
  IF position('ADMIN_APPOINTED' in v_def) = 0 THEN
    RAISE EXCEPTION 'ROLLBACK_1305_INCOMPLETE: the gate still writes no ADMIN_APPOINTED row';
  END IF;

  SELECT pg_get_functiondef(p.oid) INTO v_def
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     AND p.proname = '_admin_exec_role'
     AND pg_get_function_identity_arguments(p.oid) = 'p_actor uuid, p_admin_id uuid, p_new_role text, p_reason text';
  IF position('old_role' in v_def) <> 0 THEN
    RAISE EXCEPTION 'ROLLBACK_1305_INCOMPLETE: old_role is still in the role-change payload';
  END IF;
END
$rb$;

-- ── 3. the two-argument role-change pair comes back ──────────────────────────
-- Both bodies are restored as text, not rebuilt by surgery.
--
-- The earlier draft of this section said `_legacy_admin_set_user_role(uuid,text)`
-- had "no stored text to restore" because 534 created it by renaming, and it
-- rebuilt the function from the live three-argument body with the reason replaced
-- by NULL. That was wrong. 534:137 renamed the two-argument `admin_set_user_role`,
-- and the body it renamed is `000_baseline.sql:4487`, which is in the repository.
-- The rebuild also made this rollback depend on `_admin_exec_role`'s
-- four-argument signature surviving, and it put back a body that was not the one
-- 1305 replaced. Both functions are now restored verbatim from the files that
-- wrote them: `admin_set_user_role(uuid,text)` from 534:139-153 including its
-- REVOKE and GRANT, and `_legacy_admin_set_user_role(uuid,text)` from
-- 000_baseline.sql:4487 with the name 534 gave it and nothing else changed.
--
-- Where the audit row comes from after this: the restored baseline body ends in
-- `PERFORM public._admin_exec_role(auth.uid(), p_user_id, p_role, NULL)`, so the
-- row is `_admin_exec_role`'s (000_baseline.sql:1153) with a NULL reason, exactly
-- as it was before 1305. This rollback restores the pre-1305 two-argument text; a
-- migration above 1305 that redefines the three-argument body is not carried into
-- it, which is what rolling 1305 back means.
DO $rb2$
DECLARE
  v_body text;
  v_expect text;
BEGIN
  IF to_regprocedure('public._legacy_admin_set_user_role(uuid,text)') IS NULL THEN
    IF to_regprocedure('public._legacy_admin_set_user_role(uuid,text,text)') IS NULL THEN
      RAISE EXCEPTION 'ROLLBACK_1305_LEGACY_ABSENT: neither form of public._legacy_admin_set_user_role exists';
    END IF;
    EXECUTE $f$
CREATE OR REPLACE FUNCTION public._legacy_admin_set_user_role(p_user_id uuid, p_role text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF p_user_id = auth.uid() THEN
    RAISE EXCEPTION 'Cannot change your own role';
  END IF;
  IF p_role NOT IN ('customer','merchant','driver','admin','owner','provider','delivery') THEN
    RAISE EXCEPTION 'Invalid role';
  END IF;
  IF p_role = 'owner' AND NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'Only the owner can grant the owner role';
  END IF;
  IF p_role = 'admin'
     AND NOT EXISTS (
       SELECT 1 FROM public.admin_management
       WHERE admin_id = p_user_id AND is_active
     ) THEN
    RAISE EXCEPTION 'Use create_admin_account to create admins';
  END IF;
  -- managing an admin (or demoting one) requires supervision unless owner
  IF NOT public._is_owner_uid(auth.uid())
     AND (EXISTS (SELECT 1 FROM public.admin_management WHERE admin_id = p_user_id)
          OR p_role IN ('admin','owner'))
     AND NOT public.is_supervisor_of(auth.uid(), p_user_id) THEN
    RAISE EXCEPTION 'Not authorized for this user';
  END IF;

  PERFORM public._admin_exec_role(auth.uid(), p_user_id, p_role, NULL);
END;
$function$;
    $f$;
    REVOKE ALL ON FUNCTION public._legacy_admin_set_user_role(uuid, text) FROM PUBLIC, anon, authenticated;
  END IF;

  IF to_regprocedure('public.admin_set_user_role(uuid,text)') IS NULL THEN
    EXECUTE $f$
CREATE FUNCTION public.admin_set_user_role(p_user_id uuid, p_role text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'forbidden: owner only' USING ERRCODE = '42501';
  END IF;
  PERFORM public._legacy_admin_set_user_role(p_user_id => p_user_id, p_role => p_role);
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_set_user_role(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_user_role(uuid, text) TO authenticated, service_role;
    $f$;
  END IF;

  IF to_regprocedure('public.admin_set_user_role(uuid,text,text)') IS NOT NULL THEN
    DROP FUNCTION public.admin_set_user_role(uuid, text, text);
  END IF;
  IF to_regprocedure('public._legacy_admin_set_user_role(uuid,text,text)') IS NOT NULL THEN
    DROP FUNCTION public._legacy_admin_set_user_role(uuid, text, text);
  END IF;

  IF to_regprocedure('public.admin_set_user_role(uuid,text)') IS NULL
     OR to_regprocedure('public._legacy_admin_set_user_role(uuid,text)') IS NULL THEN
    RAISE EXCEPTION 'ROLLBACK_1305_INCOMPLETE: the two-argument role-change pair is not back';
  END IF;

  -- The bodies are compared, not probed for substrings. `prosrc` is the text
  -- between the dollar tags, so the comparison does not depend on how the catalog
  -- renders a definition, and it catches a third body that carries the owner check
  -- and something extra - which two substring checks cannot. Both checks sit after
  -- the creation branches, so they run whether the function was rebuilt or was
  -- already there.
  SELECT prosrc INTO v_body
    FROM pg_proc WHERE oid = 'public.admin_set_user_role(uuid,text)'::regprocedure;
  v_expect := $x$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'forbidden: owner only' USING ERRCODE = '42501';
  END IF;
  PERFORM public._legacy_admin_set_user_role(p_user_id => p_user_id, p_role => p_role);
END;
$x$;
  IF regexp_replace(v_body, '\s+', ' ', 'g') IS DISTINCT FROM regexp_replace(v_expect, '\s+', ' ', 'g') THEN
    RAISE EXCEPTION 'ROLLBACK_1305_WRONG_BODY: admin_set_user_role is not 534:139-153. It reads: %', v_body;
  END IF;

  SELECT prosrc INTO v_body
    FROM pg_proc WHERE oid = 'public._legacy_admin_set_user_role(uuid,text)'::regprocedure;
  v_expect := $x$
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF p_user_id = auth.uid() THEN
    RAISE EXCEPTION 'Cannot change your own role';
  END IF;
  IF p_role NOT IN ('customer','merchant','driver','admin','owner','provider','delivery') THEN
    RAISE EXCEPTION 'Invalid role';
  END IF;
  IF p_role = 'owner' AND NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'Only the owner can grant the owner role';
  END IF;
  IF p_role = 'admin'
     AND NOT EXISTS (
       SELECT 1 FROM public.admin_management
       WHERE admin_id = p_user_id AND is_active
     ) THEN
    RAISE EXCEPTION 'Use create_admin_account to create admins';
  END IF;
  -- managing an admin (or demoting one) requires supervision unless owner
  IF NOT public._is_owner_uid(auth.uid())
     AND (EXISTS (SELECT 1 FROM public.admin_management WHERE admin_id = p_user_id)
          OR p_role IN ('admin','owner'))
     AND NOT public.is_supervisor_of(auth.uid(), p_user_id) THEN
    RAISE EXCEPTION 'Not authorized for this user';
  END IF;

  PERFORM public._admin_exec_role(auth.uid(), p_user_id, p_role, NULL);
END;
$x$;
  IF regexp_replace(v_body, '\s+', ' ', 'g') IS DISTINCT FROM regexp_replace(v_expect, '\s+', ' ', 'g') THEN
    RAISE EXCEPTION 'ROLLBACK_1305_WRONG_BODY: _legacy_admin_set_user_role is not the body 534 renamed. It reads: %', v_body;
  END IF;
END
$rb2$;
