-- 1006: the merchant's insurance ledger says whether a refund it paid out has
--       reached the customer.
--
-- Gap (7 Dec review, on the merchant side of #999). `refund_payout` is a debit from
-- the merchant's insurance balance. 977 made that debit record what is owed as a
-- pending obligation instead of pretending the customer had been paid, and 1003
-- records the cash handover. The ledger row still carried nothing but a kind, so the
-- merchant's screen labelled every one of them "Refund to a customer" - a label that
-- asserts a payment that may not have happened. That is the same defect as a pending
-- refund request shown as money owed, on the other side of the counter.
--
-- The row now carries `payment_state`: owed (a pending obligation), paid (approved,
-- or settled in cash), withdrawn (the platform withdrew the obligation), or unknown
-- (no obligation row exists, which is a row written before 977). The label is the
-- client's job; the fact belongs in this response, because a merchant cannot read
-- refund_requests under RLS and a client that inferred it would be a second place
-- deciding what is owed.
--
-- DEPENDS ON: 749 (merchant_insurance_ledger), 853 (this function), 457
--   (refund_requests), 1005 (the cancelled status this reads).
-- ROLLBACK: supabase/rollback/1006_insurance_ledger_payment_state_rollback.sql
--   Restores 853's body exactly as 853 writes it.
-- Re-runnable.

DO $a0$
BEGIN
  IF to_regclass('public.merchant_insurance_ledger') IS NULL THEN
    RAISE EXCEPTION '1006 A0: merchant_insurance_ledger is missing; 749 must land first';
  END IF;
  IF to_regclass('public.refund_requests') IS NULL THEN
    RAISE EXCEPTION '1006 A0: refund_requests is missing; 457 must land first';
  END IF;
  IF to_regprocedure('public.merchant_insurance_overview(uuid)') IS NULL THEN
    RAISE EXCEPTION '1006 A0: merchant_insurance_overview is missing; 853 must land first';
  END IF;
END
$a0$;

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
    SELECT jsonb_build_object('kind', l.kind, 'amount', l.amount, 'balance_after', l.balance_after,
      'order_id', l.order_id, 'reason', l.reason, 'created_at', l.created_at,
      -- 1006: a refund_payout debit leaves the merchant's insurance before the
      -- customer is paid. 977 records what is owed as a pending obligation and 1003
      -- records the cash handover, so the row can say which of the two it is. A
      -- merchant reading "refund to a customer" on an unpaid refund is reading a
      -- label that claims a payment that has not happened.
      'payment_state', CASE WHEN l.kind <> 'refund_payout' THEN NULL ELSE
        COALESCE((SELECT CASE
                            WHEN r.status = 'pending' THEN 'owed'
                            WHEN r.status IN ('approved','settled_cash') THEN 'paid'
                            WHEN r.status = 'cancelled' THEN 'withdrawn'
                          END
                    FROM public.refund_requests r
                   WHERE r.order_id = l.order_id
                   ORDER BY (r.status = 'settled_cash') DESC,
                            (r.status = 'approved') DESC,
                            r.created_at DESC
                   LIMIT 1), 'unknown') END) AS x
      FROM public.merchant_insurance_ledger l
     WHERE l.merchant_id = v_m ORDER BY l.created_at DESC, l.id DESC LIMIT 40) s;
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

DO $post$
BEGIN
  IF has_function_privilege('anon', 'public.merchant_insurance_overview(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION '1006 postcheck: anon can read a merchant''s insurance';
  END IF;
  RAISE NOTICE '1006 postcheck: an insurance refund row says whether the customer was paid';
END
$post$;
