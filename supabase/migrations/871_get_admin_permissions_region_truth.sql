-- 871: get_admin_permissions must not show authority that has_permission refuses.
--
-- WHY. 651 returns `_default_admin_permissions() || grants` for every active
-- admin. has_permission denies every code to an active admin who holds no
-- admin_region_assignments row (651:76-81, "Unassigned admins have no regional
-- footprint: with a NULL region there is nothing to scope-check against, so
-- deny"), and denies every code to an inactive admin at the active-admin gate.
-- So the client was told an unassigned admin holds 22 codes he cannot exercise,
-- which is the same class of lie 847 fixed on the matrix page: a display that
-- claims authority the server refuses.
--
-- WHAT.
--   1. get_admin_permissions: the effective list is
--        owner            -> the full vocabulary
--        active + assigned -> default matrix + explicit grants
--        otherwise         -> empty
--      'grants' still reports the raw grant rows, because it is what was
--      granted, not what can be exercised.
--   2. admin_effective_permissions: 'effective' and 'role_permissions' follow
--      the same rule, so 847's two functions cannot disagree again. 847 said
--      "role_permissions is the platform default for an active non-owner admin";
--      an unassigned admin is now the empty list, because the default list is
--      exactly what he cannot reach.
--   3. An empty effective list is now '[]', never SQL NULL. 651 aggregated
--      DISTINCT over an empty array, which returns NULL, so an inactive admin
--      with no grants was reported as "effective": null rather than [].
--
-- WHO CAN REACH IT, BEFORE AND AFTER. Nobody gains or loses access. No grant,
-- policy, has_permission body or vocabulary changes; CREATE OR REPLACE keeps
-- each function's existing ACLs (authenticated and service_role, PUBLIC
-- revoked). Only the reported lists change, and only for an admin who can
-- reach nothing: an unassigned active admin and an inactive admin.
--
-- NOT CHANGED, on purpose: the owner still gets the full vocabulary with
-- 'effective' null in admin_effective_permissions (847's contract), and a
-- subordinate admin who holds a region is reported exactly as before.
--
-- NO top-level BEGIN/COMMIT: the applier owns the transaction.

DO $a0$
BEGIN
  IF to_regprocedure('public.get_admin_permissions(uuid)') IS NULL
     OR to_regprocedure('public.admin_effective_permissions(uuid)') IS NULL
     OR to_regprocedure('public._default_admin_permissions()') IS NULL
     OR to_regprocedure('public.has_permission(text,uuid,uuid)') IS NULL THEN
    RAISE EXCEPTION '871 aborted: required objects missing';
  END IF;
  -- 651 shape, and not already 871.
  IF position($s$'effective', to_jsonb(v_effective)$s$
              in pg_get_functiondef('public.get_admin_permissions(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '871 aborted: get_admin_permissions is not the 651 body';
  END IF;
  IF position('871' in pg_get_functiondef('public.get_admin_permissions(uuid)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '871 aborted: get_admin_permissions is already the 871 body';
  END IF;
  -- 847 shape (the 413 body had no effective key at all).
  IF position('role_is_label_only'
              in pg_get_functiondef('public.admin_effective_permissions(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '871 aborted: admin_effective_permissions is not the 847 body';
  END IF;
  IF position('871' in pg_get_functiondef('public.admin_effective_permissions(uuid)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '871 aborted: admin_effective_permissions is already the 871 body';
  END IF;
END
$a0$;

CREATE OR REPLACE FUNCTION public.get_admin_permissions(p_admin_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_grants text[];
  v_effective text[];
  v_all text[] := ARRAY[
    'ADMIN_CREATE','ADMIN_ASSIGN','ADMIN_ROLE_ASSIGN','ADMIN_REGION_ASSIGN',
    'ADMIN_SUPERVISOR_ASSIGN','ADMIN_SUSPEND',
    'MEMBER_VIEW','MEMBER_VIEW_LOCATION','MEMBER_VIEW_CHAT_HISTORY',
    'MEMBER_VIEW_COMPLAINTS','MEMBER_VIEW_TIMELINE','MEMBER_VIEW_DOCUMENTS',
    'MEMBER_MODERATE','MEMBER_WARN','MEMBER_RESTRICT','MEMBER_SUSPEND',
    'MEMBER_BAN','MEMBER_DELETE',
    'EMERGENCY_VIEW','EMERGENCY_AUDIO',
    'OFFER_CREATE','OFFER_REVIEW','OFFER_APPROVE','OFFER_PUBLISH',
    'PLATFORM_REVENUE',
    'FINANCIAL_VIEW','FINANCIAL_SETTLEMENT_APPROVE','FINANCIAL_TOPUP_APPROVE',
    'FINANCIAL_WALLET_MANAGE','FINANCIAL_COLLECT',
    'ORDER_VIEW','ORDER_MANAGE','ORDER_DISPATCH','ORDER_CANCEL',
    'MERCHANT_VIEW','MERCHANT_APPROVE','MERCHANT_SUSPEND','MERCHANT_EDIT',
    'DRIVER_VIEW','DRIVER_APPROVE','DRIVER_VERIFY','DRIVER_SUSPEND',
    'ESCALATION_VIEW','ESCALATION_RESOLVE',
    'SETTINGS_VIEW','SETTINGS_EDIT',
    'AUDIT_LOG_VIEW','ANALYTICS_VIEW','VERIFICATION_GRANT'
  ];
  v_default_set text[] := public._default_admin_permissions();
  v_assigned boolean;
BEGIN
  IF v_actor IS NULL THEN
    RETURN jsonb_build_object('authorized', false, 'grants', '[]'::jsonb, 'effective', '[]'::jsonb);
  END IF;
  IF NOT (public._is_owner_uid(v_actor)
          OR v_actor = p_admin_id
          OR public.is_supervisor_of(v_actor, p_admin_id)) THEN
    RETURN jsonb_build_object('authorized', false, 'grants', '[]'::jsonb, 'effective', '[]'::jsonb);
  END IF;

  SELECT COALESCE(array_agg(permission ORDER BY permission), ARRAY[]::text[])
    INTO v_grants
    FROM public.admin_permission_grants
   WHERE admin_id = p_admin_id;

  -- 871: the same gate has_permission applies (651:76-81). No assignment row
  -- means no region, and no region means every code is refused.
  v_assigned := EXISTS (
    SELECT 1 FROM public.admin_region_assignments WHERE admin_id = p_admin_id);

  IF public._is_owner_uid(p_admin_id) THEN
    v_effective := v_all;
  ELSIF public._is_active_admin_uid(p_admin_id) AND v_assigned THEN
    v_effective := v_default_set || v_grants;
  ELSE
    v_effective := ARRAY[]::text[];
  END IF;

  SELECT COALESCE(array_agg(DISTINCT x ORDER BY x), ARRAY[]::text[])
    INTO v_effective FROM unnest(v_effective) x;

  RETURN jsonb_build_object(
    'authorized', true,
    'grants', to_jsonb(v_grants),
    'effective', to_jsonb(v_effective)
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.admin_effective_permissions(p_admin_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_owner boolean;
  v_active boolean;
  v_assigned boolean;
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
  -- 871: an unassigned admin can exercise nothing, so he is not reported as
  -- holding the default matrix either.
  v_assigned := EXISTS (
    SELECT 1 FROM public.admin_region_assignments WHERE admin_id = p_admin_id);
  SELECT COALESCE(array_agg(DISTINCT permission ORDER BY permission), ARRAY[]::text[])
    INTO v_grants
    FROM public.admin_permission_grants WHERE admin_id = p_admin_id;
  IF v_owner THEN
    v_effective := NULL;
  ELSIF v_active AND v_assigned THEN
    SELECT COALESCE(array_agg(DISTINCT x ORDER BY x), ARRAY[]::text[])
      INTO v_effective FROM unnest(v_default || v_grants) x;
  ELSE
    v_effective := ARRAY[]::text[];
  END IF;
  RETURN jsonb_build_object(
    'role', (SELECT role_key FROM public.users WHERE id = p_admin_id),
    'role_is_label_only', true,
    'is_owner', v_owner,
    'role_permissions', to_jsonb(CASE WHEN v_active AND v_assigned AND NOT v_owner
                                      THEN v_default ELSE ARRAY[]::text[] END),
    'granted', to_jsonb(v_grants),
    'effective', CASE WHEN v_owner THEN 'null'::jsonb ELSE to_jsonb(v_effective) END,
    'regions',
      (SELECT COALESCE(jsonb_agg(DISTINCT region_id), '[]'::jsonb)
         FROM public.admin_region_assignments WHERE admin_id = p_admin_id)
  );
END;
$function$;
