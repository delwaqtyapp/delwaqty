-- Rollback for 876: remove the multi-role tables, the denial table and the
-- trigger, restore the two patched bodies to their 875 state, and drop the four
-- level roles.
--
-- What this does NOT undo: any row already written to admin_permission_grants
-- by a future functional role stays as a plain grant once role_key is dropped.
-- Level roles write no grants, so nothing of 876's own doing is left behind.

DROP TRIGGER IF EXISTS admin_permission_grants_lift_denial ON public.admin_permission_grants;
DROP FUNCTION IF EXISTS public._admin_grant_lifts_denial();

-- has_permission: remove the denial block and the role arm.
DO $r876_has_permission$
DECLARE
  v_def text;
  v_deny constant text := $D$  -- 876: an explicit denial takes the code away, whatever would have given it.
  -- It is checked before the grant so that a broken invariant fails closed. /* 876 */
  IF EXISTS (SELECT 1 FROM public.admin_permission_denials d
              WHERE d.admin_id = v_actor AND d.permission = p_permission) THEN
    RETURN false;
  END IF;

  -- Explicit grant check$D$;
  v_arm constant text := $R$  -- 876: his level's set, plus the set of every level role he holds. /* 876r */
  v_default_in_scope := p_permission = ANY (public._default_admin_permissions_for(v_actor))
                        OR p_permission = ANY (public._admin_role_permissions_for(v_actor));$R$;
  v_arm_orig constant text := $O$  v_default_in_scope := p_permission = ANY (public._default_admin_permissions_for(v_actor));$O$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.has_permission(text,uuid,uuid)'));
  v_def := replace(v_def, v_deny, '  -- Explicit grant check');
  v_def := replace(v_def, v_arm, v_arm_orig);
  EXECUTE v_def;
END $r876_has_permission$;

-- get_admin_permissions: remove the three insertions.
DO $r876_get_admin_permissions$
DECLARE
  v_def text;
  v_set constant text := $R$  -- 876: his level's set plus every level role he holds. /* 876r */
  v_default_set text[] := public._default_admin_permissions_for(p_admin_id)
                          || public._admin_role_permissions_for(p_admin_id);$R$;
  v_set_orig constant text := $O$  v_default_set text[] := public._default_admin_permissions_for(p_admin_id);$O$;
  v_sub constant text := $S$  -- 876: an explicit denial takes a code away from this admin, whatever gave it. /* 876 */
  v_effective := ARRAY(
    SELECT e FROM unnest(COALESCE(v_effective, ARRAY[]::text[])) e
     WHERE e <> ALL (SELECT d.permission FROM public.admin_permission_denials d
                      WHERE d.admin_id = p_admin_id));$S$;
  v_denied constant text := $N$,
    'denied', to_jsonb(ARRAY(
      SELECT d.permission FROM public.admin_permission_denials d
       WHERE d.admin_id = p_admin_id ORDER BY d.permission))$N$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.get_admin_permissions(uuid)'));
  v_def := replace(v_def, v_set, v_set_orig);
  v_def := replace(v_def, v_sub, '');
  v_def := replace(v_def, v_denied, '');
  EXECUTE v_def;
END $r876_get_admin_permissions$;

-- _default_admin_permissions_for: back to holding its own arrays (the 875 body).
CREATE OR REPLACE FUNCTION public._default_admin_permissions_for(p_uid uuid)
 RETURNS text[]
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
  SELECT CASE
    WHEN public._admin_level_uid(p_uid) IN ('country', 'owner') THEN ARRAY[
      'MEMBER_VIEW', 'MEMBER_VIEW_LOCATION', 'MEMBER_VIEW_CHAT_HISTORY',
      'MEMBER_VIEW_COMPLAINTS', 'MEMBER_VIEW_TIMELINE', 'MEMBER_MODERATE',
      'MEMBER_WARN', 'MEMBER_RESTRICT',
      'EMERGENCY_VIEW', 'OFFER_CREATE', 'OFFER_REVIEW',
      'ORDER_VIEW', 'MERCHANT_VIEW', 'DRIVER_VIEW', 'ANALYTICS_VIEW', 'AUDIT_LOG_VIEW'
    ]::text[]
    WHEN public._admin_level_uid(p_uid) = 'governorate' THEN ARRAY[
      'MEMBER_VIEW', 'MEMBER_VIEW_COMPLAINTS', 'MEMBER_VIEW_TIMELINE', 'MEMBER_MODERATE',
      'MEMBER_WARN', 'MEMBER_RESTRICT',
      'EMERGENCY_VIEW', 'OFFER_REVIEW',
      'ORDER_VIEW', 'MERCHANT_VIEW', 'DRIVER_VIEW', 'ANALYTICS_VIEW', 'AUDIT_LOG_VIEW'
    ]::text[]
    WHEN public._admin_level_uid(p_uid) = 'center' THEN ARRAY[
      'MEMBER_VIEW', 'MEMBER_VIEW_COMPLAINTS', 'MEMBER_VIEW_TIMELINE',
      'MEMBER_MODERATE', 'MEMBER_WARN', 'MEMBER_RESTRICT',
      'OFFER_REVIEW', 'ORDER_VIEW', 'MERCHANT_VIEW', 'DRIVER_VIEW'
    ]::text[]
    WHEN public._admin_level_uid(p_uid) = 'village' THEN ARRAY['ORDER_VIEW']::text[]
    ELSE ARRAY[]::text[]
  END;
$f$;
REVOKE ALL ON FUNCTION public._default_admin_permissions_for(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._default_admin_permissions_for(uuid) TO service_role;

DROP FUNCTION IF EXISTS public.owner_lift_admin_permission_denial(uuid, text, text);
DROP FUNCTION IF EXISTS public.owner_deny_admin_permission(uuid, text, text);
DROP FUNCTION IF EXISTS public.owner_revoke_admin_role(uuid, text, text);
DROP FUNCTION IF EXISTS public.owner_assign_admin_role(uuid, text, text);
DROP FUNCTION IF EXISTS public._admin_role_permissions_for(uuid);
DROP FUNCTION IF EXISTS public._admin_role_level(text);

DROP TABLE IF EXISTS public.admin_permission_denials;
DROP TABLE IF EXISTS public.admin_role_assignments;

DELETE FROM public.admin_roles
 WHERE role_key IN ('governorate_admin', 'center_admin', 'village_admin', 'general_admin');

ALTER TABLE public.admin_permission_grants DROP COLUMN IF EXISTS role_key;

DROP FUNCTION IF EXISTS public._level_default_permissions(text);
