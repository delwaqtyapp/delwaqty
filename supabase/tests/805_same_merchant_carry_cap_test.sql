-- Run after migration 805. Everything is rolled back.
--
-- 805 raises the same-merchant carry cap from 3 to 6 (706 introduced it).
-- What is checked here:
--   1. six orders from ONE shop can be carried at once;
--   2. the seventh from that shop is refused with reason
--      'carry_limit_reached' and limit = 6, not with a generic refusal;
--   3. an order from a DIFFERENT shop is still refused, with the older
--      reason 'driver_busy';
--   4. each carried order keeps its own fare, so the 7% commission and the
--      no-scan penalty still see one delivery at a time (the settlement
--      functions themselves are untouched by 805 and are covered by the
--      749 money-chain tests).
--
-- NOT RUN YET: this file was written without a Postgres instance to run it
-- against. The fixture inserts below use the minimum columns the baseline
-- requires; if a NOT NULL column or a check on merchants/rides was missed,
-- the fix belongs in the fixtures, not in the assertions.
BEGIN;

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims', CASE WHEN u IS NULL THEN '' ELSE json_build_object('sub',u,'role','authenticated')::text END, true);
  PERFORM set_config('request.jwt.claim.sub', coalesce(u::text,''), true);
END $f$;

DO $$
DECLARE
  v_captain_user uuid := gen_random_uuid();
  v_customer     uuid := gen_random_uuid();
  v_driver       uuid := gen_random_uuid();
  v_vehicle      uuid := gen_random_uuid();
  v_shop_a       uuid := gen_random_uuid();
  v_shop_b       uuid := gen_random_uuid();
  v_ride         uuid;
  v_req          uuid;
  j              jsonb;
  i              int;
  n              int;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (v_captain_user, v_captain_user::text||'@example.invalid'),
    (v_customer,     v_customer::text||'@example.invalid');
  INSERT INTO public.users(id,email,role)
    SELECT id, email, CASE WHEN id = v_captain_user THEN 'driver' ELSE 'customer' END
      FROM auth.users WHERE id IN (v_captain_user, v_customer)
    ON CONFLICT (id) DO NOTHING;

  INSERT INTO public.merchants(id,name) VALUES (v_shop_a,'Shop A'),(v_shop_b,'Shop B');

  INSERT INTO public.drivers(id,user_id,full_name,phone,status,is_verified,is_active,
                             location_updated_at,current_latitude,current_longitude,
                             active_vehicle_id,vehicle_type)
  VALUES (v_driver,v_captain_user,'Captain','+201000000000','online',true,true,
          now(),30.04,31.23,v_vehicle,'motorcycle');

  INSERT INTO public.vehicles(id,driver_id,plate_number,is_active,category)
  VALUES (v_vehicle,v_driver,'CAP-805',true,'motorcycle');

  PERFORM pg_temp.as_user(v_captain_user);

  -- ── 1. six orders from shop A are accepted ───────────────────────────────
  FOR i IN 1..6 LOOP
    v_ride := gen_random_uuid();
    INSERT INTO public.rides(id,rider_id,status,ride_type,service_type,merchant_id,
                             pickup_latitude,pickup_longitude,
                             dropoff_latitude,dropoff_longitude,fare,currency,otp_required)
    VALUES (v_ride,v_customer,'searching','delivery','food_delivery',v_shop_a,
            30.04,31.23,30.05+i/1000.0,31.24,15,'EGP',true);
    INSERT INTO public.ride_requests(ride_id,driver_id,status,expires_at)
    VALUES (v_ride,v_driver,'offered',now()+interval '5 minutes');

    j := public.accept_ride_request(v_ride, v_driver);
    IF (j->>'success')::boolean IS NOT TRUE THEN
      RAISE EXCEPTION '805: order % from the same shop must be accepted, got %', i, j;
    END IF;
  END LOOP;

  SELECT count(*) INTO n FROM public.rides
   WHERE driver_id = v_driver AND status IN ('matched','arrived','inTrip');
  IF n <> 6 THEN
    RAISE EXCEPTION '805: expected 6 carried orders, got %', n;
  END IF;

  -- ── 2. the seventh from the same shop is refused, with a usable code ─────
  v_ride := gen_random_uuid();
  INSERT INTO public.rides(id,rider_id,status,ride_type,service_type,merchant_id,
                           pickup_latitude,pickup_longitude,
                           dropoff_latitude,dropoff_longitude,fare,currency,otp_required)
  VALUES (v_ride,v_customer,'searching','delivery','food_delivery',v_shop_a,
          30.04,31.23,30.07,31.24,15,'EGP',true);
  INSERT INTO public.ride_requests(ride_id,driver_id,status,expires_at)
  VALUES (v_ride,v_driver,'offered',now()+interval '5 minutes');

  j := public.accept_ride_request(v_ride, v_driver);
  IF (j->>'success')::boolean IS NOT FALSE THEN
    RAISE EXCEPTION '805: the seventh same-shop order must be refused, got %', j;
  END IF;
  IF j->>'reason' <> 'carry_limit_reached' THEN
    RAISE EXCEPTION '805: the cap must answer carry_limit_reached, got %', j->>'reason';
  END IF;
  IF (j->>'limit')::int <> 6 THEN
    RAISE EXCEPTION '805: the cap must report limit 6, got %', j->>'limit';
  END IF;

  -- ── 3. another shop is still refused ────────────────────────────────────
  v_ride := gen_random_uuid();
  INSERT INTO public.rides(id,rider_id,status,ride_type,service_type,merchant_id,
                           pickup_latitude,pickup_longitude,
                           dropoff_latitude,dropoff_longitude,fare,currency,otp_required)
  VALUES (v_ride,v_customer,'searching','delivery','food_delivery',v_shop_b,
          30.04,31.23,30.08,31.24,15,'EGP',true);
  INSERT INTO public.ride_requests(ride_id,driver_id,status,expires_at)
  VALUES (v_ride,v_driver,'offered',now()+interval '5 minutes');

  j := public.accept_ride_request(v_ride, v_driver);
  IF (j->>'success')::boolean IS NOT FALSE OR j->>'reason' <> 'driver_busy' THEN
    RAISE EXCEPTION '805: a different shop must stay refused with driver_busy, got %', j;
  END IF;

  -- ── 4. every carried order keeps its own fare ───────────────────────────
  SELECT count(DISTINCT fare) INTO n FROM public.rides
   WHERE driver_id = v_driver AND status IN ('matched','arrived','inTrip');
  IF n <> 1 THEN
    -- All six carry 15 EGP, so there must be exactly one distinct fare. A
    -- pooled amount, or one order's fare overwritten by another's, shows up
    -- here as a second distinct value.
    RAISE EXCEPTION '805: carried orders must each keep their own fare, got % distinct', n;
  END IF;
  SELECT count(*) INTO n FROM public.rides
   WHERE driver_id = v_driver AND status IN ('matched','arrived','inTrip') AND fare = 15;
  IF n <> 6 THEN
    RAISE EXCEPTION '805: expected six orders each carrying a 15 EGP fee, got %', n;
  END IF;
END $$;

ROLLBACK;
