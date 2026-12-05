-- 801: a shop that accepted an order and then finds it cannot fill it has no
-- way out. cancel_order answers FORBIDDEN to a merchant (its non-customer
-- branch requires _admin_write_scope plus ORDER_CANCEL), and
-- merchant_reject_order (613) is pending-only, so once the shop taps accept
-- the order can only sit there: no timer closes it and the customer waits.
--
-- WHAT THIS FILE DOES
--   merchant_cancel_order(p_order_id uuid, p_reason text) returns jsonb
--     * merchant owner of that shop, or an admin holding ORDER_CANCEL in the
--       regional write scope: the same two-path gate merchant_reject_order
--       uses (613).
--     * allowed while the order is accepted and not yet picked up:
--       confirmed, preparing, ready. delivering answers OUT_FOR_DELIVERY,
--       pending answers USE_REJECT (merchant_reject_order already handles it),
--       delivered and cancelled answer NOT_CANCELLABLE.
--     * a reason is required (REASON_REQUIRED, max 300 chars) and is stored
--       as cancelled_reason with cancelled_by = 'merchant'.
--     * cancels through _finalize_order_cancel, so the restock, the coupon
--       release, the wallet refund and the ride release happen exactly once,
--       and the customer hears it from notify_order_events with the reason
--       (plus the refund notice 785 adds). This function sends no notice of
--       its own, so nothing is duplicated.
--     * records cancel_code = 'MERCHANT_CANCELLED', so a shop's post-accept
--       cancellations are countable later without parsing Arabic text.
--     * no fee, no penalty, no new setting: the shop gets a way out, nobody
--       is charged for it.
--   A captain who has already accepted is NOT overridden here: the call
--   answers CAPTAIN_ASSIGNED and cancels nothing. That case carries a real
--   captain cost and belongs to the owner's decision (see the PR body), so
--   this function refuses rather than inventing a rule.
--
-- ROLLBACK: supabase/rollback/801_merchant_cancel_after_accept_rollback.sql

-- ───────────────────────────── A0: preconditions ─────────────────────────
DO $a0$
BEGIN
  IF to_regprocedure('public._finalize_order_cancel(uuid,text,text,boolean,boolean,boolean,text)') IS NULL THEN
    RAISE EXCEPTION '801 A0: _finalize_order_cancel is missing (601)';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'orders'
                    AND column_name = 'cancel_code') THEN
    RAISE EXCEPTION '801 A0: orders.cancel_code is missing (787 must be applied first)';
  END IF;
  IF to_regprocedure('public.merchant_reject_order(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '801 A0: merchant_reject_order is missing (613)';
  END IF;
END $a0$;

-- ─────────── the shop's own cancel, once it has accepted the order ────────
CREATE OR REPLACE FUNCTION public.merchant_cancel_order(p_order_id uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_order public.orders%rowtype;
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_captain boolean := false;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  IF p_order_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_REQUEST');
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;

  -- Two paths, exactly as merchant_reject_order (613): the shop's own owner,
  -- or an admin with ORDER_CANCEL inside the regional write scope.
  IF NOT EXISTS (SELECT 1 FROM public.merchants m
                  WHERE m.id = v_order.merchant_id AND m.owner_user_id = v_uid)
     AND NOT (public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(v_order.merchant_id)))
              AND public.admin_has_permission('ORDER_CANCEL')) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;

  IF v_reason IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED');
  END IF;
  IF char_length(v_reason) > 300 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REASON_TOO_LONG', 'max', 300);
  END IF;

  IF v_order.status = 'pending' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'USE_REJECT', 'status', v_order.status);
  END IF;
  IF v_order.status IN ('delivered', 'cancelled') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_CANCELLABLE', 'status', v_order.status);
  END IF;
  IF v_order.status = 'delivering' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'OUT_FOR_DELIVERY', 'status', v_order.status);
  END IF;
  IF v_order.status NOT IN ('confirmed', 'preparing', 'ready') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_CANCELLABLE', 'status', v_order.status);
  END IF;

  -- A captain who already accepted has a real cost attached to the trip. This
  -- function does not override that decision; the owner decides how it is
  -- handled, so the shop gets a code it can act on instead of a silent
  -- cancellation that charges someone.
  SELECT EXISTS (
    SELECT 1 FROM public.ride_requests rr
      JOIN public.rides r ON r.id = rr.ride_id
     WHERE r.order_id = p_order_id AND rr.status = 'accepted'
  ) OR v_order.driver_id IS NOT NULL INTO v_captain;
  IF v_captain THEN
    RETURN jsonb_build_object('ok', false, 'code', 'CAPTAIN_ASSIGNED', 'status', v_order.status);
  END IF;

  PERFORM public._finalize_order_cancel(p_order_id, 'merchant', v_reason, true, true, true, 'system');
  UPDATE public.orders SET cancel_code = 'MERCHANT_CANCELLED' WHERE id = p_order_id;

  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'status', 'cancelled',
                            'refunded', v_order.payment_status = 'paid',
                            'coupon_released', v_order.coupon_id IS NOT NULL);
END;
$function$;
REVOKE ALL ON FUNCTION public.merchant_cancel_order(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_cancel_order(uuid, text) TO authenticated;

-- ───────────────────────────── postcheck ─────────────────────────────────
DO $post$
BEGIN
  IF to_regprocedure('public.merchant_cancel_order(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '801 postcheck: merchant_cancel_order missing';
  END IF;
  IF has_function_privilege('anon', 'public.merchant_cancel_order(uuid,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '801 postcheck: anon can execute merchant_cancel_order';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.merchant_cancel_order(uuid,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '801 postcheck: authenticated cannot execute merchant_cancel_order';
  END IF;
  IF position('_finalize_order_cancel' in
              (SELECT prosrc FROM pg_proc WHERE oid = 'public.merchant_cancel_order(uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '801 postcheck: merchant_cancel_order does not use the shared finalizer';
  END IF;
  IF position('CAPTAIN_ASSIGNED' in
              (SELECT prosrc FROM pg_proc WHERE oid = 'public.merchant_cancel_order(uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '801 postcheck: merchant_cancel_order does not guard the accepted-captain case';
  END IF;
  IF EXISTS (SELECT 1 FROM public.cashier_policy_pin_drift()) THEN
    RAISE EXCEPTION '801 postcheck: a 471 pin drifted (this file changes no policy or grant): %',
      (SELECT string_agg(d, ', ') FROM public.cashier_policy_pin_drift() AS d);
  END IF;
  RAISE NOTICE '801 postcheck: merchant_cancel_order is in place and closed to anon';
END $post$;
