-- 761 rollback: restore the platform-only resolvers (R4-02).
-- The pre-image is the definition live on master before 761: both resolvers
-- read ONLY platform_receiving_accounts. Verified against the master
-- baseline (resolve_receiver_for_account lines 16515-16558,
-- resolve_topup_receivers lines 16695-16722); no other 761 change exists.
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $a0$
BEGIN
  IF to_regprocedure('public.resolve_receiver_for_account()') IS NULL THEN
    RAISE EXCEPTION 'A0: resolve_receiver_for_account missing';
  END IF;
  IF to_regprocedure('public.resolve_topup_receivers()') IS NULL THEN
    RAISE EXCEPTION 'A0: resolve_topup_receivers missing';
  END IF;
  IF position('financial_receiving_accounts' in pg_get_functiondef('public.resolve_receiver_for_account()'::regprocedure)) = 0
     OR position('financial_receiving_accounts' in pg_get_functiondef('public.resolve_topup_receivers()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '761 rollback: the fallback is not applied - nothing to roll back';
  END IF;
END $a0$;

CREATE OR REPLACE FUNCTION public.resolve_receiver_for_account()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_region uuid;
  v_wallet jsonb;
  v_platform jsonb;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN NULL;
  END IF;
  SELECT region_id INTO v_region FROM public.user_region_preferences
   WHERE user_id = auth.uid() LIMIT 1;

  SELECT jsonb_build_object(
    'admin_id', w.admin_id, 'region_id', w.region_id,
    'method_type', w.method_type, 'wallet_number', w.wallet_number,
    'account_name', w.account_name, 'provider', w.provider
  ) INTO v_wallet
  FROM public.admin_receiving_wallets w
  WHERE w.is_active
    AND (v_region IS NULL OR w.region_id = v_region)
  ORDER BY w.region_id NULLS LAST
  LIMIT 1;

  IF v_wallet IS NOT NULL THEN
    RETURN jsonb_build_object('source', 'regional_admin', 'receiver', v_wallet,
      'region_id', v_region);
  END IF;

  SELECT jsonb_agg(jsonb_build_object(
    'id', a.id, 'method_type', a.method_type, 'display_name', a.display_name,
    'account_name', a.account_name, 'account_number', a.account_number,
    'wallet_number', a.wallet_number, 'instructions', a.instructions
  )) INTO v_platform
  FROM public.platform_receiving_accounts a
  WHERE a.is_active;

  RETURN jsonb_build_object('source', 'platform', 'receivers', COALESCE(v_platform, '[]'::jsonb),
    'region_id', v_region);
END;
$function$;

CREATE OR REPLACE FUNCTION public.resolve_topup_receivers()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_receivers jsonb;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN NULL;
  END IF;
  SELECT jsonb_agg(jsonb_build_object(
    'id', a.id,
    'method_type', a.method_type,
    'display_name', a.display_name,
    'account_name', a.account_name,
    'account_number', a.account_number,
    'wallet_number', a.wallet_number,
    'instructions', a.instructions
  ) ORDER BY a.method_type, a.display_name)
  INTO v_receivers
  FROM public.platform_receiving_accounts a
  WHERE a.is_active;

  RETURN jsonb_build_object('receivers', COALESCE(v_receivers, '[]'::jsonb));
END;
$function$;

DO $post$
BEGIN
  IF position('financial_receiving_accounts' in pg_get_functiondef('public.resolve_receiver_for_account()'::regprocedure)) > 0
     OR position('financial_receiving_accounts' in pg_get_functiondef('public.resolve_topup_receivers()'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '761 rollback: a resolver still carries the fallback';
  END IF;
END $post$;
