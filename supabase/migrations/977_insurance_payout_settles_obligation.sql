-- 977: the insurance refund is a payout, and a payout settles an obligation.
--
-- WHAT WAS WRONG. admin_settle_customer_refund_from_merchant_insurance debits
-- the merchant's insurance balance and writes a merchant_insurance_ledger row,
-- then flipped orders.payment_status to 'refunded'. It never credited the
-- customer and never wrote a refund_requests row. So the money left the
-- merchant, the order said the customer had been refunded, and nothing in the
-- database said the customer was owed anything. The next reviewer looking at
-- that order had nothing to look at, and a second payout had nothing to stop it.
--
-- WHAT IT DOES NOW. A payout settles the obligation for that order, or records
-- one and settles it in the same transaction. If the order already has an
-- approved refund it answers REFUND_ALREADY_SETTLED before any pound leaves the
-- insurance balance. The ledger's own idempotency guard, the amount cap at the
-- order total, the paid-order check and the region-scoped permission check are
-- all unchanged.
--
-- WHAT IT DELIBERATELY DOES NOT DO. It does not touch wallets: no _wallet_credit
-- call, no wallet_transactions row. The payout is from the merchant's insurance
-- balance, and crediting the customer's wallet as well would pay twice. It also
-- does not set refund_requests.obligation_kind - that column arrives with the
-- cancel-refund change, which owns the marker for obligations the cancel path
-- files. A row this function writes is already approved and is never reviewed
-- again, so it needs no marker.
--
-- INDEPENDENCE. This migration depends on nothing newer than 749 and 457: it
-- replaces one function and writes refund_requests, which 457 created. It can
-- land before or after the cancel-refund change without either one breaking.
--
-- DEPENDS ON: 749 (the function, _insurance_enabled, _749_clean_text,
--   _749_order_merchant_region), 457 (refund_requests).
-- ROLLBACK: supabase/rollback/977_insurance_payout_settles_obligation_rollback.sql
--   restores 749's body exactly as 749_settlement_fix.sql writes it. That body is
--   the one on every database at 749 or later, which includes production at 877:
--   no migration after 749 has replaced this function. Running it reopens the
--   hole this file closes - a status flip with no obligation row - so it is a
--   bad-deploy escape, not a state to stay in.
--
-- The pgTAP test in supabase/tests/977_insurance_payout_settles_obligation_test.sql
-- has never been executed: there is no Postgres server on the machine this was
-- written on, only the client. CI is its first run.

CREATE OR REPLACE FUNCTION public.admin_settle_customer_refund_from_merchant_insurance(p_order_id uuid, p_amount numeric, p_reason text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE o public.orders%ROWTYPE; a public.merchant_insurance_accounts%ROWTYPE; v_prev numeric; v_req_id uuid;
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
  -- 977: an order whose refund is already approved is settled. Refuse before a
  -- pound leaves the insurance balance, and before the paid check can answer for
  -- it - a settled order is 'refunded', so ORDER_NOT_PAID would hide the reason.
  IF EXISTS (SELECT 1 FROM public.refund_requests r
              WHERE r.order_id = p_order_id AND r.status = 'approved') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REFUND_ALREADY_SETTLED');
  END IF;
  -- 749 review fix (second pass): only a PAID order can be refunded. Debiting
  -- the merchant's insurance for a refund that never happened is a quiet loss
  -- with no row the merchant can see, so this refuses outright rather than
  -- debiting and merely skipping the status flip.
  IF o.payment_status IS DISTINCT FROM 'paid' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ORDER_NOT_PAID', 'payment_status', o.payment_status);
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
  -- 977: a payout with no obligation behind it is how the next reviewer pays the
  -- customer twice. So the payout settles the obligation that already exists for
  -- this order, or records one and settles it in the same transaction: the status
  -- flip below can never happen without a row behind it.
  SELECT r.id INTO v_req_id
    FROM public.refund_requests r
   WHERE r.order_id = p_order_id AND r.status = 'pending'
   ORDER BY r.created_at
   LIMIT 1;
  IF v_req_id IS NULL THEN
    INSERT INTO public.refund_requests
      (order_id, user_id, amount, reason_code, details)
    VALUES (p_order_id, o.user_id, round(p_amount, 2), 'other',
            left('Insurance payout: ' || public._749_clean_text(p_reason), 500))
    RETURNING id INTO v_req_id;
  END IF;
  UPDATE public.refund_requests
     SET status = 'approved',
         approved_amount = round(p_amount, 2),
         review_note = left('Paid from the merchant insurance balance: ' || public._749_clean_text(p_reason), 500),
         reviewed_by = auth.uid(),
         reviewed_at = now()
   WHERE id = v_req_id;
  -- The status flip stays conditional as belt and braces (749 review fix): only
  -- an order that is PAID becomes 'refunded', and now only after the obligation
  -- row above exists.
  UPDATE public.orders SET payment_status = 'refunded' WHERE id = p_order_id AND payment_status = 'paid';
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT m.owner_user_id, 'تم خصم استرداد من فلوس التأمين',
         'اتخصم ' || round(p_amount, 2)::text || ' جنيه من فلوس تأمين المحل — استرداد عميل.',
         'insurance_refund', jsonb_build_object('order_id', p_order_id, 'amount', p_amount), 'normal', true
    FROM public.merchants m WHERE m.id = o.merchant_id;
  RETURN jsonb_build_object('ok', true, 'refunded', round(p_amount, 2),
                            'refund_request_id', v_req_id);
END;
$function$;
