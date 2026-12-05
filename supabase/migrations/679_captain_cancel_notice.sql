-- 679 (R4-CAP-06): when a captain cancels after accepting, the customer
-- gets a correct notice — the captain cancelled, the order did not.
--
-- Live hole, proven on prod 2026-12-04 (Round 4, captain team): a captain
-- accepted order "b", then cancelled; the order went back to "ready" and
-- searched for a captain (good), but the customer got no notice at all from
-- the cancel itself. The only cancellation notice the customer ever saw was
-- the one from cancelling the order themselves afterwards: "Your order was
-- cancelled" with the raw body "changed_mind" — blaming the customer, with
-- the wrong reason, for the captain's cancel.
--
-- Fix: cancel_ride_lifecycle now notifies the customer (via _notify_user,
-- Arabic/English by users.language) in the driver-cancel branch: the
-- captain cancelled the delivery and another captain is being sought; the
-- order itself was not cancelled. Idempotency key driver-cancel-<ride_id>.
-- The exclusion rule itself is UNCHANGED: the cancelling captain is still
-- never re-offered the same ride (owner decision #12 — whether the
-- permanent exclusion stays is for the owner, not this PR), and the
-- redispatch, order status and trip events are untouched.
--
-- Pre-image, pinned: the live baseline body was reproduced byte-for-byte
-- from supabase/migrations/000_baseline.sql — prosrc md5
-- 89e175d7e4c7f7023881338201a5d7d5, length 4062. The gate below aborts on
-- any drift, so this file can never patch a body it was not written
-- against. Security reviewer to confirm the pin against live prod before
-- apply.
--
-- No top-level BEGIN/COMMIT: the applier owns the transaction.
-- Apply order: after 678. Rollback:
-- supabase/rollback/679_captain_cancel_notice_rollback.sql.

DO $pre679$
BEGIN
  IF md5((SELECT prosrc FROM pg_proc
          WHERE oid = 'public.cancel_ride_lifecycle(uuid,text,text)'::regprocedure))
     <> '89e175d7e4c7f7023881338201a5d7d5' THEN
    RAISE EXCEPTION '679 aborted: cancel_ride_lifecycle pre-image md5 mismatch - re-pin from prod';
  END IF;
END
$pre679$;

CREATE OR REPLACE FUNCTION public.cancel_ride_lifecycle(p_ride_id uuid, p_by text, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  r rides%ROWTYPE;
  v_is_rider BOOLEAN;
  v_is_driver BOOLEAN;
  v_driver_id uuid;
  v_dispatch jsonb;
  v_offered boolean;
  v_cancel jsonb;
BEGIN
  SELECT * INTO r FROM rides WHERE id = p_ride_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'reason', 'not_found');
  END IF;
  v_is_rider := (r.rider_id = auth.uid());
  SELECT id INTO v_driver_id FROM drivers WHERE user_id = auth.uid() AND id = r.driver_id;
  v_is_driver := (v_driver_id IS NOT NULL);
  IF auth.uid() IS NULL OR NOT (COALESCE(v_is_rider,false) OR COALESCE(v_is_driver,false)) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'forbidden');
  END IF;
  IF r.status IN ('completed','cancelled') THEN
    RETURN jsonb_build_object('success', false, 'reason', 'invalid_transition');
  END IF;

  -- Goods are physically with the driver: a plain cancellation would erase
  -- custody. This is an incident, not a cancel.
  IF r.status = 'inTrip' THEN
    RETURN jsonb_build_object('success', false, 'reason', 'in_custody');
  END IF;

  -- Driver backs out before pickup: keep the customer's delivery alive and
  -- re-offer it to other drivers automatically.
  IF v_is_driver AND r.status IN ('matched','arrived') THEN
    UPDATE ride_requests SET status = 'cancelled', responded_at = NOW()
      WHERE ride_id = p_ride_id AND driver_id = v_driver_id AND status = 'accepted';
    UPDATE ride_requests SET status = 'expired', responded_at = NOW()
      WHERE ride_id = p_ride_id AND status = 'offered';
    UPDATE driver_locations SET ride_id = NULL WHERE ride_id = p_ride_id;
    UPDATE rides SET status = 'searching', driver_id = NULL,
      cancellation_reason = p_reason, cancelled_by = 'driver'
      WHERE id = p_ride_id;
    INSERT INTO trip_events (ride_id, event_type, actor)
      VALUES (p_ride_id, 'driver_cancelled_redispatch', 'driver');

    v_dispatch := public._dispatch_delivery_internal(p_ride_id, 25.0, 15);
    v_offered := COALESCE((v_dispatch->>'success')::boolean, false);

    UPDATE public.orders
       SET driver_id = NULL,
           dispatch_status = CASE WHEN v_offered THEN 'OFFERED' ELSE 'PENDING_DISPATCH' END,
           updated_at = now()
     WHERE id = r.order_id
       AND status NOT IN ('cancelled','delivered');

    -- 679 (R4-CAP-06): the customer must hear that the CAPTAIN cancelled,
    -- not that the order was cancelled. Until now this branch sent no
    -- notice at all, so the customer only learned anything when they
    -- cancelled the order themselves afterwards — and that notice then
    -- said "Your order was cancelled" with the raw reason code
    -- (changed_mind), blaming the customer for the captain's cancel.
    -- The order itself is NOT cancelled here (it goes back to searching),
    -- so this is a redispatch notice, not a cancellation notice.
    IF r.order_id IS NOT NULL AND r.rider_id IS NOT NULL THEN
      PERFORM public._notify_user(r.rider_id,
        U&'\0623\0644\063A\0649 \0627\0644\0643\0627\0628\062A\0646 \0627\0644\062A\0648\0635\064A\0644',
        U&'\0623\0644\063A\0649 \0627\0644\0643\0627\0628\062A\0646 \0627\0644\062A\0648\0635\064A\0644 \0648\062C\0627\0631\064D \0627\0644\0628\062D\062B \0639\0646 \0643\0627\0628\062A\0646 \0622\062E\0631 \0644\064A\0643\0645\0644 \0637\0644\0628\0643. \0637\0644\0628\0643 \0646\0641\0633\0647 \0644\0645 \064A\062A\0644\063A\064E.',
        U&'The captain cancelled the delivery',
        U&'The captain cancelled the delivery and we are looking for another captain to complete your order. Your order was not cancelled.',
        'order', 'order', r.order_id, 'driver_cancelled',
        '/orders/' || r.order_id::text || '/tracking',
        'driver-cancel-' || p_ride_id::text);
    END IF;

    RETURN jsonb_build_object('success', true, 'status', 'redispatching',
      'offered', v_offered,
      'dispatch_reason', v_dispatch->>'reason');
  END IF;

  -- 194: a customer (rider) cancel with a linked order goes through
  -- cancel_order so the monthly ladder, finalization and notifications all
  -- fire exactly as on the orders screen. cancel_order's finalizer also
  -- cancels this ride (same order_id), so only the peripheral cleanup stays.
  IF v_is_rider AND r.order_id IS NOT NULL THEN
    v_cancel := public.cancel_order(r.order_id, p_reason);
    IF NOT COALESCE((v_cancel->>'ok')::boolean, false) THEN
      RETURN jsonb_build_object('success', false,
        'reason', lower(coalesce(v_cancel->>'code', 'cancel_failed')),
        'detail', v_cancel);
    END IF;
    UPDATE ride_requests SET status = 'expired', responded_at = NOW()
      WHERE ride_id = p_ride_id AND status = 'offered';
    UPDATE driver_locations SET ride_id = NULL WHERE ride_id = p_ride_id;
    INSERT INTO trip_events (ride_id, event_type, actor)
      VALUES (p_ride_id, 'cancelled', 'rider');
    RETURN jsonb_build_object('success', true, 'status', 'cancelled');
  END IF;

  UPDATE rides SET status = 'cancelled', cancelled_at = NOW(),
    cancellation_reason = p_reason,
    cancelled_by = CASE WHEN v_is_driver THEN 'driver' ELSE 'rider' END
  WHERE id = p_ride_id;

  UPDATE ride_requests SET status = 'expired', responded_at = NOW()
    WHERE ride_id = p_ride_id AND status = 'offered';
  UPDATE driver_locations SET ride_id = NULL WHERE ride_id = p_ride_id;

  INSERT INTO trip_events (ride_id, event_type, actor)
    VALUES (p_ride_id, 'cancelled', CASE WHEN v_is_driver THEN 'driver' ELSE 'rider' END);
  RETURN jsonb_build_object('success', true, 'status', 'cancelled');
END;
$function$
;
