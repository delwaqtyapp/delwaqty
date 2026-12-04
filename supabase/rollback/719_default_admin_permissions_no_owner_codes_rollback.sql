-- 719 rollback: restore the 651 default template (22 codes, including the
-- five owner-only ones) (R4-06). No top-level BEGIN/COMMIT here (the
-- applier wraps the batch).

DO $a0$
BEGIN
  IF to_regprocedure('public._default_admin_permissions()') IS NULL THEN
    RAISE EXCEPTION 'A0: _default_admin_permissions missing';
  END IF;
  IF position('ADMIN_ASSIGN' in pg_get_functiondef('public._default_admin_permissions()'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '719 rollback: an owner-only code is already in the template - nothing to roll back';
  END IF;
END $a0$;

CREATE OR REPLACE FUNCTION public._default_admin_permissions()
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
$function$;
REVOKE ALL ON FUNCTION public._default_admin_permissions() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._default_admin_permissions() TO authenticated, service_role;

DO $post$
BEGIN
  IF position('ADMIN_ASSIGN' in pg_get_functiondef('public._default_admin_permissions()'::regprocedure)) = 0
     OR position('ADMIN_SUSPEND' in pg_get_functiondef('public._default_admin_permissions()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '719 rollback: the 651 template was not restored';
  END IF;
END $post$;
