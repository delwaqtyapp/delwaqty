-- Rollback for 884: put the flat list back exactly as 651 wrote it, with the
-- same grants. Nothing reads it, so this restores a function and no behaviour.
--
-- The restore runs inside the same block as the checks around it: a raise on its
-- own does not stop the next statement when the file runs without ON_ERROR_STOP,
-- so the guard, the restore and the re-read are one statement, and the re-read
-- proves the list is back with its 22 codes and its grants.

DO $r884$
DECLARE v_def text; n int;
BEGIN
  IF to_regprocedure('public._default_admin_permissions()') IS NOT NULL THEN
    RAISE EXCEPTION 'r884: the flat list is already present, nothing to undo';
  END IF;
  IF to_regprocedure('public._level_default_permissions(text)') IS NULL THEN
    RAISE EXCEPTION 'r884: the ladder is missing, refusing to restore the flat list on its own';
  END IF;
  EXECUTE $ddl$CREATE OR REPLACE FUNCTION public._default_admin_permissions()
 RETURNS text[]
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT ARRAY[
    'ADMIN_ASSIGN', 'ADMIN_ROLE_ASSIGN',
    'ADMIN_REGION_ASSIGN', 'ADMIN_SUPERVISOR_ASSIGN', 'ADMIN_SUSPEND',
    'MEMBER_VIEW', 'MEMBER_VIEW_LOCATION', 'MEMBER_VIEW_CHAT_HISTORY',
    'MEMBER_VIEW_COMPLAINTS', 'MEMBER_VIEW_TIMELINE', 'MEMBER_MODERATE',
    'MEMBER_WARN', 'MEMBER_RESTRICT', 'MEMBER_SUSPEND',
    'EMERGENCY_VIEW', 'OFFER_CREATE', 'OFFER_REVIEW',
    'ORDER_VIEW', 'MERCHANT_VIEW', 'DRIVER_VIEW',
    'ANALYTICS_VIEW', 'AUDIT_LOG_VIEW'
  ]::text[];
$function$;$ddl$;
  EXECUTE $ddl2$GRANT EXECUTE ON FUNCTION public._default_admin_permissions() TO authenticated, service_role;$ddl2$;
  IF to_regprocedure('public._default_admin_permissions()') IS NULL THEN
    RAISE EXCEPTION 'r884 postcheck: the restore did not create the function';
  END IF;
  v_def := pg_get_functiondef('public._default_admin_permissions()'::regprocedure);
  IF position('ADMIN_ASSIGN' in v_def) = 0 OR position('AUDIT_LOG_VIEW' in v_def) = 0 THEN
    RAISE EXCEPTION 'r884 postcheck: the restored body is not the 651 list';
  END IF;
  SELECT array_length(public._default_admin_permissions(), 1) INTO n;
  IF n <> 22 THEN
    RAISE EXCEPTION 'r884 postcheck: expected the 22-code list, got %', n;
  END IF;
  IF NOT has_function_privilege('authenticated', 'public._default_admin_permissions()', 'EXECUTE') THEN
    RAISE EXCEPTION 'r884 postcheck: authenticated cannot execute the restored list';
  END IF;
END $r884$;
