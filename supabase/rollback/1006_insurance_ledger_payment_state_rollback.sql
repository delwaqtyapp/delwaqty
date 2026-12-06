-- 1006 rollback: the insurance ledger row goes back to carrying no payment state.
--
-- Written for a database at 1006 with 853 applied. Restores 853's body exactly as
-- 853 writes it, so the merchant's screen falls back to the neutral label. Nothing
-- else in 1006 touched the schema.
-- Re-runnable.

DO $guard$
BEGIN
  IF to_regprocedure('public.merchant_insurance_overview(uuid)') IS NULL THEN
    RAISE EXCEPTION '1006 rollback: merchant_insurance_overview is missing; there is nothing here to undo';
  END IF;
END
$guard$;

CREATE OR REPLACE FUNCTION public.merchant_insurance_overview(p_merchant_id uuid DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_m uuid; v_en boolean; v_b numeric; v_min numeric; v_grace integer;
  v_ledger jsonb; v_top jsonb; v_wd jsonb; v_set jsonb;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  -- Own shop only. The owner may read any shop (support), nobody else may.
  IF p_merchant_id IS NULL THEN
    SELECT id INTO v_m FROM public.merchants WHERE owner_user_id = auth.uid() ORDER BY created_at LIMIT 1;
  ELSE
    SELECT id INTO v_m FROM public.merchants
     WHERE id = p_merchant_id AND (owner_user_id = auth.uid() OR public._is_owner_uid(auth.uid()));
  END IF;
  IF v_m IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_MERCHANT'); END IF;
  v_en := public._insurance_enabled();
  SELECT COALESCE(balance, 0) INTO v_b FROM public.merchant_insurance_accounts WHERE merchant_id = v_m;
  v_b := COALESCE(v_b, 0);
  SELECT merchant_insurance_minimum INTO v_min FROM public.insurance_settings WHERE id = 1;
  v_grace := public._resolve_grace_hours('merchant', v_m, public._merchant_region(v_m));
  SELECT COALESCE(jsonb_agg(x ORDER BY x->>'created_at' DESC), '[]'::jsonb) INTO v_ledger FROM (
    SELECT jsonb_build_object('kind', kind, 'amount', amount, 'balance_after', balance_after,
      'order_id', order_id, 'reason', reason, 'created_at', created_at) AS x
      FROM public.merchant_insurance_ledger WHERE merchant_id = v_m ORDER BY created_at DESC, id DESC LIMIT 40) s;
  SELECT COALESCE(jsonb_agg(x ORDER BY x->>'created_at' DESC), '[]'::jsonb) INTO v_top FROM (
    SELECT jsonb_build_object('id', id, 'amount', amount, 'status', status, 'reference', reference,
      'review_reason', review_reason, 'created_at', created_at) AS x
      FROM public.merchant_insurance_topups WHERE merchant_id = v_m ORDER BY created_at DESC LIMIT 20) s;
  SELECT COALESCE(jsonb_agg(x ORDER BY x->>'created_at' DESC), '[]'::jsonb) INTO v_wd FROM (
    SELECT jsonb_build_object('id', id, 'amount', amount, 'status', status, 'paid_at', paid_at,
      'recharge_grace_ends_at', recharge_grace_ends_at, 'created_at', created_at) AS x
      FROM public.merchant_insurance_withdrawals WHERE merchant_id = v_m ORDER BY created_at DESC LIMIT 20) s;
  SELECT COALESCE(jsonb_agg(x ORDER BY x->>'created_at' DESC), '[]'::jsonb) INTO v_set FROM (
    SELECT jsonb_build_object('id', id, 'amount', amount, 'status', status, 'requested_at', requested_at,
      'requested_time', requested_time, 'payout_account_number', payout_account_number,
      'edit_deadline', edit_deadline, 'promised_transfer_window', promised_transfer_window,
      'postponement_reason', postponement_reason, 'created_at', created_at) AS x
      FROM public.settlement_requests WHERE requester_id = v_m AND requester_type = 'merchant'
     ORDER BY created_at DESC LIMIT 10) s;
  RETURN jsonb_build_object('ok', true, 'merchant_id', v_m, 'enabled', v_en,
    'visible', v_en OR v_b > 0,
    'balance', v_b, 'minimum', COALESCE(v_min, 200),
    'suggested', public._merchant_insurance_suggestion(v_m),
    'below_minimum', v_b < COALESCE(v_min, 200), 'nudge_hours', v_grace,
    'withdrawal_suspended', public._merchant_insurance_withdrawal_suspended(v_m),
    'ledger', v_ledger, 'topups', v_top, 'withdrawals', v_wd, 'settlements', v_set);
END;
$function$;
REVOKE ALL ON FUNCTION public.merchant_insurance_overview(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_insurance_overview(uuid) TO authenticated;
