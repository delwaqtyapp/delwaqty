-- 1036_insurance_debit_is_gated_by_its_own_ledger_row_rollback.sql
--
-- Puts back the settle body 1024 installs, to the byte, and nothing else. 1036 adds no object,
-- no index and no grant, so there is nothing to drop: the only thing it changed is the order in
-- which one function moves money against its own ledger row.
--
-- The body below is 1024's, copied from that file's tree text without editing. The pin is what
-- pg_proc reports for it on PostgreSQL 16.2 (2c5fb0d4d39842d4d82f69a840048304 / 6254), the same
-- number 1036's preflight accepts, so applying 1036 again after this rollback is a re-application
-- rather than an abort.
--
-- WHAT GOES RED AGAIN. The harness's case B (supabase/harness/1036_insurance_debit_gating_harness.sh,
-- arm 0): a payout row committed by a session that does not hold the orders row lock makes this
-- body debit without a row of its own, and the merchant's balance moves twice with one ledger row.
-- That is the reason the rollback ships: a rollback nobody can prove reopens the defect is a file
-- that only looks like a safety net.
--
-- ROLLBACK OF THE ROLLBACK: apply 1036 again.

SET lock_timeout = '5s';

CREATE OR REPLACE FUNCTION public.admin_settle_customer_refund_from_merchant_insurance(p_order_id uuid, p_amount numeric, p_reason text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE o public.orders%ROWTYPE; a public.merchant_insurance_accounts%ROWTYPE; v_prev numeric;
        v_remaining numeric;
BEGIN
  -- 557/601 rule: a money decision needs the financial-settlement approve
  -- permission, inside the admin's own region. The owner passes both checks:
  -- _is_country_admin_uid includes him and has_permission returns true for him.
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  -- 749 review fix (security): region-scoped grant, from the merchant account
  -- the money leaves.
  IF public._749_order_merchant_region(p_order_id) IS NULL THEN
    RAISE EXCEPTION 'REGION_UNRESOLVED: the order''s merchant region cannot be resolved and there is no root region to fall back to';
  END IF;
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE', public._749_order_merchant_region(p_order_id)) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF NOT public._insurance_enabled() THEN RETURN jsonb_build_object('ok', true, 'insurance_disabled', true); END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT'); END IF;
  IF char_length(btrim(COALESCE(p_reason, ''))) < 3 THEN RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED'); END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR o.merchant_id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  -- F2 FIX (trio security review, #611): idempotency guard — a second call
  -- for the same order must NOT deduct again. The ledger insert below is
  -- swallowed by ON CONFLICT DO NOTHING, so without this guard the balance
  -- drops twice with no second ledger row. 'refund_payout' is written only
  -- by this RPC, so its presence means this order was already refunded.
  SELECT amount INTO v_prev FROM public.merchant_insurance_ledger
   WHERE order_id = p_order_id AND kind = 'refund_payout' ORDER BY created_at DESC LIMIT 1;
  IF v_prev IS NOT NULL THEN
    RETURN jsonb_build_object('ok', true, 'already', true, 'refunded', -v_prev);
  END IF;
  -- 749 review fix (security): the refund is capped at the ORDER TOTAL. It was
  -- bounded only by the merchant's insurance balance, so an admin could refund
  -- far more than the customer ever paid. orders.total_amount is the order's
  -- own total (subtotal + delivery_fee + tax - discount, NOT NULL).
  IF round(p_amount, 2) > o.total_amount THEN
    RETURN jsonb_build_object('ok', false, 'code', 'AMOUNT_EXCEEDS_ORDER_TOTAL',
      'amount', round(p_amount, 2), 'order_total', o.total_amount);
  END IF;
  -- 749 review fix (second pass): only a PAID order can be refunded. Debiting
  -- the merchant's insurance for a refund that never happened is a quiet loss
  -- with no row the merchant can see, so this refuses outright rather than
  -- debiting and merely skipping the status flip.
  IF o.payment_status IS DISTINCT FROM 'paid' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ORDER_NOT_PAID', 'payment_status', o.payment_status);
  END IF;
  -- 1024: the order total was a bound on this debit on its own, so an approval that already
  -- gave back 30.00 did not stop a 100.00 settle on the same 100.00 invoice: 130.00 out, the
  -- customer holding 30.00, the merchant charged 100.00. The bound is what is LEFT of the
  -- invoice, read here under the order row lock taken above. An amount that fits leaves the
  -- order open; the flip below closes it only when this settle is the last of the invoice.
  v_remaining := public.refundable_remaining(p_order_id);
  IF round(p_amount, 2) > v_remaining THEN
    RETURN jsonb_build_object('ok', false, 'code', 'AMOUNT_EXCEEDS_REFUNDABLE_REMAINING',
      'amount', round(p_amount, 2), 'remaining', v_remaining, 'order_total', o.total_amount,
      'hint', 'This order has ' || v_remaining::text || ' of its ' || o.total_amount::text
              || ' left to refund. Settle what is left, or refuse the rest on the refund itself.');
  END IF;
  SELECT * INTO a FROM public.merchant_insurance_accounts WHERE merchant_id = o.merchant_id FOR UPDATE;
  IF COALESCE(a.balance, 0) < round(p_amount, 2) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INSUFFICIENT_INSURANCE',
      'balance', COALESCE(a.balance, 0), 'shortfall', round(p_amount, 2) - COALESCE(a.balance, 0));
  END IF;
  UPDATE public.merchant_insurance_accounts SET balance = balance - round(p_amount, 2), updated_at = now()
   WHERE merchant_id = o.merchant_id;
  INSERT INTO public.merchant_insurance_ledger (merchant_id, kind, order_id, amount, balance_after, reason, actor_id)
  VALUES (o.merchant_id, 'refund_payout', p_order_id, -round(p_amount, 2), a.balance - round(p_amount, 2),
          'customer refund — ' || public._749_clean_text(p_reason), auth.uid())
  ON CONFLICT (order_id, kind) WHERE order_id IS NOT NULL DO NOTHING;
  -- The status flip stays conditional as belt and braces (749 review fix): only
  -- an order that is PAID and not already refunded becomes 'refunded'. The
  -- ORDER_NOT_PAID guard above is what actually stops an unpaid refund; this
  -- clause keeps the write itself from ever claiming one.
  -- 1024: and only when this settle is the last of the invoice. A settle of 30.00 on a 100.00
  -- invoice used to close the order, and the 70.00 that was still owed could then be refunded by
  -- nobody. refundable_remaining already counts the ledger row written above, so the condition is
  -- that nothing is left of the invoice - not that this amount equals what was left before it.
  UPDATE public.orders SET payment_status = 'refunded'
   WHERE id = p_order_id AND payment_status = 'paid'
     AND public.refundable_remaining(p_order_id) = 0;
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT m.owner_user_id, 'تم خصم استرداد من فلوس التأمين',
         'اتخصم ' || round(p_amount, 2)::text || ' جنيه من فلوس تأمين المحل — استرداد عميل.',
         'insurance_refund', jsonb_build_object('order_id', p_order_id, 'amount', p_amount), 'normal', true
    FROM public.merchants m WHERE m.id = o.merchant_id;
  RETURN jsonb_build_object('ok', true, 'refunded', round(p_amount, 2));
END;
$function$;

-- ── verify: 1024's body is back, to the byte ─────────────────────────────────
DO $verify$
DECLARE
  v_src text;
  v_len integer;
BEGIN
  SELECT prosrc, length(prosrc) INTO v_src, v_len
    FROM pg_proc WHERE oid = to_regprocedure('public.admin_settle_customer_refund_from_merchant_insurance(uuid,numeric,text)');
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1036 rollback: admin_settle_customer_refund_from_merchant_insurance is not installed';
  END IF;
  IF md5(v_src) IS DISTINCT FROM '2c5fb0d4d39842d4d82f69a840048304' OR v_len <> 6254 THEN
    RAISE EXCEPTION '1036 rollback: the restored body is not 1024''s (md5 %, length %; expected 2c5fb0d4d39842d4d82f69a840048304 / 6254)', md5(v_src), v_len;
  END IF;
  IF position('order_fully_refunded' IN lower(v_src)) > 0 THEN
    RAISE EXCEPTION '1036 rollback: ORDER_FULLY_REFUNDED is still in the body, so this is not 1024''s text';
  END IF;
  IF to_regprocedure('public.refundable_remaining(uuid)') IS NULL THEN
    RAISE EXCEPTION '1036 rollback: refundable_remaining is missing - this rollback restores 1036 only, and 1024 is still applied';
  END IF;
END
$verify$;
