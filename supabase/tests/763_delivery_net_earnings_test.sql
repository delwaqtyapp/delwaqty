-- Run after 763. Fixtures rolled back.
-- Verifies (R4-CAP-10):
--   A. complete_delivery returns net_earnings equal to the 'trip' row
--      _record_delivery_earnings just wrote (fare minus the platform
--      commission), and strictly less than the gross fare — the
--      completion message no longer shows the gross as the earnings;
--   B. 'fare' is still present in the response (back-compat);
--   C. the same holds for complete_delivery_no_code (net + fare +
--      flagged).
--
-- Fares are the Round 4 examples (15 EGP fare -> 13.95 net at 7%).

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
  c uuid := gen_random_uuid();
  du uuid := gen_random_uuid();
  dr uuid := gen_random_uuid();
  r1 uuid := gen_random_uuid();
  r2 uuid := gen_random_uuid();
  v jsonb;
  v_trip numeric;
  v_net numeric;
BEGIN
  INSERT INTO auth.users(id,email) SELECT z, z::text||'@example.invalid' FROM unnest(ARRAY[c,du]) z;
  INSERT INTO public.users(id,email,full_name,role) SELECT z, z::text||'@example.invalid','763 fixture','customer' FROM unnest(ARRAY[c,du]) z ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.drivers(id,user_id,full_name,is_active,is_verified,verification_status)
    VALUES (dr,du,'763 driver',true,true,'verified');
  INSERT INTO public.rides(id,rider_id,driver_id,service_type,ride_type,status,payment_status,payment_method,fare,pickup_latitude,pickup_longitude,dropoff_latitude,dropoff_longitude) VALUES
    (r1,c,dr,'courier','motorcycle','inTrip','pending','cash',15,0,0,0.001,0.001),
    (r2,c,dr,'courier','motorcycle','inTrip','pending','cash',30,0,0,0.001,0.001);
  INSERT INTO public.delivery_handoff_challenges(ride_id,stage,code,expires_at)
    VALUES (r1,'dropoff','683000',now() + interval '1 hour');
  INSERT INTO storage.objects(bucket_id,name)
    VALUES ('delivery-proofs', r2::text||'/'||du::text||'/x.jpg');

  PERFORM pg_temp.as_user(du);

  -- A + B: code path — net equals the stored trip row, below the fare.
  v := public.complete_delivery(r1, dr, NULL, NULL, '683000');
  IF (v->>'success')::boolean IS NOT TRUE THEN RAISE EXCEPTION '763 A: complete failed: %', v; END IF;
  IF (v->>'fare')::numeric <> 15 THEN RAISE EXCEPTION '763 B: fare must stay 15, got %', v; END IF;
  SELECT amount INTO v_trip FROM public.driver_earnings
   WHERE ride_id = r1 AND type = 'trip';
  IF v_trip IS NULL THEN RAISE EXCEPTION '763 A: no trip earnings row written'; END IF;
  v_net := (v->>'net_earnings')::numeric;
  IF v_net IS NULL THEN RAISE EXCEPTION '763 A: response carries no net_earnings: %', v; END IF;
  IF v_net <> v_trip THEN RAISE EXCEPTION '763 A: net_earnings % must equal the trip row %', v_net, v_trip; END IF;
  IF v_net >= 15 THEN RAISE EXCEPTION '763 A: net % must be below the gross fare 15', v_net; END IF;

  -- C: no-code path — same net, fare kept, flagged kept.
  v := public.complete_delivery_no_code(r2, dr, r2::text||'/'||du::text||'/x.jpg', 'Customer absent', NULL);
  IF (v->>'success')::boolean IS NOT TRUE THEN RAISE EXCEPTION '763 C: no-code complete failed: %', v; END IF;
  IF (v->>'fare')::numeric <> 30 THEN RAISE EXCEPTION '763 C: fare must stay 30, got %', v; END IF;
  IF (v->>'flagged')::boolean IS NOT TRUE THEN RAISE EXCEPTION '763 C: flagged must stay true, got %', v; END IF;
  SELECT amount INTO v_trip FROM public.driver_earnings
   WHERE ride_id = r2 AND type = 'trip';
  IF v_trip IS NULL THEN RAISE EXCEPTION '763 C: no trip earnings row written'; END IF;
  v_net := (v->>'net_earnings')::numeric;
  IF v_net IS NULL THEN RAISE EXCEPTION '763 C: response carries no net_earnings: %', v; END IF;
  IF v_net <> v_trip THEN RAISE EXCEPTION '763 C: net_earnings % must equal the trip row %', v_net, v_trip; END IF;
  IF v_net >= 30 THEN RAISE EXCEPTION '763 C: net % must be below the gross fare 30', v_net; END IF;

  PERFORM set_config('role','none',true);
END $$;

ROLLBACK;
