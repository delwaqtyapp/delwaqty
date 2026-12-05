-- 847: the seeded admin_roles rows stop claiming authority they never had, and
-- admin_effective_permissions reports what has_permission really grants.
--
-- WHY. admin_roles.default_permissions (11 seeded rows, legacy vocabulary such as
-- USER_VIEW, ORDER_ASSIGN, DISPATCH_MANUAL) is read by nothing that decides access:
-- has_permission goes owner, vocabulary, active admin, region scope, target admin,
-- explicit grant, default matrix (_default_admin_permissions). Most of those codes
-- are not in _valid_permission() at all. admin_effective_permissions nevertheless
-- returned that list as 'role_permissions', so any caller was told an admin held
-- authority nobody holds. The client does not call it today (the matrix page reads
-- get_permission_matrix(), which is honest), but the next caller would be lied to.
--
-- WHAT.
--   1. admin_roles gets display_only boolean NOT NULL DEFAULT true; every existing
--      row is display-only, and the table and column say so in their comments.
--   2. admin_effective_permissions keeps its guard (the subject or an active admin)
--      and its keys 'role', 'granted', 'regions'. 'role_permissions' now means what
--      the role really confers, which is the platform default list for an active
--      non-owner admin (none otherwise). New keys: 'effective' (same rule as
--      get_admin_permissions: owner: null with is_owner true; active admin: default
--      list + explicit grants; otherwise explicit grants only), 'is_owner',
--      'role_is_label_only'.
--
-- WHO CAN REACH IT, BEFORE AND AFTER. Nobody gains or loses access. No grant,
-- policy or has_permission body changes; CREATE OR REPLACE keeps the function's
-- existing grants (authenticated, service_role, postgres; PUBLIC revoked). The
-- function returns different data to the same callers.
--
-- NOT CHANGED, on purpose: get_admin_permissions lists the default matrix for an
-- active admin who has no region assignment, while has_permission denies that
-- admin. That mismatch is real and is reported separately; it is not part of 847.

DO $a0$
BEGIN
  IF to_regclass('public.admin_roles') IS NULL
     OR to_regprocedure('public.admin_effective_permissions(uuid)') IS NULL
     OR to_regprocedure('public._default_admin_permissions()') IS NULL
     OR to_regprocedure('public._is_active_admin_uid(uuid)') IS NULL
     OR to_regprocedure('public._is_owner_uid(uuid)') IS NULL THEN
    RAISE EXCEPTION '847 aborted: required objects missing';
  END IF;
  IF position('restricted to the subject or an active admin'
              in pg_get_functiondef('public.admin_effective_permissions(uuid)'::regprocedure)) = 0
     AND position('847' in pg_get_functiondef('public.admin_effective_permissions(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '847 aborted: admin_effective_permissions is neither the 413 body nor the 847 body';
  END IF;
END
$a0$;

ALTER TABLE public.admin_roles
  ADD COLUMN IF NOT EXISTS display_only boolean NOT NULL DEFAULT true;
COMMENT ON TABLE public.admin_roles IS
  '847: labels only. Nothing that decides access reads this table; authority is has_permission (default matrix + explicit grants + region scope).';
COMMENT ON COLUMN public.admin_roles.default_permissions IS
  '847: display only, legacy vocabulary, not read by has_permission. Do not use as a source of authority.';
COMMENT ON COLUMN public.admin_roles.display_only IS
  '847: true on every row. A role confers nothing by itself.';

CREATE OR REPLACE FUNCTION public.admin_effective_permissions(p_admin_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_owner boolean;
  v_active boolean;
  v_default text[] := public._default_admin_permissions();
  v_grants text[];
  v_effective text[];
BEGIN
  -- 413 guard, unchanged: the subject or an active admin.
  IF auth.uid() IS DISTINCT FROM p_admin_id AND NOT public.is_admin() THEN
    RAISE EXCEPTION 'admin_effective_permissions is restricted to the subject or an active admin';
  END IF;
  v_owner := public._is_owner_uid(p_admin_id);
  v_active := public._is_active_admin_uid(p_admin_id);
  SELECT COALESCE(array_agg(DISTINCT permission ORDER BY permission), ARRAY[]::text[])
    INTO v_grants
    FROM public.admin_permission_grants WHERE admin_id = p_admin_id;
  IF v_owner THEN
    v_effective := NULL;
  ELSIF v_active THEN
    SELECT COALESCE(array_agg(DISTINCT x ORDER BY x), ARRAY[]::text[])
      INTO v_effective FROM unnest(v_default || v_grants) x;
  ELSE
    v_effective := v_grants;
  END IF;
  RETURN jsonb_build_object(
    'role', (SELECT role_key FROM public.users WHERE id = p_admin_id),
    'role_is_label_only', true,
    'is_owner', v_owner,
    -- 847: what a role really confers is the platform default, not the legacy
    -- admin_roles list.
    'role_permissions', to_jsonb(CASE WHEN v_active AND NOT v_owner THEN v_default ELSE ARRAY[]::text[] END),
    'granted', to_jsonb(v_grants),
    'effective', CASE WHEN v_owner THEN 'null'::jsonb ELSE to_jsonb(v_effective) END,
    'regions',
      (SELECT COALESCE(jsonb_agg(DISTINCT region_id), '[]'::jsonb)
         FROM public.admin_region_assignments WHERE admin_id = p_admin_id)
  );
END;
$function$;
