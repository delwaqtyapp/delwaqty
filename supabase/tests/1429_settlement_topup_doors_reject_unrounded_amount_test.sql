-- Run after 749, 853, 1227 and 1429. Fixtures roll back.
-- Fails on the pre-1429 bodies: 10.999 was stored as 11.00 instead of refused,
-- on each of the three doors.
BEGIN;
DO $$
DECLARE
  du uuid := gen_random_uuid(); mu uuid := gen_random_uuid();
  d1 uuid := gen_random_uuid(); m1 uuid := gen_random_uuid();
  v jsonb; n int; amt numeric;
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[du,mu]) x;
  INSERT INTO public.users(id,email,full_name,role)
    SELECT x, x::text||'@example.invalid', '1429 fixture', 'customer'
    FROM unnest(ARRAY[du,mu]) x ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.drivers(id,user_id,full_name,is_active,is_verified,verification_status)
    VALUES (d1, du, '1429 captain', true, true, 'verified');
  INSERT INTO public.merchants(id,owner_user_id,name,status,is_open,latitude,longitude,delivery_fee)
    VALUES (m1, mu, '1429 store', 'active', true, 0, 0, 15);
  -- The insurance doors refuse a lone sub-minimum deposit and 853's trigger
  -- refuses any insurance top-up while the feature is off; this test is about
  -- the amount guard, so the fixture opens both gates inside the rollback.
  INSERT INTO public.insurance_settings(id) VALUES (1) ON CONFLICT(id) DO NOTHING;
  UPDATE public.insurance_settings
     SET insurance_enabled = true, merchant_insurance_enabled = true,
         captain_insurance_minimum = 0, merchant_insurance_minimum = 0
   WHERE id = 1;

  -- ── driver_request_commission_topup ──────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role','authenticated',true);
  FOREACH amt IN ARRAY ARRAY[10.999, 10.994, 0.005, 0.004]::numeric[] LOOP
    v := public.driver_request_commission_topup(amt, 'r', du::text || '/1429.jpg');
    IF (v->>'ok')::boolean OR v->>'code' <> 'INVALID_AMOUNT' THEN
      RAISE EXCEPTION 'driver commission: unrounded % was not refused: %', amt, v;
    END IF;
  END LOOP;
  v := public.driver_request_commission_topup('NaN'::numeric, 'r', du::text || '/1429.jpg');
  IF (v->>'ok')::boolean OR v->>'code' <> 'INVALID_AMOUNT' THEN RAISE EXCEPTION 'driver commission: NaN was not refused: %', v; END IF;
  v := public.driver_request_commission_topup('Infinity'::numeric, 'r', du::text || '/1429.jpg');
  IF (v->>'ok')::boolean OR v->>'code' <> 'INVALID_AMOUNT' THEN RAISE EXCEPTION 'driver commission: Infinity was not refused: %', v; END IF;
  PERFORM set_config('role','none',true);
  SELECT count(*) INTO n FROM public.driver_commission_topups WHERE driver_id = d1;
  IF n <> 0 THEN RAISE EXCEPTION 'driver commission: refused amounts wrote % rows', n; END IF;
  PERFORM set_config('role','authenticated',true);
  v := public.driver_request_commission_topup(10.99, 'r', du::text || '/1429.jpg');
  IF NOT (v->>'ok')::boolean THEN RAISE EXCEPTION 'driver commission: exact 10.99 refused: %', v; END IF;
  PERFORM set_config('role','none',true);
  SELECT amount INTO amt FROM public.driver_commission_topups WHERE driver_id = d1;
  IF amt <> 10.99 THEN RAISE EXCEPTION 'driver commission: stored amount % is not 10.99', amt; END IF;

  -- ── driver_insurance_topup_request ───────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role','authenticated',true);
  FOREACH amt IN ARRAY ARRAY[10.999, 10.994, 0.005, 0.004]::numeric[] LOOP
    v := public.driver_insurance_topup_request(amt, 'r', du::text || '/1429.jpg');
    IF (v->>'ok')::boolean OR v->>'code' <> 'INVALID_AMOUNT' THEN
      RAISE EXCEPTION 'driver insurance: unrounded % was not refused: %', amt, v;
    END IF;
  END LOOP;
  v := public.driver_insurance_topup_request('NaN'::numeric, 'r', du::text || '/1429.jpg');
  IF (v->>'ok')::boolean OR v->>'code' <> 'INVALID_AMOUNT' THEN RAISE EXCEPTION 'driver insurance: NaN was not refused: %', v; END IF;
  v := public.driver_insurance_topup_request('-Infinity'::numeric, 'r', du::text || '/1429.jpg');
  IF (v->>'ok')::boolean OR v->>'code' <> 'INVALID_AMOUNT' THEN RAISE EXCEPTION 'driver insurance: -Infinity was not refused: %', v; END IF;
  PERFORM set_config('role','none',true);
  SELECT count(*) INTO n FROM public.driver_insurance_topups WHERE driver_id = d1;
  IF n <> 0 THEN RAISE EXCEPTION 'driver insurance: refused amounts wrote % rows', n; END IF;
  PERFORM set_config('role','authenticated',true);
  v := public.driver_insurance_topup_request(10.99, 'r', du::text || '/1429.jpg');
  IF NOT (v->>'ok')::boolean THEN RAISE EXCEPTION 'driver insurance: exact 10.99 refused: %', v; END IF;
  PERFORM set_config('role','none',true);
  SELECT amount INTO amt FROM public.driver_insurance_topups WHERE driver_id = d1;
  IF amt <> 10.99 THEN RAISE EXCEPTION 'driver insurance: stored amount % is not 10.99', amt; END IF;

  -- ── merchant_insurance_topup_request ─────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', mu::text, true);
  PERFORM set_config('role','authenticated',true);
  FOREACH amt IN ARRAY ARRAY[10.999, 10.994, 0.005, 0.004]::numeric[] LOOP
    v := public.merchant_insurance_topup_request(amt, 'r', mu::text || '/1429.jpg');
    IF (v->>'ok')::boolean OR v->>'code' <> 'INVALID_AMOUNT' THEN
      RAISE EXCEPTION 'merchant insurance: unrounded % was not refused: %', amt, v;
    END IF;
  END LOOP;
  v := public.merchant_insurance_topup_request('NaN'::numeric, 'r', mu::text || '/1429.jpg');
  IF (v->>'ok')::boolean OR v->>'code' <> 'INVALID_AMOUNT' THEN RAISE EXCEPTION 'merchant insurance: NaN was not refused: %', v; END IF;
  v := public.merchant_insurance_topup_request('Infinity'::numeric, 'r', mu::text || '/1429.jpg');
  IF (v->>'ok')::boolean OR v->>'code' <> 'INVALID_AMOUNT' THEN RAISE EXCEPTION 'merchant insurance: Infinity was not refused: %', v; END IF;
  PERFORM set_config('role','none',true);
  SELECT count(*) INTO n FROM public.merchant_insurance_topups WHERE merchant_id = m1;
  IF n <> 0 THEN RAISE EXCEPTION 'merchant insurance: refused amounts wrote % rows', n; END IF;
  PERFORM set_config('role','authenticated',true);
  v := public.merchant_insurance_topup_request(10.99, 'r', mu::text || '/1429.jpg');
  IF NOT (v->>'ok')::boolean THEN RAISE EXCEPTION 'merchant insurance: exact 10.99 refused: %', v; END IF;
  PERFORM set_config('role','none',true);
  SELECT amount INTO amt FROM public.merchant_insurance_topups WHERE merchant_id = m1;
  IF amt <> 10.99 THEN RAISE EXCEPTION 'merchant insurance: stored amount % is not 10.99', amt; END IF;
END $$;
ROLLBACK;
