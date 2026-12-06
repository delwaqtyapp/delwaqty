-- 855: owner correction of an insurance balance.
-- Proves: only the owner adjusts; the adjustment writes one ledger row of kind
-- adjust and moves the balance; a retry with the same key posts once and a
-- reused key with other content is refused; it cannot go below zero or below the
-- captain reserved amount; a non-finite amount never goes in; a colliding insert
-- is undone rather than half-applied; the ceiling is empty by default, refuses a
-- non-finite value and binds once set; the audit and adjustment rows say whether
-- the switch was on; and the retained history cannot be erased, by UPDATE, DELETE
-- or TRUNCATE, and no client role holds TRUNCATE on it. Fixtures rolled back.
BEGIN;

-- A stand-in for the other session in step 4c: when armed, the adjustment insert
-- collides after the function's own key read has already run, which is the window
-- a real concurrent retry commits in. It raises the same SQLSTATE a unique key
-- raises, so the function's handler runs exactly as it would there.
CREATE OR REPLACE FUNCTION public._zz855_collide() RETURNS trigger LANGUAGE plpgsql AS $f$
BEGIN
  IF current_setting('zz855.collide', true) IS DISTINCT FROM 'armed' THEN RETURN NEW; END IF;
  PERFORM set_config('zz855.collide', 'fired', true);
  RAISE EXCEPTION 'duplicate key value violates unique constraint "insurance_adjustments_idem_key_key"'
    USING ERRCODE = 'unique_violation';
END $f$;
CREATE TRIGGER zz855_collide BEFORE INSERT ON public.insurance_adjustments
  FOR EACH ROW EXECUTE FUNCTION public._zz855_collide();

-- A stand-in for the second race in step 7: an owner lowering the ceiling while
-- a correction is between its first ceiling read and its account lock. The
-- account insert happens in exactly that window, so the trigger fires there and
-- changes the ceiling the way another committed session would.
CREATE OR REPLACE FUNCTION public._zz855_shift_ceiling() RETURNS trigger LANGUAGE plpgsql AS $f$
BEGIN
  IF current_setting('zz855.shift_ceiling', true) IS DISTINCT FROM 'armed' THEN RETURN NEW; END IF;
  PERFORM set_config('zz855.shift_ceiling', 'fired', true);
  UPDATE public.platform_settings SET insurance_adjust_ceiling = 5 WHERE id = 'default';
  RETURN NEW;
END $f$;
CREATE TRIGGER zz855_shift_ceiling BEFORE INSERT ON public.driver_insurance_accounts
  FOR EACH ROW EXECUTE FUNCTION public._zz855_shift_ceiling();

DO $$
DECLARE
  ow uuid := gen_random_uuid(); mu uuid := gen_random_uuid(); du uuid := gen_random_uuid();
  du2 uuid := gen_random_uuid();
  cu uuid := gen_random_uuid(); zu uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); d1 uuid := gen_random_uuid(); d2 uuid := gen_random_uuid();
  o uuid := gen_random_uuid();
  v jsonb; v2 jsonb; n integer; bal numeric; v_caught boolean; v_rows integer;
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[ow,mu,du,du2,cu,zu]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid', 'customer', '853 fixture',
           '+2010853'||lpad((row_number() over ())::text,5,'0')
      FROM unnest(ARRAY[ow,mu,du,du2,cu,zu]) x ON CONFLICT(id) DO NOTHING;
  UPDATE public.users SET role='owner' WHERE id=ow;
  INSERT INTO public.merchants(id, owner_user_id, name, status, is_open, delivery_fee, min_order,latitude,longitude)
    VALUES (m1, mu, '853 shop', 'active', true, 20, 20,30.0444,31.2357);
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES (d1, du, '853 captain','approved',true,true,true, ARRAY['parcel']::text[], 15, 20);
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES (d2, du2, '853 captain 2','approved',true,true,true, ARRAY['parcel']::text[], 15, 20);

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
    PERFORM public.owner_adjust_insurance_balance('merchant', m1, 50, 'merchant tries', 'm855-nonowner');
  EXCEPTION WHEN OTHERS THEN v_caught := true;
  END;
  PERFORM set_config('role','none',true);
  IF NOT v_caught THEN RAISE EXCEPTION '855: a non-owner adjusted a balance'; END IF;

  -- 2. owner adjusts a merchant while the switch is OFF: one ledger row, balance moves, switch state recorded
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.owner_adjust_insurance_balance('merchant', m1, -50, 'double approved top-up', 'm855-merchant-1');
  PERFORM set_config('role','none',true);
  IF COALESCE((v->>'ok')::boolean,false) IS NOT TRUE THEN RAISE EXCEPTION '855: owner adjust failed: %', v::text; END IF;
  SELECT balance INTO bal FROM public.merchant_insurance_accounts WHERE merchant_id = m1;
  IF bal <> 200 THEN RAISE EXCEPTION '855: merchant balance should be 200, got %', bal; END IF;
  SELECT count(*) INTO n FROM public.merchant_insurance_ledger WHERE merchant_id = m1 AND kind = 'adjust' AND amount = -50 AND actor_id = ow;
  IF n <> 1 THEN RAISE EXCEPTION '855: expected one adjust ledger row, got %', n; END IF;
  SELECT count(*) INTO n FROM public.insurance_adjustments WHERE holder_id = m1 AND NOT insurance_on;
  IF n <> 1 THEN RAISE EXCEPTION '855: the adjustment row must record the switch as off'; END IF;
  SELECT count(*) INTO n FROM public.audit_log WHERE action = 'INSURANCE_ADJUST' AND (after->>'insurance_on')::boolean IS FALSE;
  IF n < 1 THEN RAISE EXCEPTION '855: the audit row must record the switch as off'; END IF;

  SELECT count(*) INTO n FROM public.insurance_adjustments WHERE holder_id = m1 AND actor_role = 'owner';
  IF n <> 1 THEN RAISE EXCEPTION '855: the adjustment row must record the caller role (owner)'; END IF;
  SELECT count(*) INTO n FROM public.audit_log WHERE action = 'INSURANCE_ADJUST' AND after->>'actor_role' = 'owner';
  IF n < 1 THEN RAISE EXCEPTION '855: the audit row must record the caller role'; END IF;

  -- 3. same key and content again posts nothing; same key with other content is refused
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.owner_adjust_insurance_balance('merchant', m1, -50, 'double approved top-up', 'm855-merchant-1');
  v2 := public.owner_adjust_insurance_balance('merchant', m1, -60, 'other', 'm855-merchant-1');
  PERFORM set_config('role','none',true);
  IF (v->>'already')::boolean IS NOT TRUE THEN RAISE EXCEPTION '855: retry should report already: %', v::text; END IF;
  IF v2->>'code' IS DISTINCT FROM 'KEY_REUSED' THEN RAISE EXCEPTION '855: reused key must be refused: %', v2::text; END IF;
  SELECT balance INTO bal FROM public.merchant_insurance_accounts WHERE merchant_id = m1;
  IF bal <> 200 THEN RAISE EXCEPTION '855: retry moved the balance, got %', bal; END IF;

  -- 4. guards: below zero, below the captain's reserved amount, reason, bad party
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.owner_adjust_insurance_balance('merchant', m1, -500, 'too much', 'm855-merchant-2');
  IF v->>'code' IS DISTINCT FROM 'BELOW_ZERO' THEN RAISE EXCEPTION '855: below zero must be refused: %', v::text; END IF;
  v := public.owner_adjust_insurance_balance('driver', d1, -250, 'strip cover', 'm855-driver-1');
  IF v->>'code' IS DISTINCT FROM 'BELOW_RESERVED' THEN RAISE EXCEPTION '855: below reserved must be refused: %', v::text; END IF;
  v := public.owner_adjust_insurance_balance('driver', d1, 20, '', 'm855-driver-2');
  IF v->>'code' IS DISTINCT FROM 'REASON_REQUIRED' THEN RAISE EXCEPTION '855: reason is required: %', v::text; END IF;
  v := public.owner_adjust_insurance_balance('cashier', d1, 20, 'x y z', 'm855-driver-3');
  IF v->>'code' IS DISTINCT FROM 'INVALID_PARTY' THEN RAISE EXCEPTION '855: bad party must be refused: %', v::text; END IF;
  v := public.owner_adjust_insurance_balance('driver', d1, -200, 'wrong captain', 'm855-driver-4');
  PERFORM set_config('role','none',true);
  IF COALESCE((v->>'ok')::boolean,false) IS NOT TRUE THEN RAISE EXCEPTION '855: a valid captain debit failed: %', v::text; END IF;
  SELECT balance INTO bal FROM public.driver_insurance_accounts WHERE driver_id = d1;
  IF bal <> 100 THEN RAISE EXCEPTION '855: captain balance should be 100, got %', bal; END IF;

  -- 4b. a non-finite amount never goes in: NaN sorts above every number, so it
  -- passes the zero test, the floor, the reserved test and a NULL ceiling, and a
  -- numeric(12,2) balance column would store it
  SELECT count(*) INTO n FROM public.insurance_adjustments WHERE holder_id = d1;
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.owner_adjust_insurance_balance('driver', d1, 'NaN'::numeric, 'nan amount', 'm855-nan-1');
  IF v->>'code' IS DISTINCT FROM 'INVALID_AMOUNT' THEN RAISE EXCEPTION '855: NaN must be refused: %', v::text; END IF;
  v := public.owner_adjust_insurance_balance('driver', d1, 'Infinity'::numeric, 'infinite amount', 'm855-inf-1');
  IF v->>'code' IS DISTINCT FROM 'INVALID_AMOUNT' THEN RAISE EXCEPTION '855: Infinity must be refused: %', v::text; END IF;
  v := public.owner_adjust_insurance_balance('driver', d1, '-Infinity'::numeric, 'minus infinite amount', 'm855-ninf-1');
  IF v->>'code' IS DISTINCT FROM 'INVALID_AMOUNT' THEN RAISE EXCEPTION '855: -Infinity must be refused: %', v::text; END IF;
  PERFORM set_config('role','none',true);
  SELECT balance INTO bal FROM public.driver_insurance_accounts WHERE driver_id = d1;
  IF bal <> 100 THEN RAISE EXCEPTION '855: a refused non-finite amount moved the captain balance to %', bal; END IF;
  IF (SELECT count(*) FROM public.insurance_adjustments WHERE holder_id = d1) <> n THEN
    RAISE EXCEPTION '855: a refused non-finite amount wrote an adjustment row';
  END IF;

  -- 4c. a colliding insert is undone, not half-applied: the stand-in trigger
  -- makes the adjustment insert collide after the key reads have run, which is
  -- the window a concurrent retry for another holder commits in
  SELECT count(*) INTO n FROM public.driver_insurance_ledger WHERE driver_id = d1;
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  PERFORM set_config('zz855.collide','armed',true);
  v := public.owner_adjust_insurance_balance('driver', d1, 10, 'colliding retry', 'm855-collide-1');
  PERFORM set_config('zz855.collide','off',true);
  PERFORM set_config('role','none',true);
  IF v->>'code' IS DISTINCT FROM 'KEY_REUSED' THEN RAISE EXCEPTION '855: a colliding insert must be refused: %', v::text; END IF;
  SELECT balance INTO bal FROM public.driver_insurance_accounts WHERE driver_id = d1;
  IF bal <> 100 THEN RAISE EXCEPTION '855: a colliding insert left the captain balance at % instead of undoing it', bal; END IF;
  IF (SELECT count(*) FROM public.driver_insurance_ledger WHERE driver_id = d1) <> n THEN
    RAISE EXCEPTION '855: a colliding insert left a ledger row behind';
  END IF;
  IF EXISTS (SELECT 1 FROM public.insurance_adjustments WHERE idem_key = 'm855-collide-1') THEN
    RAISE EXCEPTION '855: a colliding insert left an adjustment row behind';
  END IF;

  -- 5. the ceiling is empty by default, then binds once the owner sets it; switch state follows the switch
  IF (SELECT insurance_adjust_ceiling FROM public.platform_settings WHERE id = 'default') IS NOT NULL THEN
    RAISE EXCEPTION '855: the ceiling must start empty';
  END IF;
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.set_insurance_adjust_ceiling(100, 'ceiling for corrections');
  IF COALESCE((v->>'ok')::boolean,false) IS NOT TRUE THEN RAISE EXCEPTION '855: owner could not set the ceiling: %', v::text; END IF;
  v := public.owner_adjust_insurance_balance('merchant', m1, 150, 'over ceiling', 'm855-merchant-3');
  IF v->>'code' IS DISTINCT FROM 'ABOVE_CEILING' THEN RAISE EXCEPTION '855: ceiling must bind: %', v::text; END IF;
  -- 5b. the ceiling refuses a non-finite value too, by the function and by a
  -- direct update: an Infinity ceiling would let every amount through, and a NaN
  -- ceiling beats every comparison the ceiling check makes
  v := public.set_insurance_adjust_ceiling('Infinity'::numeric, 'infinite ceiling');
  IF v->>'code' IS DISTINCT FROM 'INVALID_VALUE' THEN RAISE EXCEPTION '855: an infinite ceiling must be refused: %', v::text; END IF;
  v := public.set_insurance_adjust_ceiling('NaN'::numeric, 'nan ceiling');
  IF v->>'code' IS DISTINCT FROM 'INVALID_VALUE' THEN RAISE EXCEPTION '855: a NaN ceiling must be refused: %', v::text; END IF;
  PERFORM set_config('role','none',true);
  v_caught := false;
  BEGIN
    UPDATE public.platform_settings SET insurance_adjust_ceiling = 'NaN'::numeric WHERE id = 'default';
  EXCEPTION WHEN check_violation THEN v_caught := true;
  END;
  IF NOT v_caught THEN RAISE EXCEPTION '855: the table accepted a NaN ceiling'; END IF;
  v_caught := false;
  BEGIN
    UPDATE public.platform_settings SET insurance_adjust_ceiling = 'Infinity'::numeric WHERE id = 'default';
  EXCEPTION WHEN check_violation THEN v_caught := true;
  END;
  IF NOT v_caught THEN RAISE EXCEPTION '855: the table accepted an infinite ceiling'; END IF;
  IF (SELECT insurance_adjust_ceiling FROM public.platform_settings WHERE id = 'default') IS DISTINCT FROM 100 THEN
    RAISE EXCEPTION '855: a refused ceiling changed the stored ceiling';
  END IF;
  PERFORM set_config('role','none',true);
  UPDATE public.insurance_settings SET insurance_enabled = true WHERE id = 1;
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.owner_adjust_insurance_balance('merchant', m1, 40, 'wrong merchant correction', 'm855-merchant-4');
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

  -- 7. the ceiling is read again under the account lock. An owner lowering it
  -- while a correction waited on the account refuses that correction, instead of
  -- letting it post on the limit read before the wait.
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.set_insurance_adjust_ceiling(500, 'high ceiling before the race');
  PERFORM set_config('role','none',true);
  IF COALESCE((v->>'ok')::boolean,false) IS NOT TRUE THEN
    RAISE EXCEPTION '855: the owner could not set the ceiling before the race: %', v::text;
  END IF;
  PERFORM set_config('zz855.shift_ceiling', 'armed', true);
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.owner_adjust_insurance_balance('driver', d2, 50, 'admitted under the old ceiling', 'm855-race-ceiling');
  PERFORM set_config('role','none',true);
  PERFORM set_config('zz855.shift_ceiling', '', true);
  IF v->>'code' IS DISTINCT FROM 'CEILING_CHANGED' THEN
    RAISE EXCEPTION '855: a ceiling that moved under the lock must refuse, got %', v::text;
  END IF;
  IF EXISTS (SELECT 1 FROM public.insurance_adjustments WHERE idem_key = 'm855-race-ceiling') THEN
    RAISE EXCEPTION '855: the refused correction was recorded anyway';
  END IF;
  IF (SELECT balance FROM public.driver_insurance_accounts WHERE driver_id = d2) IS DISTINCT FROM 0 THEN
    RAISE EXCEPTION '855: the refused correction moved a balance';
  END IF;
  -- the same correction posts once the caller re-asks against the limit that is
  -- live now, so the refusal is a retry, not a wall
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.owner_adjust_insurance_balance('driver', d2, 4, 're-asked under the new ceiling', 'm855-race-ceiling-2');
  PERFORM set_config('role','none',true);
  IF COALESCE((v->>'ok')::boolean,false) IS NOT TRUE THEN
    RAISE EXCEPTION '855: the correction was not admitted under the new ceiling: %', v::text;
  END IF;
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  PERFORM public.set_insurance_adjust_ceiling(NULL, 'clear before the append-only checks');
  PERFORM set_config('role','none',true);

  -- The history has to outlive every writer, not only UPDATE and DELETE: a
  -- table-wide TRUNCATE would clear the request keys while the balances and the
  -- 749 ledger rows stayed, and a retry of an old key would post again.
  SELECT count(*) INTO v_rows FROM public.insurance_adjustments;
  v_caught := false;
  BEGIN
    UPDATE public.insurance_adjustments SET reason = 'edited';
  EXCEPTION WHEN OTHERS THEN v_caught := true;
  END;
  IF NOT v_caught THEN RAISE EXCEPTION '855: an adjustment row was updated'; END IF;
  v_caught := false;
  BEGIN
    DELETE FROM public.insurance_adjustments;
  EXCEPTION WHEN OTHERS THEN v_caught := true;
  END;
  IF NOT v_caught THEN RAISE EXCEPTION '855: an adjustment row was deleted'; END IF;
  v_caught := false;
  BEGIN
    TRUNCATE public.insurance_adjustments;
  EXCEPTION WHEN OTHERS THEN v_caught := true;
  END;
  IF NOT v_caught THEN RAISE EXCEPTION '855: insurance_adjustments was truncated'; END IF;
  IF (SELECT count(*) FROM public.insurance_adjustments) <> v_rows THEN
    RAISE EXCEPTION '855: the history changed while it was refusing to be erased';
  END IF;
  IF has_table_privilege('service_role', 'public.insurance_adjustments', 'TRUNCATE')
     OR has_table_privilege('authenticated', 'public.insurance_adjustments', 'TRUNCATE')
     OR has_table_privilege('anon', 'public.insurance_adjustments', 'TRUNCATE') THEN
    RAISE EXCEPTION '855: a client role still holds TRUNCATE on insurance_adjustments';
  END IF;

  RAISE NOTICE '855 ok: owner-only adjust writes one adjust ledger row, retries post once, guards hold, ceiling empty then binding and re-read under the lock, switch state recorded, history cannot be erased';
END $$;

ROLLBACK;
