-- Rollback for 675: _is_active_admin_uid goes back to the pinned live pre-image,
-- so an admin whose users.account_status is not 'active' counts as an active
-- admin again as long as their admin_management row is active.
--
-- WARNING: after this rollback a restricted, sanctioned, banned or deactivated
-- admin keeps working admin authority on the server, and a suspended member can
-- be promoted into a working admin. That is the pre-675 behaviour, restored
-- deliberately.
--
-- The signature, SECURITY DEFINER flag, search_path and grants are unchanged, so
-- CREATE OR REPLACE is enough. Both directions are pinned: the body being
-- replaced must be the 675 body, and the restored body must hash back to the
-- live pre-image md5 fcc1ed7d21b57dd2d3494c9d545b86ee (length 325). Run as the
-- migration owner (postgres). No top-level BEGIN/COMMIT.

DO $rollback$
DECLARE
  v_oid oid := 'public._is_active_admin_uid(uuid)'::regprocedure;
  v_src text;
  c_675_md5 constant text := 'f9c2dff0658779ce82ac03816ffd6e0e';
  c_pre_md5 constant text := 'fcc1ed7d21b57dd2d3494c9d545b86ee';
  v_old text := $fn$CREATE OR REPLACE FUNCTION public._is_active_admin_uid(p_uid uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $body$
BEGIN
  RETURN EXISTS (
    SELECT 1 FROM public.users u
    WHERE u.id = p_uid
      AND (
        u.role = 'owner'
        OR (
          u.role = 'admin'
          AND EXISTS (
            SELECT 1 FROM public.admin_management m
            WHERE m.admin_id = u.id AND m.is_active
          )
        )
      )
  );
END;
$body$;$fn$;
BEGIN
  IF to_regprocedure('public._is_active_admin_uid(uuid)') IS NULL THEN
    RAISE NOTICE '675 rollback: _is_active_admin_uid is missing; nothing to do';
    RETURN;
  END IF;
  v_src := (SELECT prosrc FROM pg_proc WHERE oid = v_oid);
  IF md5(v_src) = c_pre_md5 THEN
    RAISE NOTICE '675 rollback: already rolled back';
    RETURN;
  END IF;
  IF md5(v_src) <> c_675_md5 THEN
    RAISE EXCEPTION '675 rollback: the installed body (md5 %) is not the 675 body (%); review by hand',
      md5(v_src), c_675_md5;
  END IF;

  EXECUTE v_old;

  v_src := (SELECT prosrc FROM pg_proc WHERE oid = v_oid);
  IF md5(v_src) <> c_pre_md5 OR length(v_src) <> 325 THEN
    RAISE EXCEPTION '675 rollback: the restored body (md5 %, length %) is not the pinned pre-image (% / 325)',
      md5(v_src), length(v_src), c_pre_md5;
  END IF;
  IF position('public.admin_management m' in v_src) = 0
     OR position('u.role = ''owner''' in v_src) = 0 THEN
    RAISE EXCEPTION '675 rollback: the restored body lost a branch';
  END IF;
  IF NOT has_function_privilege('authenticated', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION '675 rollback: authenticated lost EXECUTE on _is_active_admin_uid';
  END IF;
END
$rollback$;
