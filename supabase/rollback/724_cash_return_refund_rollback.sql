-- Rollback for 724: the cash-return flow goes away and the 457/601 refund
-- path is restored byte-identical to its pre-724 bodies.
--
-- WARNING: after this rollback a cash order can again be refunded to the
-- customer wallet (the 457 behaviour), and no cash return can be requested -
-- that is the pre-724 behaviour, restored deliberately. Any return request
-- rows created after 724 keep their rows but lose the return columns, so
-- review them before rolling back.
--
-- Both directions are pinned: each body being replaced must be the 724 body,
-- and each restored body must hash back to the pinned pre-image. Run as the
-- migration owner (postgres). No top-level BEGIN/COMMIT.

DO $rollback724$
DECLARE
  v_src text;
  v_rr_old text := $fn$CREATE OR REPLACE FUNCTION public.request_refund(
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
END $$;$fn$;
  v_arr_old text := $fn$CREATE OR REPLACE FUNCTION public.admin_review_refund(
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
END $$;$fn$;
  v_alr_old text := $fn$CREATE OR REPLACE FUNCTION public.admin_list_refund_requests(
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
             o.merchant_name, o.total_amount AS order_total, o.payment_method
        FROM public.refund_requests r JOIN public.orders o ON o.id = r.order_id
       WHERE (p_status IS NULL OR p_status = 'all' OR r.status = p_status)
       ORDER BY r.created_at
       LIMIT least(greatest(coalesce(p_limit, 50), 1), 200)) x), '[]'::jsonb));
END $$;$fn$;
BEGIN
  IF to_regprocedure('public.request_refund(uuid,text,text,numeric)') IS NULL THEN
    RAISE NOTICE '724 rollback: request_refund is missing; nothing to do';
    RETURN;
  END IF;
  v_src := (SELECT prosrc FROM pg_proc WHERE oid = 'public.request_refund(uuid,text,text,numeric)'::regprocedure);
  IF md5(v_src) = '5b1ff83c2e897cf7e8f04d45cc2bda8f' THEN
    RAISE NOTICE '724 rollback: request_refund already rolled back';
  ELSIF md5(v_src) <> 'da67f05ca9222f72ae7cecbf2feb9c4f' THEN
    RAISE EXCEPTION '724 rollback: request_refund body (md5 %) is not the 724 body (%); review by hand', md5(v_src), 'da67f05ca9222f72ae7cecbf2feb9c4f';
  ELSE
    EXECUTE v_rr_old;
    v_src := (SELECT prosrc FROM pg_proc WHERE oid = 'public.request_refund(uuid,text,text,numeric)'::regprocedure);
    IF md5(v_src) <> '5b1ff83c2e897cf7e8f04d45cc2bda8f' OR length(v_src) <> 2356 THEN
      RAISE EXCEPTION '724 rollback: request_refund restore failed (md5 %, length %)', md5(v_src), length(v_src);
    END IF;
  END IF;

  v_src := (SELECT prosrc FROM pg_proc WHERE oid = 'public.admin_review_refund(uuid,boolean,text,numeric)'::regprocedure);
  IF md5(v_src) = '4dda54780a7db30eed119e24b20e900e' THEN
    RAISE NOTICE '724 rollback: admin_review_refund already rolled back';
  ELSIF md5(v_src) <> 'c5c6f4ee97f5a206913bf82fdf5abc2d' THEN
    RAISE EXCEPTION '724 rollback: admin_review_refund body (md5 %) is not the 724 body (%); review by hand', md5(v_src), 'c5c6f4ee97f5a206913bf82fdf5abc2d';
  ELSE
    EXECUTE v_arr_old;
    v_src := (SELECT prosrc FROM pg_proc WHERE oid = 'public.admin_review_refund(uuid,boolean,text,numeric)'::regprocedure);
    IF md5(v_src) <> '4dda54780a7db30eed119e24b20e900e' OR length(v_src) <> 3712 THEN
      RAISE EXCEPTION '724 rollback: admin_review_refund restore failed (md5 %, length %)', md5(v_src), length(v_src);
    END IF;
  END IF;

  v_src := (SELECT prosrc FROM pg_proc WHERE oid = 'public.admin_list_refund_requests(text,integer)'::regprocedure);
  IF md5(v_src) = '2d27b742374b5694c43cf2392bfbe286' THEN
    RAISE NOTICE '724 rollback: admin_list_refund_requests already rolled back';
  ELSIF md5(v_src) <> '713e5029ef76fc6bfc93df8181d84d66' THEN
    RAISE EXCEPTION '724 rollback: admin_list_refund_requests body (md5 %) is not the 724 body (%); review by hand', md5(v_src), '713e5029ef76fc6bfc93df8181d84d66';
  ELSE
    EXECUTE v_alr_old;
    v_src := (SELECT prosrc FROM pg_proc WHERE oid = 'public.admin_list_refund_requests(text,integer)'::regprocedure);
    IF md5(v_src) <> '2d27b742374b5694c43cf2392bfbe286' OR length(v_src) <> 829 THEN
      RAISE EXCEPTION '724 rollback: admin_list_refund_requests restore failed (md5 %, length %)', md5(v_src), length(v_src);
    END IF;
  END IF;

  DROP FUNCTION IF EXISTS public.request_cash_return(uuid, text, text);
  DROP FUNCTION IF EXISTS public.admin_review_cash_return(uuid, boolean, text, boolean, numeric);
  DROP FUNCTION IF EXISTS public.confirm_cash_return_handed(uuid);
  DROP FUNCTION IF EXISTS public.order_return_eligibility(uuid);

  ALTER TABLE public.refund_requests
    DROP COLUMN IF EXISTS kind,
    DROP COLUMN IF EXISTS goods_amount,
    DROP COLUMN IF EXISTS return_delivery_fee,
    DROP COLUMN IF EXISTS cash_back,
    DROP COLUMN IF EXISTS cash_handed_at,
    DROP COLUMN IF EXISTS cash_handed_by,
    DROP COLUMN IF EXISTS condition_ok;
END
$rollback724$;
