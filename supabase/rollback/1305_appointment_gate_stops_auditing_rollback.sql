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
-- `admin_assign_region_by_id` without `_admin_exec_region` in its body, it added
-- an ADMIN_REGION_CHANGED row so that a region assignment would not go
-- unrecorded once the gate stopped writing. This rollback leaves that row in
-- place: removing a correct audit row is worse than keeping an extra one, and
-- after 1303 that function takes the other branch anyway. Say so in the PR
-- rather than letting the diff look incomplete.
--
-- Does not touch the four ADMIN_APPOINTED rows production already holds. They
-- are what the code did; see the migration header.
--
-- Order against 885's rollback: run this one FIRST. 885's rollback recreates
-- `admin_set_user_role(uuid,text)` from its stored text, which would leave this
-- file with two forms of the wrapper and a null-reason path back in place.
--
-- Idempotent: each block checks for the state it produces first.

BEGIN;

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
  v_anchor text := $q$'old_role', v_target_role,$q$;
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
    EXECUTE replace(v_def, v_anchor, '');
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
-- Restores `admin_set_user_role(uuid,text)` and `_legacy_admin_set_user_role(
-- uuid,text)` as 885 left them, and drops the three-argument forms. The legacy
-- body is rebuilt from the live three-argument definition with the reason taken
-- back out, so the checks inside it stay whatever they are now.
DO $rb2$
DECLARE
  v_def text;
  v_a1 text := $q$FUNCTION public._legacy_admin_set_user_role(p_user_id uuid, p_role text, p_reason text)$q$;
  v_a2 text := $q$  PERFORM public._admin_exec_role(auth.uid(), p_user_id, p_role, p_reason);$q$;
  n int;
BEGIN
  IF to_regprocedure('public._legacy_admin_set_user_role(uuid,text)') IS NULL THEN
    IF to_regprocedure('public._legacy_admin_set_user_role(uuid,text,text)') IS NULL THEN
      RAISE EXCEPTION 'ROLLBACK_1305_LEGACY_ABSENT: neither form of public._legacy_admin_set_user_role exists';
    END IF;
    v_def := pg_get_functiondef('public._legacy_admin_set_user_role(uuid,text,text)'::regprocedure);

    n := (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1);
    IF n <> 1 THEN
      RAISE EXCEPTION 'ROLLBACK_1305_LEGACY_UNRECOGNISED: the three-argument signature appears % times (expected 1)', n;
    END IF;
    v_def := replace(v_def, v_a1, $r$FUNCTION public._legacy_admin_set_user_role(p_user_id uuid, p_role text)$r$);

    n := (length(v_def) - length(replace(v_def, v_a2, ''))) / length(v_a2);
    IF n <> 1 THEN
      RAISE EXCEPTION 'ROLLBACK_1305_LEGACY_UNRECOGNISED: the reason call appears % times (expected 1)', n;
    END IF;
    v_def := replace(v_def, v_a2, $r$  PERFORM public._admin_exec_role(auth.uid(), p_user_id, p_role, NULL);$r$);

    EXECUTE v_def;
    REVOKE ALL ON FUNCTION public._legacy_admin_set_user_role(uuid, text) FROM PUBLIC, anon, authenticated;
  END IF;

  IF to_regprocedure('public.admin_set_user_role(uuid,text)') IS NULL THEN
    EXECUTE $f$
      CREATE FUNCTION public.admin_set_user_role(p_user_id uuid, p_role text)
       RETURNS void
       LANGUAGE plpgsql
       SECURITY DEFINER
       SET search_path TO 'public', 'pg_temp'
      AS $body$
      BEGIN
        IF auth.uid() IS NULL THEN
          RAISE EXCEPTION 'APPOINT_NO_PERMISSION' USING ERRCODE = '42501';
        END IF;
        PERFORM public._assert_may_appoint(auth.uid(), p_user_id,
          public._admin_level_uid(p_user_id),
          (SELECT a.region_id FROM public.admin_region_assignments a
            WHERE a.admin_id = p_user_id ORDER BY a.region_id LIMIT 1),
          'ADMIN_ROLE_ASSIGN');
        PERFORM public._legacy_admin_set_user_role(p_user_id => p_user_id, p_role => p_role);
      END;
      $body$;
    $f$;
    REVOKE ALL ON FUNCTION public.admin_set_user_role(uuid, text) FROM PUBLIC, anon;
    GRANT EXECUTE ON FUNCTION public.admin_set_user_role(uuid, text) TO authenticated, service_role;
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
END
$rb2$;

COMMIT;
