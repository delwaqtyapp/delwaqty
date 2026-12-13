-- 1338 (code-review HOLD H3 on #1899): a far fresh fix must not block arrival
-- or acceptance.
--
-- The evidence columns and the arrival local were sized for a city:
-- arrival_distance_m numeric(7,1) overflows past ~71.4 km straight-line
-- (x1.4 road estimate), and accepted_distance_km numeric(6,3) past ~714 km.
-- A bad GPS fix farther than that raised numeric overflow inside
-- driver_arrive before the ride was updated, so a broken position stopped
-- the delivery - the exact failure 1338's own comment says must never
-- happen ("arrival itself is never refused for want of a fix"). The types
-- are now sized for the worst case the haversine can return (half the
-- earth's circumference, x1.4), so an out-of-range distance is recorded
-- unverified and arrival and acceptance still complete.
--
-- Proves: a fresh fix ~235 km straight-line from the shop still arrives,
-- records its (large) distance and verifies nothing; the acceptance
-- distance column holds a 1500 km stamp (the value accept_ride_request
-- writes); and a penalty born from such evidence carries both distances
-- through the copy into merchant_penalties.
--
-- Fixtures roll back.
BEGIN;

DO $$
DECLARE
  mo uuid := gen_random_uuid();  -- merchant owner
  du uuid := gen_random_uuid();  -- captain's user
  cu uuid := gen_random_uuid();  -- customer
  dr uuid := gen_random_uuid();  -- captain
  m1 uuid := gen_random_uuid();
  o1 uuid := gen_random_uuid();  -- penalty carrying far evidence
  r1 uuid := gen_random_uuid();  -- the far-fix arrival
  r2 uuid := gen_random_uuid();  -- arrived, with far recorded evidence
  v jsonb; amt numeric;
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[mo,du,cu]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid', 'customer', '1338 far fixture',
           '+2010929'||lpad((row_number() over ())::text,5,'0')
      FROM unnest(ARRAY[mo,du,cu]) x ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, status, is_open, delivery_fee, min_order,
                               latitude, longitude)
    VALUES (m1, mo, '1338 far shop', 'active', true, 20, 20, 30.00000000, 31.00000000);
  -- The captain's fresh fix is at (31.5, 32.5): ~235 km straight-line from
  -- the shop at (30, 31), ~329 km as the x1.4 road estimate - far past the
  -- old numeric(7,1) ceiling of 99,999.9 m.
  INSERT INTO public.drivers(id, user_id, full_name, status, is_verified, is_active,
                             accepts_deliveries, service_types, max_delivery_distance_km,
                             max_weight_kg, current_latitude, current_longitude, location_updated_at)
    VALUES (dr, du, '1338 far captain', 'approved', true, true, true, ARRAY['parcel']::text[],
            15, 20, 31.50000000, 32.50000000, now());

  INSERT INTO public.rides(id, rider_id, merchant_id, order_id, service_type, ride_type, status,
                           pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude,
                           driver_id, accepted_at)
    VALUES (r1, cu, m1, NULL, 'courier', 'motorcycle', 'matched',
            30.00000000, 31.00000000, 30.05000000, 31.05000000, dr, now());

  -- ── the far fresh fix: arrival completes, unverified, distance recorded ──
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.driver_arrive(r1, dr);
  PERFORM set_config('role', 'none', true);
  ASSERT COALESCE((v->>'success')::boolean, false),
    '1338 H3: a far fresh fix blocked arrival, got '||v::text;
  ASSERT NOT COALESCE((v->>'arrival_verified')::boolean, false),
    '1338 H3: a fix hundreds of km away verified the arrival';
  ASSERT (SELECT status FROM public.rides WHERE id = r1) = 'arrived',
    '1338 H3: the ride did not reach arrived';
  SELECT arrival_distance_m INTO amt FROM public.rides WHERE id = r1;
  ASSERT amt IS NOT NULL AND amt > 100000,
    '1338 H3: the far distance must be recorded past the old 99,999.9 ceiling, got '||coalesce(amt::text,'null');
  ASSERT (SELECT arrival_location_verified FROM public.rides WHERE id = r1) = false,
    '1338 H3: the far arrival must record arrival_location_verified=false';

  -- ── the acceptance stamp's column holds what accept_ride_request writes ──
  -- 1500 km is past the old numeric(6,3) ceiling of 999.999; the stamp is a
  -- plain assignment of the rounded estimate, so the column holding the
  -- value is the whole overflow question on that path.
  UPDATE public.rides SET accepted_distance_km = 1500.000 WHERE id = r1;
  SELECT accepted_distance_km INTO amt FROM public.rides WHERE id = r1;
  ASSERT amt = 1500.000,
    '1338 H3: accepted_distance_km must hold a 1500 km stamp, got '||coalesce(amt::text,'null');

  -- ── the penalty copy carries far evidence without overflowing ────────────
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status,
                            payment_status, payment_method, subtotal, delivery_fee, total_amount)
    VALUES (o1, cu, m1, '1338 far shop', dr, 'ready', 'pending', 'cash', 100, 20, 120);
  INSERT INTO public.rides(id, rider_id, merchant_id, order_id, service_type, ride_type, status,
                           pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude,
                           driver_id, arrived_at, arrival_location_verified, arrival_distance_m,
                           accepted_distance_km)
    VALUES (r2, cu, m1, o1, 'food_delivery', 'motorcycle', 'arrived',
            30.00000000, 31.00000000, 30.05000000, 31.05000000, dr, now(), true, 150000.0, 1500.000);
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_cancel_order_after_arrival(o1, 'far evidence');
  PERFORM set_config('role', 'none', true);
  ASSERT COALESCE((v->>'ok')::boolean, false),
    '1338 H3: the merchant cancel failed on far evidence, got '||v::text;
  ASSERT COALESCE((v->>'penalised')::boolean, false),
    '1338 H3: verified arrival at 1500 km accepted must carry the penalty';
  SELECT accepted_distance_km INTO amt FROM public.merchant_penalties WHERE order_id = o1;
  ASSERT amt = 1500.000,
    '1338 H3: the penalty copy must carry the 1500 km acceptance distance, got '||coalesce(amt::text,'null');
  SELECT arrival_distance_m INTO amt FROM public.merchant_penalties WHERE order_id = o1;
  ASSERT amt = 150000.0,
    '1338 H3: the penalty copy must carry the 150 km arrival distance, got '||coalesce(amt::text,'null');

  PERFORM set_config('role', 'none', true);
  RAISE NOTICE '1338 H3 far-fix test: all assertions passed';
END $$;

ROLLBACK;
