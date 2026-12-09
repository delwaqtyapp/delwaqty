-- 1258_cancel_remainder_claimable.sql
--
-- A customer who was partly refunded and then cancels can claim the rest.
--
-- WHAT WAS WRONG. 1234's cancel credits the remainder only when no
-- ('refund', order_id) credit row exists yet, because the ledger's unique key -
-- wallet_transactions_user_type_ref_uniq (558:57) on (user_id, type,
-- reference_id) - refuses a second credit row for the same customer and order
-- whatever its reference_type says. So a customer who was settled 40 of 100 and
-- then cancels sits at 40 of 100 with the order still paid, and every door
-- refuses the remaining 60: the settle answers REFUND_ALREADY_CREDITED, a second
-- cancel returns because the order is already cancelled, the captain report
-- needs a delivering order, and the review door can only approve a request row
-- that request_refund refused to create for a non-delivered order.
--
-- WHAT THIS DOES. request_refund accepts a cancelled order when, and only when,
-- a ('refund', order_id) credit row already exists for that customer and order -
-- the platform has already decided this order was refundable and paid part of
-- it. The request is then capped at the remainder by the existing check, the
-- review door credits under ('refund_request', request_id) so the ledger key is
-- not in the way, and its flip to 'refunded' fires because the credits reach the
-- total. The door does not open on a cancelled order with no prior credit, which
-- is the shape of a cancellation where the platform decided no refund was due;
-- that is refused NOT_DELIVERED exactly as before.
--
-- The 14-day window and the three-request cap do not apply to the stranded
-- remainder: both bound stale and repeated claims on a delivered order, and this
-- is money the platform has already adjudicated. The remainder cap and the
-- pending/approved refusal still do.
--
-- NUMBER. Master's high-water was 1256 when this was written (the highest
-- migration file on origin/master), 1257 and 1259 are claimed by open PRs, so
-- this took 1258.
--
-- WHAT THIS DOES NOT FIX, STATED PLAINLY AND PARKED. An order can be cancelled
-- with payment_status still 'paid' and a cumulative refund at or above the fee
-- ceiling. That state is correct rather than broken: the customer has everything
-- except the fee. 849's flip sits inside its credit branch, so such an order
-- keeps 'paid' where the cancel would have flipped it. That is a label that
-- reads wrong, not money owed or stranded, and it is parked deliberately rather
-- than widened here.
--
-- One body changes: request_refund, as 1234 left it. It is pinned before it is
-- replaced, so a body that moved since 1234 ran stops this migration instead of
-- being silently reverted.

-- The body this file replaces, pinned. A mismatch here means the function moved
-- after this file was written: read the difference and re-pin, do not re-emit.
DO $pin$
DECLARE v_md5 text; v_len integer;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.request_refund(uuid,text,text,numeric)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '783a6778cbdb1df0546b21cdf1b03e7d' OR v_len IS DISTINCT FROM 2900 THEN
    RAISE EXCEPTION '1258 pins the request_refund body at md5 783a6778cbdb1df0546b21cdf1b03e7d length 2900; the installed body is md5 % length %. Read the difference and re-pin before applying.', v_md5, v_len;
  END IF;
END $pin$;

CREATE OR REPLACE FUNCTION public.request_refund(
  p_order_id uuid, p_reason_code text, p_details text DEFAULT NULL, p_amount numeric DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_order public.orders%rowtype;
  v_amount numeric;
  v_id uuid;
  v_remaining numeric;
  v_stranded boolean := false;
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
  -- 1258: a cancelled order is refused unless the platform already credited part
  -- of it. That is the state the cancel leaves behind when a settle credited
  -- first: the ledger refuses a second credit under ('refund', order_id), so the
  -- cancel credits nothing, the order stays 'paid' and a remainder is owed with
  -- no door that pays it. This is that door, and it opens only for an order the
  -- platform has already decided is refundable - the predicate is a credit row
  -- the platform itself wrote, not the order's status alone.
  v_stranded := v_order.status = 'cancelled'
    AND EXISTS (SELECT 1 FROM public.wallet_transactions wt
                 WHERE wt.reference_type = 'refund'
                   AND wt.reference_id = p_order_id
                   AND wt.type = 'credit'
                   AND wt.user_id = v_order.user_id);
  IF v_order.status <> 'delivered' AND NOT v_stranded THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_DELIVERED', 'status', v_order.status);
  END IF;
  IF v_order.payment_status <> 'paid' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_REFUNDABLE', 'payment_status', v_order.payment_status);
  END IF;
  -- 1258: the window and the request cap bound stale and repeated claims on a
  -- delivered order. The stranded remainder is money the platform has already
  -- decided it owes, so neither applies to it; what bounds that path is the
  -- remainder cap below and the pending/approved refusal above.
  IF NOT v_stranded AND v_order.created_at < now() - interval '14 days' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'WINDOW_EXPIRED');
  END IF;
  IF NOT v_stranded AND (SELECT count(*) FROM public.refund_requests WHERE order_id = p_order_id) >= 3 THEN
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
END $function$;
