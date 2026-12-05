-- 855: owner correction of an insurance balance.
-- Proves: only the owner adjusts; the adjustment writes one ledger row of kind
-- adjust and moves the balance; a retry with the same key posts once and a
-- reused key with other content is refused; it cannot go below zero or below the
-- captain reserved amount; the ceiling is empty by default and binds once set;
-- the audit and adjustment rows say whether the switch was on. Fixtures rolled back.
BEGIN;

DO $$
DECLARE
  ow uuid := gen_random_uuid(); mu uuid := gen_random_uuid(); du uuid := gen_random_uuid();
  cu uuid := gen_random_uuid(); zu uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); d1 uuid := gen_random_uuid(); o uuid := gen_random_uuid();
  v jsonb; v2 jsonb; n integer; bal numeric; v_caught boolean;
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[ow,mu,du,cu,zu]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid', 'customer', '853 fixture',
           '+2010853'||lpad((row_number() over ())::text,5,'0')
      FROM unnest(ARRAY[ow,mu,du,cu,zu]) x ON CONFLICT(id) DO NOTHING;
  UPDATE public.users SET role='owner' WHERE id=ow;
  INSERT INTO public.merchants(id, owner_user_id, name, status, is_open, delivery_fee, min_order)
    VALUES (m1, mu, '853 shop', 'active', true, 20, 20);
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES (d1, du, '853 captain','approved',true,true,true, ARRAY['parcel']::text[], 15, 20);

  -- the holders start with a balance
  INSERT INTO public.driver_insurance_accounts(driver_id, balance, reserved) VALUES (d1, 300, 100)
    ON CONFLICT (driver_id) DO UPDATE SET balance = 300, reserved = 100;
  INSERT INTO public.merchant_insurance_accounts(merchant_id, balance) VALUES (m1, 250)
    ON CONFLICT (merchant_id) DO UPDATE SET balance = 250;
  UPDATE public.insurance_settings SET insurance_enabled = false WHERE id = 1;

  -- 1. a non-owner cannot adjust, and nothing moves
  PERFORM set_config('request.jwt.claim.sub', mu::text, true);
  PERFORM set_config('role','authenticated',true);
  v_caught := false;
  BEGIN
    PERFORM public.owner_adjust_insurance_balance('merchant', m1, 50, 'merchant tries', 'key-855-nonowner');
  EXCEPTION WHEN OTHERS THEN v_caught := true;
  END;
  PERFORM set_config('role','none',true);
  IF NOT v_caught THEN RAISE EXCEPTION '855: a non-owner adjusted a balance'; END IF;

  -- 2. owner adjusts a merchant while the switch is OFF: one ledger row, balance moves, switch state recorded
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.owner_adjust_insurance_balance('merchant', m1, -50, 'double approved top-up', 'key-855-merchant-1');
  PERFORM set_config('role','none',true);
  IF COALESCE((v->>'ok')::boolean,false) IS NOT TRUE THEN RAISE EXCEPTION '855: owner adjust failed: %', v::text; END IF;
  SELECT balance INTO bal FROM public.merchant_insurance_accounts WHERE merchant_id = m1;
  IF bal <> 200 THEN RAISE EXCEPTION '855: merchant balance should be 200, got %', bal; END IF;
  SELECT count(*) INTO n FROM public.merchant_insurance_ledger WHERE merchant_id = m1 AND kind = 'adjust' AND amount = -50 AND actor_id = ow;
  IF n <> 1 THEN RAISE EXCEPTION '855: expected one adjust ledger row, got %', n; END IF;
  SELECT count(*) INTO n FROM public.insurance_adjustments WHERE holder_id = m1 AND NOT insurance_on;
  IF n <> 1 THEN RAISE EXCEPTION '855: the adjustment row must record the switch as off'; END IF;
  SELECT count(*) INTO n FROM public.audit_log WHERE action = 'INSURANCE_ADJUST' AND (details->>'insurance_on')::boolean IS FALSE;
  IF n < 1 THEN RAISE EXCEPTION '855: the audit row must record the switch as off'; END IF;

  SELECT count(*) INTO n FROM public.insurance_adjustments WHERE holder_id = m1 AND actor_role = 'owner';
  IF n <> 1 THEN RAISE EXCEPTION '855: the adjustment row must record the caller role (owner)'; END IF;
  SELECT count(*) INTO n FROM public.audit_log WHERE action = 'INSURANCE_ADJUST' AND details->>'actor_role' = 'owner';
  IF n < 1 THEN RAISE EXCEPTION '855: the audit row must record the caller role'; END IF;

  -- 3. same key and content again posts nothing; same key with other content is refused
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.owner_adjust_insurance_balance('merchant', m1, -50, 'double approved top-up', 'key-855-merchant-1');
  v2 := public.owner_adjust_insurance_balance('merchant', m1, -60, 'other', 'key-855-merchant-1');
  PERFORM set_config('role','none',true);
  IF (v->>'already')::boolean IS NOT TRUE THEN RAISE EXCEPTION '855: retry should report already: %', v::text; END IF;
  IF v2->>'code' <> 'KEY_REUSED' THEN RAISE EXCEPTION '855: reused key must be refused: %', v2::text; END IF;
  SELECT balance INTO bal FROM public.merchant_insurance_accounts WHERE merchant_id = m1;
  IF bal <> 200 THEN RAISE EXCEPTION '855: retry moved the balance, got %', bal; END IF;

  -- 4. guards: below zero, below the captain's reserved amount, reason, bad party
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.owner_adjust_insurance_balance('merchant', m1, -500, 'too much', 'key-855-merchant-2');
  IF v->>'code' <> 'BELOW_ZERO' THEN RAISE EXCEPTION '855: below zero must be refused: %', v::text; END IF;
  v := public.owner_adjust_insurance_balance('driver', d1, -250, 'strip cover', 'key-855-driver-1');
  IF v->>'code' <> 'BELOW_RESERVED' THEN RAISE EXCEPTION '855: below reserved must be refused: %', v::text; END IF;
  v := public.owner_adjust_insurance_balance('driver', d1, 20, '', 'key-855-driver-2');
  IF v->>'code' <> 'REASON_REQUIRED' THEN RAISE EXCEPTION '855: reason is required: %', v::text; END IF;
  v := public.owner_adjust_insurance_balance('cashier', d1, 20, 'x y z', 'key-855-driver-3');
  IF v->>'code' <> 'INVALID_PARTY' THEN RAISE EXCEPTION '855: bad party must be refused: %', v::text; END IF;
  v := public.owner_adjust_insurance_balance('driver', d1, -200, 'wrong captain', 'key-855-driver-4');
  PERFORM set_config('role','none',true);
  IF COALESCE((v->>'ok')::boolean,false) IS NOT TRUE THEN RAISE EXCEPTION '855: a valid captain debit failed: %', v::text; END IF;
  SELECT balance INTO bal FROM public.driver_insurance_accounts WHERE driver_id = d1;
  IF bal <> 100 THEN RAISE EXCEPTION '855: captain balance should be 100, got %', bal; END IF;

  -- 5. the ceiling is empty by default, then binds once the owner sets it; switch state follows the switch
  IF (SELECT insurance_adjust_ceiling FROM public.platform_settings WHERE id = 'default') IS NOT NULL THEN
    RAISE EXCEPTION '855: the ceiling must start empty';
  END IF;
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.set_insurance_adjust_ceiling(100, 'ceiling for corrections');
  IF COALESCE((v->>'ok')::boolean,false) IS NOT TRUE THEN RAISE EXCEPTION '855: owner could not set the ceiling: %', v::text; END IF;
  v := public.owner_adjust_insurance_balance('merchant', m1, 150, 'over ceiling', 'key-855-merchant-3');
  IF v->>'code' <> 'ABOVE_CEILING' THEN RAISE EXCEPTION '855: ceiling must bind: %', v::text; END IF;
  PERFORM set_config('role','none',true);
  UPDATE public.insurance_settings SET insurance_enabled = true WHERE id = 1;
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.owner_adjust_insurance_balance('merchant', m1, 40, 'wrong merchant correction', 'key-855-merchant-4');
  PERFORM set_config('role','none',true);
  IF (v->>'insurance_on')::boolean IS NOT TRUE THEN RAISE EXCEPTION '855: switch state on was not recorded: %', v::text; END IF;

  -- 6. only the owner sets the ceiling, by the function or by a direct update
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.set_insurance_adjust_ceiling(NULL, 'clear it again');
  PERFORM set_config('role','none',true);
  IF (SELECT insurance_adjust_ceiling FROM public.platform_settings WHERE id = 'default') IS NOT NULL THEN
    RAISE EXCEPTION '855: the owner could not clear the ceiling';
  END IF;
  -- the guard keys on the caller's id, so the update runs as the table owner
  -- (RLS out of the way) with a non-owner as the caller
  PERFORM set_config('request.jwt.claim.sub', cu::text, true);
  -- the guard fires on a change, not on the column appearing: a non-owner
  -- updating another column, or writing the ceiling to the value it already has
  -- (NULL here), must both succeed
  UPDATE public.platform_settings SET support_phone = COALESCE(support_phone, '000') WHERE id = 'default';
  UPDATE public.platform_settings SET insurance_adjust_ceiling = NULL, updated_at = now() WHERE id = 'default';
  UPDATE public.platform_settings SET insurance_adjust_ceiling = 77 WHERE id = 'default' AND false;
  v_caught := false;
  BEGIN
    UPDATE public.platform_settings SET insurance_adjust_ceiling = 5 WHERE id = 'default';
  EXCEPTION WHEN OTHERS THEN v_caught := true;
  END;
  IF NOT v_caught THEN RAISE EXCEPTION '855: a non-owner changed the ceiling directly'; END IF;
  PERFORM set_config('request.jwt.claim.sub', mu::text, true);
  PERFORM set_config('role','authenticated',true);
  v_caught := false;
  BEGIN
    PERFORM public.set_insurance_adjust_ceiling(999999, 'merchant tries');
  EXCEPTION WHEN OTHERS THEN v_caught := true;
  END;
  PERFORM set_config('role','none',true);
  IF NOT v_caught THEN RAISE EXCEPTION '855: a non-owner set the ceiling'; END IF;

  RAISE NOTICE '855 ok: owner-only adjust writes one adjust ledger row, retries post once, guards hold, ceiling empty then binding, switch state recorded';
END $$;

ROLLBACK;
