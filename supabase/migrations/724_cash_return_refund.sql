-- 724: cash return/refund flow (owner decision 2026-12-04 07:53).
-- No cash refund after the customer receives the order and pays cash, EXCEPT
-- a return: the order must be in good condition and NOT food or drink. Then
-- the refund proceeds normally (goods price refunded) and the customer bears
-- BOTH delivery costs (original delivery + return delivery).
--
-- Why this migration: the 457 refund path credits the customer wallet on
-- approval, and the customer wallet is OFF (owner decision) - an approved
-- cash refund today lands in a wallet the customer cannot spend. This adds a
-- cash-only return path and closes the wallet path for cash orders:
--   refund_requests gains kind ('refund' | 'return'), goods_amount,
--     return_delivery_fee, cash_back, cash_handed_at/by, condition_ok.
--   request_cash_return()  customer, own delivered + cash-paid order, 14 days;
--     refuses food/drink merchant types; goods = total - delivery fee.
--   admin_review_cash_return()  approve needs condition_ok=true and a return
--     delivery fee (default: the order's own delivery fee); cash_back =
--     max(goods - return fee, 0); the original delivery fee is never refunded,
--     so the customer bears both delivery costs. No wallet credit, no
--     payment_status change (the order stays 'paid': the customer paid, the
--     goods came back, the cash went back - tracked on the request row).
--   confirm_cash_return_handed()  admin records the cash handover.
--   order_return_eligibility()  read-only verdict for the customer app: the
--     app checks it before offering a return, so a food/drink order never
--     shows a return button and the warning (condition, both delivery costs)
--     is shown with the real amounts before the customer confirms.
--   request_refund() now returns CASH_USE_RETURN for cash orders, and
--     admin_review_refund() refuses return rows and legacy cash rows, so the
--     wallet path cannot be used for a cash order from any client, old or new.
-- Food/drink merchant types (perishable, no return): food, restaurants,
-- fast_food, restaurant, grocery, supermarket, fruits, meat, seafood, bakery,
-- sweets, cafe, dairy, butcher, spices, drinks. The admin still verifies the
-- goods condition at review; the type check is the server-side backstop.
-- Re-runnable. No top-level BEGIN/COMMIT.

DO $a0_724$
BEGIN
  IF (SELECT md5(prosrc) FROM pg_proc
       WHERE oid = 'public.request_refund(uuid,text,text,numeric)'::regprocedure)
     <> '5b1ff83c2e897cf7e8f04d45cc2bda8f' THEN
    RAISE EXCEPTION '724 aborted: request_refund pre-image md5 mismatch - re-pin from prod';
  END IF;
  IF (SELECT md5(prosrc) FROM pg_proc
       WHERE oid = 'public.admin_review_refund(uuid,boolean,text,numeric)'::regprocedure)
     <> '4dda54780a7db30eed119e24b20e900e' THEN
    RAISE EXCEPTION '724 aborted: admin_review_refund pre-image md5 mismatch - re-pin from prod';
  END IF;
  IF (SELECT md5(prosrc) FROM pg_proc
       WHERE oid = 'public.admin_list_refund_requests(text,integer)'::regprocedure)
     <> '2d27b742374b5694c43cf2392bfbe286' THEN
    RAISE EXCEPTION '724 aborted: admin_list_refund_requests pre-image md5 mismatch - re-pin from prod';
  END IF;
END
$a0_724$;

ALTER TABLE public.refund_requests
  ADD COLUMN IF NOT EXISTS kind text NOT NULL DEFAULT 'refund'
    CHECK (kind IN ('refund', 'return')),
  ADD COLUMN IF NOT EXISTS goods_amount numeric(12,2)
    CHECK (goods_amount IS NULL OR goods_amount > 0),
  ADD COLUMN IF NOT EXISTS return_delivery_fee numeric(12,2)
    CHECK (return_delivery_fee IS NULL OR return_delivery_fee >= 0),
  ADD COLUMN IF NOT EXISTS cash_back numeric(12,2)
    CHECK (cash_back IS NULL OR cash_back >= 0),
  ADD COLUMN IF NOT EXISTS cash_handed_at timestamptz,
  ADD COLUMN IF NOT EXISTS cash_handed_by uuid,
  ADD COLUMN IF NOT EXISTS condition_ok boolean;

CREATE OR REPLACE FUNCTION public.request_refund(
  p_order_id uuid, p_reason_code text, p_details text DEFAULT NULL, p_amount numeric DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_order public.orders%rowtype;
  v_amount numeric;
  v_id uuid;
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
  IF v_order.payment_method = 'cash' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'CASH_USE_RETURN');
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

  v_amount := round(coalesce(p_amount, v_order.total_amount), 2);
  IF v_amount IS NULL OR v_amount <= 0 OR v_amount > v_order.total_amount THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT', 'max', v_order.total_amount);
  END IF;

  INSERT INTO public.refund_requests (order_id, user_id, amount, reason_code, details)
  VALUES (p_order_id, v_uid, v_amount, p_reason_code, nullif(btrim(p_details), ''))
  RETURNING id INTO v_id;

  PERFORM public.write_audit('REFUND_REQUESTED', 'refund_requests', v_id::text,
    jsonb_build_object('order_id', p_order_id, 'amount', v_amount, 'reason_code', p_reason_code));

  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'request_id', v_id, 'amount', v_amount);
END $$;

CREATE OR REPLACE FUNCTION public.admin_review_refund(
  p_request_id uuid, p_approve boolean, p_note text DEFAULT NULL, p_amount numeric DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_req public.refund_requests%rowtype;
  v_order public.orders%rowtype;
  v_amount numeric;
  v_credit jsonb;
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
  IF v_req.kind = 'return' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'CASH_USE_RETURN');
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
  IF v_order.payment_method = 'cash' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'CASH_USE_RETURN');
  END IF;
  v_amount := round(coalesce(p_amount, v_req.amount), 2);
  IF v_amount <= 0 OR v_amount > v_order.total_amount THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT', 'max', v_order.total_amount);
  END IF;

  PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);
  v_credit := public._wallet_credit(v_req.user_id, v_amount,
    'Refund for order ' || v_req.order_id::text, 'refund_request', p_request_id);
  IF coalesce((v_credit ->> 'ok')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION 'REFUND_CREDIT_FAILED: %', v_credit;
  END IF;

  UPDATE public.refund_requests
     SET status = 'approved', approved_amount = v_amount, review_note = nullif(btrim(p_note), ''),
         reviewed_by = v_uid, reviewed_at = now()
   WHERE id = p_request_id;
  IF v_amount = v_order.total_amount THEN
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

CREATE OR REPLACE FUNCTION public.admin_list_refund_requests(
  p_status text DEFAULT 'pending', p_limit integer DEFAULT 50)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER STABLE SET search_path TO 'public', 'pg_temp' AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT public.has_financial_permission(auth.uid(), 'review_refund') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'requests', coalesce((
    SELECT jsonb_agg(to_jsonb(x) ORDER BY x.created_at) FROM (
      SELECT r.id, r.order_id, r.user_id, r.amount, r.reason_code, r.details, r.status,
             r.approved_amount, r.review_note, r.reviewed_at, r.created_at,
             r.kind, r.goods_amount, r.return_delivery_fee, r.cash_back,
             r.cash_handed_at, r.condition_ok,
             o.merchant_name, o.total_amount AS order_total, o.payment_method
        FROM public.refund_requests r JOIN public.orders o ON o.id = r.order_id
       WHERE (p_status IS NULL OR p_status = 'all' OR r.status = p_status)
       ORDER BY r.created_at
       LIMIT least(greatest(coalesce(p_limit, 50), 1), 200)) x), '[]'::jsonb));
END $$;

CREATE OR REPLACE FUNCTION public.request_cash_return(
  p_order_id uuid, p_reason_code text, p_details text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_order public.orders%rowtype;
  v_merchant_type text;
  v_goods numeric;
  v_id uuid;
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
  IF v_order.payment_method <> 'cash' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_CASH_ORDER', 'payment_method', v_order.payment_method);
  END IF;
  IF v_order.payment_status <> 'paid' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_REFUNDABLE', 'payment_status', v_order.payment_status);
  END IF;
  IF v_order.created_at < now() - interval '14 days' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'WINDOW_EXPIRED');
  END IF;
  SELECT type INTO v_merchant_type FROM public.merchants WHERE id = v_order.merchant_id;
  IF v_merchant_type IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'MERCHANT_NOT_FOUND');
  END IF;
  IF v_merchant_type IN ('food','restaurants','fast_food','restaurant','grocery',
      'supermarket','fruits','meat','seafood','bakery','sweets','cafe','dairy',
      'butcher','spices','drinks') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FOOD_OR_DRINK');
  END IF;
  v_goods := round(greatest(v_order.total_amount - coalesce(v_order.delivery_fee, 0), 0), 2);
  IF v_goods <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_REFUNDABLE');
  END IF;
  IF (SELECT count(*) FROM public.refund_requests WHERE order_id = p_order_id) >= 3 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'TOO_MANY_REQUESTS');
  END IF;
  IF EXISTS (SELECT 1 FROM public.refund_requests
              WHERE order_id = p_order_id AND status IN ('pending','approved')) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_REQUESTED');
  END IF;

  INSERT INTO public.refund_requests (order_id, user_id, amount, reason_code, details, kind, goods_amount)
  VALUES (p_order_id, v_uid, v_goods, p_reason_code, nullif(btrim(p_details), ''), 'return', v_goods)
  RETURNING id INTO v_id;

  PERFORM public.write_audit('CASH_RETURN_REQUESTED', 'refund_requests', v_id::text,
    jsonb_build_object('order_id', p_order_id, 'goods_amount', v_goods, 'reason_code', p_reason_code));

  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'request_id', v_id, 'goods_amount', v_goods);
END $$;

CREATE OR REPLACE FUNCTION public.admin_review_cash_return(
  p_request_id uuid, p_approve boolean, p_note text DEFAULT NULL,
  p_condition_ok boolean DEFAULT NULL, p_return_delivery_fee numeric DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_req public.refund_requests%rowtype;
  v_order public.orders%rowtype;
  v_merchant_type text;
  v_fee numeric;
  v_back numeric;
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
  IF v_req.kind <> 'return' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_RETURN');
  END IF;

  IF NOT p_approve THEN
    IF p_note IS NULL OR btrim(p_note) = '' THEN
      RETURN jsonb_build_object('ok', false, 'code', 'NOTE_REQUIRED');
    END IF;
    UPDATE public.refund_requests
       SET status = 'rejected', review_note = btrim(p_note), reviewed_by = v_uid, reviewed_at = now()
     WHERE id = p_request_id;
    PERFORM public.write_audit('CASH_RETURN_REJECTED', 'refund_requests', p_request_id::text,
      jsonb_build_object('order_id', v_req.order_id, 'note', btrim(p_note)));
    INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
    VALUES (v_req.user_id, 'تم رفض طلب الإرجاع', btrim(p_note), 'order',
            jsonb_build_object('order_id', v_req.order_id, 'refund_request_id', p_request_id, 'status', 'rejected'), true);
    RETURN jsonb_build_object('ok', true, 'code', 'OK', 'status', 'rejected');
  END IF;

  IF p_condition_ok IS NOT TRUE THEN
    RETURN jsonb_build_object('ok', false, 'code', 'CONDITION_NOT_OK');
  END IF;
  IF p_return_delivery_fee IS NOT NULL AND p_return_delivery_fee < 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_FEE');
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = v_req.order_id FOR UPDATE;
  IF v_order.id IS NULL OR v_order.payment_status <> 'paid' OR v_order.payment_method <> 'cash' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_REFUNDABLE');
  END IF;
  SELECT type INTO v_merchant_type FROM public.merchants WHERE id = v_order.merchant_id;
  IF v_merchant_type IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'MERCHANT_NOT_FOUND');
  END IF;
  IF v_merchant_type IN ('food','restaurants','fast_food','restaurant','grocery',
      'supermarket','fruits','meat','seafood','bakery','sweets','cafe','dairy',
      'butcher','spices','drinks') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FOOD_OR_DRINK');
  END IF;

  v_fee := round(coalesce(p_return_delivery_fee, v_order.delivery_fee, 0), 2);
  v_back := greatest(round(coalesce(v_req.goods_amount, v_req.amount), 2) - v_fee, 0);

  UPDATE public.refund_requests
     SET status = 'approved', approved_amount = v_back,
         goods_amount = coalesce(v_req.goods_amount, v_req.amount),
         return_delivery_fee = v_fee, cash_back = v_back, condition_ok = true,
         review_note = nullif(btrim(p_note), ''), reviewed_by = v_uid, reviewed_at = now()
   WHERE id = p_request_id;

  PERFORM public.write_audit('CASH_RETURN_APPROVED', 'refund_requests', p_request_id::text,
    jsonb_build_object('order_id', v_req.order_id, 'goods_amount', v_req.goods_amount,
      'return_delivery_fee', v_fee, 'cash_back', v_back));
  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (v_req.user_id, 'تم قبول طلب الإرجاع',
          'المبلغ المسترد نقدًا: ' || v_back::text || ' ج.م عند استلام المرتجع.', 'order',
          jsonb_build_object('order_id', v_req.order_id, 'refund_request_id', p_request_id, 'status', 'approved', 'cash_back', v_back), true);
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'status', 'approved',
                            'cash_back', v_back, 'return_delivery_fee', v_fee);
END $$;

CREATE OR REPLACE FUNCTION public.confirm_cash_return_handed(p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_req public.refund_requests%rowtype;
BEGIN
  IF v_uid IS NULL OR NOT public.has_financial_permission(v_uid, 'review_refund') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  SELECT * INTO v_req FROM public.refund_requests WHERE id = p_request_id FOR UPDATE;
  IF v_req.id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF v_req.kind <> 'return' OR v_req.status <> 'approved' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATUS', 'current_status', v_req.status);
  END IF;
  IF v_req.cash_handed_at IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_HANDED');
  END IF;
  UPDATE public.refund_requests
     SET cash_handed_at = now(), cash_handed_by = v_uid
   WHERE id = p_request_id;
  PERFORM public.write_audit('CASH_RETURN_HANDED', 'refund_requests', p_request_id::text,
    jsonb_build_object('order_id', v_req.order_id, 'cash_back', v_req.cash_back));
  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (v_req.user_id, 'تم تسليم المبلغ المسترد',
          'تم إعادة ' || coalesce(v_req.cash_back, 0)::text || ' ج.م نقدًا إليك.', 'order',
          jsonb_build_object('order_id', v_req.order_id, 'refund_request_id', p_request_id, 'status', 'handed'), true);
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'status', 'handed');
END $$;

CREATE OR REPLACE FUNCTION public.order_return_eligibility(p_order_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER STABLE SET search_path TO 'public', 'pg_temp' AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_order public.orders%rowtype;
  v_merchant_type text;
  v_goods numeric;
  v_live boolean;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id;
  IF v_order.id IS NULL OR v_order.user_id IS DISTINCT FROM v_uid THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF v_order.status <> 'delivered' THEN
    RETURN jsonb_build_object('ok', true, 'eligible', false, 'code', 'NOT_DELIVERED', 'status', v_order.status);
  END IF;
  IF v_order.payment_method <> 'cash' THEN
    RETURN jsonb_build_object('ok', true, 'eligible', false, 'code', 'NOT_CASH_ORDER', 'payment_method', v_order.payment_method);
  END IF;
  IF v_order.payment_status <> 'paid' THEN
    RETURN jsonb_build_object('ok', true, 'eligible', false, 'code', 'NOT_REFUNDABLE', 'payment_status', v_order.payment_status);
  END IF;
  IF v_order.created_at < now() - interval '14 days' THEN
    RETURN jsonb_build_object('ok', true, 'eligible', false, 'code', 'WINDOW_EXPIRED');
  END IF;
  SELECT type INTO v_merchant_type FROM public.merchants WHERE id = v_order.merchant_id;
  IF v_merchant_type IS NULL THEN
    RETURN jsonb_build_object('ok', true, 'eligible', false, 'code', 'MERCHANT_NOT_FOUND');
  END IF;
  IF v_merchant_type IN ('food','restaurants','fast_food','restaurant','grocery',
      'supermarket','fruits','meat','seafood','bakery','sweets','cafe','dairy',
      'butcher','spices','drinks') THEN
    RETURN jsonb_build_object('ok', true, 'eligible', false, 'code', 'FOOD_OR_DRINK');
  END IF;
  v_goods := round(greatest(v_order.total_amount - coalesce(v_order.delivery_fee, 0), 0), 2);
  IF v_goods <= 0 THEN
    RETURN jsonb_build_object('ok', true, 'eligible', false, 'code', 'NOT_REFUNDABLE');
  END IF;
  v_live := EXISTS (SELECT 1 FROM public.refund_requests
                     WHERE order_id = p_order_id AND status IN ('pending','approved'));
  IF v_live THEN
    RETURN jsonb_build_object('ok', true, 'eligible', false, 'code', 'ALREADY_REQUESTED');
  END IF;
  RETURN jsonb_build_object('ok', true, 'eligible', true, 'code', 'OK',
                            'goods_amount', v_goods,
                            'delivery_fee', round(coalesce(v_order.delivery_fee, 0), 2));
END $$;

REVOKE ALL ON FUNCTION public.request_cash_return(uuid, text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_review_cash_return(uuid, boolean, text, boolean, numeric) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.confirm_cash_return_handed(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.request_cash_return(uuid, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_review_cash_return(uuid, boolean, text, boolean, numeric) TO authenticated;
GRANT EXECUTE ON FUNCTION public.confirm_cash_return_handed(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.order_return_eligibility(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.order_return_eligibility(uuid) TO authenticated;

DO $verify724$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'refund_requests'
                    AND column_name IN ('kind','goods_amount','return_delivery_fee',
                      'cash_back','cash_handed_at','cash_handed_by','condition_ok')
                  GROUP BY table_name HAVING count(*) = 7) THEN
    RAISE EXCEPTION '724 verify: refund_requests return columns missing';
  END IF;
  IF (SELECT md5(prosrc) FROM pg_proc
       WHERE oid = 'public.request_refund(uuid,text,text,numeric)'::regprocedure)
     <> 'da67f05ca9222f72ae7cecbf2feb9c4f' THEN
    RAISE EXCEPTION '724 verify: request_refund was not replaced by the 724 body';
  END IF;
  IF (SELECT md5(prosrc) FROM pg_proc
       WHERE oid = 'public.admin_review_refund(uuid,boolean,text,numeric)'::regprocedure)
     <> 'c5c6f4ee97f5a206913bf82fdf5abc2d' THEN
    RAISE EXCEPTION '724 verify: admin_review_refund was not replaced by the 724 body';
  END IF;
  IF (SELECT md5(prosrc) FROM pg_proc
       WHERE oid = 'public.admin_list_refund_requests(text,integer)'::regprocedure)
     <> '713e5029ef76fc6bfc93df8181d84d66' THEN
    RAISE EXCEPTION '724 verify: admin_list_refund_requests was not replaced by the 724 body';
  END IF;
  IF to_regprocedure('public.order_return_eligibility(uuid)') IS NULL THEN
    RAISE EXCEPTION '724 verify: order_return_eligibility is missing';
  END IF;
  IF to_regprocedure('public.request_cash_return(uuid,text,text)') IS NULL
     OR to_regprocedure('public.admin_review_cash_return(uuid,boolean,text,boolean,numeric)') IS NULL
     OR to_regprocedure('public.confirm_cash_return_handed(uuid)') IS NULL THEN
    RAISE EXCEPTION '724 verify: a new cash-return function is missing';
  END IF;
  IF position('CASH_USE_RETURN' IN (SELECT prosrc FROM pg_proc
       WHERE oid = 'public.request_refund(uuid,text,text,numeric)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '724 verify: request_refund lost the cash gate';
  END IF;
END
$verify724$;
