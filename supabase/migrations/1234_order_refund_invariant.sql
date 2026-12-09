-- 1234_order_refund_invariant.sql
--
-- Renumbered from 1229 at merge: 1230 landed on master first, so 1229 would
-- have sat at or below the registry's high-water and could never have been
-- applied. The "-- 1229:" markers inside the five bodies below are left as
-- they are on purpose. Those comments are part of the installed function text,
-- so editing one would move that body's md5, break the rollback's pins and void
-- the part of the review that was about the bodies. The file is 1234; the bodies
-- say 1229 because that is what they said when they were verified.
--
-- One refund invariant per order.
--
-- THE DEFECT. Four functions credit a refund against an order and each one
-- decides alone whether the money has already been paid, because each uses its
-- own reference key: the settle (1228) and the cancel (601) and the captain's
-- refusal report (849) credit ('refund', order_id); the refund review (601)
-- credits ('refund_request', request_id). Neither door sees the other's money,
-- and every door caps at the order total rather than at what is left of it.
--
--   Double credit. An order of 100, delivered, paid, no request. A partial
--   settle of 40 credits ('refund', order) and leaves the order paid. The
--   customer can still file a refund request, because delivered, paid, inside
--   14 days, under three priors and no request in pending or approved are all
--   still true; the review approves it for the full 100 and credits
--   ('refund_request', request). The customer is 140 up against a 100 order.
--
--   A refund claimed that never happened. _finalize_order_cancel discarded the
--   result of _wallet_credit and marked the order refunded whenever it had been
--   paid, so a prior ('refund', order) credit made the second credit conflict
--   and the order was still marked refunded. 849 read only ok, not duplicate,
--   and returned the amount it meant to credit.
--
-- THE INVARIANT. For any order, the sum of wallet credits that are refunds of
-- that order, through any door, never exceeds what that door may refund, and
-- orders.payment_status becomes 'refunded' only when that sum reaches the
-- door's ceiling: the order total for the settle, the request and the cancel;
-- total - delivery_fee for 849, which deliberately keeps the fee.
--
-- THE HELPER. _order_refund_credited(order_id) sums both keys and is the only
-- place that knows where a refund credit can live. It is SECURITY DEFINER with
-- a pinned search_path so the sum is a property of the function and not of
-- whoever calls it: an invoker-rights sum would depend on the caller's view of
-- refund_requests under RLS, and a caller who sees fewer rows would get a
-- bigger remainder and could refund more than the order allows. It is internal:
-- revoked from PUBLIC and anon, and not granted to authenticated.
--
-- WHAT EACH DOOR DOES NOW. Each computes the remainder and refuses by name
-- rather than capping silently. The settle keeps its ('refund', order_id)
-- duplicate refusal exactly as it was, and gains REFUND_EXCEEDS_ORDER_TOTAL
-- for money another key already credited - a refusal that has never fired
-- before, because until now a second settle was caught by the duplicate guard
-- first. The review gains AMOUNT_EXCEEDS_REMAINING. The customer request
-- refuses above the remainder and refuses outright at zero. The cancel credits
-- the remainder under the key it already uses, and only when no ('refund',
-- order_id) row exists yet. 849 does the same under its fee ceiling and reports
-- what it actually credited.
--
-- WHAT THIS DOES NOT FIX, STATED PLAINLY. A cancel cannot top up a partial
-- refund. The ledger's uniqueness key is per order and not per refund -
-- wallet_transactions_user_type_ref_uniq (558:57) is on (user_id, type,
-- reference_id) - so a second credit row for the same customer and the same
-- order is refused whatever its reference_type says. A customer who is partly
-- settled and then cancels therefore sits at 40 of 100 with the order still
-- paid, and collects the remaining 60 through the refund-request door, which
-- this migration caps at what is left rather than at the total. Two steps, not
-- stranded. The index is not changed: two refunds on one order are already
-- possible through different doors because a ('refund_request', request_id)
-- credit carries the request id, and widening the index would only allow two
-- rows under one reference_id, which nothing needs yet.
--
-- Every body replaced here is pinned by md5 and length first, and the applier
-- refuses on a mismatch, so a body that moved since this file was written stops
-- the migration instead of being silently reverted.
--
-- Rollback: supabase/rollback/1234_order_refund_invariant_rollback.sql.

-- ===================== the helper =====================

CREATE OR REPLACE FUNCTION public._order_refund_credited(p_order_id uuid)
 RETURNS numeric
 LANGUAGE sql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $fn$
  SELECT coalesce(sum(wt.amount), 0)::numeric
    FROM public.wallet_transactions wt
   WHERE wt.type = 'credit'
     AND wt.reference_id IS NOT NULL
     AND (
          (wt.reference_type = 'refund' AND wt.reference_id = p_order_id)
       OR (wt.reference_type = 'refund_request'
           AND wt.reference_id IN (SELECT r.id FROM public.refund_requests r
                                    WHERE r.order_id = p_order_id))
     );
$fn$;

-- Internal only: the five bodies below are the only callers, and every one of
-- them is SECURITY DEFINER. A client role that could call this would learn what
-- an order has been refunded, which no surface asks for.
REVOKE ALL ON FUNCTION public._order_refund_credited(uuid) FROM PUBLIC, anon;

-- ===================== the settle (1228): refuse above what is left of the order =====================

-- The body this file replaces, pinned. A mismatch here means the function moved
-- after this file was written: read the difference and re-pin, do not re-emit.
DO $pin$
DECLARE v_md5 text; v_len integer;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.admin_settle_customer_refund_from_merchant_insurance(uuid,numeric,text)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '0ba845e4742e6a6391996a6e676ad1eb' OR v_len IS DISTINCT FROM 9252 THEN
    RAISE EXCEPTION '1229 pins the admin_settle_customer_refund_from_merchant_insurance body at md5 0ba845e4742e6a6391996a6e676ad1eb length 9252; the installed body is md5 % length %. Read the difference and re-pin before applying.', v_md5, v_len;
  END IF;
END $pin$;

CREATE OR REPLACE FUNCTION public.admin_settle_customer_refund_from_merchant_insurance(p_order_id uuid, p_amount numeric, p_reason text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE o public.orders%ROWTYPE; a public.merchant_insurance_accounts%ROWTYPE; v_prev numeric; v_credit jsonb; v_already numeric; v_closed integer; v_closed_row integer; v_balance_after numeric; v_ledger_row integer; v_flipped_row integer;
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
  IF NOT public._merchant_insurance_enabled() THEN RETURN jsonb_build_object('ok', true, 'insurance_disabled', true); END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT'); END IF;
  IF char_length(btrim(COALESCE(p_reason, ''))) < 3 THEN RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED'); END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR o.merchant_id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  -- 1228: there is nobody to credit without a customer, and a debit with no
  -- credit is the quiet loss this migration exists to stop.
  IF o.user_id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'ORDER_HAS_NO_CUSTOMER'); END IF;
  -- F2 FIX (trio security review, #611): idempotency guard - a second call for
  -- the same order must NOT deduct again. 'refund_payout' is written only by
  -- this RPC, so its presence means this order was already refunded.
  SELECT amount INTO v_prev FROM public.merchant_insurance_ledger
   WHERE order_id = p_order_id AND kind = 'refund_payout' ORDER BY created_at DESC LIMIT 1;
  IF v_prev IS NOT NULL THEN
    RETURN jsonb_build_object('ok', true, 'already', true, 'refunded', -v_prev);
  END IF;
  -- 749 review fix (security): the refund is capped at the ORDER TOTAL.
  IF round(p_amount, 2) > o.total_amount THEN
    RETURN jsonb_build_object('ok', false, 'code', 'AMOUNT_EXCEEDS_ORDER_TOTAL',
      'amount', round(p_amount, 2), 'order_total', o.total_amount);
  END IF;

  -- 749 review fix (second pass): only a PAID order can be refunded.
  IF o.payment_status IS DISTINCT FROM 'paid' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ORDER_NOT_PAID', 'payment_status', o.payment_status);
  END IF;
  SELECT * INTO a FROM public.merchant_insurance_accounts WHERE merchant_id = o.merchant_id FOR UPDATE;
  IF COALESCE(a.balance, 0) < round(p_amount, 2) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INSUFFICIENT_INSURANCE',
      'balance', COALESCE(a.balance, 0), 'shortfall', round(p_amount, 2) - COALESCE(a.balance, 0));
  END IF;
  -- 1228 review fix (blocking): a credit for ('refund', order_id) may already
  -- exist, written by the cancellation path, which uses the same reference key.
  -- _wallet_credit answers that with ok:true AND duplicate:true and credits
  -- nothing, so a guard that reads only ok passes and this function would then
  -- debit the merchant, write the ledger row, flip the order and report a
  -- credit it never made. The refund_payout guard above does not cover it: it
  -- looks for a ledger row this path writes, not for a wallet credit another
  -- path already wrote. Checked BEFORE the debit, and the call below is fatal
  -- if it still reports a duplicate.
  -- The type='credit' filter is deliberate and it is _wallet_credit's own
  -- predicate (wallet, type='credit', reference_type, reference_id), so this
  -- refuses exactly the cases where the credit below would be skipped. A wider
  -- filter would refuse a settle whose credit would actually be made, which
  -- blocks a real refund to prevent nothing. This guard is about the ('refund',
  -- order_id) key only. A refund written under another key - 601's
  -- admin_review_refund writes ('refund_request', request_id) - is not a
  -- duplicate of this credit and is covered by the cumulative check below
  -- (1229), not by this one.
  IF EXISTS (SELECT 1 FROM public.wallet_transactions wt
              WHERE wt.reference_type = 'refund' AND wt.reference_id = p_order_id
                AND wt.type = 'credit') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REFUND_ALREADY_CREDITED',
      'order_id', p_order_id, 'amount', round(p_amount, 2));
  END IF;
  -- 1229: the refunds against this order, through every door, cannot pass the
  -- order total. The refusal above covers a credit another path wrote under the
  -- same key; this one covers money a different key already credited -
  -- admin_review_refund writes ('refund_request', request_id), which that guard
  -- cannot see. Without this, a partial settle followed by an approved request
  -- pays the customer twice for one order. Placed after the duplicate refusal on
  -- purpose: a second settle on the same key must keep answering
  -- REFUND_ALREADY_CREDITED, which is the behaviour #1352 pinned.
  v_already := public._order_refund_credited(p_order_id);
  IF round(v_already + round(p_amount, 2), 2) > o.total_amount THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REFUND_EXCEEDS_ORDER_TOTAL',
      'order_id', p_order_id, 'already_credited', round(v_already, 2),
      'amount', round(p_amount, 2), 'order_total', o.total_amount);
  END IF;
  -- money_rowcount: the debit proves itself with RETURNING, not with a ROW_COUNT
  -- counter. NULL here means no insurance row was touched, so no money moved.
  UPDATE public.merchant_insurance_accounts SET balance = balance - round(p_amount, 2), updated_at = now()
   WHERE merchant_id = o.merchant_id
   RETURNING balance INTO v_balance_after;
  IF v_balance_after IS NULL THEN
    RAISE EXCEPTION 'MERCHANT_INSURANCE_NOT_DEBITED: no merchant_insurance_accounts row for merchant %; refusing to credit a customer from a debit that did not happen', o.merchant_id;
  END IF;
  INSERT INTO public.merchant_insurance_ledger (merchant_id, kind, order_id, amount, balance_after, reason, actor_id)
  VALUES (o.merchant_id, 'refund_payout', p_order_id, -round(p_amount, 2), a.balance - round(p_amount, 2),
          'customer refund - ' || public._749_clean_text(p_reason), auth.uid())
  ON CONFLICT (order_id, kind) WHERE order_id IS NOT NULL DO NOTHING
  RETURNING 1 INTO v_ledger_row;
  IF v_ledger_row IS NULL THEN
    RAISE EXCEPTION 'REFUND_LEDGER_ROW_MISSING: the refund_payout ledger insert for order % wrote nothing, so the debit has no row; refusing the whole refund', p_order_id;
  END IF;
  -- 1228: the customer is credited in the SAME transaction as the debit, under
  -- the reference ('refund', order_id) - the same key the cancellation path
  -- uses, so the order is the single idempotency key for the money and a later
  -- cancel cannot credit twice. _wallet_credit refuses unless the internal flag
  -- is on in this transaction (1166), set here the way 601's
  -- admin_review_refund sets it.
  PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);
  v_credit := public._wallet_credit(o.user_id, round(p_amount, 2),
    'Refund for order ' || p_order_id::text, 'refund', p_order_id);
  IF COALESCE((v_credit ->> 'ok')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION 'REFUND_CREDIT_FAILED: %', v_credit;
  END IF;
  -- ok:true with duplicate:true means nothing was credited. Raising rolls the
  -- debit back with it; returning would commit a debit for a credit that was
  -- never made.
  IF COALESCE((v_credit ->> 'duplicate')::boolean, false) THEN
    RAISE EXCEPTION 'REFUND_ALREADY_CREDITED: a wallet credit for (refund, %) already exists and this call credited nothing; refusing to debit the merchant for it. %', p_order_id, v_credit;
  END IF;
  -- 1228: a live request for this order is closed here, in the same transaction
  -- and after the credit, so the settle never leaves a request pending behind it
  -- and never needs the review door to finish its own work.
  UPDATE public.refund_requests
     SET status = 'approved', approved_amount = round(p_amount, 2),
         reviewed_by = auth.uid(), reviewed_at = now(),
         review_note = COALESCE(review_note, 'closed by merchant-insurance settle')
   WHERE order_id = p_order_id AND status = 'pending'
   RETURNING 1 INTO v_closed_row;
  v_closed := CASE WHEN v_closed_row IS NULL THEN 0 ELSE 1 END;
  -- 1228: the flip is the statement that the customer got their money back, so
  -- it happens only when the refunds for this order reach the total. A partial
  -- leaves the order paid. The WHERE clause stays as belt and braces (749
  -- review fix): only an order that is PAID becomes 'refunded'.
  IF round(v_already + round(p_amount, 2), 2) >= o.total_amount THEN
    UPDATE public.orders SET payment_status = 'refunded' WHERE id = p_order_id AND payment_status = 'paid'
     RETURNING 1 INTO v_flipped_row;
  ELSE
    v_flipped_row := NULL;
  END IF;
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT m.owner_user_id, 'تم خصم استرداد من فلوس التأمين',
         'اتخصم ' || round(p_amount, 2)::text || ' جنيه من فلوس تأمين المحل — استرداد عميل.',
         'insurance_refund', jsonb_build_object('order_id', p_order_id, 'amount', p_amount), 'normal', true
    FROM public.merchants m WHERE m.id = o.merchant_id;
  RETURN jsonb_build_object('ok', true, 'refunded', round(p_amount, 2), 'credited', true,
    'closed_requests', v_closed, 'order_refunded', v_flipped_row IS NOT NULL);
END;
$function$;

-- ===================== the refund review (601): refuse above what is left, flip only at the total =====================

-- The body this file replaces, pinned. A mismatch here means the function moved
-- after this file was written: read the difference and re-pin, do not re-emit.
DO $pin$
DECLARE v_md5 text; v_len integer;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.admin_review_refund(uuid,boolean,text,numeric)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '4dda54780a7db30eed119e24b20e900e' OR v_len IS DISTINCT FROM 3712 THEN
    RAISE EXCEPTION '1229 pins the admin_review_refund body at md5 4dda54780a7db30eed119e24b20e900e length 3712; the installed body is md5 % length %. Read the difference and re-pin before applying.', v_md5, v_len;
  END IF;
END $pin$;

CREATE OR REPLACE FUNCTION public.admin_review_refund(
  p_request_id uuid, p_approve boolean, p_note text DEFAULT NULL, p_amount numeric DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_req public.refund_requests%rowtype;
  v_order public.orders%rowtype;
  v_amount numeric;
  v_credit jsonb;
  v_already numeric;
  v_remaining numeric;
BEGIN
  IF v_uid IS NULL OR NOT public.has_financial_permission(v_uid, 'review_refund') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF p_approve IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_REQUEST'); END IF;
  IF p_note IS NOT NULL AND char_length(p_note) > 500 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOTE_TOO_LONG');
  END IF;

  SELECT * INTO v_req FROM public.refund_requests WHERE id = p_request_id FOR UPDATE;
  IF v_req.id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF v_req.user_id = v_uid THEN RETURN jsonb_build_object('ok', false, 'code', 'SELF_REVIEW_NOT_ALLOWED'); END IF;
  IF v_req.status <> 'pending' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATUS', 'current_status', v_req.status);
  END IF;

  IF NOT p_approve THEN
    IF p_note IS NULL OR btrim(p_note) = '' THEN
      RETURN jsonb_build_object('ok', false, 'code', 'NOTE_REQUIRED');
    END IF;
    UPDATE public.refund_requests
       SET status = 'rejected', review_note = btrim(p_note), reviewed_by = v_uid, reviewed_at = now()
     WHERE id = p_request_id;
    PERFORM public.write_audit('REFUND_REJECTED', 'refund_requests', p_request_id::text,
      jsonb_build_object('order_id', v_req.order_id, 'note', btrim(p_note)));
    INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
    VALUES (v_req.user_id, 'تم رفض طلب الاسترداد', btrim(p_note), 'order',
            jsonb_build_object('order_id', v_req.order_id, 'refund_request_id', p_request_id, 'status', 'rejected'), true);
    RETURN jsonb_build_object('ok', true, 'code', 'OK', 'status', 'rejected');
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = v_req.order_id FOR UPDATE;
  IF v_order.id IS NULL OR v_order.payment_status <> 'paid' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_REFUNDABLE');
  END IF;
  v_amount := round(coalesce(p_amount, v_req.amount), 2);
  IF v_amount <= 0 OR v_amount > v_order.total_amount THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT', 'max', v_order.total_amount);
  END IF;
  -- 1229: the cap above is the order total; this is what is still owed. A
  -- settle credits ('refund', order_id) and this door credits
  -- ('refund_request', request_id), so neither saw the other and a partial
  -- settle plus an approved request paid the customer twice. Refused by name
  -- rather than capped silently, so the reviewer sees the number.
  v_already := public._order_refund_credited(v_order.id);
  v_remaining := round(v_order.total_amount - v_already, 2);
  IF v_amount > v_remaining THEN
    RETURN jsonb_build_object('ok', false, 'code', 'AMOUNT_EXCEEDS_REMAINING',
      'order_id', v_order.id, 'remaining', v_remaining,
      'already_credited', round(v_already, 2), 'amount', v_amount,
      'order_total', v_order.total_amount);
  END IF;

  PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);
  v_credit := public._wallet_credit(v_req.user_id, v_amount,
    'Refund for order ' || v_req.order_id::text, 'refund_request', p_request_id);
  -- 1229: the duplicate flag is read here too, so all four doors read the same
  -- two things. It is unreachable today - a request is only approvable from
  -- pending and the key is the request id, so a second approval cannot reach the
  -- credit - but it is one guard away from the shape this migration fixes.
  IF coalesce((v_credit ->> 'ok')::boolean, false) IS NOT TRUE
     OR coalesce((v_credit ->> 'duplicate')::boolean, false) THEN
    RAISE EXCEPTION 'REFUND_CREDIT_FAILED: %', v_credit;
  END IF;

  UPDATE public.refund_requests
     SET status = 'approved', approved_amount = v_amount, review_note = nullif(btrim(p_note), ''),
         reviewed_by = v_uid, reviewed_at = now()
   WHERE id = p_request_id;
  -- 1229: refunded only when the refunds for this order, through every door,
  -- reach the total. A partial leaves the order paid.
  IF round(v_already + v_amount, 2) >= v_order.total_amount THEN
    UPDATE public.orders SET payment_status = 'refunded', updated_at = now() WHERE id = v_order.id;
  END IF;

  PERFORM public.write_audit('REFUND_APPROVED', 'refund_requests', p_request_id::text,
    jsonb_build_object('order_id', v_req.order_id, 'amount', v_amount, 'requested', v_req.amount));
  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (v_req.user_id, 'تم قبول طلب الاسترداد',
          'تمت إضافة ' || v_amount::text || ' ج.م إلى محفظتك.', 'order',
          jsonb_build_object('order_id', v_req.order_id, 'refund_request_id', p_request_id, 'status', 'approved'), true);
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'status', 'approved',
                            'amount', v_amount, 'new_balance', v_credit -> 'new_balance');
END $$;

-- ===================== the customer request (457): ask only for what is left =====================

-- The body this file replaces, pinned. A mismatch here means the function moved
-- after this file was written: read the difference and re-pin, do not re-emit.
DO $pin$
DECLARE v_md5 text; v_len integer;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.request_refund(uuid,text,text,numeric)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '5b1ff83c2e897cf7e8f04d45cc2bda8f' OR v_len IS DISTINCT FROM 2356 THEN
    RAISE EXCEPTION '1229 pins the request_refund body at md5 5b1ff83c2e897cf7e8f04d45cc2bda8f length 2356; the installed body is md5 % length %. Read the difference and re-pin before applying.', v_md5, v_len;
  END IF;
END $pin$;

CREATE OR REPLACE FUNCTION public.request_refund(
  p_order_id uuid, p_reason_code text, p_details text DEFAULT NULL, p_amount numeric DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_order public.orders%rowtype;
  v_amount numeric;
  v_id uuid;
  v_remaining numeric;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  IF p_reason_code IS NULL OR p_reason_code NOT IN
     ('missing_item','wrong_item','quality','late','damaged','other') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_REASON');
  END IF;
  IF p_details IS NOT NULL AND char_length(p_details) > 500 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'DETAILS_TOO_LONG');
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF v_order.id IS NULL OR v_order.user_id IS DISTINCT FROM v_uid THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF v_order.status <> 'delivered' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_DELIVERED', 'status', v_order.status);
  END IF;
  IF v_order.payment_status <> 'paid' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_REFUNDABLE', 'payment_status', v_order.payment_status);
  END IF;
  IF v_order.created_at < now() - interval '14 days' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'WINDOW_EXPIRED');
  END IF;
  IF (SELECT count(*) FROM public.refund_requests WHERE order_id = p_order_id) >= 3 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'TOO_MANY_REQUESTS');
  END IF;
  IF EXISTS (SELECT 1 FROM public.refund_requests
              WHERE order_id = p_order_id AND status IN ('pending','approved')) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_REQUESTED');
  END IF;

  -- 1229: a customer can only ask for what is still owed. The settle and the
  -- review door both credit against this order and neither writes a request
  -- row, so this path asks the ledger what they already paid out. The default
  -- amount is what is left, not the order total.
  v_remaining := round(v_order.total_amount - public._order_refund_credited(v_order.id), 2);
  IF v_remaining <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_REFUNDABLE',
      'payment_status', v_order.payment_status, 'remaining', 0);
  END IF;
  v_amount := round(coalesce(p_amount, v_remaining), 2);
  IF v_amount IS NULL OR v_amount <= 0 OR v_amount > v_remaining THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT', 'max', v_remaining);
  END IF;

  INSERT INTO public.refund_requests (order_id, user_id, amount, reason_code, details)
  VALUES (p_order_id, v_uid, v_amount, p_reason_code, nullif(btrim(p_details), ''))
  RETURNING id INTO v_id;

  PERFORM public.write_audit('REFUND_REQUESTED', 'refund_requests', v_id::text,
    jsonb_build_object('order_id', p_order_id, 'amount', v_amount, 'reason_code', p_reason_code));

  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'request_id', v_id, 'amount', v_amount);
END $$;

-- ===================== the cancel (601): credit the remainder once, read the result, flip only at the total =====================

-- The body this file replaces, pinned. A mismatch here means the function moved
-- after this file was written: read the difference and re-pin, do not re-emit.
DO $pin$
DECLARE v_md5 text; v_len integer;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public._finalize_order_cancel(uuid,text,text,boolean,boolean,boolean,text)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '7fdfe2949adbf9d94669acb21c274e71' OR v_len IS DISTINCT FROM 3151 THEN
    RAISE EXCEPTION '1229 pins the _finalize_order_cancel body at md5 7fdfe2949adbf9d94669acb21c274e71 length 3151; the installed body is md5 % length %. Read the difference and re-pin before applying.', v_md5, v_len;
  END IF;
END $pin$;

CREATE OR REPLACE FUNCTION public._finalize_order_cancel(p_order_id uuid, p_actor text, p_reason text, p_restock boolean DEFAULT true, p_refund boolean DEFAULT true, p_release_coupon boolean DEFAULT true, p_ride_cancelled_by text DEFAULT 'system'::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_order public.orders%rowtype;
  v_already numeric := 0;
  v_remaining numeric;
  v_credit jsonb;
begin
  select * into v_order from public.orders where id = p_order_id for update;
  if not found then
    raise exception 'ORDER_NOT_FOUND';
  end if;
  if v_order.status in ('delivered','cancelled') then
    return; -- already closed: nothing to finalize
  end if;

  if p_restock and v_order.stock_decremented then
    update public.products p
       set stock_quantity = p.stock_quantity + s.qty
      from (select oi.product_id, sum(oi.quantity) as qty
              from public.order_items oi
             where oi.order_id = p_order_id
             group by oi.product_id) s
     where p.id = s.product_id
       and p.stock_quantity is not null;
  end if;

  if p_release_coupon and v_order.coupon_id is not null then
    delete from public.coupon_redemptions
     where coupon_id = v_order.coupon_id
       and user_id = v_order.user_id;
    if found then
      update public.coupons
         set used_count = greatest(used_count - 1, 0)
       where id = v_order.coupon_id;
    end if;
  end if;

  -- 395: an order cancelled or rejected before delivery returns the
  -- platform credit it consumed, so the gift survives the failed order.
  -- The terminal-state early return above plus the order row lock make
  -- this fire once; the ledger partial-unique index backstops it.
  if coalesce(v_order.platform_credit_applied, 0) > 0 then
    perform public._platform_credit_restore(
      v_order.user_id, v_order.platform_credit_applied, p_order_id);
  end if;

  if p_refund and v_order.payment_status = 'paid' then
    PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);
    -- 1229: the refunds against this order, through every door, cannot pass the
    -- total, and the credit is written only when it can be. Two quantities,
    -- deliberately different scopes:
    --   v_already is the cap, summed over the ORDER, because the invariant is
    --     about the order and not about who holds the rows.
    --   the duplicate guard is per WALLET, because the ledger's uniqueness key
    --     is (user_id, type, reference_id)
    --     (wallet_transactions_user_type_ref_uniq, 558:57), which is one row
    --     per customer per order: this customer's ('refund', order_id) row
    --     cannot be followed by a second one, and a row held by a different
    --     customer cannot collide with it, so it must not stop this one.
    -- When this customer's row exists this path credits nothing and does not
    -- claim a refund; the customer collects the rest through the
    -- refund-request door, which 1229 caps at what is left, not at the total.
    v_already := public._order_refund_credited(p_order_id);
    if v_order.user_id is null then
      -- A paid order with no customer has no wallet to credit. No path in the
      -- tree produces that state: every function that inserts an order takes
      -- user_id from auth.uid() and refuses a null one (221:40, 217:39,
      -- 523:200, and every later re-emission of those bodies). orders.user_id
      -- has never carried NOT NULL, though, so a legacy row cannot be excluded
      -- from the tree alone. For that row, closing the order without a refund
      -- is what happened before 1229, and it leaves the money visibly owed:
      -- the order stays 'paid' and this audit row is the durable record of it.
      -- Raising instead would leave an order nobody can cancel, which is the
      -- worse failure of the two.
      perform public.write_audit(
        'REFUND_OWED_NO_CUSTOMER', 'orders', p_order_id::text,
        jsonb_build_object('reason', p_reason, 'actor', p_actor,
                           -- the same quantity 849 reports: what is left of this
                           -- order's ceiling, not the whole total, so two rows
                           -- about one debt cannot disagree
                           'amount_owed', greatest(round(v_order.total_amount - v_already, 2), 0)));
    elsif not exists (select 1
                     from public.wallet_transactions wt
                     join public.wallets w on w.id = wt.wallet_id
                    where wt.reference_type = 'refund' and wt.reference_id = p_order_id
                      and wt.type = 'credit'
                      and w.user_id = v_order.user_id) then
      v_remaining := round(v_order.total_amount - v_already, 2);
      if v_remaining > 0 then
        v_credit := public._wallet_credit(
          p_user_id := v_order.user_id,
          p_amount := v_remaining,
          p_description := 'Refund for cancelled order ' || p_order_id::text,
          p_reference_type := 'refund',
          p_reference_id := p_order_id
        );
        -- 1229: the result is read. Before this it was discarded and the order
        -- was marked refunded whatever the credit did.
        if coalesce((v_credit ->> 'ok')::boolean, false) is not true
           or coalesce((v_credit ->> 'duplicate')::boolean, false) then
          raise exception 'REFUND_CREDIT_FAILED: %', v_credit;
        end if;
        v_already := round(v_already + v_remaining, 2);
      end if;
    end if;
  end if;

  update public.orders
     set status = 'cancelled',
         cancelled_reason = p_reason,
         cancelled_by = p_actor,
         cancelled_at = now(),
         payment_status = case when p_refund and payment_status = 'paid'
                                 and v_already >= v_order.total_amount then 'refunded' else payment_status end,
         stock_decremented = false,
         driver_id = null,
         updated_at = now()
   where id = p_order_id;

  -- 196: release the driver and close open offers on every ride of the order.
  update public.driver_locations
     set ride_id = null
   where ride_id in (select id from public.rides where order_id = p_order_id);
  update public.ride_requests
     set status = 'expired', responded_at = now()
   where ride_id in (select id from public.rides where order_id = p_order_id)
     and status = 'offered';
  update public.ride_requests
     set status = 'cancelled', responded_at = now()
   where ride_id in (select id from public.rides where order_id = p_order_id)
     and status = 'accepted';

  update public.rides
     set status = 'cancelled',
         cancelled_at = now(),
         cancelled_by = p_ride_cancelled_by,
         cancellation_reason = p_reason
   where order_id = p_order_id
     and status not in ('completed', 'cancelled');
end;
$function$;

-- ===================== captain refused (849): the remainder under its fee ceiling, report what was credited =====================

-- The body this file replaces, pinned. A mismatch here means the function moved
-- after this file was written: read the difference and re-pin, do not re-emit.
DO $pin$
DECLARE v_md5 text; v_len integer;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.captain_report_customer_refused(uuid,text)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '39ef09af93cea223ebc1c79889483e7b' OR v_len IS DISTINCT FROM 6068 THEN
    RAISE EXCEPTION '1229 pins the captain_report_customer_refused body at md5 39ef09af93cea223ebc1c79889483e7b length 6068; the installed body is md5 % length %. Read the difference and re-pin before applying.', v_md5, v_len;
  END IF;
END $pin$;

CREATE OR REPLACE FUNCTION public.captain_report_customer_refused(
  p_order_id uuid,
  p_note text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_order public.orders%rowtype;
  v_ride uuid;
  v_driver uuid;
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
  v_fee numeric := 0;
  v_refund numeric := 0;
  v_already numeric := 0;
  v_credited numeric := 0;
  v_paid boolean := false;
  v_incident uuid;
  v_credit jsonb;
  v_existing uuid;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  IF p_order_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_REQUEST');
  END IF;
  IF v_note IS NOT NULL AND char_length(v_note) > 300 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOTE_TOO_LONG', 'max', 300);
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;

  -- Only the captain carrying this order may report it. The shared finalizer
  -- clears orders.driver_id when it closes the order, so a second tap from the
  -- same captain arrives with no driver left on the order: the incident's own
  -- reporter is what authorizes that repeat, and nobody else gets it.
  v_driver := v_order.driver_id;
  IF v_driver IS NULL OR NOT EXISTS (
       SELECT 1 FROM public.drivers d
        WHERE d.user_id = v_uid AND d.id = v_driver) THEN
    SELECT i.id INTO v_existing
      FROM public.delivery_incidents i
     WHERE i.order_id = p_order_id AND i.kind = 'customer_refused'
       AND i.reporter_user_id = v_uid
     LIMIT 1;
    IF v_existing IS NOT NULL THEN
      RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_REPORTED',
                                'duplicate', true, 'incident_id', v_existing,
                                'status', v_order.status);
    END IF;
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;

  SELECT r.id INTO v_ride
    FROM public.rides r
   WHERE r.order_id = p_order_id
   ORDER BY r.created_at DESC
   LIMIT 1;
  IF v_ride IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_RIDE');
  END IF;

  -- Idempotent: a second tap answers the first report instead of paying twice.
  SELECT i.id INTO v_existing
    FROM public.delivery_incidents i
   WHERE i.order_id = p_order_id AND i.kind = 'customer_refused'
   LIMIT 1;
  IF v_existing IS NOT NULL THEN
    RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_REPORTED',
                              'duplicate', true, 'incident_id', v_existing,
                              'status', v_order.status);
  END IF;

  IF v_order.status IN ('delivered', 'cancelled') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_REFUSABLE', 'status', v_order.status);
  END IF;
  IF v_order.status <> 'delivering' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE', 'status', v_order.status);
  END IF;

  -- The customer's scan is the only proof of delivery. If it already happened,
  -- the delivery happened: this path must not close the order as a refusal.
  IF EXISTS (SELECT 1 FROM public.delivery_handoff_challenges c
              WHERE c.ride_id = v_ride AND c.stage = 'dropoff'
                AND c.verified_at IS NOT NULL) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'DELIVERY_PROVEN',
                              'status', v_order.status);
  END IF;

  v_fee := greatest(coalesce(v_order.delivery_fee, 0), 0);
  v_refund := greatest(coalesce(v_order.total_amount, 0) - v_fee, 0);
  v_paid := v_order.payment_status = 'paid';

  INSERT INTO public.delivery_incidents
    (ride_id, order_id, reporter_user_id, reporter_role, kind, note, status)
  VALUES (v_ride, p_order_id, v_uid, 'driver', 'customer_refused',
          coalesce(v_note, 'Customer did not take the delivery'), 'open')
  RETURNING id INTO v_incident;

  -- The goods do not come back to the shop's shelf: they left with the captain.
  -- So no restock, and no automatic refund: the delivery fee stays behind.
  -- The return of the goods to the shop is not modelled yet (no return trip, no
  -- restock, no shop credit): that absence is a known gap, not an oversight.
  --
  -- Both sides record the cause as the customer, the ride included: a report
  -- that counts a captain's cancellation rate must not charge him for a
  -- customer's refusal, and he is the one person in this flow who did nothing
  -- wrong.
  PERFORM public._finalize_order_cancel(
    p_order_id, 'customer',
    coalesce(v_note, 'Customer did not take the delivery'),
    false, false, true, 'customer');

  -- 1229: what is still owed after every door's refunds, under this path's
  -- own ceiling - it keeps the delivery fee, so it can refund at most
  -- total - fee. The cap is summed over the order; the duplicate guard is per
  -- wallet, because 558:57's uniqueness key (user_id, type, reference_id) is
  -- one row per customer per order and a row another customer holds cannot
  -- collide with this one. When this customer's row exists this path credits
  -- nothing and says so instead of reporting a refund.
  v_already := public._order_refund_credited(p_order_id);
  v_refund := greatest(round(coalesce(v_order.total_amount, 0) - v_fee - v_already, 2), 0);
  IF v_paid AND v_refund > 0 AND v_order.user_id IS NULL THEN
    -- The same state the cancel documents: no path produces it, a legacy row
    -- can still be one, and the money stays visibly owed rather than the
    -- captain's report failing on an order he cannot close. Nothing is
    -- credited, and 'refunded' below reports 0.
    PERFORM public.write_audit(
      'REFUND_OWED_NO_CUSTOMER', 'orders', p_order_id::text,
      jsonb_build_object('reason', 'customer_refused', 'amount_owed', v_refund));
  ELSIF v_paid AND v_refund > 0
     AND NOT EXISTS (SELECT 1
                       FROM public.wallet_transactions wt
                       JOIN public.wallets w ON w.id = wt.wallet_id
                      WHERE wt.reference_type = 'refund' AND wt.reference_id = p_order_id
                        AND wt.type = 'credit'
                        AND w.user_id = v_order.user_id) THEN
    PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);
    v_credit := public._wallet_credit(
      p_user_id := v_order.user_id,
      p_amount := v_refund,
      p_description := 'Refund for order ' || p_order_id::text
                       || ' not taken (delivery fee ' || v_fee::text || ' kept)',
      p_reference_type := 'refund',
      p_reference_id := p_order_id
    );
    IF coalesce((v_credit ->> 'ok')::boolean, false) IS NOT TRUE
       OR coalesce((v_credit ->> 'duplicate')::boolean, false) THEN
      RAISE EXCEPTION 'REFUND_CREDIT_FAILED: %', v_credit;
    END IF;
    v_credited := v_refund;
    v_already := round(v_already + v_refund, 2);
    -- 1229: refunded only when the customer has everything except the fee.
    IF v_already >= round(coalesce(v_order.total_amount, 0) - v_fee, 2) THEN
      UPDATE public.orders
         SET payment_status = 'refunded', updated_at = now()
       WHERE id = p_order_id;
    END IF;
  END IF;

  -- The captain is paid the fee by the platform, and it is a ledger row so the
  -- cost can be totalled: SUM(amount) over this type is what the platform bore.
  IF v_fee > 0 THEN
    INSERT INTO public.driver_earnings
      (driver_id, ride_id, order_id, type, amount, currency, description)
    VALUES (v_driver, v_ride, p_order_id, 'cancellation_compensation', v_fee, 'EGP',
            'Platform-borne trip compensation: the customer did not take the delivery (order '
            || left(p_order_id::text, 8) || ')');
  END IF;

  RETURN jsonb_build_object(
    'ok', true, 'code', 'OK', 'status', 'cancelled',
    'incident_id', v_incident,
    'fee_collected', v_paid,
    'refunded', v_credited,
    'delivery_fee_kept', case when v_paid then v_fee else 0 end,
    'captain_compensation', v_fee,
    'driver_id', v_driver);
END;
$function$;

-- ===================== postcheck =====================

DO $post$
DECLARE
  v_body text; v_secdef boolean; v_cfg text;
BEGIN
  -- the helper is a definer function with a pinned search_path, because the sum
  -- must not depend on what the caller can see
  SELECT p.prosecdef, array_to_string(p.proconfig, ' ')
    INTO v_secdef, v_cfg
    FROM pg_proc p WHERE p.oid = 'public._order_refund_credited(uuid)'::regprocedure;
  IF v_secdef IS NOT TRUE THEN
    RAISE EXCEPTION '1229 postcheck: _order_refund_credited is not SECURITY DEFINER, so the sum would depend on the caller''s view of refund_requests';
  END IF;
  IF coalesce(v_cfg, '') NOT LIKE '%search_path=%' THEN
    RAISE EXCEPTION '1229 postcheck: _order_refund_credited has no pinned search_path';
  END IF;
  IF has_function_privilege('anon', 'public._order_refund_credited(uuid)', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public._order_refund_credited(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION '1229 postcheck: a client role can execute the refund sum';
  END IF;

  -- every door asks the helper, or it is not covered by the invariant
  FOR v_body IN
    SELECT prosrc FROM pg_proc WHERE oid IN (
      'public.admin_settle_customer_refund_from_merchant_insurance(uuid,numeric,text)'::regprocedure,
      'public.admin_review_refund(uuid,boolean,text,numeric)'::regprocedure,
      'public.request_refund(uuid,text,text,numeric)'::regprocedure,
      'public._finalize_order_cancel(uuid,text,text,boolean,boolean,boolean,text)'::regprocedure,
      'public.captain_report_customer_refused(uuid,text)'::regprocedure)
  LOOP
    IF position('_order_refund_credited' in v_body) = 0 THEN
      RAISE EXCEPTION '1229 postcheck: one of the five doors does not ask _order_refund_credited, so it is outside the invariant';
    END IF;
  END LOOP;

  -- the settle: the named refusal exists and the flip is cumulative
  SELECT prosrc INTO v_body FROM pg_proc
   WHERE oid = 'public.admin_settle_customer_refund_from_merchant_insurance(uuid,numeric,text)'::regprocedure;
  IF position('REFUND_EXCEEDS_ORDER_TOTAL' in v_body) = 0 THEN
    RAISE EXCEPTION '1229 postcheck: the settle does not refuse a cumulative over-refund by name';
  END IF;
  IF position('IF round(p_amount, 2) >= o.total_amount THEN' in v_body) > 0 THEN
    RAISE EXCEPTION '1229 postcheck: the settle still flips on this call''s amount rather than the cumulative';
  END IF;
  IF position('REFUND_ALREADY_CREDITED' in v_body) = 0 THEN
    RAISE EXCEPTION '1229 postcheck: the settle lost the duplicate-credit refusal #1352 pinned';
  END IF;

  -- the cancel: the credit result is read, and the old unconditional credit is gone
  SELECT prosrc INTO v_body FROM pg_proc
   WHERE oid = 'public._finalize_order_cancel(uuid,text,text,boolean,boolean,boolean,text)'::regprocedure;
  IF position('v_credit := public._wallet_credit(' in v_body) = 0 THEN
    RAISE EXCEPTION '1229 postcheck: the cancel still discards the credit result';
  END IF;
  IF position('p_amount := v_order.total_amount' in v_body) > 0 THEN
    RAISE EXCEPTION '1229 postcheck: the cancel still credits the full total instead of the remainder';
  END IF;

  -- 849 reports what it credited
  SELECT prosrc INTO v_body FROM pg_proc
   WHERE oid = 'public.captain_report_customer_refused(uuid,text)'::regprocedure;
  IF position('''refunded'', v_credited' in v_body) = 0 THEN
    RAISE EXCEPTION '1229 postcheck: 849 still reports the amount it meant to credit rather than the amount it credited';
  END IF;

  RAISE NOTICE '1229 postcheck: OK';
END $post$;
