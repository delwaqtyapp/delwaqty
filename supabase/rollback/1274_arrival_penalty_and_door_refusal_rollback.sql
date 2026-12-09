-- 1274_arrival_penalty_and_door_refusal_rollback.sql
--
-- Puts back the four bodies exactly as 1274 found them - accept_ride_request as
-- 217 wrote it, driver_arrive as 614 wrote it, cancel_order as 503 wrote it and
-- the 2-arg captain_report_customer_refused as 849 wrote it - then drops what
-- 1274 added: the fee-aware 3-arg refusal report, the merchant penalty table and
-- its two functions, the five ride evidence columns, and the merchant value on
-- rides.cancelled_by.
--
-- It refuses when an installed body is not the one 1274 wrote, so it cannot
-- overwrite a body this file did not install. The two bodies 1274 re-emits in
-- full are pinned by md5 and length; the two it patches by anchor are pinned by
-- the marker 1274 inserts, because the installed text is the old body with that
-- marker in it and a hash of it would name the patch rather than the function.
--
-- Restore first, drop last: a rollback that drops and then fails leaves less than
-- it started with.
-- Agent: arrival-penalty lane

DO $drift$
DECLARE v_md5 text; v_len integer; v_def text;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.driver_arrive(uuid,uuid)'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'ff38b8c24f635e7a9a1b1107402066c2' OR v_len IS DISTINCT FROM 2203 THEN
    RAISE EXCEPTION '1274 rollback: the installed driver_arrive body is md5 % length %, not the one 1274 wrote; refusing to overwrite a body this file did not install', v_md5, v_len;
  END IF;
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.captain_report_customer_refused(uuid,text)'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'c7435759a1f1db6e941cb60fdd42d69a' OR v_len IS DISTINCT FROM 317 THEN
    RAISE EXCEPTION '1274 rollback: the installed 2-arg captain_report_customer_refused body is md5 % length %, not the one 1274 wrote; refusing to overwrite a body this file did not install', v_md5, v_len;
  END IF;
  v_def := pg_get_functiondef(to_regprocedure('public.accept_ride_request(uuid,uuid)'));
  IF position('/* 1274 A:' in v_def) = 0 THEN
    RAISE EXCEPTION '1274 rollback: accept_ride_request carries no 1274 A marker; it is not the body this file patched';
  END IF;
  v_def := pg_get_functiondef(to_regprocedure('public.cancel_order(uuid,text)'));
  IF position('/* 1274 C */' in v_def) = 0 THEN
    RAISE EXCEPTION '1274 rollback: cancel_order carries no 1274 C marker; it is not the body this file patched';
  END IF;
END $drift$;

-- ─────────── restore the four bodies ───────────
CREATE OR REPLACE FUNCTION public.accept_ride_request(p_ride_id uuid, p_driver_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_owner UUID;
  v_status TEXT;
  v_req_status TEXT;
  v_expires timestamptz;
  v_otp TEXT;
  drv drivers%ROWTYPE;
  veh vehicles%ROWTYPE;
BEGIN
  SELECT * INTO drv FROM public.drivers WHERE id=p_driver_id FOR UPDATE;
  IF auth.uid() IS NULL OR drv.user_id IS DISTINCT FROM auth.uid() THEN
    RETURN jsonb_build_object('success', false, 'reason', 'forbidden');
  END IF;
  IF drv.location_updated_at IS NULL OR drv.location_updated_at <= now()-interval '2 minutes' THEN
    RETURN jsonb_build_object('success',false,'reason','stale_location');
  END IF;
  IF drv.is_verified IS DISTINCT FROM true OR drv.is_active IS DISTINCT FROM true
     OR drv.status IS DISTINCT FROM 'online' THEN
    RETURN jsonb_build_object('success', false, 'reason', 'driver_ineligible');
  END IF;
  -- Serialize by ride before offer rows, so competing acceptances do not
  -- deadlock while expiring one another's offers.
  SELECT status INTO v_status FROM public.rides WHERE id=p_ride_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'reason', 'ride_unavailable');
  END IF;
  IF EXISTS (SELECT 1 FROM rides WHERE driver_id = p_driver_id
             AND status IN ('matched','arrived','inTrip')) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'driver_busy');
  END IF;

  SELECT status, expires_at INTO v_req_status, v_expires FROM ride_requests
    WHERE ride_id = p_ride_id AND driver_id = p_driver_id FOR UPDATE;
  IF v_req_status IS NULL THEN
    RETURN jsonb_build_object('success', false, 'reason', 'no_offer');
  END IF;
  IF v_req_status = 'offered' AND (v_expires IS NULL OR v_expires <= now()) THEN
    UPDATE public.ride_requests SET status='expired', responded_at=now()
      WHERE ride_id=p_ride_id AND driver_id=p_driver_id;
    RETURN jsonb_build_object('success', false, 'reason', 'offer_expired');
  END IF;
  IF v_req_status <> 'offered' THEN
    RETURN jsonb_build_object('success', false, 'reason', 'offer_' || v_req_status);
  END IF;

  IF v_status IS DISTINCT FROM 'searching' THEN
    UPDATE ride_requests SET status = 'expired', responded_at = NOW()
      WHERE ride_id = p_ride_id AND driver_id = p_driver_id;
    RETURN jsonb_build_object('success', false, 'reason', 'ride_unavailable');
  END IF;

  SELECT * INTO drv FROM drivers WHERE id = p_driver_id;
  SELECT * INTO veh FROM vehicles
    WHERE id=drv.active_vehicle_id AND driver_id=p_driver_id AND is_active=true;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'reason', 'no_active_vehicle');
  END IF;
  v_otp := lpad((floor(random() * 10000))::INT::TEXT, 4, '0');

  UPDATE rides SET
    driver_id = p_driver_id,
    driver_name = drv.full_name,
    driver_phone = drv.phone,
    vehicle_type = COALESCE(veh.category, drv.vehicle_type),
    vehicle_plate = COALESCE(veh.plate_number, drv.vehicle_plate),
    vehicle_color = COALESCE(veh.color, drv.vehicle_color),
    driver_latitude = drv.current_latitude,
    driver_longitude = drv.current_longitude,
    status = 'matched',
    matched_at = NOW(),
    accepted_at = NOW(),
    pickup_otp = v_otp
  WHERE id = p_ride_id;

  UPDATE ride_requests SET status = 'accepted', responded_at = NOW()
    WHERE ride_id = p_ride_id AND driver_id = p_driver_id;
  UPDATE ride_requests SET status = 'expired', responded_at = NOW()
    WHERE ride_id = p_ride_id AND driver_id <> p_driver_id AND status = 'offered';

  INSERT INTO trip_events (ride_id, event_type, actor) VALUES (p_ride_id, 'accepted', 'driver');
  -- NOTE: OTP intentionally NOT included in the driver-facing return payload.
  RETURN jsonb_build_object('success', true);
END;
$function$;

REVOKE ALL ON FUNCTION public.accept_ride_request(p_ride_id uuid, p_driver_id uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.accept_ride_request(p_ride_id uuid, p_driver_id uuid) TO authenticated, postgres, service_role;

CREATE OR REPLACE FUNCTION public.driver_arrive(p_ride_id uuid, p_driver_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  r rides%ROWTYPE;
  v_owner UUID;
BEGIN
  SELECT user_id INTO v_owner FROM drivers WHERE id = p_driver_id;
  IF v_owner IS DISTINCT FROM auth.uid() THEN
    RETURN jsonb_build_object('success', false, 'reason', 'forbidden');
  END IF;
  -- 614: a suspended or deactivated captain cannot progress a trip.
  IF NOT public._driver_operational(p_driver_id) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'driver_not_operational');
  END IF;
  SELECT * INTO r FROM rides WHERE id = p_ride_id FOR UPDATE;
  IF r.driver_id IS DISTINCT FROM p_driver_id THEN
    RETURN jsonb_build_object('success', false, 'reason', 'not_your_ride');
  END IF;
  IF r.status <> 'matched' THEN
    RETURN jsonb_build_object('success', false, 'reason', 'invalid_transition');
  END IF;
  UPDATE rides SET status = 'arrived', arrived_at = NOW(),
    driver_arrived_confirmed = true WHERE id = p_ride_id;
  INSERT INTO trip_events (ride_id, event_type, actor) VALUES (p_ride_id, 'driver_arrived', 'driver');
  RETURN jsonb_build_object('success', true, 'status', 'arrived');
END;
$function$;

REVOKE ALL ON FUNCTION public.driver_arrive(p_ride_id uuid, p_driver_id uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.driver_arrive(p_ride_id uuid, p_driver_id uuid) TO authenticated, postgres, service_role;

CREATE OR REPLACE FUNCTION public.cancel_order(p_order_id uuid, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_order public.orders%rowtype;
  v_uid uuid := auth.uid();
  v_suspend_after boolean := false;
  v_refunded boolean := false;
  v_actor uuid;
  v_suspension_days integer;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  end if;

  select * into v_order from public.orders where id = p_order_id for update;
  if v_order.id is null then
    return jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  end if;

  if v_order.user_id is distinct from v_uid and not (public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(v_order.merchant_id))) AND public.admin_has_permission('ORDER_CANCEL')) then
    return jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  end if;

  if v_order.status in ('delivered', 'cancelled') then
    return jsonb_build_object('ok', false, 'code', 'NOT_CANCELLABLE', 'status', v_order.status);
  end if;

  -- Customer self-cancel policy (owner-confirmed 2026-11-21, mig 185):
  -- no solo-cancel once the order is out for delivery, and a MONTHLY
  -- allowance of 2 customer cancels (Cairo calendar month; further cancels
  -- go through merchant/support).
  if v_uid = v_order.user_id and not (public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(v_order.merchant_id))) AND public.admin_has_permission('ORDER_CANCEL')) then
    if v_order.status = 'delivering' then
      return jsonb_build_object('ok', false, 'code', 'OUT_FOR_DELIVERY', 'status', v_order.status);
    end if;
    -- 188: the 3rd monthly cancel EXECUTES and triggers a suspension
    -- (length configurable by the owner since 393); it is not blocked.
    if (select count(*) from public.orders
         where user_id = v_uid and cancelled_by = 'customer'
           and cancelled_at >= date_trunc('month', now() at time zone 'Africa/Cairo') at time zone 'Africa/Cairo') >= 2 then
      v_suspend_after := true;
    end if;
  end if;

  -- 194: shared finalizer owns stock/coupon/refund/order+ride cancellation.
  v_refunded := v_order.payment_status = 'paid';
  perform public._finalize_order_cancel(
    p_order_id,
    case when v_uid = v_order.user_id then 'customer' else 'admin' end,
    coalesce(p_reason, v_order.cancelled_reason, 'Order cancelled'),
    true, true, true,
    case when v_uid is distinct from v_order.user_id then 'system' else 'rider' end);

  -- Driver and merchant cancel notices come from the notify_order_events trigger (status -> cancelled), not from here:
  -- sending them here as well produced two pushes per cancel.

  -- 188/393: suspension after the 3rd monthly cancel. The duration comes
  -- from platform_settings.cancel_suspension_days (owner-only, default 5);
  -- the moderation engine owns account_status. The message routes the
  -- customer to in-app support to understand the repeated cancellations.
  if v_suspend_after then
    v_actor := coalesce(
      (select id from public.users where role = 'owner' order by created_at limit 1),
      v_order.user_id);
    v_suspension_days := coalesce(
      (select ps.cancel_suspension_days
         from public.platform_settings ps
        where ps.id = 'default'),
      5);
    perform public._member_exec_sanction(
      v_actor, v_order.user_id, 'suspension',
      'تجاوز سماحية الإلغاء الشهرية (إلغاء ثالث خلال شهر واحد)', v_suspension_days);
    insert into public.notifications (user_id, title, body, type, data, deep_link, send_push)
    values (v_order.user_id,
            'تم إيقاف حسابك ' || v_suspension_days || ' يوم',
            'تم تنفيذ إلغاء الطلب، لكن ده ثالث إلغاء ليك هذا الشهر (السماحية: 2). اتوقف حسابك ' || v_suspension_days || ' يوم. تواصل مع الدعم من التطبيق عشان تفهم سبب تكرار الإلغاء وإزاي تتجنب الإيقاف مرة تانية.',
            'account',
            jsonb_build_object('event', 'cancel_suspension', 'order_id', v_order.id,
                               'duration_days', v_suspension_days),
            '/support',
            true);
    return jsonb_build_object('ok', true, 'code', 'OK', 'status', 'cancelled',
                              'refunded', v_refunded, 'suspended', true,
                              'suspension_days', v_suspension_days);
  end if;

  return jsonb_build_object('ok', true, 'code', 'OK', 'status', 'cancelled', 'refunded', v_refunded);
end;
$function$;

REVOKE ALL ON FUNCTION public.cancel_order(p_order_id uuid, p_reason text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cancel_order(p_order_id uuid, p_reason text) TO authenticated, postgres, service_role;

CREATE OR REPLACE FUNCTION public.captain_report_customer_refused(p_order_id uuid,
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

  IF v_paid AND v_refund > 0 THEN
    PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);
    v_credit := public._wallet_credit(
      p_user_id := v_order.user_id,
      p_amount := v_refund,
      p_description := 'Refund for order ' || p_order_id::text
                       || ' not taken (delivery fee ' || v_fee::text || ' kept)',
      p_reference_type := 'refund',
      p_reference_id := p_order_id
    );
    IF coalesce((v_credit ->> 'ok')::boolean, false) IS NOT TRUE THEN
      RAISE EXCEPTION 'REFUND_CREDIT_FAILED: %', v_credit;
    END IF;
    UPDATE public.orders
       SET payment_status = 'refunded', updated_at = now()
     WHERE id = p_order_id;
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
    'refunded', case when v_paid then v_refund else 0 end,
    'delivery_fee_kept', case when v_paid then v_fee else 0 end,
    'captain_compensation', v_fee,
    'driver_id', v_driver);
END;
$function$;

REVOKE ALL ON FUNCTION public.captain_report_customer_refused(p_order_id uuid,
  p_note text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.captain_report_customer_refused(p_order_id uuid,
  p_note text) TO authenticated, postgres, service_role;

-- ─────────── the constraint back to the values 849 set ───────────
ALTER TABLE public.rides DROP CONSTRAINT IF EXISTS rides_cancelled_by_check;
ALTER TABLE public.rides ADD CONSTRAINT rides_cancelled_by_check
  CHECK ((cancelled_by = ANY (ARRAY['rider'::text, 'driver'::text, 'system'::text,
                                    'admin'::text, 'customer'::text])));

-- ─────────── drop what 1274 added ───────────
DROP FUNCTION IF EXISTS public.captain_report_customer_refused(uuid, text, boolean);
DROP FUNCTION IF EXISTS public.merchant_cancel_order_after_arrival(uuid, text);
DROP FUNCTION IF EXISTS public.merchant_my_penalties(integer);
DROP TABLE IF EXISTS public.merchant_penalties;
ALTER TABLE public.rides
  DROP COLUMN IF EXISTS arrival_location_verified,
  DROP COLUMN IF EXISTS arrival_distance_m,
  DROP COLUMN IF EXISTS accepted_distance_km,
  DROP COLUMN IF EXISTS accepted_lon,
  DROP COLUMN IF EXISTS accepted_lat;

-- ─────────── postcheck: the pre-state came back ───────────
DO $post$
DECLARE v_n integer;
BEGIN
  SELECT count(*) INTO v_n FROM information_schema.columns
   WHERE table_schema = 'public' AND table_name = 'rides'
     AND column_name IN ('accepted_lat','accepted_lon','accepted_distance_km',
                         'arrival_distance_m','arrival_location_verified');
  IF v_n <> 0 THEN
    RAISE EXCEPTION '1274 rollback postcheck: % ride evidence column(s) are still present', v_n;
  END IF;
  IF to_regclass('public.merchant_penalties') IS NOT NULL THEN
    RAISE EXCEPTION '1274 rollback postcheck: merchant_penalties is still present';
  END IF;
  IF to_regprocedure('public.captain_report_customer_refused(uuid,text,boolean)') IS NOT NULL THEN
    RAISE EXCEPTION '1274 rollback postcheck: the 3-arg refusal report is still present';
  END IF;
  IF position('1274' in pg_get_functiondef(to_regprocedure('public.accept_ride_request(uuid,uuid)'))) > 0 THEN
    RAISE EXCEPTION '1274 rollback postcheck: accept_ride_request still carries a 1274 marker';
  END IF;
  IF position('1274' in pg_get_functiondef(to_regprocedure('public.cancel_order(uuid,text)'))) > 0 THEN
    RAISE EXCEPTION '1274 rollback postcheck: cancel_order still carries a 1274 marker';
  END IF;
END $post$;
