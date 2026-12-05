-- 847_admin_roles_display_only_effective_truth_rollback.sql
--
-- Restores the 413 body of admin_effective_permissions (which reports the legacy
-- admin_roles list as role_permissions) and drops the display_only column. No
-- client calls the function, so this is safe with any app build.

SET lock_timeout = '5s';

DO $guard$
BEGIN
  IF position('847' in pg_get_functiondef('public.admin_effective_permissions(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '847 rollback aborted: admin_effective_permissions is not the 847 body';
  END IF;
END $guard$;

CREATE OR REPLACE FUNCTION public.admin_effective_permissions(p_admin_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS DISTINCT FROM p_admin_id AND NOT public.is_admin() THEN
    RAISE EXCEPTION 'admin_effective_permissions is restricted to the subject or an active admin';
  END IF;
  RETURN jsonb_build_object(
    'role', (SELECT role_key FROM users WHERE id = p_admin_id),
    'role_permissions',
      (SELECT COALESCE(r.default_permissions, '[]'::jsonb)
         FROM public.admin_roles r WHERE r.role_key = (SELECT role_key FROM users WHERE id = p_admin_id)),
    'granted',
      (SELECT COALESCE(jsonb_agg(DISTINCT permission), '[]'::jsonb)
         FROM public.admin_permission_grants WHERE admin_id = p_admin_id),
    'regions',
      (SELECT COALESCE(jsonb_agg(DISTINCT region_id), '[]'::jsonb)
         FROM public.admin_region_assignments WHERE admin_id = p_admin_id)
  );
END;
$function$;

COMMENT ON TABLE public.admin_roles IS NULL;
COMMENT ON COLUMN public.admin_roles.default_permissions IS NULL;
ALTER TABLE public.admin_roles DROP COLUMN IF EXISTS display_only;
