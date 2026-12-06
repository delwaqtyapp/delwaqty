-- 861 test: the dispatch gate and driver_block_reason() must never disagree, and a captain is
-- never locked out of cash work because a shop stayed silent.
-- Run after 861. Fixtures rolled back.
--
-- One scenario, six phases, because it is one question asked from different sides:
--   A  the helper answers the two captains differently (stamped handover vs not)
--   B  dispatch agrees with the helper on a CASH ride, the assertion this migration exists for
--   C  a CARD ride is not the helper's question: both captains still get it
--   D  the control, the captain's OWN debt (owed_to='platform') still blocks him
--   E  the ceiling code, with nothing overdue
--   F  the sweep's suspension code
--   G  the captain's own read says why, in Arabic
BEGIN;
DO $$
DECLARE
  cu uuid := gen_random_uuid();
  mo uuid := gen_random_uuid();
  du1 uuid := gen_random_uuid();
  du2 uuid := gen_random_uuid();
  m  uuid := gen_random_uuid();
  d1 uuid := gen_random_uuid();
  d2 uuid := gen_random_uuid();
  v1 uuid := gen_random_uuid();
  v2 uuid := gen_random_uuid();
  o1 uuid := gen_random_uuid();
  o2 uuid := gen_random_uuid();
  o3 uuid := gen_random_uuid();
  r1 uuid := gen_random_uuid();
  r2 uuid := gen_random_uuid();
  r3 uuid := gen_random_uuid();
  r4 uuid := gen_random_uuid();
  v_disp jsonb;
  v_b jsonb;
  v_did uuid;
  v_offered boolean;
  v_blocked boolean;
  v_n integer;
BEGIN
  UPDATE public.platform_settings
     SET settlement_driver_cash_ceiling = 1000,
         settlement_suspension_amount = 1500,
         settlement_suspension_days = 5,
         settlement_escalation_hours = 24,
         settlement_warn_percent = 80;

  INSERT INTO auth.users(id,email)
    SELECT z, z::text || '@example.invalid' FROM unnest(ARRAY[cu, mo, du1, du2]) z;
  INSERT INTO public.users(id,email,role,full_name,phone)
    VALUES (cu,  cu::text  || '@example.invalid', 'customer', 'Fixture Customer', '+2010600' || lpad((random()*99999)::int::text,5,'0')),
           (mo,  mo::text  || '@example.invalid', 'merchant', 'Fixture Shop Owner', '+2010600' || lpad((random()*99999)::int::text,5,'0')),
           (du1, du1::text || '@example.invalid', 'driver',   'Stamped Handover', '+2010600' || lpad((random()*99999)::int::text,5,'0')),
           (du2, du2::text || '@example.invalid', 'driver',   'Silent Shop',      '+2010600' || lpad((random()*99999)::int::text,5,'0'))
    ON CONFLICT (id) DO NOTHING;

  INSERT INTO public.merchants(id, owner_user_id, name, status, delivery_fee, latitude, longitude)
    VALUES (m, mo, 'Fixture Shop 861', 'active', 20, 30.0, 31.0);

  -- Both captains are available for work: online, fresh location, a live motorcycle, no busy ride.
  INSERT INTO public.drivers(id, user_id, full_name, status, is_verified, is_active, accepts_deliveries,
                             current_latitude, current_longitude, location_updated_at, active_vehicle_id)
    VALUES (d1, du1, 'Stamped Handover', 'online', true, true, true, 30.0, 31.0, now(), v1),
           (d2, du2, 'Silent Shop',      'online', true, true, true, 30.0, 31.0, now(), v2);
  INSERT INTO public.vehicles(id, driver_id, category, plate_number, is_active)
    VALUES (v1, d1, 'motorcycle', 'TEST-861-A', true),
           (v2, d2, 'motorcycle', 'TEST-861-B', true);

  -- The two goods orders whose cash each captain is holding.
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, subtotal, delivery_fee, discount,
                            total_amount, payment_method, delivery_latitude, delivery_longitude)
    VALUES (o1, cu, m, d1, 'delivered', 100, 20, 0, 120, 'cash', 30.1, 31.1),
           (o2, cu, m, d2, 'delivered', 100, 20, 0, 120, 'cash', 30.1, 31.1),
           (o3, cu, m, d1, 'delivered',  50, 20, 0,  70, 'cash', 30.1, 31.1);

  -- Both owe the shop 900 EGP for the goods, both 25 hours past due.
  INSERT INTO public.driver_obligations(driver_id, merchant_id, order_id, kind, amount, currency, owed_to, status, due_at)
    VALUES (d1, m, o1, 'goods', 900, 'EGP', 'merchant', 'open', now() - interval '25 hours'),
           (d2, m, o2, 'goods', 900, 'EGP', 'merchant', 'open', now() - interval '25 hours');

  -- d1 tapped "سلّمت الكاش" an hour ago; the shop has not answered. d2 has stamped nothing.
  -- The rows themselves come from the producer 894 adds, which turns a goods
  -- obligation into the handoff the two sides confirm; inserting them here as
  -- well would be a second row for the same order. The fixture sets the states.
  UPDATE public.direct_handoffs
     SET state = 'driver_confirmed', driver_confirmed_at = now() - interval '1 hour'
   WHERE order_id = o1;
  UPDATE public.direct_handoffs
     SET state = 'pending', driver_confirmed_at = NULL
   WHERE order_id = o2;

  -- ═══ A. the helper answers the two captains differently ═══════════════════
  v_b := public.driver_block_reason(d1);
  IF v_b IS NOT NULL THEN
    RAISE EXCEPTION 'A: a stamped handover is still a block for the captain (%)', v_b::text;
  END IF;
  v_b := public.driver_block_reason(d2);
  IF v_b IS NULL OR v_b->>'code' <> 'cash_overdue' THEN
    RAISE EXCEPTION 'A: the captain holding unhanded cash was not told cash_overdue (%)', COALESCE(v_b::text,'null');
  END IF;
  IF (v_b->>'unblock') IS DISTINCT FROM 'remit' THEN
    RAISE EXCEPTION 'A: cash_overdue names no unblocking surface (%)', v_b::text;
  END IF;
  IF COALESCE(v_b->>'message_ar','') = '' THEN
    RAISE EXCEPTION 'A: cash_overdue carries no Arabic reason';
  END IF;

  -- ═══ B. dispatch agrees with the helper on a cash ride ════════════════════
  INSERT INTO public.rides(id, rider_id, merchant_id, order_id, service_type, ride_type, status,
                           payment_method, fare, pickup_latitude, pickup_longitude,
                           dropoff_latitude, dropoff_longitude)
    VALUES (r1, cu, m, NULL, 'food_delivery', 'motorcycle', 'searching', 'cash', 20, 30.0, 31.0, 30.1, 31.1);

  v_disp := public._dispatch_delivery_internal(r1, 10.0, 5);
  IF (v_disp->>'offered_to')::int IS DISTINCT FROM 1 THEN
    RAISE EXCEPTION 'B: expected exactly one offer, dispatch said %', v_disp::text;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.ride_requests WHERE ride_id = r1 AND driver_id = d1 AND status = 'offered') THEN
    RAISE EXCEPTION 'B: the shop-silent captain was not offered the cash ride';
  END IF;
  IF EXISTS (SELECT 1 FROM public.ride_requests WHERE ride_id = r1 AND driver_id = d2 AND status = 'offered') THEN
    RAISE EXCEPTION 'B: a captain holding unhanded cash was offered a cash ride';
  END IF;

  -- the assertion this migration exists for: two answers to one question must be one answer
  FOREACH v_did IN ARRAY ARRAY[d1, d2] LOOP
    v_offered := EXISTS (SELECT 1 FROM public.ride_requests
                          WHERE ride_id = r1 AND driver_id = v_did AND status = 'offered');
    v_blocked := public.driver_block_reason(v_did) IS NOT NULL;
    IF v_offered = v_blocked THEN
      RAISE EXCEPTION 'B: dispatch and helper disagree for % (offered=%, helper=%)',
        v_did, v_offered, COALESCE(public.driver_block_reason(v_did)::text, 'null');
    END IF;
  END LOOP;

  -- ═══ C. a card ride is not the helper's question ══════════════════════════
  INSERT INTO public.rides(id, rider_id, merchant_id, order_id, service_type, ride_type, status,
                           payment_method, fare, pickup_latitude, pickup_longitude,
                           dropoff_latitude, dropoff_longitude)
    VALUES (r2, cu, m, NULL, 'food_delivery', 'motorcycle', 'searching', 'card', 20, 30.0, 31.0, 30.1, 31.1);
  v_disp := public._dispatch_delivery_internal(r2, 10.0, 5);
  IF (v_disp->>'offered_to')::int IS DISTINCT FROM 2 THEN
    RAISE EXCEPTION 'C: the cash gate leaked onto a card ride, dispatch said %', v_disp::text;
  END IF;

  -- ═══ D. the control: his OWN debt still blocks him ════════════════════════
  DELETE FROM public.direct_handoffs WHERE order_id IN (o1, o2);
  DELETE FROM public.driver_obligations WHERE order_id IN (o1, o2);
  INSERT INTO public.driver_obligations(driver_id, order_id, kind, amount, currency, owed_to, status, due_at)
    VALUES (d1, o3, 'commission', 300, 'EGP', 'platform', 'open', now() - interval '3 hours');
  v_b := public.driver_block_reason(d1);
  IF v_b IS NULL OR v_b->>'code' <> 'cash_overdue' THEN
    RAISE EXCEPTION 'D: the captain''s own overdue platform debt stopped blocking him (%)', COALESCE(v_b::text,'null');
  END IF;
  INSERT INTO public.rides(id, rider_id, merchant_id, order_id, service_type, ride_type, status,
                           payment_method, fare, pickup_latitude, pickup_longitude,
                           dropoff_latitude, dropoff_longitude)
    VALUES (r3, cu, m, NULL, 'food_delivery', 'motorcycle', 'searching', 'cash', 20, 30.0, 31.0, 30.1, 31.1);
  v_disp := public._dispatch_delivery_internal(r3, 10.0, 5);
  IF EXISTS (SELECT 1 FROM public.ride_requests WHERE ride_id = r3 AND driver_id = d1 AND status = 'offered') THEN
    RAISE EXCEPTION 'D: overdue platform debt no longer blocks the cash dispatch';
  END IF;

  -- ═══ E. the ceiling, with nothing overdue ═════════════════════════════════
  UPDATE public.driver_obligations SET due_at = now() + interval '1 hour' WHERE driver_id = d1;
  INSERT INTO public.driver_obligations(driver_id, kind, amount, currency, owed_to, status, due_at)
    VALUES (d1, 'commission', 800, 'EGP', 'platform', 'open', now() + interval '1 hour');
  v_b := public.driver_block_reason(d1);
  IF v_b IS NULL OR v_b->>'code' <> 'cash_ceiling' THEN
    RAISE EXCEPTION 'E: 1100 of open cash under a 1000 ceiling was not cash_ceiling (%)', COALESCE(v_b::text,'null');
  END IF;
  IF (v_b->>'weighted')::numeric <> 1100 THEN
    RAISE EXCEPTION 'E: weighted total is wrong (%)', v_b->>'weighted';
  END IF;

  -- ═══ F. the sweep's suspension ════════════════════════════════════════════
  UPDATE public.drivers SET settlement_suspended_until = now() + interval '3 days' WHERE id = d2;
  v_b := public.driver_block_reason(d2);
  IF v_b IS NULL OR v_b->>'code' <> 'settlement_suspended' THEN
    RAISE EXCEPTION 'F: a suspended captain was not told settlement_suspended (%)', COALESCE(v_b::text,'null');
  END IF;

  -- ═══ G. the captain's own read ════════════════════════════════════════════
  PERFORM set_config('request.jwt.claim.sub', du2::text, true);
  PERFORM set_config('request.jwt.claims',
                     json_build_object('sub', du2, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_b := public.my_block_reason();
  PERFORM set_config('role', 'none', true);
  IF (v_b->>'ok')::boolean IS NOT TRUE OR (v_b->>'blocked')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION 'G: the captain''s own read did not report the block (%)', v_b::text;
  END IF;
  IF v_b->'block'->>'code' <> 'settlement_suspended' THEN
    RAISE EXCEPTION 'G: the captain''s own read gave a different reason (%)', v_b->'block'->>'code';
  END IF;
  IF COALESCE(v_b->'block'->>'message_ar','') = '' THEN
    RAISE EXCEPTION 'G: the captain''s own read carries no Arabic reason';
  END IF;

  PERFORM set_config('request.jwt.claim.sub', cu::text, true);
  PERFORM set_config('request.jwt.claims',
                     json_build_object('sub', cu, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_b := public.my_block_reason();
  PERFORM set_config('role', 'none', true);
  IF v_b->>'code' IS DISTINCT FROM 'NOT_A_DRIVER' THEN
    RAISE EXCEPTION 'G: a non-driver got a driver answer (%)', v_b::text;
  END IF;
END $$;
ROLLBACK;
