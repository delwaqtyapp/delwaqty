-- 1121: the insurance refund is a payout, and a payout settles an obligation.
--
-- WHAT WAS WRONG. admin_settle_customer_refund_from_merchant_insurance debits
-- the merchant's insurance balance and writes a merchant_insurance_ledger row,
-- then flipped orders.payment_status to 'refunded'. It never credited the
-- customer and never wrote a refund_requests row. So the money left the
-- merchant, the order said the customer had been refunded, and nothing in the
-- database said the customer was owed anything. The next reviewer looking at
-- that order had nothing to look at, and a second payout had nothing to stop it.
--
-- WHAT IT DOES NOW. It debits the merchant's insurance balance, then records what
-- is OWED as a PENDING refund_requests row carrying the shortfall - the payout
-- minus whatever the customer has already been credited for that order. It does
-- not approve anything: approved means the customer was paid, and the cash
-- settlement (1003) is what closes the row with a reference and a timestamp. The
-- customer is notified in the same statement.
--
-- It never touches a request the customer filed: one live row per order is the
-- table's own rule, so when one exists this refuses before any money leaves the
-- balance, naming the row and its status (OBLIGATION_ALREADY_OPEN for a pending
-- one, REFUND_ALREADY_SETTLED for an approved one). If the order is already
-- credited in full it refuses with ALREADY_CREDITED before debiting.
--
-- The ledger's own idempotency guard, the amount cap at the order total, the
-- paid-order check and the region-scoped permission check are all unchanged.
--
-- payment_status is NOT flipped here. The money left the merchant, but the
-- customer has not been paid yet, so the order still says 'paid' until the cash
-- settlement records the handover.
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
-- ROLLBACK: supabase/rollback/1121_insurance_payout_settles_obligation_rollback.sql
--   restores 749's body exactly as 749_settlement_fix.sql writes it. That body is
--   the one on every database at 749 or later, which includes production at 877:
--   no migration after 749 has replaced this function. Running it reopens the
--   hole this file closes - a status flip with no obligation row - so it is a
--   bad-deploy escape, not a state to stay in.
--
-- The pgTAP test in supabase/tests/1121_insurance_payout_settles_obligation_test.sql
-- has never been executed: there is no Postgres server on the machine this was
-- written on, only the client. CI is its first run.

CREATE OR REPLACE FUNCTION public.admin_settle_customer_refund_from_merchant_insurance(p_order_id uuid, p_amount numeric, p_reason text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE o public.orders%ROWTYPE; a public.merchant_insurance_accounts%ROWTYPE; v_prev numeric;
  v_req_id uuid; v_req_status text; v_already numeric; v_owed numeric;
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
  -- 1121 review: this payout never touches a request the CUSTOMER filed. Their
  -- words about why they asked stay their words, and their row's status is not
  -- this function's to move. One live row per order is the rule the table already
  -- enforces (refund_requests_one_live_per_order), so when one is there this
  -- refuses and names it before a pound leaves the insurance balance.
  SELECT r.id, r.status INTO v_req_id, v_req_status
    FROM public.refund_requests r
   WHERE r.order_id = p_order_id AND r.status IN ('pending','approved')
   ORDER BY (r.status = 'pending') DESC, r.created_at
   LIMIT 1;
  IF v_req_id IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false,
      'code', CASE WHEN v_req_status = 'approved'
                   THEN 'REFUND_ALREADY_SETTLED' ELSE 'OBLIGATION_ALREADY_OPEN' END,
      'refund_request_id', v_req_id, 'status', v_req_status,
      'message', CASE WHEN v_req_status = 'approved'
        THEN 'This order already has an approved refund; paying it again from insurance would pay the customer twice.'
        ELSE 'This order already has a live refund request. Settle that request - in cash with a reference - instead of opening a second one.' END);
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
  -- 1121 review: the payout records what is now OWED, and nothing more. It does not
  -- write 'approved' - approved means the customer was paid, and admin_review_refund
  -- pairs approval with a credit in the same statement. An approved row with no
  -- payment behind it would be a lie in the one place a customer can read it.
  -- The row this writes is PENDING: the cash settlement closes it with a reference
  -- and a timestamp, and only then is it approved.
  --
  -- The amount is the SHORTFALL, not the payout: what the customer has already
  -- been credited for this order comes off the top, so a partial earlier credit is
  -- not paid twice.
  SELECT coalesce(sum(t.amount), 0) INTO v_already
    FROM public.wallet_transactions t
    JOIN public.wallets w ON w.id = t.wallet_id
   WHERE w.user_id = o.user_id AND t.type = 'credit'
     AND t.reference_type = 'refund' AND t.reference_id = p_order_id;
  v_owed := round(p_amount - v_already, 2);
  IF v_owed <= 0 THEN
    -- Everything was already credited: there is nothing left to owe, and paying
    -- it out of insurance would be the double payment this change exists to stop.
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_CREDITED',
      'already_credited', v_already, 'amount', round(p_amount, 2));
  END IF;

  INSERT INTO public.refund_requests
    (order_id, user_id, amount, reason_code, details, status)
  VALUES (p_order_id, o.user_id, v_owed, 'other',
          left('Insurance payout from the merchant balance: '
               || public._749_clean_text(p_reason)
               || ' (paid out ' || round(p_amount, 2)::text || ')', 500),
          'pending')
  RETURNING id INTO v_req_id;

  -- The customer is told what is owed and that it comes in cash, the same way the
  -- refund review tells them the outcome of a request.
  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (o.user_id, 'مبلغ مستحق ليك',
          'اتسجل ليك استرداد ' || v_owed::text || ' ج.م على الطلب، وهيتصرف ليك نقدًا.',
          'order',
          jsonb_build_object('order_id', p_order_id, 'refund_request_id', v_req_id,
                             'status', 'pending', 'amount', v_owed),
          true);

  RETURN jsonb_build_object('ok', true, 'refunded', false, 'owed', v_owed,
                            'paid_out', round(p_amount, 2),
                            'already_credited', v_already,
                            'refund_request_id', v_req_id,
                            'refund_request_status', 'pending');
END;
$function$;
