-- PIN RULE: every md5 pin that names the body this migration INSTALLS must
-- be computed from a clean apply of the migration (md5 of pg_proc.prosrc, or
-- of the text between the function's dollar-quote tags in the migration),
-- never copied from the pre-migration body and never carried over after the
-- migration text changes. Renumbering edits comments inside the body and
-- changes its hash: recompute the pin whenever the migration file changes.
-- Only the pre-image pin comes from the old (live) body.

-- Rollback for 679: cancel_ride_lifecycle goes back to the pinned live
-- pre-image (baseline body), so a captain cancel sends no notice to the
-- customer again.
--
-- WARNING: after this rollback the customer hears nothing when their
-- captain cancels (R4-CAP-06 returns): the only cancellation notice they
-- ever see is the misleading "Your order was cancelled / changed_mind" one
-- from cancelling the order themselves afterwards. That is the pre-679
-- behaviour, restored deliberately.
--
-- The signature, SECURITY DEFINER flag, search_path and grants are
-- unchanged, so CREATE OR REPLACE is enough. Both directions are pinned:
-- the body being replaced must be the 679 body, and the restored body must
-- hash back to the live pre-image md5 89e175d7e4c7f7023881338201a5d7d5
-- (length 4062). Run as the migration owner (postgres). No top-level
-- BEGIN/COMMIT.

DO $rollback$
DECLARE
  v_oid oid := 'public.cancel_ride_lifecycle(uuid,text,text)'::regprocedure;
  v_src text;
  c_679_md5 constant text := '90527eae1133f2a634132b6c3eae95fd';
  c_pre_md5 constant text := '89e175d7e4c7f7023881338201a5d7d5';
  v_old text := $fn$CREATE OR REPLACE FUNCTION public.cancel_ride_lifecycle(p_ride_id uuid, p_by text, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $body$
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
$body$
;$fn$;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = v_oid;
  IF md5(v_src) <> c_679_md5 THEN
    RAISE EXCEPTION '679 rollback aborted: live body is not the 679 body';
  END IF;
  EXECUTE v_old;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = v_oid;
  IF md5(v_src) <> c_pre_md5 THEN
    RAISE EXCEPTION '679 rollback aborted: restored body does not match the pre-image';
  END IF;
END
$rollback$;
