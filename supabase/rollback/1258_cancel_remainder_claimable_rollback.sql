-- 1258_cancel_remainder_claimable_rollback.sql
--
-- Puts back request_refund exactly as 1234 left it, which is the body this file
-- replaces: it refuses every order that is not delivered, and it applies the
-- 14-day window and the three-request cap to everything it accepts.
--
-- The guard is the body this migration installs, pinned by md5 and length. A
-- mismatch means the function moved after 1258 ran, and this file refuses rather
-- than overwriting a body it did not install.

DO $pin$
DECLARE v_md5 text; v_len integer;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.request_refund(uuid,text,text,numeric)'::regprocedure;
  IF v_md5 IS NULL THEN RAISE EXCEPTION '1258 rollback: request_refund is absent'; END IF;
  IF v_md5 IS DISTINCT FROM '3c946a5d0fee4d5ff58cefa42795f4a5' OR v_len IS DISTINCT FROM 4139 THEN
    RAISE EXCEPTION '1258 rollback: the installed request_refund body is md5 % length %, not the md5 3c946a5d0fee4d5ff58cefa42795f4a5 length 4139 that 1258 wrote; refusing to overwrite a body this file did not install', v_md5, v_len;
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
END $function$;
