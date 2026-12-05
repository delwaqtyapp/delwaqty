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
  -- A restore that did not match would leave this live body calling helpers the
  -- tail of this file drops. Re-read and refuse instead of printing success.
  v_def := pg_get_functiondef(to_regprocedure('public.has_permission(text,uuid,uuid)'));
  IF position('876' in v_def) > 0
     OR position('_admin_role_permissions_for' in v_def) > 0
     OR position('admin_permission_denials' in v_def) > 0 THEN
    RAISE EXCEPTION '876 rollback refused: has_permission still carries the 876 body after the restore, so nothing was dropped';
  END IF;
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
  v_def := pg_get_functiondef(to_regprocedure('public.get_admin_permissions(uuid)'));
  IF position('876' in v_def) > 0
     OR position('_admin_role_permissions_for' in v_def) > 0
     OR position('admin_permission_denials' in v_def) > 0 THEN
    RAISE EXCEPTION '876 rollback refused: get_admin_permissions still carries the 876 body after the restore, so nothing was dropped';
  END IF;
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

-- The drops run inside one block, after a check, for the same reason as 875's:
-- a raise does not stop the next statement when a rollback file runs without
-- ON_ERROR_STOP, so a check that only raises would still let the DROP lines
-- execute and break whatever it complained about.
DO $r876_tail$
DECLARE
  v_left text;
BEGIN
  SELECT string_agg(p.oid::regprocedure::text, ', ' ORDER BY p.oid::regprocedure::text)
    INTO v_left
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     AND p.prokind = 'f'
     AND p.proname NOT IN ('_level_default_permissions', '_admin_role_level',
                           '_admin_role_permissions_for', '_admin_grant_lifts_denial',
                           'owner_assign_admin_role', 'owner_revoke_admin_role',
                           'owner_deny_admin_permission', 'owner_lift_admin_permission_denial')
     AND pg_get_functiondef(p.oid) ~ '(_level_default_permissions|_admin_role_level|_admin_role_permissions_for)[[:space:]]*\(';
  IF v_left IS NOT NULL THEN
    RAISE EXCEPTION '876 rollback refused: these functions still call the role helpers, so nothing was dropped: %', v_left;
  END IF;

  EXECUTE 'DROP FUNCTION IF EXISTS public.owner_lift_admin_permission_denial(uuid, text, text)';
  EXECUTE 'DROP FUNCTION IF EXISTS public.owner_deny_admin_permission(uuid, text, text)';
  EXECUTE 'DROP FUNCTION IF EXISTS public.owner_revoke_admin_role(uuid, text, text)';
  EXECUTE 'DROP FUNCTION IF EXISTS public.owner_assign_admin_role(uuid, text, text)';
  EXECUTE 'DROP FUNCTION IF EXISTS public._admin_role_permissions_for(uuid)';
  EXECUTE 'DROP FUNCTION IF EXISTS public._admin_role_level(text)';
  EXECUTE 'DROP TABLE IF EXISTS public.admin_permission_denials';
  EXECUTE 'DROP TABLE IF EXISTS public.admin_role_assignments';
  EXECUTE $q$DELETE FROM public.admin_roles
             WHERE role_key IN ('governorate_admin', 'center_admin', 'village_admin', 'general_admin')$q$;
  EXECUTE 'ALTER TABLE public.admin_permission_grants DROP COLUMN IF EXISTS role_key';
  EXECUTE 'DROP FUNCTION IF EXISTS public._level_default_permissions(text)';
END $r876_tail$;
