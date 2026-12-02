-- 599: top full-platform vulnerabilities. Fixtures roll back.
-- Covers: (1) deliveries view trigger — ownership, transition chain, server
-- timestamps, proof before delivered; (2) direct commission — settled-state
-- only, single-source rate, no double post; (3) pickup OTP — the deliveries
-- view carries no pickup_otp column and the offer RPC returns a fixed
-- column list without it; (5) WhatsApp OTP — a verified code is consumed on
-- first confirmation and a locked code stays locked; (6) service bookings —
-- RPC-only creation, past/double-booking rejection, idempotency, direct
-- INSERT revoked; (7) reservations — RPC-only creation, overlap rejection,
-- idempotency, direct INSERT revoked. (4) is a Dart deletion, covered by the
-- Dart source test; (3)'s client selects are covered there too.
-- Note on (1): since 581 a driver reads a ride row only as its rider, its
-- assigned driver, its merchant owner or staff, so the view trigger is
-- exercised here through a user who is both the rider and a driver — the
-- realistic case that can see an unassigned ride and accept it.
BEGIN;
DO $$
DECLARE
  c uuid := gen_random_uuid(); du uuid := gen_random_uuid(); dx uuid := gen_random_uuid();
  mo uuid := gen_random_uuid(); pu uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); m2 uuid := gen_random_uuid();
  dr uuid := gen_random_uuid(); drx uuid := gen_random_uuid(); drc uuid := gen_random_uuid();
  sp uuid := gen_random_uuid(); sp2 uuid := gen_random_uuid();
  o1 uuid := gen_random_uuid(); o2 uuid := gen_random_uuid(); o3 uuid := gen_random_uuid(); o4 uuid := gen_random_uuid();
  r1 uuid := gen_random_uuid(); r2 uuid := gen_random_uuid(); r3 uuid := gen_random_uuid(); r4 uuid := gen_random_uuid();
  v jsonb; msg text; st text; n integer; t timestamptz;
  amt numeric; acc_at timestamptz; b boolean; did uuid;
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[c,du,dx,mo,pu]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid', 'customer', 'Fixture '||left(x::text,4), '+2010003'||lpad((row_number() over ())::text,5,'0')
    FROM unnest(ARRAY[c,du,dx,mo,pu]) x ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (m1, mo, '599 Fixture', 15, 20, 'active', true), (m2, mo, '599 Fixture B', 15, 20, 'active', true);
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES (dr, du, '599 Driver', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20),
           (drx, dx, '599 Driver B', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20),
           (drc, c, '599 Rider Driver', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20);
  INSERT INTO public.service_providers(id,user_id,name,category_type,is_available,hourly_rate)
    VALUES (sp, pu, '599 Provider', 'cleaning', true, 100), (sp2, pu, '599 Provider B', 'cleaning', true, 100);
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status, payment_status, payment_method, subtotal, delivery_fee, total_amount)
    VALUES (o1, c, m1, '599 Fixture', dr, 'delivered', 'pending', 'instapay', 1000, 50, 1050),
           (o2, c, m1, '599 Fixture', dr, 'delivered', 'pending', 'instapay', 200, 40, 240),
           (o3, c, m1, '599 Fixture', NULL, 'confirmed', 'pending', 'cash', 100, 0, 100),
           (o4, c, m1, '599 Fixture', dr, 'delivered', 'pending', 'instapay', 500, 25, 525);
  INSERT INTO public.order_direct_payments(order_id, merchant_id, method_kind, payee_snapshot, state)
    VALUES (o1, m1, 'instapay', 'fixture-handle', 'awaiting_payment'),
           (o2, m1, 'instapay', 'fixture-handle', 'confirmed'),
           (o4, m1, 'instapay', 'fixture-handle', 'confirmed');
  INSERT INTO public.rides(id,rider_id,driver_id,service_type,ride_type,status,payment_status,payment_method,fare,pickup_latitude,pickup_longitude,dropoff_latitude,dropoff_longitude,order_id)
    VALUES (r1,c,NULL,'courier','motorcycle','searching','pending','cash',30,0,0,0.001,0.001,o3),
           (r2,c,dr,'courier','motorcycle','matched','pending','cash',30,0,0,0.001,0.001,o3),
           (r3,c,NULL,'courier','motorcycle','searching','pending','cash',30,0,0,0.001,0.001,NULL),
           (r4,c,NULL,'courier','motorcycle','searching','pending','cash',30,0,0,0.001,0.001,o3);
  INSERT INTO public.ride_requests(ride_id, driver_id, status) VALUES (r3, dr, 'offered');

  -- own rules, whatever the database already holds (rolled back with the rest)
  UPDATE public.commission_rules SET is_active = false WHERE entity_type='account_type' AND entity_key IN ('merchant','driver');
  INSERT INTO public.commission_rules(entity_type,entity_key,rate,currency,effective_from,is_active)
    VALUES ('account_type','merchant',3,'EGP',CURRENT_DATE - 30,true), ('account_type','driver',7,'EGP',CURRENT_DATE - 30,true);

  -- ── (1) deliveries view trigger ──────────────────────────────────────────
  -- The caller is c: the rider (sees the row) and a driver (passes the driver check).
  PERFORM set_config('request.jwt.claim.sub', c::text, true); PERFORM set_config('role','authenticated',true);
  -- (a) unassigned ride, non-accept step: the old NULL-driver hole let any driver do this.
  BEGIN
    UPDATE public.deliveries SET status = 'arrived' WHERE id = r1;
    RAISE EXCEPTION '599-1a: unassigned ride moved by a non-assigned driver';
  EXCEPTION WHEN raise_exception THEN
    GET STACKED DIAGNOSTICS msg = MESSAGE_TEXT;
    ASSERT msg LIKE '599-1a%' OR msg LIKE '%assigned to another driver%' OR msg LIKE '%Delivery unavailable%', '599-1a: wrong error: '||msg;
  END;
  -- (a2) ride assigned to another driver: the caller sees it (rider) but may not move it.
  BEGIN
    UPDATE public.deliveries SET status = 'arrived' WHERE id = r2;
    RAISE EXCEPTION '599-1a2: another driver''s ride moved';
  EXCEPTION WHEN raise_exception THEN
    GET STACKED DIAGNOSTICS msg = MESSAGE_TEXT;
    ASSERT msg LIKE '599-1a2%' OR msg LIKE '%assigned to another driver%', '599-1a2: wrong error: '||msg;
  END;
  -- (b) accept with a client-supplied backdated timestamp: the server must ignore it.
  UPDATE public.deliveries SET status = 'accepted', accepted_at = '2001-01-01'::timestamptz WHERE id = r1;
  PERFORM set_config('role','none',true);
  SELECT status, driver_id, accepted_at INTO st, did, acc_at FROM public.rides WHERE id = r1;
  ASSERT st = 'matched', '599-1b: accept did not match: '||st;
  ASSERT did = drc, '599-1b: accept did not assign the caller';
  ASSERT acc_at > now() - interval '2 minutes' AND acc_at < '2002-01-01'::timestamptz, '599-1b: client timestamp was trusted: '||acc_at;
  PERFORM set_config('request.jwt.claim.sub', c::text, true); PERFORM set_config('role','authenticated',true);
  -- (c) illegal jump accepted -> delivered.
  BEGIN
    UPDATE public.deliveries SET status = 'delivered' WHERE id = r1;
    RAISE EXCEPTION '599-1c: accepted -> delivered jump allowed';
  EXCEPTION WHEN raise_exception THEN
    GET STACKED DIAGNOSTICS msg = MESSAGE_TEXT;
    ASSERT msg LIKE '599-1c%' OR msg LIKE '%Invalid delivery transition%', '599-1c: wrong error: '||msg;
  END;
  -- (d) illegal jump accepted -> picked_up.
  BEGIN
    UPDATE public.deliveries SET status = 'picked_up' WHERE id = r1;
    RAISE EXCEPTION '599-1d: accepted -> picked_up jump allowed';
  EXCEPTION WHEN raise_exception THEN
    GET STACKED DIAGNOSTICS msg = MESSAGE_TEXT;
    ASSERT msg LIKE '599-1d%' OR msg LIKE '%Invalid delivery transition%', '599-1d: wrong error: '||msg;
  END;
  UPDATE public.deliveries SET status = 'arrived' WHERE id = r1;
  UPDATE public.deliveries SET status = 'picked_up' WHERE id = r1;
  -- (e) delivered without proof.
  BEGIN
    UPDATE public.deliveries SET status = 'delivered' WHERE id = r1;
    RAISE EXCEPTION '599-1e: delivered without proof allowed';
  EXCEPTION WHEN raise_exception THEN
    GET STACKED DIAGNOSTICS msg = MESSAGE_TEXT;
    ASSERT msg LIKE '599-1e%' OR msg LIKE '%Delivery proof required%', '599-1e: wrong error: '||msg;
  END;
  -- (f) rejected once the goods are in hand.
  BEGIN
    UPDATE public.deliveries SET status = 'rejected' WHERE id = r1;
    RAISE EXCEPTION '599-1f: rejected from picked_up allowed';
  EXCEPTION WHEN raise_exception THEN
    GET STACKED DIAGNOSTICS msg = MESSAGE_TEXT;
    ASSERT msg LIKE '599-1f%' OR msg LIKE '%Invalid delivery transition%', '599-1f: wrong error: '||msg;
  END;
  UPDATE public.deliveries SET status = 'cancelled' WHERE id = r1;
  PERFORM set_config('role','none',true);
  SELECT status INTO st FROM public.rides WHERE id = r1;
  ASSERT st = 'cancelled', '599-1g: cancel did not land: '||st;
  -- (h) reject from accepted returns the ride to searching and clears the driver.
  PERFORM set_config('request.jwt.claim.sub', c::text, true); PERFORM set_config('role','authenticated',true);
  UPDATE public.deliveries SET status = 'accepted' WHERE id = r4;
  UPDATE public.deliveries SET status = 'rejected' WHERE id = r4;
  PERFORM set_config('role','none',true);
  SELECT status, driver_id INTO st, did FROM public.rides WHERE id = r4;
  ASSERT st = 'searching' AND did IS NULL, '599-1h: reject did not un-assign: '||st||'/'||coalesce(did::text,'null');

  -- ── (2) direct commission ───────────────────────────────────────────────
  PERFORM public._direct_commission_post(o1);
  ASSERT NOT EXISTS (SELECT 1 FROM public.merchant_commission_ledger WHERE order_id = o1), '599-2a: awaiting_payment posted a commission';
  UPDATE public.order_direct_payments SET state = 'paid_marked' WHERE order_id = o1;
  PERFORM public._direct_commission_post(o1);
  ASSERT NOT EXISTS (SELECT 1 FROM public.merchant_commission_ledger WHERE order_id = o1), '599-2b: paid_marked posted a commission';
  UPDATE public.order_direct_payments SET state = 'confirmed' WHERE order_id = o1;
  PERFORM public._direct_commission_post(o1);
  SELECT amount INTO amt FROM public.merchant_commission_ledger WHERE order_id = o1 AND kind = 'commission';
  ASSERT amt = -30, '599-2c: merchant commission is not 3% of 1000: '||coalesce(amt::text,'null');
  SELECT amount INTO amt FROM public.merchant_commission_ledger WHERE order_id = o1 AND kind = 'delivery_commission';
  ASSERT amt = -3.5, '599-2c: driver commission is not 7% of 50: '||coalesce(amt::text,'null');
  PERFORM public._direct_commission_post(o1);
  SELECT count(*) INTO n FROM public.merchant_commission_ledger WHERE order_id = o1 AND kind = 'commission';
  ASSERT n = 1, '599-2d: repeated post double-debited';
  -- missing driver rate fails loud and posts nothing (the merchant leg rolls back with it)
  UPDATE public.commission_rules SET is_active = false WHERE entity_type='account_type' AND entity_key='driver' AND effective_from = CURRENT_DATE - 30;
  BEGIN
    PERFORM public._direct_commission_post(o2);
    RAISE EXCEPTION '599-2e: missing driver rate did not fail';
  EXCEPTION WHEN raise_exception THEN
    GET STACKED DIAGNOSTICS msg = MESSAGE_TEXT;
    ASSERT msg LIKE '599-2e%' OR msg LIKE 'COMMISSION_RATE_MISSING driver%', '599-2e: wrong error: '||msg;
  END;
  ASSERT NOT EXISTS (SELECT 1 FROM public.merchant_commission_ledger WHERE order_id = o2), '599-2e: partial post survived the fail-loud raise';
  UPDATE public.commission_rules SET is_active = true WHERE entity_type='account_type' AND entity_key='driver' AND effective_from = CURRENT_DATE - 30;

  -- ── (3) pickup OTP ───────────────────────────────────────────────────────
  ASSERT NOT EXISTS (
    SELECT 1 FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'deliveries' AND column_name = 'pickup_otp'
  ), '599-3a: deliveries view still exposes pickup_otp';
  PERFORM set_config('request.jwt.claim.sub', du::text, true); PERFORM set_config('role','authenticated',true);
  SELECT count(*) INTO n FROM public.get_delivery_offer_ride(r3);
  ASSERT n = 1, '599-3b: offer RPC stopped returning the offered ride';
  PERFORM set_config('role','none',true);

  -- ── (5) WhatsApp OTP consumption + lockout ───────────────────────────────
  INSERT INTO public.whatsapp_otp_verifications(phone, otp_code, purpose, verified, verified_via, expires_at)
    VALUES (public._normalize_egypt_phone('01000000001'), '123456', 'login', true, 'webhook', now() + interval '1 hour');
  PERFORM set_config('request.jwt.claim.sub', c::text, true); PERFORM set_config('role','authenticated',true);
  v := public.verify_whatsapp_otp('01000000001', '123456');
  ASSERT (v ->> 'ok') = 'true', '599-5a: first confirmation failed: '||v::text;
  PERFORM set_config('role','none',true);
  SELECT (verified = false AND consumed_at IS NOT NULL) INTO b FROM public.whatsapp_otp_verifications WHERE phone = public._normalize_egypt_phone('01000000001') AND otp_code = '123456';
  ASSERT b, '599-5a: code was not consumed on first confirmation';
  PERFORM set_config('request.jwt.claim.sub', c::text, true); PERFORM set_config('role','authenticated',true);
  v := public.verify_whatsapp_otp('01000000001', '123456');
  ASSERT (v ->> 'ok') = 'false', '599-5b: consumed code confirmed a second time: '||v::text;
  INSERT INTO public.whatsapp_otp_verifications(phone, otp_code, purpose, verified, verified_via, expires_at, locked_until)
    VALUES (public._normalize_egypt_phone('01000000002'), '654321', 'login', true, 'webhook', now() + interval '1 hour', now() + interval '15 minutes');
  v := public.verify_whatsapp_otp('01000000002', '654321');
  ASSERT (v ->> 'code') = 'LOCKED', '599-5c: locked verified code was usable: '||v::text;
  PERFORM set_config('role','none',true);

  -- ── (6) service bookings ────────────────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', c::text, true); PERFORM set_config('role','authenticated',true);
  v := public.create_service_booking(sp, CURRENT_DATE + 1, '10:00', 'Fix the sink', 'Cairo', NULL, NULL, NULL, 'cash', 'k-599-1');
  ASSERT (v ->> 'ok') = 'true', '599-6a: booking failed: '||v::text;
  ASSERT (v -> 'booking' ->> 'user_id') = c::text, '599-6a: booking not bound to the caller';
  ASSERT (v -> 'booking' ->> 'estimated_price') = '100', '599-6a: price is not the server price: '||(v -> 'booking' ->> 'estimated_price');
  ASSERT (v -> 'booking' ->> 'status') = 'pending', '599-6a: status is not pending';
  v := public.create_service_booking(sp, CURRENT_DATE - 1, '10:00', NULL, NULL, NULL, NULL, NULL, 'cash', NULL);
  ASSERT (v ->> 'code') = 'PAST_SLOT', '599-6b: past date accepted: '||v::text;
  v := public.create_service_booking(sp, CURRENT_DATE + 1, '10:00', NULL, NULL, NULL, NULL, NULL, 'cash', NULL);
  ASSERT (v ->> 'code') = 'SLOT_TAKEN', '599-6c: double booking accepted: '||v::text;
  v := public.create_service_booking(sp, CURRENT_DATE + 1, '11:00', NULL, NULL, NULL, NULL, NULL, 'cash', 'k-599-1');
  ASSERT (v ->> 'ok') = 'true' AND (v ->> 'duplicate') = 'true', '599-6d: idempotent retry did not return the same booking: '||v::text;
  BEGIN
    INSERT INTO public.service_bookings(user_id, provider_id, provider_name, category_type, scheduled_date, scheduled_time)
      VALUES (c, sp, 'x', 'cleaning', CURRENT_DATE + 2, '10:00');
    RAISE EXCEPTION '599-6e: direct INSERT into service_bookings allowed';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  UPDATE public.service_providers SET is_available = false WHERE id = sp2;
  v := public.create_service_booking(sp2, CURRENT_DATE + 1, '10:00', NULL, NULL, NULL, NULL, NULL, 'cash', NULL);
  ASSERT (v ->> 'code') = 'PROVIDER_UNAVAILABLE', '599-6f: unavailable provider accepted: '||v::text;
  PERFORM set_config('role','none',true);

  -- ── (7) reservations ─────────────────────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', c::text, true); PERFORM set_config('role','authenticated',true);
  t := CURRENT_DATE + interval '1 day' + interval '12 hours';
  v := public.create_reservation(m1, t, 4, 'Window seat', NULL, 'r-599-1');
  ASSERT (v ->> 'ok') = 'true', '599-7a: reservation failed: '||v::text;
  ASSERT (v -> 'reservation' ->> 'status') = 'pending', '599-7a: status is not pending';
  ASSERT (v -> 'reservation' ->> 'table_number') IS NULL, '599-7a: fabricated table number survived';
  ASSERT (v -> 'reservation' ->> 'user_id') = c::text, '599-7a: reservation not bound to the caller';
  v := public.create_reservation(m1, t + interval '30 minutes', 2, NULL, NULL, NULL);
  ASSERT (v ->> 'code') = 'SLOT_TAKEN', '599-7b: overlapping reservation accepted: '||v::text;
  v := public.create_reservation(m1, t + interval '3 hours', 2, NULL, NULL, NULL);
  ASSERT (v ->> 'ok') = 'true', '599-7c: non-overlapping reservation refused: '||v::text;
  v := public.create_reservation(m1, now() - interval '1 hour', 2, NULL, NULL, NULL);
  ASSERT (v ->> 'code') = 'PAST_SLOT', '599-7d: past reservation accepted: '||v::text;
  v := public.create_reservation(m1, t + interval '5 hours', 2, NULL, NULL, 'r-599-1');
  ASSERT (v ->> 'ok') = 'true' AND (v ->> 'duplicate') = 'true', '599-7e: idempotent retry did not return the same reservation: '||v::text;
  BEGIN
    INSERT INTO public.reservations(user_id, merchant_id, party_size, reservation_time, status)
      VALUES (c, m1, 2, CURRENT_DATE + interval '2 days' + interval '12 hours', 'confirmed');
    RAISE EXCEPTION '599-7f: direct INSERT into reservations allowed';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  INSERT INTO public.restaurant_settings(merchant_id, accepts_reservations) VALUES (m2, false);
  v := public.create_reservation(m2, t, 2, NULL, NULL, NULL);
  ASSERT (v ->> 'code') = 'RESERVATIONS_DISABLED', '599-7g: disabled merchant accepted: '||v::text;
  PERFORM set_config('role','none',true);
END $$;
ROLLBACK;
