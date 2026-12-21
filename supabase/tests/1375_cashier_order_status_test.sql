-- Run after 1375. Fixtures rolled back.
-- Founder decision 2026-12-12 21:46 EET: the cashier moves an order from
-- "order received" to "preparing", and the move to "out for delivery"
-- happens when the cashier scans the captain's QR to start the delivery.
--
-- Cases:
--   A. cashier_start_preparing: owner+device and kitchen staff+device move
--      pending -> preparing (recorded as pending->confirmed->preparing);
--      staff without can_manage_orders is refused; another shop's cashier
--      gets NOT_FOUND / NOT_ALLOWED; wrong-state orders are refused by
--      name; a repeat call is an idempotent no-op.
--   B. pickup QR: only the assigned captain can mint a token; the cashier
--      scan starts the delivery (ride inTrip, order delivering, token
--      consumed, events + trip event recorded with the cashier actor);
--      replay, wrong order, expired token and not-ready order are each
--      refused by name; a preparing order goes ready->delivering in the
--      one scan; the captain OTP path (start_trip) is refused with
--      USE_CASHIER_QR_SCAN at a shop that runs a cashier device, and since
--      1379 at a merchant shop without one too; a live 749
--      batch trip token still starts its batch at a till shop.
--   C. cashier_orders_list returns only the caller's shop orders.
BEGIN;

CREATE FUNCTION pg_temp.zz1375_as(p_uid uuid) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config('request.jwt.claim.sub', p_uid::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
END $$;

CREATE FUNCTION pg_temp.zz1375_off() RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config('role', 'none', true);
END $$;

DO $$
DECLARE
  own1 uuid := gen_random_uuid(); own2 uuid := gen_random_uuid(); own3 uuid := gen_random_uuid();
  cust uuid := gen_random_uuid();
  k_u  uuid := gen_random_uuid();  -- kitchen staff user (can_manage_orders by role default)
  c_u  uuid := gen_random_uuid();  -- cashier staff user (no can_manage_orders)
  d1_u uuid := gen_random_uuid(); d2_u uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); m2 uuid := gen_random_uuid(); m3 uuid := gen_random_uuid();
  b1 uuid := gen_random_uuid();
  dev1 uuid := gen_random_uuid(); dev2 uuid := gen_random_uuid();
  drv1 uuid := gen_random_uuid(); drv2 uuid := gen_random_uuid();
  o1 uuid := gen_random_uuid(); o1b uuid := gen_random_uuid(); o1c uuid := gen_random_uuid();
  o2 uuid := gen_random_uuid(); o4 uuid := gen_random_uuid(); o5 uuid := gen_random_uuid();
  o6 uuid := gen_random_uuid(); o7 uuid := gen_random_uuid(); o8 uuid := gen_random_uuid();
  o9 uuid := gen_random_uuid(); o10 uuid := gen_random_uuid();
  r2 uuid := gen_random_uuid(); r4 uuid := gen_random_uuid(); r6 uuid := gen_random_uuid();
  r7 uuid := gen_random_uuid(); r9 uuid := gen_random_uuid(); r10 uuid := gen_random_uuid();
  r8 uuid := gen_random_uuid();
  o11 uuid := gen_random_uuid(); r11 uuid := gen_random_uuid(); bt1 uuid := gen_random_uuid();
  v_salt bytea := decode('00112233445566778899aabbccddeeff', 'hex');
  v_res jsonb; v_err text; v_tok text; v_tok4 text; v_tok7 text; v_tok9 text; v_tok10 text;
  v_n int; v_status text;
BEGIN
  INSERT INTO auth.users(id, email)
    SELECT z, z::text || '@x.invalid' FROM unnest(ARRAY[own1, own2, own3, cust, k_u, c_u, d1_u, d2_u]) z;
  INSERT INTO public.users(id, email, role)
    SELECT z, z::text || '@x.invalid', 'customer' FROM unnest(ARRAY[own1, own2, own3, cust, k_u, c_u, d1_u, d2_u]) z
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'merchant' WHERE id IN (own1, own2, own3);

  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open, latitude, longitude) VALUES
    (m1, own1, 'zz1375 shop one', 15, 20, 'active', true, 30.04440000, 31.23570000),
    (m2, own2, 'zz1375 shop two', 15, 20, 'active', true, 30.04440000, 31.23570000),
    (m3, own3, 'zz1375 shop no till', 15, 20, 'active', true, 30.04440000, 31.23570000);
  INSERT INTO public.branches(id, merchant_id, name, is_primary) VALUES (b1, m1, 'zz1375 main', true);
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, status, expires_at) VALUES
    (m1, 'ZZ1375-LIC-1', 'core_monthly', 'active', now() + interval '30 days'),
    (m2, 'ZZ1375-LIC-2', 'core_monthly', 'active', now() + interval '30 days');
  INSERT INTO public.merchant_staff(merchant_id, user_id, username, full_name, role, branch_id, is_active, must_change_password) VALUES
    (m1, k_u, 'zz1375kitchen', 'zz1375 kitchen', 'kitchen', b1, true, false),
    (m1, c_u, 'zz1375cashier', 'zz1375 cashier', 'cashier', b1, true, false);
  INSERT INTO public.cashier_devices(id, merchant_id, name, branch_id, secret_salt, secret_hash, status) VALUES
    (dev1, m1, 'zz1375 till 1', b1, v_salt, public._cashier_device_secret_hash(v_salt, 'zz1375-dev-secret-1-0123456789abcdef'), 'active'),
    (dev2, m2, 'zz1375 till 2', NULL, v_salt, public._cashier_device_secret_hash(v_salt, 'zz1375-dev-secret-2-0123456789abcdef'), 'active');
  INSERT INTO public.drivers(id, user_id, full_name) VALUES
    (drv1, d1_u, 'zz1375 captain one'), (drv2, d2_u, 'zz1375 captain two');

  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, dispatch_status, subtotal, total_amount, items) VALUES
    (o1,  cust, m1, NULL, 'pending',    'PENDING_DISPATCH', 100, 115, '[{"name":"zz1375 item","quantity":1}]'::jsonb),
    (o1b, cust, m1, NULL, 'pending',    'PENDING_DISPATCH', 100, 115, '[]'::jsonb),
    (o1c, cust, m1, NULL, 'pending',    'PENDING_DISPATCH', 100, 115, '[]'::jsonb),
    (o2,  cust, m1, drv1, 'ready',      'ASSIGNED',         100, 115, '[]'::jsonb),
    (o4,  cust, m1, drv1, 'preparing',  'ASSIGNED',         100, 115, '[]'::jsonb),
    (o5,  cust, m1, drv1, 'delivered',  'ACCEPTED',         100, 115, '[]'::jsonb),
    (o6,  cust, m3, drv2, 'ready',      'ASSIGNED',         100, 115, '[]'::jsonb),
    (o7,  cust, m1, drv1, 'ready',      'ASSIGNED',         100, 115, '[]'::jsonb),
    (o8,  cust, m1, NULL, 'pending',    'PENDING_DISPATCH', 100, 115, '[]'::jsonb),
    (o9,  cust, m1, drv1, 'ready',      'ASSIGNED',         100, 115, '[]'::jsonb),
    (o10, cust, m1, drv1, 'ready',      'ASSIGNED',         100, 115, '[]'::jsonb);
  INSERT INTO public.rides(id, order_id, driver_id, status, pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude) VALUES
    (r2,  o2,  drv1, 'matched', 30.04440000, 31.23570000, 30.05300000, 31.23570000),
    (r4,  o4,  drv1, 'arrived', 30.04440000, 31.23570000, 30.05300000, 31.23570000),
    (r6,  o6,  drv2, 'arrived', 30.04440000, 31.23570000, 30.05300000, 31.23570000),
    (r7,  o7,  drv1, 'matched', 30.04440000, 31.23570000, 30.05300000, 31.23570000),
    (r9,  o9,  drv1, 'matched', 30.04440000, 31.23570000, 30.05300000, 31.23570000),
    (r10, o10, drv1, 'arrived', 30.04440000, 31.23570000, 30.05300000, 31.23570000),
    (r8,  o8,  drv1, 'matched', 30.04440000, 31.23570000, 30.05300000, 31.23570000);

  -- ─── A1. owner cashier: pending -> preparing, both steps recorded ──────
  PERFORM pg_temp.zz1375_as(own1);
  v_res := public.cashier_start_preparing(m1, o1, dev1, 'zz1375-dev-secret-1-0123456789abcdef');
  PERFORM pg_temp.zz1375_off();
  ASSERT (v_res->>'ok')::boolean AND v_res->>'status' = 'preparing',
    format('1375 A1: owner cashier could not start preparing (%s)', v_res);
  SELECT status INTO v_status FROM public.orders WHERE id = o1;
  ASSERT v_status = 'preparing', format('1375 A1: order not preparing (%s)', v_status);
  SELECT count(*) INTO v_n FROM public.order_status_events
   WHERE order_id = o1 AND actor_kind = 'cashier' AND actor_user_id = own1 AND actor_device_id = dev1
     AND ((from_status = 'pending' AND to_status = 'confirmed')
       OR (from_status = 'confirmed' AND to_status = 'preparing'));
  ASSERT v_n = 2, format('1375 A1: expected 2 cashier events, got %s', v_n);

  -- ─── A2. kitchen staff with can_manage_orders ──────────────────────────
  PERFORM pg_temp.zz1375_as(k_u);
  v_res := public.cashier_start_preparing(m1, o1b, dev1, 'zz1375-dev-secret-1-0123456789abcdef');
  PERFORM pg_temp.zz1375_off();
  ASSERT (v_res->>'ok')::boolean AND v_res->>'status' = 'preparing',
    format('1375 A2: kitchen staff could not start preparing (%s)', v_res);

  -- ─── A3. cashier-role staff without can_manage_orders is refused ──────
  v_err := NULL;
  PERFORM pg_temp.zz1375_as(c_u);
  BEGIN
    v_res := public.cashier_start_preparing(m1, o1c, dev1, 'zz1375-dev-secret-1-0123456789abcdef');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  PERFORM pg_temp.zz1375_off();
  ASSERT v_err = 'NOT_ALLOWED', format('1375 A3: staff without the flag was allowed (err=%s res=%s)', coalesce(v_err, '<none>'), coalesce(v_res::text, '<none>'));
  SELECT status INTO v_status FROM public.orders WHERE id = o1c;
  ASSERT v_status = 'pending', format('1375 A3: refused call moved the order (%s)', v_status);

  -- ─── A4. another shop's cashier: no oracle, no move ───────────────────
  PERFORM pg_temp.zz1375_as(own2);
  v_res := public.cashier_start_preparing(m2, o1c, dev2, 'zz1375-dev-secret-2-0123456789abcdef');
  PERFORM pg_temp.zz1375_off();
  ASSERT NOT (v_res->>'ok')::boolean AND v_res->>'code' = 'NOT_FOUND',
    format('1375 A4: cross-shop order leaked (%s)', v_res);
  v_err := NULL;
  PERFORM pg_temp.zz1375_as(own2);
  BEGIN
    v_res := public.cashier_start_preparing(m1, o1c, dev2, 'zz1375-dev-secret-2-0123456789abcdef');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  PERFORM pg_temp.zz1375_off();
  ASSERT v_err = 'NOT_ALLOWED', format('1375 A4: foreign owner acted on shop one (err=%s)', coalesce(v_err, '<none>'));

  -- ─── A5. wrong-state orders refused by name ───────────────────────────
  PERFORM pg_temp.zz1375_as(own1);
  v_res := public.cashier_start_preparing(m1, o5, dev1, 'zz1375-dev-secret-1-0123456789abcdef');
  ASSERT NOT (v_res->>'ok')::boolean AND v_res->>'code' = 'INVALID_TRANSITION',
    format('1375 A5: delivered order accepted a preparing move (%s)', v_res);
  v_res := public.cashier_start_preparing(m1, o2, dev1, 'zz1375-dev-secret-1-0123456789abcdef');
  PERFORM pg_temp.zz1375_off();
  ASSERT NOT (v_res->>'ok')::boolean AND v_res->>'code' = 'INVALID_TRANSITION',
    format('1375 A5: ready order accepted a preparing move (%s)', v_res);

  -- ─── A6. repeat call is an idempotent no-op ───────────────────────────
  SELECT count(*) INTO v_n FROM public.order_status_events WHERE order_id = o1;
  PERFORM pg_temp.zz1375_as(own1);
  v_res := public.cashier_start_preparing(m1, o1, dev1, 'zz1375-dev-secret-1-0123456789abcdef');
  PERFORM pg_temp.zz1375_off();
  ASSERT (v_res->>'ok')::boolean AND (v_res->>'already')::boolean,
    format('1375 A6: repeat preparing call was not an idempotent ok (%s)', v_res);
  ASSERT (SELECT count(*) FROM public.order_status_events WHERE order_id = o1) = v_n,
    '1375 A6: repeat call wrote a second event';

  -- ─── B1. only the assigned captain mints a pickup token ───────────────
  PERFORM pg_temp.zz1375_as(d2_u);
  v_res := public.captain_create_pickup_token(r2);
  PERFORM pg_temp.zz1375_off();
  ASSERT NOT (v_res->>'ok')::boolean AND v_res->>'code' = 'NOT_YOUR_ORDER',
    format('1375 B1: unassigned captain minted a token (%s)', v_res);
  PERFORM pg_temp.zz1375_as(d1_u);
  v_res := public.captain_create_pickup_token(r2);
  PERFORM pg_temp.zz1375_off();
  ASSERT (v_res->>'ok')::boolean AND v_res->>'token' IS NOT NULL,
    format('1375 B1: assigned captain could not mint a token (%s)', v_res);
  v_tok := v_res->>'token';
  PERFORM pg_temp.zz1375_as(d1_u);
  v_res := public.captain_create_pickup_token(r8);
  PERFORM pg_temp.zz1375_off();
  ASSERT NOT (v_res->>'ok')::boolean AND v_res->>'code' = 'ORDER_NOT_READY',
    format('1375 B1: token minted for a pending order (%s)', v_res);

  -- ─── B2. cashier scan starts the delivery ─────────────────────────────
  PERFORM pg_temp.zz1375_as(own1);
  v_res := public.cashier_start_delivery(m1, o2, v_tok, dev1, 'zz1375-dev-secret-1-0123456789abcdef');
  PERFORM pg_temp.zz1375_off();
  ASSERT (v_res->>'ok')::boolean AND v_res->>'status' = 'delivering',
    format('1375 B2: cashier scan did not start delivery (%s)', v_res);
  SELECT status INTO v_status FROM public.orders WHERE id = o2;
  ASSERT v_status = 'delivering', format('1375 B2: order not delivering (%s)', v_status);
  SELECT status INTO v_status FROM public.rides WHERE id = r2;
  ASSERT v_status = 'inTrip', format('1375 B2: ride not inTrip (%s)', v_status);
  ASSERT EXISTS (SELECT 1 FROM public.captain_pickup_tokens t
                  WHERE t.order_id = o2 AND t.consumed_at IS NOT NULL
                    AND t.consumed_by_user_id = own1 AND t.consumed_device_id = dev1),
    '1375 B2: token not consumed by the scanning cashier';
  ASSERT EXISTS (SELECT 1 FROM public.order_status_events
                  WHERE order_id = o2 AND from_status = 'ready' AND to_status = 'delivering'
                    AND actor_kind = 'cashier'),
    '1375 B2: delivering event missing or not cashier-attributed';
  ASSERT EXISTS (SELECT 1 FROM public.trip_events WHERE ride_id = r2 AND event_type = 'picked_up' AND actor = 'cashier'),
    '1375 B2: picked_up trip event missing';

  -- ─── B3. replay of the same QR is refused ─────────────────────────────
  PERFORM pg_temp.zz1375_as(own1);
  v_res := public.cashier_start_delivery(m1, o2, v_tok, dev1, 'zz1375-dev-secret-1-0123456789abcdef');
  PERFORM pg_temp.zz1375_off();
  ASSERT NOT (v_res->>'ok')::boolean AND v_res->>'code' = 'TOKEN_USED',
    format('1375 B3: replayed token accepted (%s)', v_res);

  -- ─── B4. a token for another order is refused ─────────────────────────
  PERFORM pg_temp.zz1375_as(d1_u);
  v_res := public.captain_create_pickup_token(r4);
  PERFORM pg_temp.zz1375_off();
  ASSERT (v_res->>'ok')::boolean, format('1375 B4: token for preparing order refused (%s)', v_res);
  v_tok4 := v_res->>'token';
  PERFORM pg_temp.zz1375_as(own1);
  v_res := public.cashier_start_delivery(m1, o2, v_tok4, dev1, 'zz1375-dev-secret-1-0123456789abcdef');
  PERFORM pg_temp.zz1375_off();
  ASSERT NOT (v_res->>'ok')::boolean AND v_res->>'code' = 'TOKEN_ORDER_MISMATCH',
    format('1375 B4: foreign-order token accepted (%s)', v_res);

  -- ─── B7. preparing order: one scan goes ready -> delivering ───────────
  PERFORM pg_temp.zz1375_as(own1);
  v_res := public.cashier_start_delivery(m1, o4, v_tok4, dev1, 'zz1375-dev-secret-1-0123456789abcdef');
  PERFORM pg_temp.zz1375_off();
  ASSERT (v_res->>'ok')::boolean AND v_res->>'status' = 'delivering',
    format('1375 B7: preparing order scan failed (%s)', v_res);
  SELECT count(*) INTO v_n FROM public.order_status_events
   WHERE order_id = o4 AND actor_kind = 'cashier'
     AND ((from_status = 'preparing' AND to_status = 'ready')
       OR (from_status = 'ready' AND to_status = 'delivering'));
  ASSERT v_n = 2, format('1375 B7: expected ready+delivering cashier events, got %s', v_n);

  -- ─── B5. expired token refused ────────────────────────────────────────
  PERFORM pg_temp.zz1375_as(d1_u);
  v_res := public.captain_create_pickup_token(r7);
  PERFORM pg_temp.zz1375_off();
  v_tok7 := v_res->>'token';
  UPDATE public.captain_pickup_tokens SET expires_at = now() - interval '1 minute' WHERE order_id = o7;
  PERFORM pg_temp.zz1375_as(own1);
  v_res := public.cashier_start_delivery(m1, o7, v_tok7, dev1, 'zz1375-dev-secret-1-0123456789abcdef');
  PERFORM pg_temp.zz1375_off();
  ASSERT NOT (v_res->>'ok')::boolean AND v_res->>'code' = 'TOKEN_EXPIRED',
    format('1375 B5: expired token accepted (%s)', v_res);
  SELECT status INTO v_status FROM public.orders WHERE id = o7;
  ASSERT v_status = 'ready', format('1375 B5: expired scan moved the order (%s)', v_status);

  -- ─── B6. order cancelled after token issue: scan refused ──────────────
  PERFORM pg_temp.zz1375_as(d1_u);
  v_res := public.captain_create_pickup_token(r9);
  PERFORM pg_temp.zz1375_off();
  v_tok9 := v_res->>'token';
  UPDATE public.orders SET status = 'cancelled' WHERE id = o9;
  PERFORM pg_temp.zz1375_as(own1);
  v_res := public.cashier_start_delivery(m1, o9, v_tok9, dev1, 'zz1375-dev-secret-1-0123456789abcdef');
  PERFORM pg_temp.zz1375_off();
  ASSERT NOT (v_res->>'ok')::boolean AND v_res->>'code' = 'ORDER_NOT_READY',
    format('1375 B6: cancelled order started delivery (%s)', v_res);

  -- ─── B8. OTP path: closed at a till shop, open without one ────────────
  PERFORM pg_temp.zz1375_as(d1_u);
  v_res := public.start_trip(r10, drv1, '000000');
  PERFORM pg_temp.zz1375_off();
  ASSERT (v_res->>'success')::boolean IS NOT TRUE AND v_res->>'reason' = 'USE_CASHIER_QR_SCAN',
    format('1375 B8: OTP start not refused at a till shop (%s)', v_res);
  -- Since 1379 the OTP pickup is closed at a shop without a till too (the
  -- merchant app scans the QR there); the open-path positive control for a
  -- ride with no merchant order lives in 1379's test.
  PERFORM pg_temp.zz1375_as(d2_u);
  v_res := public.start_trip(r6, drv2, '000000');
  PERFORM pg_temp.zz1375_off();
  ASSERT (v_res->>'success')::boolean IS NOT TRUE AND v_res->>'reason' = 'USE_CASHIER_QR_SCAN',
    format('1375 B8 (since 1379): OTP start not refused at a no-till merchant shop (%s)', v_res);

  -- ─── B9. 749 batch trip token still starts at a till shop ─────────────
  INSERT INTO public.delivery_batches(id, merchant_id, driver_id) VALUES (bt1, m1, drv1);
  INSERT INTO public.merchant_trip_tokens(merchant_id, batch_id, token, expires_at, created_by)
    VALUES (m1, bt1, 'zz1375-trip-token', now() + interval '10 minutes', own1);
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, dispatch_status, subtotal, total_amount, items, batch_id)
    VALUES (o11, cust, m1, drv1, 'ready', 'ASSIGNED', 100, 115, '[]'::jsonb, bt1);
  INSERT INTO public.rides(id, order_id, driver_id, status, pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude)
    VALUES (r11, o11, drv1, 'arrived', 30.04440000, 31.23570000, 30.05300000, 31.23570000);
  PERFORM pg_temp.zz1375_as(d1_u);
  v_res := public.start_trip(r11, drv1, 'zz1375-trip-token');
  PERFORM pg_temp.zz1375_off();
  ASSERT (v_res->>'success')::boolean IS TRUE,
    format('1375 B9: 749 batch token refused at a till shop (%s)', v_res);
  SELECT status INTO v_status FROM public.rides WHERE id = r11;
  ASSERT v_status = 'inTrip', format('1375 B9: batch ride not inTrip (%s)', v_status);

  -- ─── B10. suspended captain: mint and scan both refused (614 gate) ────
  UPDATE public.drivers SET is_active = false WHERE id = drv1;
  PERFORM pg_temp.zz1375_as(d1_u);
  v_res := public.captain_create_pickup_token(r10);
  PERFORM pg_temp.zz1375_off();
  ASSERT NOT (v_res->>'ok')::boolean AND v_res->>'code' = 'CAPTAIN_NOT_OPERATIONAL',
    format('1375 B10: suspended captain minted a token (%s)', v_res);
  UPDATE public.drivers SET is_active = true WHERE id = drv1;
  PERFORM pg_temp.zz1375_as(d1_u);
  v_res := public.captain_create_pickup_token(r10);
  PERFORM pg_temp.zz1375_off();
  ASSERT (v_res->>'ok')::boolean, format('1375 B10: reinstated captain could not mint (%s)', v_res);
  v_tok10 := v_res->>'token';
  UPDATE public.drivers SET is_active = false WHERE id = drv1;
  PERFORM pg_temp.zz1375_as(own1);
  v_res := public.cashier_start_delivery(m1, o10, v_tok10, dev1, 'zz1375-dev-secret-1-0123456789abcdef');
  PERFORM pg_temp.zz1375_off();
  ASSERT NOT (v_res->>'ok')::boolean AND v_res->>'code' = 'CAPTAIN_NOT_OPERATIONAL',
    format('1375 B10: suspended captain started delivery by QR (%s)', v_res);
  ASSERT EXISTS (SELECT 1 FROM public.captain_pickup_tokens
                  WHERE order_id = o10 AND consumed_at IS NULL AND revoked_at IS NULL),
    '1375 B10: refused scan consumed the token';
  SELECT status INTO v_status FROM public.orders WHERE id = o10;
  ASSERT v_status = 'ready', format('1375 B10: refused scan moved the order (%s)', v_status);
  UPDATE public.drivers SET is_active = true WHERE id = drv1;

  -- ─── C. orders list is shop-scoped ────────────────────────────────────
  PERFORM pg_temp.zz1375_as(own1);
  v_res := public.cashier_orders_list(m1, dev1, 'zz1375-dev-secret-1-0123456789abcdef');
  PERFORM pg_temp.zz1375_off();
  ASSERT (v_res->>'ok')::boolean, format('1375 C: orders list refused (%s)', v_res);
  ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(v_res->'orders') e WHERE e->>'id' = o1::text),
    '1375 C: own pending order missing from list';
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v_res->'orders') e WHERE e->>'id' = o6::text),
    '1375 C: another shop order leaked into list';

  PERFORM pg_temp.zz1375_off();
END $$;

ROLLBACK;
