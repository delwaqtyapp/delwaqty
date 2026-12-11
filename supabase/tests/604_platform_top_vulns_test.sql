-- 604: top full-platform vulnerabilities. Fixtures roll back.
-- Covers: (1) deliveries view trigger — ownership, transition chain, server
-- timestamps, proof before delivered; (2) direct commission — settled-state
-- only, resolved three-level merchant rate (749 §4f), driver leg removed
-- (Q-5), no double post; (3) pickup OTP — the deliveries
-- view carries no pickup_otp column and the offer RPC returns a fixed
-- column list without it; (5) WhatsApp OTP — a verified code is consumed on
-- first confirmation and a locked code stays locked; (6) service bookings —
-- RPC-only creation, past/double-booking rejection, idempotency, direct
-- INSERT revoked; old 11-parameter baseline overload dropped (Instinct #393);
-- branch_id NOT added to service_bookings (Instinct #393 amendment — no
-- provider→branch mapping, no writer sets it); (7) reservations — RPC-only creation, overlap rejection,
-- idempotency, direct INSERT revoked, two partial branch-scoped slot
-- indexes (UI reviewer note, 1186).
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
  br1 uuid := gen_random_uuid(); br2 uuid := gen_random_uuid();
  o1 uuid := gen_random_uuid(); o2 uuid := gen_random_uuid(); o3 uuid := gen_random_uuid(); o4 uuid := gen_random_uuid();
  o5 uuid := gen_random_uuid(); o6 uuid := gen_random_uuid();
  r1 uuid := gen_random_uuid(); r2 uuid := gen_random_uuid(); r3 uuid := gen_random_uuid(); r4 uuid := gen_random_uuid();
  v jsonb; msg text; st text; n integer; t timestamptz;
  amt numeric; acc_at timestamptz; b boolean; did uuid;
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[c,du,dx,mo,pu]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid', 'customer', 'Fixture '||left(x::text,4), '+2010003'||lpad((row_number() over ())::text,5,'0')
    FROM unnest(ARRAY[c,du,dx,mo,pu]) x ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (m1, mo, '604 Fixture', 15, 20, 'active', true), (m2, mo, '604 Fixture B', 15, 20, 'active', true);
  INSERT INTO public.branches(id, merchant_id, name, is_primary)
    VALUES (br1, m1, '604 Branch 1', true), (br2, m1, '604 Branch 2', false);
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES (dr, du, '604 Driver', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20),
           (drx, dx, '604 Driver B', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20),
           (drc, c, '604 Rider Driver', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20);
  INSERT INTO public.service_providers(id,user_id,name,category_type,is_available,hourly_rate)
    VALUES (sp, pu, '604 Provider', 'cleaning', true, 100), (sp2, pu, '604 Provider B', 'cleaning', true, 100);
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status, payment_status, payment_method, subtotal, delivery_fee, total_amount)
    VALUES (o1, c, m1, '604 Fixture', dr, 'delivered', 'pending', 'instapay', 1000, 50, 1050),
           (o2, c, m1, '604 Fixture', dr, 'delivered', 'pending', 'instapay', 200, 40, 240),
           (o3, c, m1, '604 Fixture', NULL, 'confirmed', 'pending', 'cash', 100, 0, 100),
           (o4, c, m1, '604 Fixture', dr, 'delivered', 'pending', 'instapay', 500, 25, 525),
           (o5, c, m1, '604 Fixture', NULL, 'confirmed', 'pending', 'cash', 100, 0, 100),
           (o6, c, m1, '604 Fixture', NULL, 'confirmed', 'pending', 'cash', 100, 0, 100);
  INSERT INTO public.order_direct_payments(order_id, merchant_id, method_kind, payee_snapshot, state)
    VALUES (o1, m1, 'instapay', 'fixture-handle', 'awaiting_payment'),
           (o2, m1, 'instapay', 'fixture-handle', 'confirmed'),
           (o4, m1, 'instapay', 'fixture-handle', 'confirmed');
  -- One active ride per order (335 rides_one_active_delivery_per_order):
  -- r2/r4 each get their own confirmed order; sharing o3 raised 23505.
  INSERT INTO public.rides(id,rider_id,driver_id,service_type,ride_type,status,payment_status,payment_method,fare,pickup_latitude,pickup_longitude,dropoff_latitude,dropoff_longitude,order_id)
    VALUES (r1,c,NULL,'courier','motorcycle','searching','pending','cash',30,0,0,0.001,0.001,o3),
           (r2,c,dr,'courier','motorcycle','matched','pending','cash',30,0,0,0.001,0.001,o5),
           (r3,c,NULL,'courier','motorcycle','searching','pending','cash',30,0,0,0.001,0.001,NULL),
           (r4,c,NULL,'courier','motorcycle','searching','pending','cash',30,0,0,0.001,0.001,o6);
  INSERT INTO public.ride_requests(ride_id, driver_id, status) VALUES (r3, dr, 'offered');

  -- own rules, whatever the database already holds (rolled back with the rest)
  UPDATE public.commission_rules SET is_active = false WHERE entity_type='account_type' AND entity_key IN ('merchant','driver');
  INSERT INTO public.commission_rules(entity_type,entity_key,rate,currency,effective_from,is_active)
    VALUES ('account_type','merchant',3,'EGP',CURRENT_DATE - 30,true), ('account_type','driver',7,'EGP',CURRENT_DATE - 30,true);

  -- ── (1) deliveries view trigger ──────────────────────────────────────────
  -- The caller is c: the rider (sees the row) and a driver (passes the driver check).
  -- 966 revokes UPDATE on this view from authenticated, so the trigger chain below
  -- is driven as service_role, which keeps the privilege. The client's door is
  -- asserted shut first, because that is what 966 bought.
  PERFORM set_config('request.jwt.claim.sub', c::text, true); PERFORM set_config('role','authenticated',true);
  BEGIN
    UPDATE public.deliveries SET status = 'arrived' WHERE id = r1;
    RAISE EXCEPTION '604-1z: authenticated still UPDATEs the deliveries view (966 did not land)';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;
  PERFORM set_config('role','service_role',true);
  -- (a) unassigned ride, non-accept step: the old NULL-driver hole let any driver do this.
  BEGIN
    UPDATE public.deliveries SET status = 'arrived' WHERE id = r1;
    RAISE EXCEPTION '604-1a: unassigned ride moved by a non-assigned driver';
  EXCEPTION WHEN raise_exception THEN
    GET STACKED DIAGNOSTICS msg = MESSAGE_TEXT;
    ASSERT msg LIKE '604-1a%' OR msg LIKE '%assigned to another driver%' OR msg LIKE '%Delivery unavailable%', '604-1a: wrong error: '||msg;
  END;
  -- (a2) ride assigned to another driver: the caller sees it (rider) but may not move it.
  BEGIN
    UPDATE public.deliveries SET status = 'arrived' WHERE id = r2;
    RAISE EXCEPTION '604-1a2: another driver''s ride moved';
  EXCEPTION WHEN raise_exception THEN
    GET STACKED DIAGNOSTICS msg = MESSAGE_TEXT;
    ASSERT msg LIKE '604-1a2%' OR msg LIKE '%assigned to another driver%', '604-1a2: wrong error: '||msg;
  END;
  -- (b) accept with a client-supplied backdated timestamp: the server must ignore it.
  UPDATE public.deliveries SET status = 'accepted', accepted_at = '2001-01-01'::timestamptz WHERE id = r1;
  PERFORM set_config('role','none',true);
  SELECT status, driver_id, accepted_at INTO st, did, acc_at FROM public.rides WHERE id = r1;
  ASSERT st = 'matched', '604-1b: accept did not match: '||st;
  ASSERT did = drc, '604-1b: accept did not assign the caller';
  ASSERT acc_at > now() - interval '2 minutes' AND acc_at > '2002-01-01'::timestamptz, '604-1b: client timestamp was trusted: '||acc_at;
  PERFORM set_config('request.jwt.claim.sub', c::text, true); PERFORM set_config('role','service_role',true);
  -- (c) illegal jump accepted -> delivered.
  BEGIN
    UPDATE public.deliveries SET status = 'delivered' WHERE id = r1;
    RAISE EXCEPTION '604-1c: accepted -> delivered jump allowed';
  EXCEPTION WHEN raise_exception THEN
    GET STACKED DIAGNOSTICS msg = MESSAGE_TEXT;
    ASSERT msg LIKE '604-1c%' OR msg LIKE '%Invalid delivery transition%', '604-1c: wrong error: '||msg;
  END;
  -- (d) illegal jump accepted -> picked_up.
  BEGIN
    UPDATE public.deliveries SET status = 'picked_up' WHERE id = r1;
    RAISE EXCEPTION '604-1d: accepted -> picked_up jump allowed';
  EXCEPTION WHEN raise_exception THEN
    GET STACKED DIAGNOSTICS msg = MESSAGE_TEXT;
    ASSERT msg LIKE '604-1d%' OR msg LIKE '%Invalid delivery transition%', '604-1d: wrong error: '||msg;
  END;
  UPDATE public.deliveries SET status = 'arrived' WHERE id = r1;
  UPDATE public.deliveries SET status = 'picked_up' WHERE id = r1;
  -- (e) delivered without proof.
  BEGIN
    UPDATE public.deliveries SET status = 'delivered' WHERE id = r1;
    RAISE EXCEPTION '604-1e: delivered without proof allowed';
  EXCEPTION WHEN raise_exception THEN
    GET STACKED DIAGNOSTICS msg = MESSAGE_TEXT;
    ASSERT msg LIKE '604-1e%' OR msg LIKE '%Delivery proof required%', '604-1e: wrong error: '||msg;
  END;
  -- (f) rejected once the goods are in hand.
  BEGIN
    UPDATE public.deliveries SET status = 'rejected' WHERE id = r1;
    RAISE EXCEPTION '604-1f: rejected from picked_up allowed';
  EXCEPTION WHEN raise_exception THEN
    GET STACKED DIAGNOSTICS msg = MESSAGE_TEXT;
    ASSERT msg LIKE '604-1f%' OR msg LIKE '%Invalid delivery transition%', '604-1f: wrong error: '||msg;
  END;
  UPDATE public.deliveries SET status = 'cancelled' WHERE id = r1;
  PERFORM set_config('role','none',true);
  SELECT status INTO st FROM public.rides WHERE id = r1;
  ASSERT st = 'cancelled', '604-1g: cancel did not land: '||st;
  -- (h) reject from accepted returns the ride to searching and clears the driver.
  PERFORM set_config('request.jwt.claim.sub', c::text, true); PERFORM set_config('role','service_role',true);
  UPDATE public.deliveries SET status = 'accepted' WHERE id = r4;
  UPDATE public.deliveries SET status = 'rejected' WHERE id = r4;
  PERFORM set_config('role','none',true);
  SELECT status, driver_id INTO st, did FROM public.rides WHERE id = r4;
  ASSERT st = 'searching' AND did IS NULL, '604-1h: reject did not un-assign: '||st||'/'||coalesce(did::text,'null');

  -- ── (2) direct commission ───────────────────────────────────────────────
  PERFORM public._direct_commission_post(o1);
  ASSERT NOT EXISTS (SELECT 1 FROM public.merchant_commission_ledger WHERE order_id = o1), '604-2a: awaiting_payment posted a commission';
  UPDATE public.order_direct_payments SET state = 'paid_marked' WHERE order_id = o1;
  PERFORM public._direct_commission_post(o1);
  ASSERT NOT EXISTS (SELECT 1 FROM public.merchant_commission_ledger WHERE order_id = o1), '604-2b: paid_marked posted a commission';
  UPDATE public.order_direct_payments SET state = 'confirmed' WHERE order_id = o1;
  PERFORM public._direct_commission_post(o1);
  SELECT amount INTO amt FROM public.merchant_commission_ledger WHERE order_id = o1 AND kind = 'commission';
  ASSERT amt = -30, '604-2c: merchant commission is not 3% of 1000: '||coalesce(amt::text,'null');
  -- 749 (Q-5, §4f): the 5% driver leg is REMOVED — no delivery_commission
  -- ledger row and no 'order_driver' platform row for a direct order.
  ASSERT NOT EXISTS (SELECT 1 FROM public.merchant_commission_ledger WHERE order_id = o1 AND kind = 'delivery_commission'), '604-2c: driver leg posted after 749';
  ASSERT NOT EXISTS (SELECT 1 FROM public.platform_commissions WHERE reference_id = o1 AND reference_type = 'order_driver'), '604-2c: order_driver row posted after 749';
  PERFORM public._direct_commission_post(o1);
  SELECT count(*) INTO n FROM public.merchant_commission_ledger WHERE order_id = o1 AND kind = 'commission';
  ASSERT n = 1, '604-2d: repeated post double-debited';
  -- 749 (Q-5, §4f): the driver leg is REMOVED from _direct_commission_post,
  -- so the driver rate is irrelevant to direct posts now — deactivating it
  -- must NOT fail the post, and only the merchant leg posts (o2: 3% of 200).
  UPDATE public.commission_rules SET is_active = false WHERE entity_type='account_type' AND entity_key='driver' AND effective_from = CURRENT_DATE - 30;
  PERFORM public._direct_commission_post(o2);
  SELECT amount INTO amt FROM public.merchant_commission_ledger WHERE order_id = o2 AND kind = 'commission';
  ASSERT amt = -6, '604-2e: merchant commission is not 3% of 200 with the driver rule off: '||coalesce(amt::text,'null');
  ASSERT NOT EXISTS (SELECT 1 FROM public.merchant_commission_ledger WHERE order_id = o2 AND kind = 'delivery_commission'), '604-2e: driver leg posted with the driver rule off';
  ASSERT NOT EXISTS (SELECT 1 FROM public.platform_commissions WHERE reference_id = o2 AND reference_type = 'order_driver'), '604-2e: order_driver row posted with the driver rule off';
  UPDATE public.commission_rules SET is_active = true WHERE entity_type='account_type' AND entity_key='driver' AND effective_from = CURRENT_DATE - 30;
  -- the fail-loud property moved to the merchant rate (resolved three-level
  -- rate, §4f): with no platform merchant rate the post raises and nothing
  -- posts (the merchant leg rolls back with it). o4 is fresh (never posted).
  -- NOTE (749): the old 2e used `ASSERT msg LIKE '604-2e%' OR ...` in the
  -- handler, which passes VACUOUSLY on its own marker raise (the marker
  -- itself matches the first LIKE) — the strict form below re-raises the
  -- marker, as 595 does with ZZ595.
  -- 901: the rate can come from either table now, so "no merchant rate" means
  -- neither table answers. Before 901 the charging path read commission_rates
  -- only, so deleting that one row was the whole condition; the ladder reads
  -- commission_rules as well, and this fixture's own rule near the top of the
  -- file would answer 3% and the assertion below would pass while testing
  -- nothing. The assertions themselves are unchanged.
  UPDATE public.commission_rules SET is_active = false
   WHERE entity_type = 'account_type' AND entity_key = 'merchant' AND effective_from = CURRENT_DATE - 30;
  DELETE FROM public.commission_rates WHERE scope = 'platform' AND entity_type = 'merchant' AND entity_id IS NULL;
  BEGIN
    PERFORM public._direct_commission_post(o4);
    RAISE EXCEPTION '604-2e: missing merchant rate did not fail';
  EXCEPTION WHEN raise_exception THEN
    GET STACKED DIAGNOSTICS msg = MESSAGE_TEXT;
    IF msg LIKE '604-2e%' THEN RAISE; END IF;
    ASSERT msg LIKE '749: no platform commission rate for merchant%', '604-2e: wrong error: '||msg;
  END;
  ASSERT NOT EXISTS (SELECT 1 FROM public.merchant_commission_ledger WHERE order_id = o4), '604-2e: partial post survived the fail-loud raise';
  UPDATE public.commission_rules SET is_active = true
   WHERE entity_type = 'account_type' AND entity_key = 'merchant' AND effective_from = CURRENT_DATE - 30;
  INSERT INTO public.commission_rates (scope, entity_type, entity_id, rate_pct, set_by, reason)
    VALUES ('platform', 'merchant', NULL, 3, '00000000-0000-0000-0000-000000000000'::uuid, 'migration 749 seed');

  -- ── (3) pickup OTP ───────────────────────────────────────────────────────
  ASSERT NOT EXISTS (
    SELECT 1 FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'deliveries' AND column_name = 'pickup_otp'
  ), '604-3a: deliveries view still exposes pickup_otp';
  PERFORM set_config('request.jwt.claim.sub', du::text, true); PERFORM set_config('role','authenticated',true);
  SELECT count(*) INTO n FROM public.get_delivery_offer_ride(r3);
  ASSERT n = 1, '604-3b: offer RPC stopped returning the offered ride';
  PERFORM set_config('role','none',true);

  -- ── (5) WhatsApp OTP consumption + lockout ───────────────────────────────
  -- 388 revoked EXECUTE on verify_whatsapp_otp from anon/authenticated (the
  -- app confirms via whatsapp_otp_status polling instead; the Dart sheet
  -- never calls this RPC), so a client role must NOT be able to call it.
  -- The calls below therefore run as service_role — the role that still
  -- holds EXECUTE (386/604 "test tooling") — with request.jwt.claim.role
  -- kept at 'authenticated' so the function takes its client branch
  -- (auth.role() reads the JWT claim, not the session role; cf. 472's
  -- service_role call of claim_phone_change and 588's claim.role setting).
  -- The locked-row fixture is inserted as postgres: the table has RLS
  -- enabled with no policies, so no client role can write it.
  ASSERT NOT has_function_privilege('authenticated', 'public.verify_whatsapp_otp(text, text)', 'EXECUTE'), '604-5: authenticated regained EXECUTE on verify_whatsapp_otp (388)';
  INSERT INTO public.whatsapp_otp_verifications(phone, otp_code, purpose, verified, verified_via, expires_at)
    VALUES (public._normalize_egypt_phone('01000000001'), '123456', 'login', true, 'webhook', now() + interval '1 hour');
  PERFORM set_config('request.jwt.claim.sub', c::text, true); PERFORM set_config('request.jwt.claim.role', 'authenticated', true); PERFORM set_config('role','service_role',true);
  v := public.verify_whatsapp_otp('01000000001', '123456');
  ASSERT (v ->> 'ok') = 'true', '604-5a: first confirmation failed: '||v::text;
  PERFORM set_config('role','none',true);
  SELECT (verified = false AND consumed_at IS NOT NULL) INTO b FROM public.whatsapp_otp_verifications WHERE phone = public._normalize_egypt_phone('01000000001') AND otp_code = '123456';
  ASSERT b, '604-5a: code was not consumed on first confirmation';
  PERFORM set_config('request.jwt.claim.sub', c::text, true); PERFORM set_config('request.jwt.claim.role', 'authenticated', true); PERFORM set_config('role','service_role',true);
  v := public.verify_whatsapp_otp('01000000001', '123456');
  ASSERT (v ->> 'ok') = 'false', '604-5b: consumed code confirmed a second time: '||v::text;
  PERFORM set_config('role','none',true);
  INSERT INTO public.whatsapp_otp_verifications(phone, otp_code, purpose, verified, verified_via, expires_at, locked_until)
    VALUES (public._normalize_egypt_phone('01000000002'), '654321', 'login', true, 'webhook', now() + interval '1 hour', now() + interval '15 minutes');
  PERFORM set_config('request.jwt.claim.sub', c::text, true); PERFORM set_config('request.jwt.claim.role', 'authenticated', true); PERFORM set_config('role','service_role',true);
  v := public.verify_whatsapp_otp('01000000002', '654321');
  ASSERT (v ->> 'code') = 'LOCKED', '604-5c: locked verified code was usable: '||v::text;
  PERFORM set_config('role','none',true);

  -- ── (6) service bookings ────────────────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', c::text, true); PERFORM set_config('role','authenticated',true);
  v := public.create_service_booking(sp, CURRENT_DATE + 1, '10:00', 'Fix the sink', 'Cairo', NULL, NULL, NULL, 'cash', 'k-604-1');
  ASSERT (v ->> 'ok') = 'true', '604-6a: booking failed: '||v::text;
  ASSERT (v -> 'booking' ->> 'user_id') = c::text, '604-6a: booking not bound to the caller';
  ASSERT (v -> 'booking' ->> 'estimated_price')::numeric = 100, '604-6a: price is not the server price: '||(v -> 'booking' ->> 'estimated_price');
  ASSERT (v -> 'booking' ->> 'status') = 'pending', '604-6a: status is not pending';
  v := public.create_service_booking(sp, CURRENT_DATE - 1, '10:00', NULL, NULL, NULL, NULL, NULL, 'cash', NULL);
  ASSERT (v ->> 'code') = 'PAST_SLOT', '604-6b: past date accepted: '||v::text;
  v := public.create_service_booking(sp, CURRENT_DATE + 1, '10:00', NULL, NULL, NULL, NULL, NULL, 'cash', NULL);
  ASSERT (v ->> 'code') = 'SLOT_TAKEN', '604-6c: double booking accepted: '||v::text;
  v := public.create_service_booking(sp, CURRENT_DATE + 1, '11:00', NULL, NULL, NULL, NULL, NULL, 'cash', 'k-604-1');
  ASSERT (v ->> 'ok') = 'true' AND (v ->> 'duplicate') = 'true', '604-6d: idempotent retry did not return the same booking: '||v::text;
  BEGIN
    INSERT INTO public.service_bookings(user_id, provider_id, provider_name, category_type, scheduled_date, scheduled_time)
      VALUES (c, sp, 'x', 'cleaning', CURRENT_DATE + 2, '10:00');
    RAISE EXCEPTION '604-6e: direct INSERT into service_bookings allowed';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  -- 604-6f fixture: 556 revoked SELECT on service_providers from
  -- authenticated entirely, and Postgres requires SELECT on the columns an
  -- UPDATE's WHERE reads — so the flip runs as postgres and the RPC call
  -- below runs as authenticated again (cf. 397 S15).
  PERFORM set_config('role','postgres',true);
  UPDATE public.service_providers SET is_available = false WHERE id = sp2;
  PERFORM set_config('request.jwt.claim.sub', c::text, true); PERFORM set_config('role','authenticated',true);
  v := public.create_service_booking(sp2, CURRENT_DATE + 1, '10:00', NULL, NULL, NULL, NULL, NULL, 'cash', NULL);
  ASSERT (v ->> 'code') = 'PROVIDER_UNAVAILABLE', '604-6f: unavailable provider accepted: '||v::text;
  -- 604-6g (Instinct #393): the old 11-parameter baseline overload is gone;
  -- the 604 10-parameter form is the only create_service_booking.
  SELECT count(*) INTO n FROM pg_proc p
    JOIN pg_namespace nsp ON nsp.oid = p.pronamespace
   WHERE nsp.nspname = 'public' AND p.proname = 'create_service_booking' AND p.pronargs = 11;
  ASSERT n = 0, '604-6g: 11-parameter create_service_booking overload still exists';
  SELECT count(*) INTO n FROM pg_proc p
    JOIN pg_namespace nsp ON nsp.oid = p.pronamespace
   WHERE nsp.nspname = 'public' AND p.proname = 'create_service_booking';
  ASSERT n = 1, '604-6g: expected exactly one create_service_booking overload, found '||n;
  ASSERT has_function_privilege('authenticated', 'public.create_service_booking(uuid, date, text, text, text, double precision, double precision, text, text, text)', 'EXECUTE'), '604-6g: 604 overload lost EXECUTE for authenticated';
  -- 604-6h (Instinct #393): '10:00:00' is the same slot as '10:00' — the
  -- server-side duplicate check normalises the clock before comparing.
  v := public.create_service_booking(sp, CURRENT_DATE + 1, '10:00:00', NULL, NULL, NULL, NULL, NULL, 'cash', NULL);
  ASSERT (v ->> 'code') = 'SLOT_TAKEN', '604-6h: 10:00:00 double booking accepted: '||v::text;
  -- 604-6i (Instinct #393 amendment): branch_id was REMOVED from 604 —
  -- no provider→branch mapping exists and no writer sets it, so the
  -- column must not exist and no service_bookings index may cover it.
  ASSERT NOT EXISTS (
    SELECT 1 FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'service_bookings' AND column_name = 'branch_id'
  ), '604-6i: service_bookings unexpectedly has a branch_id column';
  SELECT count(*) INTO n FROM pg_indexes
   WHERE schemaname = 'public' AND tablename = 'service_bookings'
     AND indexdef LIKE '%branch_id%';
  ASSERT n = 0, '604-6i: a service_bookings index covers branch_id';
  PERFORM set_config('role','none',true);

  -- ── (7) reservations ─────────────────────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', c::text, true); PERFORM set_config('role','authenticated',true);
  t := CURRENT_DATE + interval '1 day' + interval '12 hours';
  v := public.create_reservation(m1, t, 4, 'Window seat', NULL, 'r-604-1');
  ASSERT (v ->> 'ok') = 'true', '604-7a: reservation failed: '||v::text;
  ASSERT (v -> 'reservation' ->> 'status') = 'pending', '604-7a: status is not pending';
  ASSERT (v -> 'reservation' ->> 'table_number') IS NULL, '604-7a: fabricated table number survived';
  ASSERT (v -> 'reservation' ->> 'user_id') = c::text, '604-7a: reservation not bound to the caller';
  v := public.create_reservation(m1, t + interval '30 minutes', 2, NULL, NULL, NULL);
  ASSERT (v ->> 'code') = 'SLOT_TAKEN', '604-7b: overlapping reservation accepted: '||v::text;
  v := public.create_reservation(m1, t + interval '3 hours', 2, NULL, NULL, NULL);
  ASSERT (v ->> 'ok') = 'true', '604-7c: non-overlapping reservation refused: '||v::text;
  v := public.create_reservation(m1, now() - interval '1 hour', 2, NULL, NULL, NULL);
  ASSERT (v ->> 'code') = 'PAST_SLOT', '604-7d: past reservation accepted: '||v::text;
  v := public.create_reservation(m1, t + interval '5 hours', 2, NULL, NULL, 'r-604-1');
  ASSERT (v ->> 'ok') = 'true' AND (v ->> 'duplicate') = 'true', '604-7e: idempotent retry did not return the same reservation: '||v::text;
  BEGIN
    INSERT INTO public.reservations(user_id, merchant_id, party_size, reservation_time, status)
      VALUES (c, m1, 2, CURRENT_DATE + interval '2 days' + interval '12 hours', 'confirmed');
    RAISE EXCEPTION '604-7f: direct INSERT into reservations allowed';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  -- 604-7g fixture: restaurant_settings has RLS on with SELECT-only
  -- policies (baseline; 588 kept it that way) and no INSERT policy, so
  -- an authenticated INSERT is barred by RLS even though the grant
  -- exists — the fixture row goes in as postgres, like the 6f flip
  -- and the 7k/7l direct rows, and the RPC call below runs as
  -- authenticated again.
  PERFORM set_config('role','postgres',true);
  INSERT INTO public.restaurant_settings(merchant_id, accepts_reservations) VALUES (m2, false);
  PERFORM set_config('request.jwt.claim.sub', c::text, true); PERFORM set_config('role','authenticated',true);
  v := public.create_reservation(m2, t, 2, NULL, NULL, NULL);
  ASSERT (v ->> 'code') = 'RESERVATIONS_DISABLED', '604-7g: disabled merchant accepted: '||v::text;
  -- 604-7h/7i/7j (UI reviewer note): the slot index is branch-scoped, like
  -- the RPC check — two branches of one merchant may book the same time.
  -- t2 is day+3 so it cannot collide with the 7f direct row (day+2).
  t := CURRENT_DATE + interval '3 days' + interval '12 hours';
  v := public.create_reservation(m1, t, 4, NULL, br1, NULL);
  ASSERT (v ->> 'ok') = 'true', '604-7h: branch-1 reservation failed: '||v::text;
  v := public.create_reservation(m1, t, 4, NULL, br2, NULL);
  ASSERT (v ->> 'ok') = 'true', '604-7h: same-time booking at a different branch refused: '||v::text;
  v := public.create_reservation(m1, t, 4, NULL, br1, NULL);
  ASSERT (v ->> 'code') = 'SLOT_TAKEN', '604-7i: same-branch same-time booking accepted: '||v::text;
  v := public.create_reservation(m1, t, 4, NULL, NULL, NULL);
  ASSERT (v ->> 'code') = 'SLOT_TAKEN', '604-7j: NULL-branch (merchant-wide) booking accepted over branch rows: '||v::text;
  -- 604-7k (reviewer note 1186): the NULL-branch same-time case must fail
  -- VIA THE INDEX, not only via the RPC overlap check. Direct INSERT as
  -- postgres bypasses the RPC and the authenticated INSERT revoke, so
  -- only ux_reservations_merchant_time_active_null_branch can stop the
  -- second row. t3 is day+4 so it cannot collide with any other fixture.
  PERFORM set_config('role','postgres',true);
  INSERT INTO public.reservations(user_id, merchant_id, party_size, reservation_time, status)
    VALUES (c, m1, 2, CURRENT_DATE + interval '4 days' + interval '12 hours', 'pending');
  BEGIN
    INSERT INTO public.reservations(user_id, merchant_id, party_size, reservation_time, status)
      VALUES (c, m1, 2, CURRENT_DATE + interval '4 days' + interval '12 hours', 'pending');
    RAISE EXCEPTION '604-7k: second NULL-branch reservation at the same time was not barred by the index';
  EXCEPTION WHEN unique_violation THEN
    ASSERT SQLERRM LIKE '%ux_reservations_merchant_time_active_null_branch%',
      '604-7k: duplicate blocked by the wrong constraint: '||SQLERRM;
  END;
  -- 604-7l: the branch partial must not over-block — the same time at
  -- two branches passes at the index level too (7h proves it via the RPC).
  INSERT INTO public.reservations(user_id, merchant_id, branch_id, party_size, reservation_time, status)
    VALUES (c, m1, br1, 2, CURRENT_DATE + interval '4 days' + interval '14 hours', 'pending');
  INSERT INTO public.reservations(user_id, merchant_id, branch_id, party_size, reservation_time, status)
    VALUES (c, m1, br2, 2, CURRENT_DATE + interval '4 days' + interval '14 hours', 'pending');
  PERFORM set_config('request.jwt.claim.sub', c::text, true); PERFORM set_config('role','authenticated',true);
  PERFORM set_config('role','none',true);
END $$;
ROLLBACK;
