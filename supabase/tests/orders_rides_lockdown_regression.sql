-- Run after migration 390. Every fixture and resulting row is rolled back.
-- Verifies: customers cannot rewrite their orders, merchants cannot mark
-- delivered directly but can via merchant_complete_order (which records the
-- commission idempotently), and rides reject client-side tampering.
--
-- Two traps this file is written around, both of which make a red look like a
-- different failure than it is. A guard keyed on current_user is not exercised
-- unless the role is actually set, so every probe below switches to
-- 'authenticated' explicitly rather than relying on the session's role. And an
-- UPDATE that RLS filters to zero rows never reaches the BEFORE trigger, so it
-- raises nothing: the rides probes assert the stored fare and payment_status
-- (read back as the owner) rather than the absence of an exception.
BEGIN;
DO $$
DECLARE
  c uuid := gen_random_uuid();      -- customer
  mo uuid := gen_random_uuid();     -- merchant owner
  m uuid := gen_random_uuid();      -- merchant
  o uuid := gen_random_uuid();      -- order
  r uuid := gen_random_uuid();      -- ride
  v_blocked boolean;
  v_rows integer;
  v_fare_after numeric;
  v_pay_after text;
  v_res jsonb;
  v_ride rides%ROWTYPE;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (c,c::text||'@example.invalid'),(mo,mo::text||'@example.invalid');
  INSERT INTO public.users(id,email) VALUES
    (c,c::text||'@example.invalid'),(mo,mo::text||'@example.invalid')
    ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name)
    VALUES (m, mo, 'Lockdown Fixture');
  INSERT INTO public.orders(id, user_id, merchant_id, status, subtotal, total_amount)
    VALUES (o, c, m, 'confirmed', 100, 120);

  -- ── customer tampering ──
  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  PERFORM set_config('role','authenticated',true);

  v_blocked := false;
  BEGIN
    UPDATE public.orders SET payment_status = 'paid' WHERE id = o;
  EXCEPTION WHEN OTHERS THEN v_blocked := true; END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'customer marked own order paid'; END IF;

  v_blocked := false;
  BEGIN
    UPDATE public.orders SET status = 'delivered' WHERE id = o;
  EXCEPTION WHEN OTHERS THEN v_blocked := true; END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'customer marked own order delivered'; END IF;

  v_blocked := false;
  BEGIN
    UPDATE public.orders SET total_amount = 1 WHERE id = o;
  EXCEPTION WHEN OTHERS THEN v_blocked := true; END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'customer rewrote order total'; END IF;

  -- Notes are RPC-managed too, not an arbitrary direct-write escape.
  v_blocked := false;
  BEGIN
    UPDATE public.orders SET notes = 'please call on arrival' WHERE id = o;
  EXCEPTION WHEN OTHERS THEN v_blocked := true; END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'customer rewrote order notes'; END IF;

  -- ── merchant boundaries ──
  PERFORM set_config('role','none',true);
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role','authenticated',true);

  UPDATE public.orders SET status = 'preparing' WHERE id = o;
  UPDATE public.orders SET status = 'ready' WHERE id = o;

  v_blocked := false;
  BEGIN
    UPDATE public.orders SET status = 'delivered' WHERE id = o;
  EXCEPTION WHEN OTHERS THEN v_blocked := true; END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'merchant marked delivered directly'; END IF;

  v_blocked := false;
  BEGIN
    UPDATE public.orders SET subtotal = 1 WHERE id = o;
  EXCEPTION WHEN OTHERS THEN v_blocked := true; END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'merchant rewrote subtotal'; END IF;

  -- 616: merchant_complete_order now fails loud without a rate (was a silent
  -- 3% fallback); seed the explicit 3% account_type rule it records.
  -- 556 revoked INSERT and UPDATE on commission_rules from authenticated, so
  -- the rate is seeded the way the platform seeds it - as the owner - and the
  -- merchant then reaches it only through the sanctioned RPC below.
  PERFORM set_config('role','none',true);
  UPDATE public.commission_rules SET is_active = false WHERE entity_type='account_type' AND entity_key='merchant';
  INSERT INTO public.commission_rules(entity_type,entity_key,rate,currency,effective_from,is_active)
    VALUES ('account_type','merchant',3,'EGP',CURRENT_DATE - 30,true);
  PERFORM set_config('role','authenticated',true);

  -- the sanctioned completion path records the commission
  SELECT public.merchant_complete_order(o) INTO v_res;
  IF NOT (v_res->>'ok')::boolean THEN
    RAISE EXCEPTION 'merchant_complete_order refused: %', v_res;
  END IF;
  IF (SELECT status FROM public.orders WHERE id = o) <> 'delivered' THEN
    RAISE EXCEPTION 'order not delivered after RPC';
  END IF;
  -- idempotent
  SELECT public.merchant_complete_order(o) INTO v_res;
  IF v_res->>'reason' <> 'ALREADY_DONE' THEN
    RAISE EXCEPTION 'second completion not refused: %', v_res;
  END IF;

  -- ── rides tampering ──
  PERFORM set_config('role','none',true);
  IF NOT EXISTS (
    SELECT 1 FROM public.platform_commissions
    WHERE reference_type='order' AND reference_id=o
      AND gross_amount=100 AND commission_amount=3.00 AND net_amount=97.00
  ) THEN
    RAISE EXCEPTION 'commission row missing or wrong amounts';
  END IF;
  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  PERFORM set_config('role','authenticated',true);

  -- 430 revoked INSERT on rides from anon and authenticated: a ride is created
  -- only by the SECURITY DEFINER RPCs (request_courier_delivery, accept_order),
  -- which set rider_id and every money field server-side. The old block
  -- inserted a ride here as the rider and checked that the guard trigger had
  -- neutralised the client-supplied status and payment - it was asserting a
  -- write path 430 removed. The denial is the contract now, and it is asserted
  -- by SQLSTATE rather than by "something raised".
  v_blocked := false;
  BEGIN
    INSERT INTO public.rides(id, rider_id, status, payment_status, fare,
        pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude)
      VALUES (r, c, 'completed', 'paid', 0, 30.0, 31.0, 30.1, 31.1);
  EXCEPTION WHEN insufficient_privilege THEN v_blocked := true; END;
  IF NOT v_blocked THEN
    RAISE EXCEPTION 'rider inserted a ride directly (430 revoked INSERT on rides)';
  END IF;
  IF EXISTS (SELECT 1 FROM public.rides WHERE id = r) THEN
    RAISE EXCEPTION 'a refused ride insert left a row behind';
  END IF;

  -- The two tamper probes below need a row, so it is created the way the
  -- platform creates one: as the owner, then read and attacked as the rider.
  PERFORM set_config('role','none',true);
  INSERT INTO public.rides(id, rider_id, status, payment_status, fare,
      pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude)
    VALUES (r, c, 'searching', 'pending', 20, 30.0, 31.0, 30.1, 31.1);
  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  PERFORM set_config('role','authenticated',true);

  -- These two probes assert the outcome - what the row holds afterwards -
  -- not "something raised". A refused write, an RLS-filtered no-op and a
  -- silent rewrite all leave v_blocked false, and only the stored row can
  -- tell them apart, so the row count and the resulting value go into the
  -- failure message.
  v_blocked := false;
  v_rows := 0;
  BEGIN
    UPDATE public.rides SET fare = 0 WHERE id = r;
    GET DIAGNOSTICS v_rows = ROW_COUNT;
  EXCEPTION WHEN OTHERS THEN v_blocked := true; END;
  PERFORM set_config('role','none',true);
  SELECT fare INTO v_fare_after FROM public.rides WHERE id = r;
  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  PERFORM set_config('role','authenticated',true);
  IF v_fare_after IS DISTINCT FROM 20::numeric THEN
    RAISE EXCEPTION 'rider rewrote ride fare: fare is now % (raised=%, rows touched=%)',
      v_fare_after, v_blocked, v_rows;
  END IF;
  IF NOT v_blocked THEN
    RAISE NOTICE 'ride fare probe: no exception and % row(s) touched, fare unchanged - the refusal is RLS visibility, not the guard trigger', v_rows;
  END IF;

  v_blocked := false;
  v_rows := 0;
  BEGIN
    UPDATE public.rides SET payment_status = 'paid' WHERE id = r;
    GET DIAGNOSTICS v_rows = ROW_COUNT;
  EXCEPTION WHEN OTHERS THEN v_blocked := true; END;
  PERFORM set_config('role','none',true);
  SELECT payment_status INTO v_pay_after FROM public.rides WHERE id = r;
  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  PERFORM set_config('role','authenticated',true);
  IF v_pay_after IS DISTINCT FROM 'pending' THEN
    RAISE EXCEPTION 'rider marked ride paid: payment_status is now % (raised=%, rows touched=%)',
      v_pay_after, v_blocked, v_rows;
  END IF;
  IF NOT v_blocked THEN
    RAISE NOTICE 'ride payment probe: no exception and % row(s) touched, payment_status unchanged - the refusal is RLS visibility, not the guard trigger', v_rows;
  END IF;

  PERFORM set_config('role','none',true);
END;
$$;
SELECT 'PASS: orders_rides_lockdown_regression.sql' AS result;
ROLLBACK;
