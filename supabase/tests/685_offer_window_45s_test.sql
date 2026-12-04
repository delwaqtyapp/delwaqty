-- Run after 685. Fixtures rolled back.
-- Verifies (R4-CAP-12):
--   A. dispatch offers a nearby captain with a 45-second window (was 20);
--   B. the ride_requests.expires_at column default is 45 seconds too,
--      so any path creating an offer without an explicit expiry gets
--      the same window.
--
-- The window is checked as "more than 40s, at most 46s from now" to
-- absorb the milliseconds the test itself takes.

BEGIN;

DO $$
DECLARE
  c uuid := gen_random_uuid();
  u1 uuid := gen_random_uuid();
  d1 uuid := gen_random_uuid();
  v1 uuid := gen_random_uuid();
  r uuid := gen_random_uuid();
  r2 uuid := gen_random_uuid();
  a jsonb;
  v_exp timestamptz;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (c,c::text||'@example.invalid'),(u1,u1::text||'@example.invalid');
  INSERT INTO public.users(id,email) VALUES
    (c,c::text||'@example.invalid'),(u1,u1::text||'@example.invalid')
    ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,current_latitude,current_longitude,location_updated_at)
    VALUES (d1,u1,'685 driver','online',true,true,true,30.001,31.001,now());
  INSERT INTO public.vehicles(id,driver_id,category,plate_number,is_active)
    VALUES (v1,d1,'motorcycle','685-1',true);
  UPDATE public.drivers SET active_vehicle_id=v1 WHERE id=d1;
  INSERT INTO public.rides(id,rider_id,driver_id,service_type,ride_type,status,payment_status,payment_method,fare,pickup_latitude,pickup_longitude,dropoff_latitude,dropoff_longitude) VALUES
    (r,c,NULL,'courier','motorcycle','searching','pending','card',15,30,31,30.001,31.001),
    (r2,c,NULL,'courier','motorcycle','searching','pending','card',15,30,31,30.001,31.001);

  -- A: dispatch offers the captain with a 45s window.
  a := public._dispatch_delivery_internal(r, 10, 5);
  IF (a->>'success')::boolean IS NOT TRUE THEN RAISE EXCEPTION '685 A: dispatch failed: %', a; END IF;
  IF (a->>'offered_to')::int <> 1 THEN RAISE EXCEPTION '685 A: must offer to exactly 1 captain, got %', a; END IF;
  SELECT expires_at INTO v_exp FROM public.ride_requests WHERE ride_id = r AND driver_id = d1;
  IF v_exp IS NULL THEN RAISE EXCEPTION '685 A: no offer row created'; END IF;
  IF v_exp <= now() + interval '40 seconds' OR v_exp > now() + interval '46 seconds' THEN
    RAISE EXCEPTION '685 A: offer window must be 45s, expires_at is %', v_exp;
  END IF;

  -- B: the column default is 45s.
  INSERT INTO public.ride_requests(ride_id,driver_id,status) VALUES (r2,d1,'offered');
  SELECT expires_at INTO v_exp FROM public.ride_requests WHERE ride_id = r2 AND driver_id = d1;
  IF v_exp <= now() + interval '40 seconds' OR v_exp > now() + interval '46 seconds' THEN
    RAISE EXCEPTION '685 B: default window must be 45s, expires_at is %', v_exp;
  END IF;
END $$;

ROLLBACK;
