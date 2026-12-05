-- Rollback for 766: the vocabulary goes back to the 477 list, the matrix back to
-- the 651 shape, and the alias machinery is dropped.
--
-- Not reversible: the backfill that rewrote stored legacy codes in
-- admin_permission_grants, admin_appointment_grants and admin_roles.permissions.
-- Those rows keep their canonical names (ORDER_DISPATCH instead of
-- DISPATCH_MANUAL and so on). Under the restored vocabulary those canonical
-- names are valid, so nothing breaks; only the legacy spelling is gone.
-- assign_order_manual goes back to passing 'DISPATCH_MANUAL', which
-- _valid_permission does not accept, so that path refuses every admin again:
-- that is what the pre-766 state was.
--
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $r766$
DECLARE
  v_oid oid := to_regprocedure('public.assign_order_manual(uuid,uuid,uuid,text)');
  v_def text;
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '766 rollback aborted: assign_order_manual(uuid,uuid,uuid,text) is missing';
  END IF;
  v_def := pg_get_functiondef(v_oid);
  IF position('''ORDER_DISPATCH''' in v_def) > 0 THEN
    EXECUTE replace(v_def, '''ORDER_DISPATCH''', '''DISPATCH_MANUAL''');
  END IF;
END
$r766$;

CREATE OR REPLACE FUNCTION public._valid_permission(p_permission text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT p_permission IN (
    'ADMIN_CREATE', 'ADMIN_ASSIGN', 'ADMIN_ROLE_ASSIGN', 'ADMIN_REGION_ASSIGN',
    'ADMIN_SUPERVISOR_ASSIGN', 'ADMIN_SUSPEND',
    'MEMBER_VIEW', 'MEMBER_VIEW_LOCATION', 'MEMBER_VIEW_CHAT_HISTORY',
    'MEMBER_VIEW_COMPLAINTS', 'MEMBER_VIEW_TIMELINE', 'MEMBER_VIEW_DOCUMENTS',
    'MEMBER_MODERATE', 'MEMBER_WARN', 'MEMBER_RESTRICT', 'MEMBER_SUSPEND',
    'MEMBER_BAN', 'MEMBER_DELETE',
    'EMERGENCY_VIEW', 'EMERGENCY_AUDIO',
    'OFFER_CREATE', 'OFFER_REVIEW', 'OFFER_APPROVE', 'OFFER_PUBLISH',
    'PLATFORM_REVENUE',
    'FINANCIAL_VIEW', 'FINANCIAL_SETTLEMENT_APPROVE', 'FINANCIAL_TOPUP_APPROVE',
    'FINANCIAL_WALLET_MANAGE', 'FINANCIAL_COLLECT',
    'ORDER_VIEW', 'ORDER_MANAGE', 'ORDER_DISPATCH', 'ORDER_CANCEL',
    'MERCHANT_VIEW', 'MERCHANT_APPROVE', 'MERCHANT_SUSPEND', 'MERCHANT_EDIT',
    'DRIVER_VIEW', 'DRIVER_APPROVE', 'DRIVER_VERIFY', 'DRIVER_SUSPEND',
    'ESCALATION_VIEW', 'ESCALATION_RESOLVE',
    'SETTINGS_VIEW', 'SETTINGS_EDIT',
    'AUDIT_LOG_VIEW', 'ANALYTICS_VIEW',
    'VERIFICATION_GRANT'
  );
$function$;

CREATE OR REPLACE FUNCTION public.get_permission_matrix()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_all text[];
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'Not authorized' USING ERRCODE = '42501';
  END IF;
  SELECT array_agg(c ORDER BY c) INTO v_all
    FROM unnest(ARRAY[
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
    ]) c
   WHERE public._valid_permission(c);
  RETURN jsonb_build_object(
    'all', to_jsonb(v_all),
    'defaults', to_jsonb(public._default_admin_permissions()),
    'owner_only', to_jsonb(ARRAY(
      SELECT c FROM unnest(v_all) c WHERE NOT public._delegable_permission(c) ORDER BY c))
  );
END;
$function$;

DROP TRIGGER IF EXISTS zz766_canonical_permission ON public.admin_permission_grants;
DROP TRIGGER IF EXISTS zz766_canonical_permission ON public.admin_appointment_grants;
DROP FUNCTION IF EXISTS public._canonicalize_permission();
DROP FUNCTION IF EXISTS public._canonical_permission(text);

-- 766 G redefined get_admin_permissions so the owner's set comes from the
-- shared vocabulary. Back to the 651 body, with its own list, before that
-- function goes away.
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

DROP FUNCTION IF EXISTS public._permission_vocabulary();
