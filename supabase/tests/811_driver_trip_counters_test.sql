-- Run after 811. Fixtures rolled back.
-- Verifies (R4-CAP-14):
--   A. a 'trip' earnings row bumps total_trips and (for a delivery)
--      total_deliveries;
--   B. a 'trip' row for a passenger ride (service_type 'ride') bumps
--      total_trips only, not total_deliveries;
--   C. non-trip rows and trip rows without a ride do not move the
--      counters;
--   D. the 413 guard still blocks a direct counter write from an
--      authenticated non-admin (the engine owns the counters).
--
-- The backfill itself is not re-tested here: it ran when 811 was
-- applied, before these fixtures existed. Its rule (completed rides,
-- deliveries = service_type != 'ride') is the same rule the trigger
-- applies per row, covered by A and B.

BEGIN;

DO $$
DECLARE
  u1 uuid := gen_random_uuid();
  d1 uuid := gen_random_uuid();
  c uuid := gen_random_uuid();
  r1 uuid := gen_random_uuid();
  r2 uuid := gen_random_uuid();
  v_trips int;
  v_del int;
  v_txt text;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (c,c::text||'@example.invalid'),(u1,u1::text||'@example.invalid');
  INSERT INTO public.users(id,email) VALUES
    (c,c::text||'@example.invalid'),(u1,u1::text||'@example.invalid')
    ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries)
    VALUES (d1,u1,'688 driver','online',true,true,true);
  INSERT INTO public.rides(id,rider_id,driver_id,service_type,ride_type,status,payment_status,payment_method,fare,pickup_latitude,pickup_longitude,dropoff_latitude,dropoff_longitude) VALUES
    (r1,c,d1,'courier','motorcycle','completed','paid','cash',15,30,31,30.001,31.001),
    (r2,c,d1,'ride','motorcycle','completed','paid','cash',20,30,31,30.001,31.001);

  -- A: a delivery trip bumps both counters.
  INSERT INTO public.driver_earnings(driver_id,ride_id,type,amount,description)
    VALUES (d1,r1,'trip',13.95,'688 delivery');
  SELECT total_trips, total_deliveries INTO v_trips, v_del FROM public.drivers WHERE id = d1;
  IF v_trips <> 1 OR v_del <> 1 THEN
    RAISE EXCEPTION '811 A: delivery trip must give trips=1 deliveries=1, got %/%', v_trips, v_del;
  END IF;

  -- B: a passenger ride bumps trips only.
  INSERT INTO public.driver_earnings(driver_id,ride_id,type,amount,description)
    VALUES (d1,r2,'trip',18.60,'688 ride');
  SELECT total_trips, total_deliveries INTO v_trips, v_del FROM public.drivers WHERE id = d1;
  IF v_trips <> 2 OR v_del <> 1 THEN
    RAISE EXCEPTION '811 B: passenger ride must give trips=2 deliveries=1, got %/%', v_trips, v_del;
  END IF;

  -- C: a withdrawal and a ride-less trip row move nothing.
  INSERT INTO public.driver_earnings(driver_id,ride_id,type,amount,description)
    VALUES (d1,r1,'withdrawal',-5,'688 withdrawal');
  INSERT INTO public.driver_earnings(driver_id,ride_id,type,amount,description)
    VALUES (d1,NULL,'trip',5,'688 ride-less');
  SELECT total_trips, total_deliveries INTO v_trips, v_del FROM public.drivers WHERE id = d1;
  IF v_trips <> 2 OR v_del <> 1 THEN
    RAISE EXCEPTION '811 C: non-trip / ride-less rows must not move the counters, got %/%', v_trips, v_del;
  END IF;

  -- D: the 413 guard still blocks a direct counter write.
  PERFORM set_config('role','authenticated',true);
  PERFORM pg_temp.as_user(u1);
  v_txt := NULL;
  BEGIN
    UPDATE public.drivers SET total_trips = 99 WHERE id = d1;
  EXCEPTION WHEN OTHERS THEN v_txt := SQLERRM; END;
  IF v_txt IS NULL OR v_txt NOT LIKE '%managed by the trip engine%' THEN
    RAISE EXCEPTION '811 D: direct counter write must be blocked, got %', v_txt;
  END IF;
  PERFORM set_config('role','none',true);
END $$;

ROLLBACK;
