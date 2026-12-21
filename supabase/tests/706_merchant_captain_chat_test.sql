-- Run after migration 706. Fixtures rolled back.
-- Merchant <-> captain chat (merchant_driver rooms), the delivery-price
-- agreement (propose/accept, manual + google_auto, surcharge preservation,
-- pickup guard, reassignment reset), the same-merchant multi-order
-- relaxation (dispatch + accept + cap 3), and the platform setting
-- (setter + guard triggers + ACLs). The pickup guard bites only while a
-- price proposal is outstanding: a pending order picks up as before 706.
BEGIN;
DO $$
DECLARE
  own uuid := gen_random_uuid();
  cu  uuid := gen_random_uuid();
  mu  uuid := gen_random_uuid();
  du  uuid := gen_random_uuid();
  du2 uuid := gen_random_uuid();
  ot  uuid := gen_random_uuid();
  mid  uuid := gen_random_uuid();
  mid2 uuid := gen_random_uuid();
  oid  uuid := gen_random_uuid();
  oid2 uuid := gen_random_uuid();
  oid3 uuid := gen_random_uuid();
  oid4 uuid := gen_random_uuid();
  oidG uuid := gen_random_uuid();
  oidA uuid := gen_random_uuid();
  oidB uuid := gen_random_uuid();
  oidB2 uuid := gen_random_uuid();
  oidA2 uuid := gen_random_uuid();
  oidA3 uuid := gen_random_uuid();
  rid  uuid := gen_random_uuid();
  rid2 uuid := gen_random_uuid();
  rid3 uuid := gen_random_uuid();
  ridG uuid := gen_random_uuid();
  ridA uuid := gen_random_uuid();
  ridB uuid := gen_random_uuid();
  ridC uuid := gen_random_uuid();
  ridB2 uuid := gen_random_uuid();
  ridA2 uuid := gen_random_uuid();
  ridA3 uuid := gen_random_uuid();
  vid  uuid := gen_random_uuid();
  mroom uuid;
  v jsonb;
  v_blocked boolean;
  v_disp jsonb;
BEGIN
  INSERT INTO auth.users(id,email)
    SELECT z, z::text||'@example.invalid'
      FROM unnest(ARRAY[own,cu,mu,du,du2,ot]) z;
  INSERT INTO public.users(id,email,role,account_status) VALUES
    (own, own::text||'@example.invalid', 'owner', 'active'),
    (cu,  cu::text||'@example.invalid',  'customer', 'active'),
    (mu,  mu::text||'@example.invalid',  'customer', 'active'),
    (du,  du::text||'@example.invalid',  'customer', 'active'),
    (du2, du2::text||'@example.invalid', 'customer', 'active'),
    (ot,  ot::text||'@example.invalid',  'customer', 'active')
  ON CONFLICT (id) DO UPDATE SET role = excluded.role,
                                 account_status = excluded.account_status;

  INSERT INTO public.merchants(id, owner_user_id, name, status, delivery_fee, latitude, longitude)
    VALUES (mid, mu, 'Fixture Merchant', 'active', 20, 30.0, 31.0),
           (mid2, mu, 'Fixture Merchant 2', 'active', 20, 30.0, 31.0);
  -- Drivers first: orders.driver_id references drivers(id) through the
  -- non-deferrable orders_driver_id_fkey, so a drivers row must exist
  -- before any order names it (CI failed on this with exit code 3).
  INSERT INTO public.drivers(id, user_id, full_name, status, is_verified, is_active, accepts_deliveries, current_latitude, current_longitude, location_updated_at, active_vehicle_id)
    VALUES (du, du, 'Fixture Driver', 'online', true, true, true, 30.0, 31.0, now(), vid),
           (du2, du2, 'Fixture Driver 2', 'online', true, true, true, 30.0, 31.0, now(), NULL);
  INSERT INTO public.vehicles(id, driver_id, category, plate_number, is_active)
    VALUES (vid, du, 'motorcycle', 'TEST-706', true);
  -- Main order: preparing, platform price 15, no surcharge (1383).
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, subtotal, delivery_fee, discount, total_amount, delivery_latitude, delivery_longitude)
    VALUES (oid, cu, mid, du, 'preparing', 100, 15, 0, 115, 30.1, 31.1);
  -- Grouped order: platform price 15 + 5 multi-store surcharge (673).
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, subtotal, delivery_fee, discount, total_amount, delivery_latitude, delivery_longitude)
    VALUES (oid2, cu, mid, du, 'preparing', 50, 20, 0, 70, 30.1, 31.1);
  -- No-driver order: propose must refuse it.
  INSERT INTO public.orders(id, user_id, merchant_id, status, subtotal, delivery_fee, discount, total_amount, delivery_latitude, delivery_longitude)
    VALUES (oid3, cu, mid, 'preparing', 40, 15, 0, 55, 30.1, 31.1);
  -- Guard-test order (own arrived ride) and auto-price order (own matched ride).
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, subtotal, delivery_fee, discount, total_amount, delivery_latitude, delivery_longitude)
    VALUES (oidG, cu, mid, du, 'preparing', 80, 15, 0, 95, 30.1, 31.1),
           (oidA, cu, mid, du, 'preparing', 60, 15, 0, 75, 30.1, 31.1);
  -- Dispatch-test orders (card payment, so the cash settlement gate is off).
  INSERT INTO public.orders(id, user_id, merchant_id, status, subtotal, delivery_fee, discount, total_amount, payment_method, delivery_latitude, delivery_longitude)
    VALUES (oid4, cu, mid2, 'preparing', 40, 15, 0, 55, 'card', 30.1, 31.1),
           (oidB, cu, mid, 'preparing', 40, 15, 0, 55, 'card', 30.1, 31.1),
           (oidB2, cu, mid, 'preparing', 40, 15, 0, 55, 'card', 30.1, 31.1),
           (oidA2, cu, mid, 'preparing', 40, 15, 0, 55, 'card', 30.1, 31.1),
           (oidA3, cu, mid, 'preparing', 40, 15, 0, 55, 'card', 30.1, 31.1);

  INSERT INTO public.rides(id, rider_id, driver_id, merchant_id, order_id, service_type, ride_type, status, payment_method, fare, pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude)
    VALUES (rid, cu, du, mid, oid, 'food_delivery', 'motorcycle', 'arrived', 'card', 15, 30.0, 31.0, 30.1, 31.1),
           (rid2, cu, du, mid, oid2, 'food_delivery', 'motorcycle', 'matched', 'card', 20, 30.0, 31.0, 30.1, 31.1),
           (rid3, cu, NULL, mid, oid3, 'food_delivery', 'motorcycle', 'searching', 'card', 15, 30.0, 31.0, 30.1, 31.1),
           (ridG, cu, du, mid, oidG, 'food_delivery', 'motorcycle', 'arrived', 'card', 15, 30.0, 31.0, 30.1, 31.1),
           (ridA, cu, du, mid, oidA, 'food_delivery', 'motorcycle', 'matched', 'card', 15, 30.0, 31.0, 30.1, 31.1),
           (ridB, cu, NULL, mid, oidB, 'food_delivery', 'motorcycle', 'searching', 'card', 15, 30.0, 31.0, 30.1, 31.1),
           (ridC, cu, NULL, mid2, oid4, 'food_delivery', 'motorcycle', 'searching', 'card', 15, 30.0, 31.0, 30.1, 31.1),
           (ridB2, cu, NULL, mid, oidB2, 'food_delivery', 'motorcycle', 'searching', 'card', 15, 30.0, 31.0, 30.1, 31.1);
  -- food_delivery pricing row for the google_auto band check.
  INSERT INTO public.delivery_pricing(service_type, base_fee, per_km, per_kg, minimum_fee, priority_multiplier, express_multiplier, currency, is_active)
    VALUES ('food_delivery', 10, 1, 0, 15, 1, 1.5, 'EGP', true)
    ON CONFLICT (service_type) DO UPDATE SET base_fee = 10, per_km = 1, minimum_fee = 15, is_active = true;

  -- ─── A. defaults ────────────────────────────────────────────────────────
  ASSERT (SELECT delivery_price_status FROM public.orders WHERE id = oid) = 'pending',
    '706: a new order does not start pending';
  ASSERT (SELECT delivery_pricing_mode FROM public.platform_settings WHERE id = 'default') = 'manual'
     AND (SELECT manual_delivery_price_egp FROM public.platform_settings WHERE id = 'default') = 15,
    '706: the delivery-price setting default is not manual / 15';

  -- ─── C. the merchant_driver room ────────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', mu::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',mu,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  mroom := public.merchant_driver_chat_open(oid);
  ASSERT mroom IS NOT NULL, '706: merchant could not open the price chat';
  ASSERT (SELECT order_chat_kind FROM public.chat_rooms WHERE id = mroom) = 'merchant_driver',
    '706: the price chat kind is wrong';
  ASSERT (SELECT participant_ids FROM public.chat_rooms WHERE id = mroom) @> ARRAY[mu, du]
     AND (SELECT participant_ids FROM public.chat_rooms WHERE id = mroom) <@ ARRAY[mu, du],
    '706: the price chat participants are not exactly merchant + captain';
  ASSERT NOT ((SELECT participant_ids FROM public.chat_rooms WHERE id = mroom) @> ARRAY[cu]),
    '706: the customer is a participant in the price chat';
  -- the captain opens the same room
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',du,'role','authenticated')::text, true);
  ASSERT public.merchant_driver_chat_open(oid) = mroom,
    '706: the captain did not get the same price chat room';
  -- the customer and a stranger cannot open it
  PERFORM set_config('request.jwt.claim.sub', cu::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',cu,'role','authenticated')::text, true);
  v_blocked := false;
  BEGIN PERFORM public.merchant_driver_chat_open(oid); EXCEPTION WHEN OTHERS THEN v_blocked := true; END;
  ASSERT v_blocked, '706: the customer opened the price chat';
  PERFORM set_config('request.jwt.claim.sub', ot::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',ot,'role','authenticated')::text, true);
  v_blocked := false;
  BEGIN PERFORM public.merchant_driver_chat_open(oid); EXCEPTION WHEN OTHERS THEN v_blocked := true; END;
  ASSERT v_blocked, '706: a stranger opened the price chat';
  -- no driver assigned: the room refuses
  PERFORM set_config('request.jwt.claim.sub', mu::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',mu,'role','authenticated')::text, true);
  v_blocked := false;
  BEGIN PERFORM public.merchant_driver_chat_open(oid3); EXCEPTION WHEN OTHERS THEN v_blocked := true; END;
  ASSERT v_blocked, '706: the price chat opened with no captain assigned';
  PERFORM set_config('role','none',true);

  -- ─── D. propose / accept (manual, fixed 15) ─────────────────────────────
  -- the customer and the captain cannot propose; only the merchant can
  PERFORM set_config('request.jwt.claim.sub', cu::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',cu,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.delivery_price_propose(oid);
  ASSERT (v->>'ok')::boolean IS FALSE AND v->>'reason' = 'FORBIDDEN',
    format('706: the customer proposed a price (%s)', v::text);
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',du,'role','authenticated')::text, true);
  v := public.delivery_price_propose(oid);
  ASSERT (v->>'ok')::boolean IS FALSE AND v->>'reason' = 'FORBIDDEN',
    format('706: the captain proposed a price (%s)', v::text);
  -- no driver: propose refuses
  PERFORM set_config('request.jwt.claim.sub', mu::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',mu,'role','authenticated')::text, true);
  v := public.delivery_price_propose(oid3);
  ASSERT (v->>'ok')::boolean IS FALSE AND v->>'reason' = 'DELIVERY_NOT_ASSIGNED',
    format('706: propose without a captain did not refuse (%s)', v::text);
  -- the merchant proposes: the fixed platform price, 15
  v := public.delivery_price_propose(oid);
  ASSERT (v->>'ok')::boolean IS TRUE AND (v->>'price')::numeric = 15 AND v->>'mode' = 'manual',
    format('706: manual propose did not return the platform price (%s)', v::text);
  ASSERT (SELECT delivery_price_status FROM public.orders WHERE id = oid) = 'proposed'
     AND (SELECT delivery_price_proposed FROM public.orders WHERE id = oid) = 15,
    '706: the order did not record the proposal';
  -- the merchant cannot accept his own proposal; the customer cannot either
  v := public.delivery_price_accept(oid);
  ASSERT (v->>'ok')::boolean IS FALSE AND v->>'reason' = 'FORBIDDEN',
    format('706: the merchant accepted his own proposal (%s)', v::text);
  PERFORM set_config('request.jwt.claim.sub', cu::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',cu,'role','authenticated')::text, true);
  v := public.delivery_price_accept(oid);
  ASSERT (v->>'ok')::boolean IS FALSE AND v->>'reason' = 'FORBIDDEN',
    format('706: the customer accepted the price (%s)', v::text);
  -- the captain accepts: fee 15, total 115, ride fare follows
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',du,'role','authenticated')::text, true);
  v := public.delivery_price_accept(oid);
  ASSERT (v->>'ok')::boolean IS TRUE AND (v->>'delivery_fee')::numeric = 15
     AND (v->>'total_amount')::numeric = 115,
    format('706: accept did not set fee 15 / total 115 (%s)', v::text);
  -- The order row is re-read as the merchant owner: the assigned captain
  -- has no direct SELECT on orders (532: drivers read orders through the
  -- driver_direct_orders() RPC), so this read as du returns no row and the
  -- assert fails even though the RPC recorded the agreement.
  PERFORM set_config('request.jwt.claim.sub', mu::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',mu,'role','authenticated')::text, true);
  ASSERT (SELECT delivery_price_status FROM public.orders WHERE id = oid) = 'agreed'
     AND (SELECT delivery_fee FROM public.orders WHERE id = oid) = 15
     AND (SELECT total_amount FROM public.orders WHERE id = oid) = 115,
    '706: the order row did not record the agreement';
  -- The ride fare is the captain's own ride, so it is read back as du
  -- (581 'rides participant read' covers the assigned driver).
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',du,'role','authenticated')::text, true);
  ASSERT (SELECT fare FROM public.rides WHERE id = rid) = 15,
    '706: the ride fare did not follow the agreed price';
  -- agreed is final
  v := public.delivery_price_accept(oid);
  ASSERT (v->>'ok')::boolean IS FALSE AND v->>'reason' = 'ALREADY_AGREED',
    format('706: a second accept did not refuse (%s)', v::text);
  PERFORM set_config('request.jwt.claim.sub', mu::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',mu,'role','authenticated')::text, true);
  v := public.delivery_price_propose(oid);
  ASSERT (v->>'ok')::boolean IS FALSE AND v->>'reason' = 'ALREADY_AGREED',
    format('706: re-propose after agreement did not refuse (%s)', v::text);
  PERFORM set_config('role','none',true);

  -- ─── D. surcharge preservation (multi-store +5) ─────────────────────────
  PERFORM set_config('request.jwt.claim.sub', mu::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',mu,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.delivery_price_propose(oid2);
  ASSERT (v->>'ok')::boolean IS TRUE AND (v->>'price')::numeric = 15,
    format('706: grouped propose failed (%s)', v::text);
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',du,'role','authenticated')::text, true);
  v := public.delivery_price_accept(oid2);
  ASSERT (v->>'ok')::boolean IS TRUE AND (v->>'delivery_fee')::numeric = 20
     AND (v->>'total_amount')::numeric = 70,
    format('706: accept dropped the +5 surcharge (%s)', v::text);
  PERFORM set_config('role','none',true);

  -- ─── G. reassignment resets the agreement + swaps the room ───────────────
  -- oid is agreed with captain du; reassigning the ride to du2 must reset
  -- the price to proposed (the new captain must accept) and swap the room.
  UPDATE public.rides SET driver_id = du2 WHERE id = rid;
  ASSERT (SELECT delivery_price_status FROM public.orders WHERE id = oid) = 'proposed'
     AND (SELECT delivery_price_agreed FROM public.orders WHERE id = oid) IS NULL,
    '706: reassignment did not reset the agreed price';
  ASSERT (SELECT participant_ids FROM public.chat_rooms WHERE id = mroom) @> ARRAY[du2]
     AND NOT ((SELECT participant_ids FROM public.chat_rooms WHERE id = mroom) @> ARRAY[du]),
    '706: reassignment did not swap the price chat to the new captain';
  UPDATE public.rides SET driver_id = du WHERE id = rid;
  ASSERT (SELECT participant_ids FROM public.chat_rooms WHERE id = mroom) @> ARRAY[du],
    '706: the price chat did not swap back to the first captain';

  -- ─── F. pickup guard ────────────────────────────────────────────────────
  -- Backward compatibility (UI review NO-GO on #516): an order with NO
  -- proposal yet (pending) picks up exactly as before 706 — the guard only
  -- bites once the merchant has proposed a price. Since 1379 the OTP pickup
  -- of a merchant order is refused with USE_CASHIER_QR_SCAN by the guard
  -- that sits after the price guard, so reaching that refusal proves the
  -- price guard let the pickup through.
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',du,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.start_trip(ridG, du, '0000');
  ASSERT (v->>'success')::boolean IS FALSE AND v->>'reason' = 'USE_CASHIER_QR_SCAN',
    format('706: pickup of a pending order did not pass the price guard (%s)', v::text);
  -- the merchant proposes: now pickup waits for the captain to accept.
  PERFORM set_config('request.jwt.claim.sub', mu::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',mu,'role','authenticated')::text, true);
  v := public.delivery_price_propose(oidG);
  ASSERT (v->>'ok')::boolean IS TRUE, format('706: guard-order propose failed (%s)', v::text);
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',du,'role','authenticated')::text, true);
  v := public.start_trip(ridG, du, '0000');
  ASSERT (v->>'success')::boolean IS FALSE AND v->>'reason' = 'PRICE_NOT_AGREED',
    format('706: pickup with a proposal outstanding did not refuse (%s)', v::text);
  -- the captain accepts: the guard releases (1379's QR-scan refusal answers
  -- instead).
  v := public.delivery_price_accept(oidG);
  ASSERT (v->>'ok')::boolean IS TRUE, format('706: guard-order accept failed (%s)', v::text);
  v := public.start_trip(ridG, du, '0000');
  ASSERT (v->>'success')::boolean IS FALSE AND v->>'reason' = 'USE_CASHIER_QR_SCAN',
    format('706: the price guard still blocks after agreement (%s)', v::text);
  PERFORM set_config('role','none',true);

  -- ─── B. the setting: owner setter + google_auto band ────────────────────
  -- a plain customer cannot set the price
  PERFORM set_config('request.jwt.claim.sub', cu::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',cu,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  v_blocked := false;
  BEGIN PERFORM public.admin_set_delivery_pricing('manual', 20); EXCEPTION WHEN OTHERS THEN v_blocked := true; END;
  ASSERT v_blocked, '706: a customer set the delivery price';
  -- the owner flips the mode to google_auto
  PERFORM set_config('request.jwt.claim.sub', own::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',own,'role','authenticated')::text, true);
  v := public.admin_set_delivery_pricing('google_auto', NULL);
  ASSERT (v->>'delivery_pricing_mode') = 'google_auto'
     AND (v->>'manual_delivery_price_egp')::numeric = 15,
    format('706: the owner could not flip the mode (%s)', v::text);
  -- auto propose (1383, Decision Team 2026-12-12): the server fetches
  -- the road distance itself and the checkout fee is final. Simulate
  -- a checkout priced on a 20 km server road distance (base 10 +
  -- 1/km = 30): the stored fee is 30 and the total 90. Propose
  -- ignores every client price and distance and confirms 30; accept
  -- confirms it too, never raising the total above checkout.
  PERFORM set_config('role','none',true);
  UPDATE public.orders SET delivery_fee = 30, total_amount = 90 WHERE id = oidA;
  PERFORM set_config('role','authenticated',true);
  PERFORM set_config('app.test_road_km', '20', true);
  PERFORM set_config('request.jwt.claim.sub', mu::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',mu,'role','authenticated')::text, true);
  v := public.delivery_price_propose(oidA, 999, 999);
  ASSERT (v->>'ok')::boolean IS TRUE AND (v->>'price')::numeric = 30 AND v->>'mode' = 'google_auto',
    format('706: auto propose did not confirm the stored final fee (client inputs must be ignored) (%s)', v::text);
  v := public.delivery_price_propose(oidA, NULL, NULL);
  ASSERT (v->>'ok')::boolean IS TRUE AND (v->>'price')::numeric = 30,
    format('706: auto propose with no client distance did not confirm the stored final fee (%s)', v::text);
  ASSERT (SELECT delivery_price_proposed FROM public.orders WHERE id = oidA) = 30,
    '706: the proposal did not record the stored final fee';
  PERFORM set_config('app.test_road_km', '', true);
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',du,'role','authenticated')::text, true);
  v := public.delivery_price_accept(oidA);
  ASSERT (v->>'ok')::boolean IS TRUE AND (v->>'delivery_fee')::numeric = 30
     AND (v->>'total_amount')::numeric = 90,
    format('706: auto accept did not set fee 30 / total 90 (%s)', v::text);
  -- the owner flips the mode back to manual 15
  PERFORM set_config('request.jwt.claim.sub', own::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',own,'role','authenticated')::text, true);
  v := public.admin_set_delivery_pricing('manual', 15);
  ASSERT (v->>'delivery_pricing_mode') = 'manual'
     AND (v->>'manual_delivery_price_egp')::numeric = 15,
    format('706: the owner could not flip the mode back (%s)', v::text);
  PERFORM set_config('role','none',true);

  -- ─── A/G. the guard triggers ─────────────────────────────────────────────
  -- a direct client write of the price columns is reverted
  PERFORM set_config('request.jwt.claim.sub', cu::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',cu,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  UPDATE public.orders SET delivery_price_status = 'agreed', delivery_price_agreed = 1 WHERE id = oidA;
  PERFORM set_config('role','none',true);
  ASSERT (SELECT delivery_price_status FROM public.orders WHERE id = oidA) = 'agreed'
     AND (SELECT delivery_price_agreed FROM public.orders WHERE id = oidA) = 30,
    '706: a client write changed the price columns';
  -- a direct client write of the setting is blocked: the UPDATE policy is
  -- 367's _is_country_admin_uid, so a plain customer's UPDATE matches no
  -- row and the 706 guard trigger never fires (RLS filters before the
  -- trigger; the trigger's real audience is a country admin without
  -- SETTINGS_EDIT, per 672's comments). The guarantee is the value
  -- below: the write changed nothing.
  PERFORM set_config('request.jwt.claim.sub', cu::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',cu,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  UPDATE public.platform_settings SET manual_delivery_price_egp = 99 WHERE id = 'default';
  PERFORM set_config('role','none',true);
  ASSERT (SELECT manual_delivery_price_egp FROM public.platform_settings WHERE id = 'default') = 15,
    '706: the setting row was changed by the blocked write';

  -- Retire the guard-test rides before section E: sections F/B used ridG
  -- (arrived) and ridA (matched), and both still count as active
  -- same-merchant rides for du. Without this du would carry 4 active
  -- rides and the 706 cap (3) would refuse ridB. 'completed' is outside
  -- the active set ('matched','arrived','inTrip'), so after this du
  -- carries exactly rid + rid2 (2 active).
  UPDATE public.rides SET status = 'completed' WHERE id IN (ridG, ridA);

  -- ─── E. multi-order: same merchant offered, other merchant refused ──────
  -- du carries rid (arrived, mid) + rid2 (matched, mid): 2 active
  -- same-merchant rides (ridG/ridA were retired above, after sections F/B
  -- used them). A third same-merchant ride is offered; a ride from mid2
  -- is not.
  v_disp := public._dispatch_delivery_internal(ridB, 25.0, 5);
  ASSERT COALESCE((v_disp->>'success')::boolean, false) IS TRUE
     AND (v_disp->>'offered_to')::int >= 1,
    format('706: a same-merchant second ride was not offered (%s)', v_disp::text);
  v_disp := public._dispatch_delivery_internal(ridC, 25.0, 5);
  ASSERT COALESCE((v_disp->>'success')::boolean, false) IS FALSE
     AND v_disp->>'reason' = 'no_drivers_available',
    format('706: a different-merchant ride was offered to a busy captain (%s)', v_disp::text);
  -- cap: a third active same-merchant ride (ridA2) fills the cap; a fourth
  -- same-merchant ride (ridB2) is then refused.
  INSERT INTO public.rides(id, rider_id, driver_id, merchant_id, order_id, service_type, ride_type, status, payment_method, fare, pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude)
    VALUES (ridA2, cu, du, mid, oidA2, 'food_delivery', 'motorcycle', 'matched', 'card', 15, 30.0, 31.0, 30.1, 31.1);
  v_disp := public._dispatch_delivery_internal(ridB2, 25.0, 5);
  ASSERT COALESCE((v_disp->>'success')::boolean, false) IS FALSE
     AND v_disp->>'reason' = 'no_drivers_available',
    format('706: the 3-ride cap did not block a fourth same-merchant ride (%s)', v_disp::text);
  -- the accept gate agrees: du2 (free) can accept the mid2 ride, du cannot.
  INSERT INTO public.ride_requests(ride_id, driver_id, status, expires_at)
    VALUES (ridC, du2, 'offered', now() + interval '20 seconds'),
           (ridC, du, 'offered', now() + interval '20 seconds');
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',du,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.accept_ride_request(ridC, du);
  ASSERT (v->>'success')::boolean IS FALSE AND v->>'reason' = 'driver_busy',
    format('706: a busy captain accepted a different-merchant ride (%s)', v::text);
  PERFORM set_config('role','none',true);

  -- ─── C. close: the customer cannot close; either side can ───────────────
  PERFORM set_config('request.jwt.claim.sub', cu::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',cu,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  v_blocked := false;
  BEGIN PERFORM public.order_chat_close(mroom); EXCEPTION WHEN OTHERS THEN v_blocked := true; END;
  ASSERT v_blocked, '706: the customer closed the price chat';
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',du,'role','authenticated')::text, true);
  PERFORM public.order_chat_close(mroom);
  -- verify the stored close as role none, like 521's close check: the
  -- guarantee is the row itself (closed / driver), not the captain's
  -- direct read of it.
  PERFORM set_config('role','none',true);
  ASSERT (SELECT status FROM public.chat_rooms WHERE id = mroom) = 'closed'
     AND (SELECT closed_reason FROM public.chat_rooms WHERE id = mroom) = 'driver',
    '706: the captain could not close the price chat';
  ASSERT public.merchant_driver_chat_open(oid) IS NULL,
    '706: a closed price chat reopened';
  PERFORM set_config('role','none',true);

  -- ─── ACLs ───────────────────────────────────────────────────────────────
  ASSERT NOT has_function_privilege('anon', 'public.merchant_driver_chat_open(uuid)', 'EXECUTE'),
    '706: anon can open the price chat';
  ASSERT NOT has_function_privilege('anon', 'public.delivery_price_propose(uuid,numeric,numeric)', 'EXECUTE'),
    '706: anon can propose a price';
  ASSERT NOT has_function_privilege('anon', 'public.delivery_price_accept(uuid)', 'EXECUTE'),
    '706: anon can accept a price';
  ASSERT NOT has_function_privilege('anon', 'public.admin_set_delivery_pricing(text,numeric)', 'EXECUTE'),
    '706: anon can set the delivery price';
  ASSERT has_function_privilege('authenticated', 'public.merchant_driver_chat_open(uuid)', 'EXECUTE'),
    '706: authenticated lost the price chat RPC';
  ASSERT has_function_privilege('authenticated', 'public.delivery_price_propose(uuid,numeric,numeric)', 'EXECUTE'),
    '706: authenticated lost the propose RPC';
  ASSERT has_function_privilege('authenticated', 'public.delivery_price_accept(uuid)', 'EXECUTE'),
    '706: authenticated lost the accept RPC';
END $$;

ROLLBACK;
