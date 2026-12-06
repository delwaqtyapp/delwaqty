-- Rollback for 884: put the flat list back exactly as 651 wrote it, with the
-- same grants - including 651's explicit REVOKE from PUBLIC and anon. A restore
-- that only grants leaves the default PUBLIC execute in place, so anon could
-- call the list 651 deliberately closed. Nothing reads the function, so this
-- restores a function and no behaviour.
--
-- UNDO ORDER: undo 884 first, then 876, then 875. 875's rollback puts the callers
-- of this function back, so it must run while this function exists; 876's
-- rollback removes the ladder this file refuses to restore without (below).
-- 875's rollback carries the matching guard: it refuses while this function is
-- missing, which is what makes the order enforced rather than remembered.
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
  EXECUTE $ddl3$REVOKE ALL ON FUNCTION public._default_admin_permissions() FROM PUBLIC, anon;$ddl3$;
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
  -- The restore has to put 651's boundary back, not just the function: PUBLIC
  -- execute is the default for a new function, and anon inherits it. The role
  -- exists on Supabase; the guard keeps the postcheck from failing for the wrong
  -- reason on a database that has no anon role at all.
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon')
     AND has_function_privilege('anon', 'public._default_admin_permissions()', 'EXECUTE') THEN
    RAISE EXCEPTION 'r884 postcheck: anon can execute the restored list, which 651 closed';
  END IF;
END $r884$;
