-- 719: the default permission template must not promise owner-only codes
-- (R4-06).
--
-- The default template (_default_admin_permissions, 651) hands every active
-- admin 22 codes, including five admin-management codes - ADMIN_ASSIGN,
-- ADMIN_ROLE_ASSIGN, ADMIN_REGION_ASSIGN, ADMIN_SUPERVISOR_ASSIGN,
-- ADMIN_SUSPEND - that can never work for any non-owner admin: migration
-- 534 wrapped all fourteen admin-management functions in a hard owner-only
-- gate, and no wrapper consults those codes (ADM-002). So the permission
-- matrix showed every admin as holding powers that always answer
-- "forbidden: owner only".
--
-- Fix: remove the five codes from the default template. They stay valid
-- codes (the vocabulary is unchanged), and an explicit grant still counts
-- in has_permission - this only stops the system from granting them to
-- every admin by default. The owner is unaffected (owner passes every
-- check before the defaults are consulted). Real delegation of these codes
-- is ADM-002's prepared fix (migration 683): once the wrappers consult the
-- codes, an admin will need an explicit grant to manage other admins -
-- which is exactly what removing them from the defaults prepares.
--
-- Method: CREATE OR REPLACE on _default_admin_permissions only (same
-- signature, so grants are preserved). A0 refuses unless the live body is
-- the 651 body carrying the five codes. Rollback:
-- supabase/rollback/719_default_admin_permissions_no_owner_codes_rollback.sql
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $a0$
BEGIN
  IF to_regprocedure('public._default_admin_permissions()') IS NULL THEN
    RAISE EXCEPTION 'A0: _default_admin_permissions missing';
  END IF;
  IF position('ADMIN_ASSIGN' in pg_get_functiondef('public._default_admin_permissions()'::regprocedure)) = 0
     OR position('ADMIN_ROLE_ASSIGN' in pg_get_functiondef('public._default_admin_permissions()'::regprocedure)) = 0
     OR position('ADMIN_REGION_ASSIGN' in pg_get_functiondef('public._default_admin_permissions()'::regprocedure)) = 0
     OR position('ADMIN_SUPERVISOR_ASSIGN' in pg_get_functiondef('public._default_admin_permissions()'::regprocedure)) = 0
     OR position('ADMIN_SUSPEND' in pg_get_functiondef('public._default_admin_permissions()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION 'A0: _default_admin_permissions is not the 651 body (a code is already gone) - reconcile drift first';
  END IF;
  IF position('MEMBER_VIEW' in pg_get_functiondef('public._default_admin_permissions()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION 'A0: _default_admin_permissions lost MEMBER_VIEW - pre-image changed';
  END IF;
END $a0$;

CREATE OR REPLACE FUNCTION public._default_admin_permissions()
 RETURNS text[]
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT ARRAY[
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
  IF position('ADMIN_ASSIGN' in pg_get_functiondef('public._default_admin_permissions()'::regprocedure)) > 0
     OR position('ADMIN_ROLE_ASSIGN' in pg_get_functiondef('public._default_admin_permissions()'::regprocedure)) > 0
     OR position('ADMIN_REGION_ASSIGN' in pg_get_functiondef('public._default_admin_permissions()'::regprocedure)) > 0
     OR position('ADMIN_SUPERVISOR_ASSIGN' in pg_get_functiondef('public._default_admin_permissions()'::regprocedure)) > 0
     OR position('ADMIN_SUSPEND' in pg_get_functiondef('public._default_admin_permissions()'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '719: an owner-only code is still in the default template';
  END IF;
  IF position('MEMBER_VIEW' in pg_get_functiondef('public._default_admin_permissions()'::regprocedure)) = 0
     OR position('AUDIT_LOG_VIEW' in pg_get_functiondef('public._default_admin_permissions()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '719: a real default code was lost';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public._default_admin_permissions()', 'EXECUTE') THEN
    RAISE EXCEPTION '719: authenticated lost EXECUTE on _default_admin_permissions';
  END IF;
END $post$;
