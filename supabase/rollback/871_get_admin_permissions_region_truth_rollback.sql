-- 871 rollback: restore the 651 get_admin_permissions and the 847
-- admin_effective_permissions bodies verbatim.
--
-- This returns the display to "an active admin holds the default matrix even
-- with no region assignment", which is the state 871 was written to correct.
-- Apply only to undo 871; it grants and revokes nothing.
--
-- NO top-level BEGIN/COMMIT: the applier owns the transaction.

DO $a0$
BEGIN
  IF to_regprocedure('public.get_admin_permissions(uuid)') IS NULL
     OR to_regprocedure('public.admin_effective_permissions(uuid)') IS NULL THEN
    RAISE EXCEPTION '871 rollback aborted: functions missing';
  END IF;
  IF position('871' in pg_get_functiondef('public.get_admin_permissions(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '871 rollback aborted: get_admin_permissions is not the 871 body';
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
  v_default text[];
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

  IF public._is_owner_uid(p_admin_id) THEN
    v_effective := v_all;
  ELSIF public._is_active_admin_uid(p_admin_id) THEN
    v_effective := v_default_set || v_grants;
  ELSE
    v_effective := v_grants;
  END IF;

  SELECT array_agg(DISTINCT x) INTO v_effective FROM unnest(v_effective) x;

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
