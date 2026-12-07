-- 1124: a customer cannot request a return once the handoff has happened.
--
-- WHY. Owner ruling, 2026-12-07 (voice, relayed to this lane): as soon as the
-- customer receives the order and gives the delivery QR, there is NO RETURN IN
-- THE APP. Anything after that goes through support - the customer contacts
-- support, support contacts the shop, and they agree between them. His reason
-- is the design rationale, not a detail: an order will almost never be
-- cancelled by the customer after receiving it. They rate it and complain, they
-- do not return it. So the path is removed rather than hardened.
--
-- WHAT. request_refund (457) is the only writer of refund_requests: git grep
-- finds no other INSERT into that table and no SQL caller of the function. It
-- is therefore the whole of the customer return path on the server, and a
-- hidden button would leave it callable by any customer client. It gains one
-- guard, placed after the ownership check and before everything else: once the
-- handoff has happened it answers ok:false with the code RETURN_AFTER_HANDOFF
-- and writes nothing.
--
-- ROWS THAT ALREADY EXIST: NONE. Production's refund_requests holds no rows at
-- all, none pending - read at 18:07 on 2026-12-07 by the lane that holds the
-- connection. The table itself exists (to_regclass finds it, with the columns
-- 457 gives it) and it is the only table in public whose name contains
-- 'refund', so this is no rows rather than no table. Nothing is stranded by
-- this migration and the admin queue inherits nothing.
--
-- That emptiness is a fact about today, not a property of the design. A row created
-- before 1124 would stay pending and the admin queue could still approve it,
-- deliberately: a support-approved return still has to be settled somewhere,
-- and the queue is where it happens. The support-side creator is not built, so
-- nothing can create such a row now.
--
-- THE BOUNDARY IS THE QR, NOT THE WORD 'delivered'. The goods change hands when
-- captain_confirm_delivery_code records orders.delivery_code_used_at (896:123),
-- which is a different moment from orders.status becoming 'delivered' (the
-- delivery confirmations set that separately, e.g. 000_baseline:6578). The
-- guard keys on either, because either one means the customer has the order.
--
-- READ THIS BEFORE CALLING THE REST OF THE BODY DEAD. Every order that survives
-- the guard is not delivered, and the next check refuses it as NOT_DELIVERED
-- exactly as it does today; every delivered order is refused above. So the
-- eligibility checks below the guard - paid, 14 days, three requests, one live
-- request, amount - cannot fire while the guard stands. They are kept verbatim
-- rather than deleted: the rollback restores this body to the byte, and this is
-- the shape a support-side path would reuse if the owner ever reopens a
-- pre-handoff return. They are not evidence that a pre-handoff return is
-- reachable today.
--
-- ONE CONSEQUENCE, STATED SO IT IS NOT MISTAKEN FOR A REGRESSION. A delivered
-- order that is unpaid, already refunded, or outside the 14-day window used to
-- answer NOT_REFUNDABLE or WINDOW_EXPIRED. It now answers RETURN_AFTER_HANDOFF,
-- because the guard is the first thing a delivered order meets. That is the
-- ruling, not a change of policy about those orders, and the two suites that
-- asserted the old codes are updated in the same change (457 harness).
--
-- NOT IN THIS MIGRATION, deliberately: the support-side return path,
-- admin_review_refund and admin_settle_customer_refund_from_merchant_insurance
-- are untouched. Whether the shop hands cash back or the platform reverses a
-- wallet payment is a fork the owner has not settled, and the two need
-- different records.
--
-- NUMBER. 1124. Every remote branch scanned: high-water on refs is 1120, and
-- the allocator's 1123 is not on a ref yet. Numbers are reassigned at merge
-- (CONTRIBUTING), so the merger's number wins over this one.
--
-- PROVEN. supabase/harness/1124_handoff_refusal_harness.sh, red on the 457 body
-- and green on this one, on PostgreSQL 16.2 with the function's own schema
-- shape. Three cases at the boundary: delivered with the code used, delivered
-- without it, and pre-handoff.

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

  -- 1124: the handoff closes the customer return path. Keyed on the QR
  -- (delivery_code_used_at) OR the delivered status, because the two are set by
  -- different writers and either one means the customer has the goods.
  IF v_order.delivery_code_used_at IS NOT NULL OR v_order.status = 'delivered' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'RETURN_AFTER_HANDOFF');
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
END $$;

-- Postcheck: the guard is in the body that is actually installed, not only in
-- the file. A CREATE OR REPLACE that silently kept an older body would leave
-- the ruling unenforced while the migration reports success.
DO $$
DECLARE v_def text;
BEGIN
  IF to_regprocedure('public.request_refund(uuid,text,text,numeric)') IS NULL THEN
    RAISE EXCEPTION '1124: request_refund is missing';
  END IF;
  IF NOT (SELECT prosecdef FROM pg_proc
           WHERE oid = 'public.request_refund(uuid,text,text,numeric)'::regprocedure) THEN
    RAISE EXCEPTION '1124: request_refund is not SECURITY DEFINER';
  END IF;
  v_def := pg_get_functiondef('public.request_refund(uuid,text,text,numeric)'::regprocedure);
  IF position('RETURN_AFTER_HANDOFF' in v_def) = 0 THEN
    RAISE EXCEPTION '1124 postcheck: the handoff guard is not in the installed body';
  END IF;
  IF position('delivery_code_used_at' in v_def) = 0 THEN
    RAISE EXCEPTION '1124 postcheck: the guard does not key on the QR (delivery_code_used_at)';
  END IF;
END $$;
