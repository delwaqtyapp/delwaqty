-- Run after 679. Fixtures rolled back.
-- Verifies (R4-CAP-06, notice half only):
--   A. when a captain cancels after accepting, the customer gets a notice
--      saying the CAPTAIN cancelled and another captain is being sought —
--      in the customer's own language (Arabic here);
--   B. the order itself is NOT cancelled by the captain's cancel (it goes
--      back to searching / PENDING_DISPATCH) and no "Your order was
--      cancelled" notice is sent for it;
--   C. the redispatch result is unchanged (redispatching; the cancelling
--      captain is still excluded — owner decision #12, not this PR).
--
-- The exclusion rule is deliberately NOT re-tested here: it is covered by
-- supabase/tests/incident_redispatch_regression.sql.

BEGIN;

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void
LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claim.sub', COALESCE(u::text, ''), true);
  PERFORM set_config('request.jwt.claims',
    CASE WHEN u IS NULL THEN '{"role":"authenticated"}'
         ELSE json_build_object('sub', u, 'role', 'authenticated')::text END, true);
  PERFORM set_config('role', 'authenticated', true);
END $f$;


DO $$
DECLARE
  c uuid := gen_random_uuid();   -- customer (Arabic)
  u1 uuid := gen_random_uuid();  -- driver 1 (cancels)
  d1 uuid := gen_random_uuid();
  v1 uuid := gen_random_uuid();
  m_user uuid := gen_random_uuid();
  m uuid := gen_random_uuid();
  o uuid := gen_random_uuid();
  r uuid := gen_random_uuid();
  a jsonb;
  v_title text;
  v_body text;
  v_n int;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (c,c::text||'@example.invalid'),(m_user,m_user::text||'@example.invalid'),
    (u1,u1::text||'@example.invalid');
  INSERT INTO public.users(id,email,language) VALUES
    (c,c::text||'@example.invalid','ar'),
    (m_user,m_user::text||'@example.invalid','ar'),
    (u1,u1::text||'@example.invalid','ar')
    ON CONFLICT(id) DO UPDATE SET language = excluded.language;
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,current_latitude,current_longitude)
    VALUES (d1,u1,'679 driver one','online',true,true,true,30,31);
  INSERT INTO public.vehicles(id,driver_id,category,plate_number,is_active)
    VALUES (v1,d1,'motorcycle','679-1',true);
  UPDATE public.drivers SET active_vehicle_id=v1, location_updated_at=now() WHERE id=d1;
  INSERT INTO public.merchants(id,name,owner_user_id,latitude,longitude)
    VALUES (m,'679 merchant',m_user,30,31);
  INSERT INTO public.orders(id,user_id,merchant_id,subtotal,total_amount,delivery_fee,delivery_latitude,delivery_longitude,payment_method,status,dispatch_status)
    VALUES (o,c,m,100,120,20,30.001,31.001,'cash','ready','OFFERED');
  INSERT INTO public.rides(id,rider_id,driver_id,order_id,merchant_id,pickup_latitude,pickup_longitude,dropoff_latitude,dropoff_longitude,status,payment_method,service_type)
    VALUES (r,c,d1,o,m,30,31,30.001,31.001,'matched','cash','courier');
  INSERT INTO public.ride_requests(ride_id,driver_id,status,distance_km,offered_at,expires_at)
    VALUES (r,d1,'accepted',1.0,now(),now() + interval '20 seconds');

  PERFORM pg_temp.as_user(u1);
  a := public.cancel_ride_lifecycle(r, 'driver', 'emergency');
  IF a->>'success' <> 'true' OR a->>'status' <> 'redispatching' THEN
    RAISE EXCEPTION '679: driver cancel must redispatch, got %', a;
  END IF;

  -- A: the customer got the captain-cancelled notice, in Arabic. Read it as the
  -- customer: notifications is under RLS and a user sees only his own rows, so a
  -- read as the driver finds nothing whatever the RPC did. That the customer can
  -- see this notice at all is part of what 679 has to prove.
  PERFORM pg_temp.as_user(c);
  SELECT title, body INTO v_title, v_body FROM public.notifications
    WHERE user_id = c AND idempotency_key = 'driver-cancel-' || r::text;
  IF v_title IS NULL THEN RAISE EXCEPTION '679 A: no driver-cancel notice for the customer'; END IF;
  IF v_title NOT LIKE '%الكابتن%' THEN RAISE EXCEPTION '679 A: notice must name the captain, got %', v_title; END IF;
  IF v_body NOT LIKE '%لم يتلغ%' THEN RAISE EXCEPTION '679 A: notice must say the order was not cancelled, got %', v_body; END IF;

  PERFORM set_config('role', 'postgres', true);

  -- B: the order is alive (not cancelled) and no order-cancelled notice exists.
  IF (SELECT status FROM public.orders WHERE id = o) = 'cancelled' THEN
    RAISE EXCEPTION '679 B: the captain cancel must not cancel the order';
  END IF;
  SELECT count(*) INTO v_n FROM public.notifications
    WHERE user_id = c AND title LIKE '%Your order was cancelled%';
  IF v_n <> 0 THEN RAISE EXCEPTION '679 B: a misleading order-cancelled notice was sent'; END IF;

  -- C: the ride is searching again with no driver.
  IF (SELECT status FROM public.rides WHERE id = r) <> 'searching' THEN
    RAISE EXCEPTION '679 C: ride must be searching, got %', (SELECT status FROM public.rides WHERE id = r);
  END IF;
  IF (SELECT driver_id FROM public.rides WHERE id = r) IS NOT NULL THEN
    RAISE EXCEPTION '679 C: ride must have no driver after the cancel';
  END IF;
END $$;

ROLLBACK;
