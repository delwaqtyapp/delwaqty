-- Run after 1379. Fixtures rolled back.
-- Founder decision 2026-12-13: at a shop with no cashier program, the
-- captain's pickup QR is scanned from the merchant app, on the phone of the
-- merchant who received the order or of a staff member working under that
-- merchant's account. That scan starts the delivery.
--
-- Cases:
--   A. merchant_start_delivery at a shop with no till (no licence, no
--      device): the owner's scan starts the delivery (ride inTrip, order
--      delivering, token consumed by the owner, merchant_app events, trip
--      event 'merchant'); a kitchen staff member's scan works and records
--      the staff id; a cashier-role staff member (no can_manage_orders) is
--      refused NOT_ALLOWED; a staff member who must still change the
--      password, an inactive one and another shop's owner read NOT_FOUND;
--      replay TOKEN_USED, expired TOKEN_EXPIRED, wrong captain
--      CAPTAIN_MISMATCH, an outstanding price proposal PRICE_NOT_AGREED, a
--      suspended shop NOT_ALLOWED, no session UNAUTHENTICATED. Every refusal
--      leaves the token unconsumed and the order where it was.
--   B. grants: authenticated may call merchant_start_delivery, anon may
--      not; no client role may call _pickup_token_handover.
--   C. start_trip: the captain's OTP start is refused USE_CASHIER_QR_SCAN at
--      a merchant shop without a till; a ride with no order and a ride whose
--      order has no merchant still reach the OTP check; a live 749 batch trip
--      token still starts its batch at a merchant shop.
--   D. cashier_start_delivery (re-issued over the shared handover) refuses
--      PRICE_NOT_AGREED at a till shop, and still starts a delivery there.
--   E. a scan on a ride still 'matched' records the captain's arrival
--      first (1338's evidence shape: arrived_at, driver_arrived_confirmed,
--      the road-distance estimate from a fix at most 5 minutes old,
--      verified within 300 m, a 'driver_arrived' trip event by the
--      scanning actor) and only then starts the trip. A missing or stale
--      fix records an unverified arrival and never blocks the handover.
--   F. the merchant-app scan at a shop that runs an active cashier device
--      is refused USE_CASHIER_QR_SCAN and consumes nothing; the same QR
--      still starts the delivery at the till.
--   G. staff reach their shop's orders in the app: resolve_my_merchant
--      returns the staff member's shop (and creates none for staff who
--      must still change their password); an active staff member with
--      can_manage_orders reads the shop's orders and their items; a
--      cashier-role member, one who must change the password, an inactive
--      one and another shop's owner read neither. The owner's reads are
--      unchanged.
BEGIN;

CREATE FUNCTION pg_temp.zz1379_as(p_uid uuid) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config('request.jwt.claim.sub', p_uid::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
END $$;

CREATE FUNCTION pg_temp.zz1379_off() RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config('role', 'none', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM set_config('request.jwt.claims', '{}', true);
END $$;

-- Mint a pickup QR as the captain and return the raw token.
CREATE FUNCTION pg_temp.zz1379_qr(p_captain_user uuid, p_ride uuid) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v jsonb;
BEGIN
  PERFORM pg_temp.zz1379_as(p_captain_user);
  v := public.captain_create_pickup_token(p_ride);
  PERFORM pg_temp.zz1379_off();
  IF NOT COALESCE((v->>'ok')::boolean, false) THEN
    RAISE EXCEPTION '1379 fixture: captain could not mint a pickup QR for ride % (%)', p_ride, v;
  END IF;
  RETURN v->>'token';
END $$;

-- The merchant app's scan, as p_uid.
CREATE FUNCTION pg_temp.zz1379_scan(p_uid uuid, p_order uuid, p_token text) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v jsonb;
BEGIN
  PERFORM pg_temp.zz1379_as(p_uid);
  v := public.merchant_start_delivery(p_order, p_token);
  PERFORM pg_temp.zz1379_off();
  RETURN v;
END $$;

DO $$
DECLARE
  own1 uuid := gen_random_uuid(); own2 uuid := gen_random_uuid(); own3 uuid := gen_random_uuid();
  own4 uuid := gen_random_uuid();
  cust uuid := gen_random_uuid();
  k_u  uuid := gen_random_uuid();   -- kitchen staff of shop one (can_manage_orders by role default)
  c_u  uuid := gen_random_uuid();   -- cashier-role staff of shop one (no can_manage_orders)
  p_u  uuid := gen_random_uuid();   -- kitchen staff who must still change the password
  i_u  uuid := gen_random_uuid();   -- inactive kitchen staff
  d1_u uuid := gen_random_uuid(); d2_u uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid();     -- shop one: no licence, no device
  m2 uuid := gen_random_uuid();     -- shop two: another owner
  m3 uuid := gen_random_uuid();     -- shop three: suspended
  m4 uuid := gen_random_uuid();     -- shop four: runs a till (licence + device)
  b1 uuid := gen_random_uuid(); b4 uuid := gen_random_uuid();
  dev4 uuid := gen_random_uuid();
  drv1 uuid := gen_random_uuid(); drv2 uuid := gen_random_uuid();
  oA uuid := gen_random_uuid(); oS uuid := gen_random_uuid(); oX uuid := gen_random_uuid();
  oE uuid := gen_random_uuid(); oW uuid := gen_random_uuid(); oP uuid := gen_random_uuid();
  oZ uuid := gen_random_uuid(); oG uuid := gen_random_uuid(); oNoM uuid := gen_random_uuid();
  oB uuid := gen_random_uuid(); oT uuid := gen_random_uuid(); oT2 uuid := gen_random_uuid();
  oM uuid := gen_random_uuid(); oM2 uuid := gen_random_uuid(); oM3 uuid := gen_random_uuid();
  oT3 uuid := gen_random_uuid(); oV uuid := gen_random_uuid();
  rA uuid := gen_random_uuid(); rS uuid := gen_random_uuid(); rX uuid := gen_random_uuid();
  rE uuid := gen_random_uuid(); rW uuid := gen_random_uuid(); rP uuid := gen_random_uuid();
  rZ uuid := gen_random_uuid(); rG uuid := gen_random_uuid(); rNoM uuid := gen_random_uuid();
  rC uuid := gen_random_uuid(); rB uuid := gen_random_uuid(); rT uuid := gen_random_uuid();
  rT2 uuid := gen_random_uuid();
  rM uuid := gen_random_uuid(); rM2 uuid := gen_random_uuid(); rM3 uuid := gen_random_uuid();
  rT3 uuid := gen_random_uuid();
  v_prod uuid := gen_random_uuid();
  v_id uuid;
  bt1 uuid := gen_random_uuid();
  v_salt bytea := decode('00112233445566778899aabbccddeeff', 'hex');
  v_secret text := 'zz1379-dev-secret-4-0123456789abcdef';
  v_res jsonb; v_tok text; v_status text; v_n int;
BEGIN
  INSERT INTO auth.users(id, email)
    SELECT z, z::text || '@x.invalid'
      FROM unnest(ARRAY[own1, own2, own3, own4, cust, k_u, c_u, p_u, i_u, d1_u, d2_u]) z;
  INSERT INTO public.users(id, email, role)
    SELECT z, z::text || '@x.invalid', 'customer'
      FROM unnest(ARRAY[own1, own2, own3, own4, cust, k_u, c_u, p_u, i_u, d1_u, d2_u]) z
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'merchant' WHERE id IN (own1, own2, own3, own4);

  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open, latitude, longitude) VALUES
    (m1, own1, 'zz1379 shop no till',   15, 20, 'active',    true, 30.04440000, 31.23570000),
    (m2, own2, 'zz1379 other shop',     15, 20, 'active',    true, 30.04440000, 31.23570000),
    (m3, own3, 'zz1379 suspended shop', 15, 20, 'active',    true, 30.04440000, 31.23570000),
    (m4, own4, 'zz1379 till shop',      15, 20, 'active',    true, 30.04440000, 31.23570000);
  INSERT INTO public.branches(id, merchant_id, name, is_primary) VALUES
    (b1, m1, 'zz1379 main', true), (b4, m4, 'zz1379 till main', true);
  INSERT INTO public.merchant_staff(merchant_id, user_id, username, full_name, role, branch_id, is_active, must_change_password) VALUES
    (m1, k_u, 'zz1379kitchen', 'zz1379 kitchen', 'kitchen', b1, true,  false),
    (m1, c_u, 'zz1379cashier', 'zz1379 cashier', 'cashier', b1, true,  false),
    (m1, p_u, 'zz1379newpass', 'zz1379 new',     'kitchen', b1, true,  true),
    (m1, i_u, 'zz1379gone',    'zz1379 gone',    'kitchen', b1, false, false);
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, status, expires_at) VALUES
    (m4, 'ZZ1379-LIC-4', 'core_monthly', 'active', now() + interval '30 days');
  INSERT INTO public.cashier_devices(id, merchant_id, name, branch_id, secret_salt, secret_hash, status) VALUES
    (dev4, m4, 'zz1379 till 4', NULL, v_salt, public._cashier_device_secret_hash(v_salt, v_secret), 'active');
  INSERT INTO public.drivers(id, user_id, full_name) VALUES
    (drv1, d1_u, 'zz1379 captain one'), (drv2, d2_u, 'zz1379 captain two');

  -- Shop one has no till at all: the merchant-app path needs neither.
  ASSERT NOT EXISTS (SELECT 1 FROM public.cashier_devices WHERE merchant_id = m1)
     AND NOT EXISTS (SELECT 1 FROM public.cashier_licenses WHERE merchant_id = m1),
    '1379 fixture: shop one must have no cashier device and no licence';

  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, dispatch_status, subtotal, total_amount, items) VALUES
    (oA, cust, m1, drv1, 'ready',     'ASSIGNED', 100, 115, '[]'::jsonb),
    (oS, cust, m1, drv1, 'preparing', 'ASSIGNED', 100, 115, '[]'::jsonb),
    (oX, cust, m1, drv1, 'ready',     'ASSIGNED', 100, 115, '[]'::jsonb),
    (oE, cust, m1, drv1, 'ready',     'ASSIGNED', 100, 115, '[]'::jsonb),
    (oW, cust, m1, drv1, 'ready',     'ASSIGNED', 100, 115, '[]'::jsonb),
    (oP, cust, m1, drv1, 'ready',     'ASSIGNED', 100, 115, '[]'::jsonb),
    (oZ, cust, m3, drv1, 'ready',     'ASSIGNED', 100, 115, '[]'::jsonb),
    (oG, cust, m1, drv2, 'ready',     'ASSIGNED', 100, 115, '[]'::jsonb),
    (oT, cust, m4, drv2, 'ready',     'ASSIGNED', 100, 115, '[]'::jsonb),
    (oT2, cust, m4, drv2, 'ready',    'ASSIGNED', 100, 115, '[]'::jsonb);
  INSERT INTO public.rides(id, order_id, driver_id, status, pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude) VALUES
    (rA, oA, drv1, 'arrived', 30.04440000, 31.23570000, 30.05300000, 31.23570000),
    (rS, oS, drv1, 'arrived', 30.04440000, 31.23570000, 30.05300000, 31.23570000),
    (rX, oX, drv1, 'matched', 30.04440000, 31.23570000, 30.05300000, 31.23570000),
    (rE, oE, drv1, 'arrived', 30.04440000, 31.23570000, 30.05300000, 31.23570000),
    (rW, oW, drv1, 'arrived', 30.04440000, 31.23570000, 30.05300000, 31.23570000),
    (rP, oP, drv1, 'arrived', 30.04440000, 31.23570000, 30.05300000, 31.23570000),
    (rZ, oZ, drv1, 'arrived', 30.04440000, 31.23570000, 30.05300000, 31.23570000),
    (rG, oG, drv2, 'arrived', 30.04440000, 31.23570000, 30.05300000, 31.23570000),
    (rT, oT, drv2, 'arrived', 30.04440000, 31.23570000, 30.05300000, 31.23570000),
    (rT2, oT2, drv2, 'arrived', 30.04440000, 31.23570000, 30.05300000, 31.23570000);

  -- ─── A1. owner of a no-till shop scans: the delivery starts ───────────
  v_tok := pg_temp.zz1379_qr(d1_u, rA);
  v_res := pg_temp.zz1379_scan(own1, oA, v_tok);
  ASSERT (v_res->>'ok')::boolean AND v_res->>'status' = 'delivering',
    format('1379 A1: owner scan did not start the delivery (%s)', v_res);
  SELECT status INTO v_status FROM public.orders WHERE id = oA;
  ASSERT v_status = 'delivering', format('1379 A1: order not delivering (%s)', v_status);
  SELECT status INTO v_status FROM public.rides WHERE id = rA;
  ASSERT v_status = 'inTrip', format('1379 A1: ride not inTrip (%s)', v_status);
  ASSERT EXISTS (SELECT 1 FROM public.captain_pickup_tokens t
                  WHERE t.order_id = oA AND t.consumed_at IS NOT NULL AND t.consumed_by_user_id = own1
                    AND t.consumed_staff_id IS NULL AND t.consumed_device_id IS NULL),
    '1379 A1: token not consumed by the owner (or a staff/device id was stamped)';
  ASSERT EXISTS (SELECT 1 FROM public.order_status_events
                  WHERE order_id = oA AND from_status = 'ready' AND to_status = 'delivering'
                    AND actor_kind = 'merchant_app' AND actor_user_id = own1
                    AND actor_staff_id IS NULL AND actor_device_id IS NULL),
    '1379 A1: delivering event missing or not attributed to the owner on the merchant app';
  ASSERT EXISTS (SELECT 1 FROM public.trip_events WHERE ride_id = rA AND event_type = 'picked_up' AND actor = 'merchant'),
    '1379 A1: picked_up trip event missing or not by the merchant';

  -- ─── A2. replay of the same QR is refused ─────────────────────────────
  v_res := pg_temp.zz1379_scan(own1, oA, v_tok);
  ASSERT NOT (v_res->>'ok')::boolean AND v_res->>'code' = 'TOKEN_USED',
    format('1379 A2: replayed token accepted (%s)', v_res);

  -- ─── A3. cashier-role staff (no can_manage_orders) is refused ─────────
  v_tok := pg_temp.zz1379_qr(d1_u, rS);
  v_res := pg_temp.zz1379_scan(c_u, oS, v_tok);
  ASSERT NOT (v_res->>'ok')::boolean AND v_res->>'code' = 'NOT_ALLOWED',
    format('1379 A3: staff without can_manage_orders was allowed (%s)', v_res);
  -- ─── A4. staff who must change the password, inactive staff, another
  --         shop's owner: none of them learns about the order ────────────
  v_res := pg_temp.zz1379_scan(p_u, oS, v_tok);
  ASSERT NOT (v_res->>'ok')::boolean AND v_res->>'code' = 'NOT_FOUND',
    format('1379 A4: staff with a pending password change was let in (%s)', v_res);
  v_res := pg_temp.zz1379_scan(i_u, oS, v_tok);
  ASSERT NOT (v_res->>'ok')::boolean AND v_res->>'code' = 'NOT_FOUND',
    format('1379 A4: inactive staff was let in (%s)', v_res);
  v_res := pg_temp.zz1379_scan(own2, oS, v_tok);
  ASSERT NOT (v_res->>'ok')::boolean AND v_res->>'code' = 'NOT_FOUND',
    format('1379 A4: another shop''s owner reached the order (%s)', v_res);
  ASSERT EXISTS (SELECT 1 FROM public.captain_pickup_tokens
                  WHERE order_id = oS AND consumed_at IS NULL AND revoked_at IS NULL),
    '1379 A3/A4: a refused scan consumed the token';
  SELECT status INTO v_status FROM public.orders WHERE id = oS;
  ASSERT v_status = 'preparing', format('1379 A3/A4: a refused scan moved the order (%s)', v_status);

  -- ─── A5. kitchen staff of the shop scans: preparing -> delivering ─────
  v_res := pg_temp.zz1379_scan(k_u, oS, v_tok);
  ASSERT (v_res->>'ok')::boolean AND v_res->>'status' = 'delivering',
    format('1379 A5: kitchen staff scan did not start the delivery (%s)', v_res);
  ASSERT EXISTS (SELECT 1 FROM public.captain_pickup_tokens t
                   JOIN public.merchant_staff s ON s.id = t.consumed_staff_id
                  WHERE t.order_id = oS AND t.consumed_by_user_id = k_u AND s.user_id = k_u),
    '1379 A5: token not stamped with the scanning staff member';
  SELECT count(*) INTO v_n FROM public.order_status_events e
    JOIN public.merchant_staff s ON s.id = e.actor_staff_id
   WHERE e.order_id = oS AND e.actor_kind = 'merchant_app' AND s.user_id = k_u
     AND ((e.from_status = 'preparing' AND e.to_status = 'ready')
       OR (e.from_status = 'ready' AND e.to_status = 'delivering'));
  ASSERT v_n = 2, format('1379 A5: expected ready + delivering staff events, got %s', v_n);

  -- ─── A6. expired QR refused ───────────────────────────────────────────
  v_tok := pg_temp.zz1379_qr(d1_u, rE);
  UPDATE public.captain_pickup_tokens SET expires_at = now() - interval '1 minute' WHERE order_id = oE;
  v_res := pg_temp.zz1379_scan(own1, oE, v_tok);
  ASSERT NOT (v_res->>'ok')::boolean AND v_res->>'code' = 'TOKEN_EXPIRED',
    format('1379 A6: expired token accepted (%s)', v_res);
  SELECT status INTO v_status FROM public.orders WHERE id = oE;
  ASSERT v_status = 'ready', format('1379 A6: expired scan moved the order (%s)', v_status);

  -- ─── A7. the order went to another captain after the QR: refused ──────
  v_tok := pg_temp.zz1379_qr(d1_u, rW);
  UPDATE public.orders SET driver_id = drv2 WHERE id = oW;
  v_res := pg_temp.zz1379_scan(own1, oW, v_tok);
  ASSERT NOT (v_res->>'ok')::boolean AND v_res->>'code' = 'CAPTAIN_MISMATCH',
    format('1379 A7: QR of a captain who no longer holds the order accepted (%s)', v_res);
  ASSERT EXISTS (SELECT 1 FROM public.captain_pickup_tokens
                  WHERE order_id = oW AND consumed_at IS NULL),
    '1379 A7: refused scan consumed the token';
  -- a token for a different order is refused too
  v_res := pg_temp.zz1379_scan(own1, oX, v_tok);
  ASSERT NOT (v_res->>'ok')::boolean AND v_res->>'code' = 'TOKEN_ORDER_MISMATCH',
    format('1379 A7: QR for another order accepted (%s)', v_res);

  -- ─── A8. outstanding delivery price proposal: refused (706 guard) ─────
  v_tok := pg_temp.zz1379_qr(d1_u, rP);
  UPDATE public.orders SET delivery_price_status = 'proposed' WHERE id = oP;
  v_res := pg_temp.zz1379_scan(own1, oP, v_tok);
  ASSERT NOT (v_res->>'ok')::boolean AND v_res->>'code' = 'PRICE_NOT_AGREED',
    format('1379 A8: pickup with a price proposal outstanding accepted (%s)', v_res);
  ASSERT EXISTS (SELECT 1 FROM public.captain_pickup_tokens
                  WHERE order_id = oP AND consumed_at IS NULL),
    '1379 A8: refused scan consumed the token';
  SELECT status INTO v_status FROM public.rides WHERE id = rP;
  ASSERT v_status = 'arrived', format('1379 A8: refused scan moved the ride (%s)', v_status);

  -- ─── A9. a suspended shop's owner is refused ──────────────────────────
  v_tok := pg_temp.zz1379_qr(d1_u, rZ);
  UPDATE public.merchants SET status = 'suspended' WHERE id = m3;
  v_res := pg_temp.zz1379_scan(own3, oZ, v_tok);
  ASSERT NOT (v_res->>'ok')::boolean AND v_res->>'code' = 'NOT_ALLOWED',
    format('1379 A9: suspended shop started a delivery (%s)', v_res);

  -- ─── A10. no session ──────────────────────────────────────────────────
  PERFORM pg_temp.zz1379_off();
  v_res := public.merchant_start_delivery(oG, 'whatever');
  ASSERT NOT (v_res->>'ok')::boolean AND v_res->>'code' = 'UNAUTHENTICATED',
    format('1379 A10: call without a session was not refused (%s)', v_res);

  -- ─── B. grants ────────────────────────────────────────────────────────
  ASSERT has_function_privilege('authenticated', 'public.merchant_start_delivery(uuid,text)', 'EXECUTE'),
    '1379 B: authenticated cannot call merchant_start_delivery';
  ASSERT NOT has_function_privilege('anon', 'public.merchant_start_delivery(uuid,text)', 'EXECUTE'),
    '1379 B: anon can call merchant_start_delivery';
  ASSERT NOT has_function_privilege('authenticated', 'public._pickup_token_handover(uuid,uuid,text,uuid,uuid,uuid,text)', 'EXECUTE')
     AND NOT has_function_privilege('anon', 'public._pickup_token_handover(uuid,uuid,text,uuid,uuid,uuid,text)', 'EXECUTE'),
    '1379 B: a client role can call _pickup_token_handover';
  ASSERT (SELECT prosecdef FROM pg_proc WHERE oid = 'public.merchant_start_delivery(uuid,text)'::regprocedure)
     AND EXISTS (SELECT 1 FROM pg_proc p, unnest(p.proconfig) c
                  WHERE p.oid = 'public.merchant_start_delivery(uuid,text)'::regprocedure
                    AND c LIKE 'search_path=%'),
    '1379 B: merchant_start_delivery is not SECURITY DEFINER with a pinned search_path';

  -- ─── C1. OTP start refused at a merchant shop without a till ──────────
  PERFORM pg_temp.zz1379_as(d2_u);
  v_res := public.start_trip(rG, drv2, '000000');
  PERFORM pg_temp.zz1379_off();
  ASSERT (v_res->>'success')::boolean IS NOT TRUE AND v_res->>'reason' = 'USE_CASHIER_QR_SCAN',
    format('1379 C1: OTP start not refused at a no-till merchant shop (%s)', v_res);
  SELECT status INTO v_status FROM public.rides WHERE id = rG;
  ASSERT v_status = 'arrived', format('1379 C1: refused OTP start moved the ride (%s)', v_status);

  -- ─── C2. a ride with no order keeps the OTP path ──────────────────────
  INSERT INTO public.rides(id, rider_id, driver_id, status, pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude)
    VALUES (rC, cust, drv2, 'arrived', 30.04440000, 31.23570000, 30.05300000, 31.23570000);
  PERFORM pg_temp.zz1379_as(d2_u);
  v_res := public.start_trip(rC, drv2, '000000');
  PERFORM pg_temp.zz1379_off();
  ASSERT (v_res->>'success')::boolean IS NOT TRUE AND v_res->>'reason' = 'INVALID_OR_LOCKED_PICKUP_CODE',
    format('1379 C2: a ride with no order did not reach the OTP check (%s)', v_res);

  -- ─── C3. a ride whose order has no merchant keeps the OTP path ────────
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, dispatch_status, subtotal, total_amount, items)
    VALUES (oNoM, cust, NULL, drv2, 'ready', 'ASSIGNED', 100, 115, '[]'::jsonb);
  INSERT INTO public.rides(id, order_id, driver_id, status, pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude)
    VALUES (rNoM, oNoM, drv2, 'arrived', 30.04440000, 31.23570000, 30.05300000, 31.23570000);
  PERFORM pg_temp.zz1379_as(d2_u);
  v_res := public.start_trip(rNoM, drv2, '000000');
  PERFORM pg_temp.zz1379_off();
  ASSERT (v_res->>'success')::boolean IS NOT TRUE AND v_res->>'reason' = 'INVALID_OR_LOCKED_PICKUP_CODE',
    format('1379 C3: a ride whose order has no merchant did not reach the OTP check (%s)', v_res);

  -- ─── C4. a live 749 batch trip token still starts at a merchant shop ──
  INSERT INTO public.delivery_batches(id, merchant_id, driver_id) VALUES (bt1, m1, drv1);
  INSERT INTO public.merchant_trip_tokens(merchant_id, batch_id, token, expires_at, created_by)
    VALUES (m1, bt1, 'zz1379-trip-token', now() + interval '10 minutes', own1);
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, dispatch_status, subtotal, total_amount, items, batch_id)
    VALUES (oB, cust, m1, drv1, 'ready', 'ASSIGNED', 100, 115, '[]'::jsonb, bt1);
  INSERT INTO public.rides(id, order_id, driver_id, status, pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude)
    VALUES (rB, oB, drv1, 'arrived', 30.04440000, 31.23570000, 30.05300000, 31.23570000);
  PERFORM pg_temp.zz1379_as(d1_u);
  v_res := public.start_trip(rB, drv1, 'zz1379-trip-token');
  PERFORM pg_temp.zz1379_off();
  ASSERT (v_res->>'success')::boolean IS TRUE,
    format('1379 C4: 749 batch token refused at a no-till merchant shop (%s)', v_res);
  SELECT status INTO v_status FROM public.rides WHERE id = rB;
  ASSERT v_status = 'inTrip', format('1379 C4: batch ride not inTrip (%s)', v_status);

  -- ─── D. the till path over the shared handover ────────────────────────
  v_tok := pg_temp.zz1379_qr(d2_u, rT);
  UPDATE public.orders SET delivery_price_status = 'proposed' WHERE id = oT;
  PERFORM pg_temp.zz1379_as(own4);
  v_res := public.cashier_start_delivery(m4, oT, v_tok, dev4, v_secret);
  PERFORM pg_temp.zz1379_off();
  ASSERT NOT (v_res->>'ok')::boolean AND v_res->>'code' = 'PRICE_NOT_AGREED',
    format('1379 D: till scan with a price proposal outstanding accepted (%s)', v_res);
  ASSERT EXISTS (SELECT 1 FROM public.captain_pickup_tokens WHERE order_id = oT AND consumed_at IS NULL),
    '1379 D: refused till scan consumed the token';
  v_tok := pg_temp.zz1379_qr(d2_u, rT2);
  PERFORM pg_temp.zz1379_as(own4);
  v_res := public.cashier_start_delivery(m4, oT2, v_tok, dev4, v_secret);
  PERFORM pg_temp.zz1379_off();
  ASSERT (v_res->>'ok')::boolean AND v_res->>'status' = 'delivering',
    format('1379 D: till scan no longer starts the delivery (%s)', v_res);
  ASSERT EXISTS (SELECT 1 FROM public.captain_pickup_tokens
                  WHERE order_id = oT2 AND consumed_by_user_id = own4 AND consumed_device_id = dev4),
    '1379 D: till scan did not stamp the device on the token';
  ASSERT EXISTS (SELECT 1 FROM public.trip_events WHERE ride_id = rT2 AND event_type = 'picked_up' AND actor = 'cashier'),
    '1379 D: till scan trip event is no longer the cashier''s';

  -- ─── E1. scan on a 'matched' ride records the arrival, then starts ────
  UPDATE public.drivers SET current_latitude = 30.04440000, current_longitude = 31.23570000,
         location_updated_at = now() WHERE id = drv1;
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, dispatch_status, subtotal, total_amount, items)
    VALUES (oM, cust, m1, drv1, 'ready', 'ASSIGNED', 100, 115, '[]'::jsonb);
  INSERT INTO public.rides(id, order_id, driver_id, status, pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude)
    VALUES (rM, oM, drv1, 'matched', 30.04440000, 31.23570000, 30.05300000, 31.23570000);
  v_tok := pg_temp.zz1379_qr(d1_u, rM);
  v_res := pg_temp.zz1379_scan(own1, oM, v_tok);
  ASSERT (v_res->>'ok')::boolean AND v_res->>'status' = 'delivering',
    format('1379 E1: scan on a matched ride did not start the delivery (%s)', v_res);
  ASSERT EXISTS (SELECT 1 FROM public.rides
                  WHERE id = rM AND status = 'inTrip' AND arrived_at IS NOT NULL
                    AND driver_arrived_confirmed AND arrival_distance_m = 0
                    AND arrival_location_verified AND arrived_at <= picked_up_at),
    '1379 E1: matched scan started the trip without recording a verified arrival at the shop';
  ASSERT EXISTS (SELECT 1 FROM public.trip_events WHERE ride_id = rM AND event_type = 'driver_arrived' AND actor = 'merchant'),
    '1379 E1: no driver_arrived trip event by the scanning merchant';
  ASSERT EXISTS (SELECT 1 FROM public.trip_events WHERE ride_id = rM AND event_type = 'picked_up' AND actor = 'merchant'),
    '1379 E1: picked_up trip event missing after the recorded arrival';

  -- ─── E2. matched with no fix at all: arrival recorded, unverified ─────
  UPDATE public.drivers SET current_latitude = NULL, current_longitude = NULL,
         location_updated_at = NULL WHERE id = drv2;
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, dispatch_status, subtotal, total_amount, items)
    VALUES (oM2, cust, m1, drv2, 'ready', 'ASSIGNED', 100, 115, '[]'::jsonb);
  INSERT INTO public.rides(id, order_id, driver_id, status, pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude)
    VALUES (rM2, oM2, drv2, 'matched', 30.04440000, 31.23570000, 30.05300000, 31.23570000);
  v_tok := pg_temp.zz1379_qr(d2_u, rM2);
  v_res := pg_temp.zz1379_scan(own1, oM2, v_tok);
  ASSERT (v_res->>'ok')::boolean AND v_res->>'status' = 'delivering',
    format('1379 E2: scan with no captain fix was blocked (%s)', v_res);
  ASSERT EXISTS (SELECT 1 FROM public.rides
                  WHERE id = rM2 AND status = 'inTrip' AND arrived_at IS NOT NULL
                    AND driver_arrived_confirmed AND arrival_distance_m IS NULL
                    AND NOT arrival_location_verified),
    '1379 E2: arrival without a fix was not recorded as unverified';

  -- ─── E3. matched with a stale fix (>5 min): unverified, not blocked ──
  UPDATE public.drivers SET location_updated_at = now() - interval '10 minutes' WHERE id = drv1;
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, dispatch_status, subtotal, total_amount, items)
    VALUES (oM3, cust, m1, drv1, 'ready', 'ASSIGNED', 100, 115, '[]'::jsonb);
  INSERT INTO public.rides(id, order_id, driver_id, status, pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude)
    VALUES (rM3, oM3, drv1, 'matched', 30.04440000, 31.23570000, 30.05300000, 31.23570000);
  v_tok := pg_temp.zz1379_qr(d1_u, rM3);
  v_res := pg_temp.zz1379_scan(own1, oM3, v_tok);
  ASSERT (v_res->>'ok')::boolean AND v_res->>'status' = 'delivering',
    format('1379 E3: scan with a stale captain fix was blocked (%s)', v_res);
  ASSERT EXISTS (SELECT 1 FROM public.rides
                  WHERE id = rM3 AND arrived_at IS NOT NULL AND driver_arrived_confirmed
                    AND arrival_distance_m IS NULL AND NOT arrival_location_verified),
    '1379 E3: a stale fix was treated as arrival evidence';

  -- ─── F. a shop with an active till: the app scan is refused ───────────
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, dispatch_status, subtotal, total_amount, items)
    VALUES (oT3, cust, m4, drv2, 'ready', 'ASSIGNED', 100, 115, '[]'::jsonb);
  INSERT INTO public.rides(id, order_id, driver_id, status, pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude)
    VALUES (rT3, oT3, drv2, 'arrived', 30.04440000, 31.23570000, 30.05300000, 31.23570000);
  v_tok := pg_temp.zz1379_qr(d2_u, rT3);
  v_res := pg_temp.zz1379_scan(own4, oT3, v_tok);
  ASSERT NOT (v_res->>'ok')::boolean AND v_res->>'code' = 'USE_CASHIER_QR_SCAN',
    format('1379 F: merchant-app scan bypassed the shop''s active till (%s)', v_res);
  ASSERT EXISTS (SELECT 1 FROM public.captain_pickup_tokens WHERE order_id = oT3 AND consumed_at IS NULL),
    '1379 F: refused app scan consumed the token';
  SELECT status INTO v_status FROM public.orders WHERE id = oT3;
  ASSERT v_status = 'ready', format('1379 F: refused app scan moved the order (%s)', v_status);
  SELECT status INTO v_status FROM public.rides WHERE id = rT3;
  ASSERT v_status = 'arrived', format('1379 F: refused app scan moved the ride (%s)', v_status);
  -- the same QR still works where it belongs: at the till
  PERFORM pg_temp.zz1379_as(own4);
  v_res := public.cashier_start_delivery(m4, oT3, v_tok, dev4, v_secret);
  PERFORM pg_temp.zz1379_off();
  ASSERT (v_res->>'ok')::boolean AND v_res->>'status' = 'delivering',
    format('1379 F: till scan after the refused app scan did not start (%s)', v_res);

  -- ─── G1. resolve_my_merchant: staff resolve to their shop ─────────────
  -- A merchant-role account is exactly what the resolver's self-create
  -- branch would provision a shop for; staff must resolve to their
  -- employer's shop instead, and staff who must still change their
  -- password must get neither a shop nor a new one of their own.
  UPDATE public.users SET role = 'merchant' WHERE id IN (k_u, p_u);
  PERFORM pg_temp.zz1379_as(k_u);
  v_id := public.resolve_my_merchant();
  PERFORM pg_temp.zz1379_off();
  ASSERT v_id = m1, format('1379 G1: kitchen staff resolved to %s, not their shop', v_id);
  ASSERT NOT EXISTS (SELECT 1 FROM public.merchants WHERE owner_user_id = k_u),
    '1379 G1: resolving created a shop for a staff member';
  PERFORM pg_temp.zz1379_as(p_u);
  v_id := public.resolve_my_merchant();
  PERFORM pg_temp.zz1379_off();
  ASSERT v_id IS NULL, format('1379 G1: staff with a pending password change resolved to %s', v_id);
  ASSERT NOT EXISTS (SELECT 1 FROM public.merchants WHERE owner_user_id = p_u),
    '1379 G1: resolving created a shop for staff with a pending password change';
  PERFORM pg_temp.zz1379_as(own1);
  v_id := public.resolve_my_merchant();
  PERFORM pg_temp.zz1379_off();
  ASSERT v_id = m1, format('1379 G1: the owner no longer resolves to their own shop (%s)', v_id);

  -- ─── G2. who can read the shop's orders (and their items) ─────────────
  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (v_prod, m1, 'zz1379 item', 20, true, 10);
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, dispatch_status, subtotal, total_amount, items)
    VALUES (oV, cust, m1, drv1, 'ready', 'ASSIGNED', 100, 115, '[]'::jsonb);
  INSERT INTO public.order_items(order_id, product_id, quantity, unit_price, total_price)
    VALUES (oV, v_prod, 2, 20, 40);

  PERFORM pg_temp.zz1379_as(k_u);
  SELECT count(*) INTO v_n FROM public.orders WHERE id = oV;
  ASSERT v_n = 1, format('1379 G2: kitchen staff cannot read their shop''s order (%s rows)', v_n);
  SELECT count(*) INTO v_n FROM public.order_items WHERE order_id = oV;
  ASSERT v_n = 1, format('1379 G2: kitchen staff cannot read their shop''s order items (%s rows)', v_n);
  PERFORM pg_temp.zz1379_off();

  PERFORM pg_temp.zz1379_as(c_u);
  SELECT count(*) INTO v_n FROM public.orders WHERE id = oV;
  ASSERT v_n = 0, format('1379 G2: cashier-role staff read the shop''s order (%s rows)', v_n);
  SELECT count(*) INTO v_n FROM public.order_items WHERE order_id = oV;
  ASSERT v_n = 0, format('1379 G2: cashier-role staff read the shop''s order items (%s rows)', v_n);
  PERFORM pg_temp.zz1379_off();

  PERFORM pg_temp.zz1379_as(p_u);
  SELECT count(*) INTO v_n FROM public.orders WHERE id = oV;
  ASSERT v_n = 0, format('1379 G2: staff with a pending password change read the order (%s rows)', v_n);
  SELECT count(*) INTO v_n FROM public.order_items WHERE order_id = oV;
  ASSERT v_n = 0, format('1379 G2: staff with a pending password change read the order items (%s rows)', v_n);
  PERFORM pg_temp.zz1379_off();

  PERFORM pg_temp.zz1379_as(i_u);
  SELECT count(*) INTO v_n FROM public.orders WHERE id = oV;
  ASSERT v_n = 0, format('1379 G2: inactive staff read the order (%s rows)', v_n);
  PERFORM pg_temp.zz1379_off();

  PERFORM pg_temp.zz1379_as(own2);
  SELECT count(*) INTO v_n FROM public.orders WHERE id = oV;
  ASSERT v_n = 0, format('1379 G2: another shop''s owner read the order (%s rows)', v_n);
  SELECT count(*) INTO v_n FROM public.order_items WHERE order_id = oV;
  ASSERT v_n = 0, format('1379 G2: another shop''s owner read the order items (%s rows)', v_n);
  PERFORM pg_temp.zz1379_off();

  PERFORM pg_temp.zz1379_as(own1);
  SELECT count(*) INTO v_n FROM public.orders WHERE id = oV;
  ASSERT v_n = 1, format('1379 G2: the owner lost read access to their order (%s rows)', v_n);
  SELECT count(*) INTO v_n FROM public.order_items WHERE order_id = oV;
  ASSERT v_n = 1, format('1379 G2: the owner lost read access to their order items (%s rows)', v_n);
  PERFORM pg_temp.zz1379_off();

  ASSERT EXISTS (SELECT 1 FROM pg_policies
                  WHERE schemaname = 'public' AND tablename = 'orders'
                    AND policyname = 'orders_select_merchant_staff' AND cmd = 'SELECT'),
    '1379 G2: the staff SELECT policy on orders is missing';
  ASSERT EXISTS (SELECT 1 FROM pg_policies
                  WHERE schemaname = 'public' AND tablename = 'order_items'
                    AND policyname = 'order_items_select_merchant_staff' AND cmd = 'SELECT'),
    '1379 G2: the staff SELECT policy on order_items is missing';

  PERFORM pg_temp.zz1379_off();
END $$;

ROLLBACK;
