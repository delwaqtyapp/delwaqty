-- 602: admin_update_delivery_status — a validating RPC for admin delivery
-- status changes. Replaces the direct PostgREST update on `rides` that the
-- admin deliveries page used to do.
--
-- Why this exists (admin sweep F10): the page offered every transition from
-- every state (pending -> delivered, delivered -> cancelled, ...), with no
-- confirmation and no row-match check, and it wrote values (`delivered`,
-- `picked_up`, `confirmed`) that are not even in `rides_status_check`
-- (searching/matched/arrived/inTrip/completed/cancelled), so the write
-- failed in the DB while the UI reported success. The source of truth is
-- `rides.status`; `delivery_status` is synced from it by the
-- `sync_delivery_status` trigger, so this RPC takes a `rides.status` value
-- and lets the trigger do the syncing (inTrip -> in_transit, completed ->
-- delivered). `picked_up` is not a separate target: the driver flow records
-- it as inTrip with picked_up_at set, which this RPC mirrors.
--
-- Legal transitions (rides.status):
--   searching  -> matched, cancelled
--   matched    -> arrived, cancelled
--   arrived    -> inTrip, cancelled
--   inTrip     -> completed (a cancel of an inTrip delivery is refused
--                 with IN_CUSTODY: the goods are with the driver, so it is
--                 an incident, not a cancel; same rule as cancel_ride_lifecycle)
--   completed / cancelled -> terminal, no transitions
-- Completing runs _record_delivery_earnings (idempotent: one earnings /
-- commission pair per ride) and clears driver_locations.ride_id. Cancelling also closes the ride's open
-- ride_requests (accepted -> cancelled, offered -> expired) and clears
-- driver_locations.ride_id, like cancel_ride_lifecycle.
-- Cancelling needs ORDER_CANCEL; every other step needs ORDER_MANAGE.
-- Region scope follows 592: the ride's merchant region must be in the
-- caller's write scope (unresolvable / merchant-less rides: owner or
-- country admin only, via _admin_write_scope(NULL)).
-- Business failures are returned as {ok:false, code} (never raised), the
-- same shape update_order_status uses, so the client can show a message.
--
-- Guards (security/code review of #387):
--   * Rides linked to an order (order_id IS NOT NULL) are refused for
--     completed / cancelled with LINKED_TO_ORDER. The sync_linked_delivery_order
--     trigger would flip the order with no order-side checks, and this RPC
--     has no refund / restock / coupon path; those moves go through
--     update_order_status, whose cancel path runs _finalize_order_cancel
--     (refund, restock, coupon release).
--   * Cancelling a ride whose payment_status is 'paid' is refused with
--     PAYMENT_SETTLED: this RPC does not refund, so a paid ride must not
--     be cancelled silently.
--   * matched and completed need rides.driver_id (DRIVER_REQUIRED).
--   * completed also needs proof of delivery (delivery_proof_url) or cash
--     collected (cash_collected_at), else PROOF_REQUIRED.
--   * A non-empty reason is mandatory for completed and cancelled
--     (MISSING_REASON).
--
-- 602 also widens rides_cancelled_by_check: the RPC records
-- cancelled_by='admin' on admin cancel, but the baseline CHECK allowed
-- only 'rider'/'driver'/'system', so that UPDATE raised in production.
-- The CHECK is recreated here with 'admin' added; NULL still passes,
-- and the existing writers ('rider'/'driver'/'system') are untouched.
CREATE OR REPLACE FUNCTION public.admin_update_delivery_status(
  p_delivery_id uuid,
  p_status text,
  p_reason text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_ride public.rides%ROWTYPE;
  v_old_status text;
  v_legal boolean := false;
  v_reason text := NULLIF(btrim(p_reason), '');
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;

  IF p_status NOT IN ('searching', 'matched', 'arrived', 'inTrip', 'completed', 'cancelled') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATUS');
  END IF;

  IF p_status = 'cancelled' THEN
    IF NOT public.admin_has_permission('ORDER_CANCEL') THEN
      RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
    END IF;
  ELSIF NOT public.admin_has_permission('ORDER_MANAGE') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;

  SELECT * INTO v_ride FROM public.rides WHERE id = p_delivery_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;

  IF v_ride.service_type = 'ride' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_DELIVERY');
  END IF;

  v_old_status := v_ride.status;

  IF v_old_status IN ('completed', 'cancelled') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'TERMINAL_STATE');
  END IF;

  v_legal := CASE v_old_status
    WHEN 'searching' THEN p_status IN ('matched', 'cancelled')
    WHEN 'matched'   THEN p_status IN ('arrived', 'cancelled')
    WHEN 'arrived'   THEN p_status IN ('inTrip', 'cancelled')
    WHEN 'inTrip'    THEN p_status IN ('completed')
    ELSE false
  END;
  IF NOT v_legal AND v_old_status = 'inTrip' AND p_status = 'cancelled' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'IN_CUSTODY');
  END IF;
  IF NOT v_legal THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_TRANSITION');
  END IF;

  IF v_ride.merchant_id IS NOT NULL THEN
    IF NOT public._admin_write_scope(public._merchant_region_id(v_ride.merchant_id)) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
    END IF;
  ELSIF NOT public._admin_write_scope(NULL) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;

  -- Order-linked rides are managed through the order (refund / restock /
  -- coupon release live there); checked after scope so the code does not
  -- reveal rides outside the caller's region.
  IF p_status IN ('completed', 'cancelled') AND v_ride.order_id IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'LINKED_TO_ORDER');
  END IF;

  IF p_status IN ('completed', 'cancelled') AND v_reason IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'MISSING_REASON');
  END IF;

  IF p_status IN ('matched', 'completed') AND v_ride.driver_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'DRIVER_REQUIRED');
  END IF;

  IF p_status = 'completed'
     AND NULLIF(btrim(COALESCE(v_ride.delivery_proof_url, '')), '') IS NULL
     AND v_ride.cash_collected_at IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'PROOF_REQUIRED');
  END IF;

  IF p_status = 'cancelled' AND v_ride.payment_status = 'paid' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'PAYMENT_SETTLED');
  END IF;

  UPDATE public.rides
     SET status = p_status,
         started_at = CASE WHEN p_status = 'inTrip' THEN COALESCE(started_at, now()) ELSE started_at END,
         picked_up_at = CASE WHEN p_status = 'inTrip' THEN COALESCE(picked_up_at, now()) ELSE picked_up_at END,
         completed_at = CASE WHEN p_status = 'completed' THEN COALESCE(completed_at, now()) ELSE completed_at END,
         delivered_at = CASE WHEN p_status = 'completed' THEN COALESCE(delivered_at, now()) ELSE delivered_at END,
         cancelled_at = CASE WHEN p_status = 'cancelled' THEN COALESCE(cancelled_at, now()) ELSE cancelled_at END,
         cancelled_by = CASE WHEN p_status = 'cancelled' THEN 'admin' ELSE cancelled_by END
   WHERE id = p_delivery_id;

  -- Row-match check: the row was locked above, so 0 rows means it vanished
  -- under us; report it instead of claiming success.
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;

  IF p_status = 'completed' THEN
    PERFORM public._record_delivery_earnings(p_delivery_id);
    UPDATE public.driver_locations SET ride_id = NULL WHERE ride_id = p_delivery_id;
  ELSIF p_status = 'cancelled' THEN
    UPDATE public.ride_requests SET status = 'cancelled', responded_at = now()
     WHERE ride_id = p_delivery_id AND status = 'accepted';
    UPDATE public.ride_requests SET status = 'expired', responded_at = now()
     WHERE ride_id = p_delivery_id AND status = 'offered';
    UPDATE public.driver_locations SET ride_id = NULL WHERE ride_id = p_delivery_id;
  END IF;

  PERFORM public.log_admin_action(
    'DELIVERY_STATUS_UPDATE', 'rides', p_delivery_id::text,
    jsonb_build_object('status', v_old_status),
    jsonb_build_object('status', p_status),
    v_reason, NULL);

  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'status', p_status);
END;
$function$;

-- Widen rides_cancelled_by_check to admit the 'admin' value this RPC
-- writes on cancel (see header). Same expression as the baseline CHECK
-- (000_baseline.sql:399) with 'admin' appended.
-- Pre-check (review): re-adding the CHECK validates the whole table, so
-- an unexpected existing value would fail the apply with a bare constraint
-- error. Fail loudly with the offending values instead.
DO $c602$
DECLARE
  v_bad text;
BEGIN
  SELECT string_agg(DISTINCT cancelled_by, ',') INTO v_bad
    FROM public.rides
   WHERE cancelled_by IS NOT NULL
     AND cancelled_by NOT IN ('rider', 'driver', 'system', 'admin');
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '602 aborted: rides.cancelled_by has unexpected values: %', v_bad;
  END IF;
END
$c602$;

ALTER TABLE public.rides DROP CONSTRAINT IF EXISTS rides_cancelled_by_check;
ALTER TABLE public.rides ADD CONSTRAINT rides_cancelled_by_check
  CHECK ((cancelled_by = ANY (ARRAY['rider'::text, 'driver'::text, 'system'::text, 'admin'::text])));

REVOKE ALL ON FUNCTION public.admin_update_delivery_status(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_update_delivery_status(uuid, text, text) TO authenticated, service_role;
