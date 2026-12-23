-- 853: the platform switch and the completed insurance wallets.
-- Proves: the switch and 749's flag stay equal both ways; off stops new top-ups
-- but never strands a balance (settlement request still works); turning off
-- while balances exist is a confirmed warning with the holdings named; every
-- flip is logged; the overviews follow the visibility rule; a single order's
-- shortfall can be accepted once and reserves what the captain can cover.
-- Fixtures rolled back.
BEGIN;

DO $$
DECLARE
  ow uuid := gen_random_uuid(); mu uuid := gen_random_uuid(); du uuid := gen_random_uuid();
  cu uuid := gen_random_uuid(); zu uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); d1 uuid := gen_random_uuid(); o uuid := gen_random_uuid();
  v jsonb; n integer; v_bool boolean; v_caught boolean;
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

  -- 1. the switch starts equal to 749's flag, and 749 ships it off
  UPDATE public.insurance_settings SET insurance_enabled = false WHERE id = 1;
  IF public.platform_feature_enabled('insurance') THEN
    RAISE EXCEPTION '853: the switch must follow insurance_settings (off)';
  END IF;
  IF public.platform_feature_enabled('no_such_feature') THEN
    RAISE EXCEPTION '853: an unknown feature must read as off';
  END IF;

  -- 2. only the owner flips it
  PERFORM set_config('request.jwt.claim.sub', mu::text, true);
  PERFORM set_config('role','authenticated',true);
  v_caught := false;
  BEGIN
    PERFORM public.set_platform_feature('insurance', true, 'merchant tries');
  EXCEPTION WHEN OTHERS THEN v_caught := true;
  END;
  PERFORM set_config('role','none',true);
  IF NOT v_caught THEN RAISE EXCEPTION '853: a non-owner flipped the switch'; END IF;

  -- 3. owner turns it on: 749's flag follows, one log row
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  -- 1170: two keys now, one per side, and the single 'insurance' key is derived:
  -- setting it returns DERIVED_KEY and changes nothing. The owner flips both.
  v := public.set_platform_feature('insurance_captain', true, '853 on: captain');
  PERFORM set_config('role','none',true);
  IF COALESCE((v->>'ok')::boolean,false) IS NOT TRUE THEN RAISE EXCEPTION '853: owner could not turn the captain switch on: %', COALESCE(v->>'code', v::text); END IF;
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.set_platform_feature('insurance_merchant', true, '853 on: merchant');
  PERFORM set_config('role','none',true);
  IF COALESCE((v->>'ok')::boolean,false) IS NOT TRUE THEN RAISE EXCEPTION '853: owner could not turn the merchant switch on: %', COALESCE(v->>'code', v::text); END IF;
  IF NOT public._insurance_enabled() OR NOT public._merchant_insurance_enabled() THEN RAISE EXCEPTION '853: the 749 flags did not follow the switches'; END IF;
  SELECT count(*) INTO n FROM public.platform_feature_log WHERE feature_key IN ('insurance_captain','insurance_merchant') AND enabled AND actor_id=ow;
  IF n <> 2 THEN RAISE EXCEPTION '853: expected one log row per flip on, got %', n; END IF;

  -- 4. flipping through 749's own owner RPC moves the switch too and is logged
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  PERFORM public.owner_set_insurance_enabled(false, '853 via 749 rpc');
  PERFORM set_config('role','none',true);
  IF public.platform_feature_enabled('insurance') THEN RAISE EXCEPTION '853: the switch did not follow owner_set_insurance_enabled'; END IF;
  SELECT count(*) INTO n FROM public.platform_feature_log WHERE feature_key='insurance' AND NOT enabled;
  IF n <> 1 THEN RAISE EXCEPTION '853: the 749 path must log too, got %', n; END IF;
  -- 1170: the merchant switch is a separate key and 749's setter moves only the
  -- captain side. Turn the merchant side off through its own key, or step 5
  -- would be asserting the captain switch against a merchant top-up.
  IF NOT public._merchant_insurance_enabled() THEN
    RAISE EXCEPTION '853: 749''s captain setter must not move the merchant switch';
  END IF;
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.set_platform_feature('insurance_merchant', false, '853 merchant off for step 5');
  PERFORM set_config('role','none',true);
  IF COALESCE((v->>'ok')::boolean,false) IS NOT TRUE THEN RAISE EXCEPTION '853: could not turn the merchant switch off: %', COALESCE(v->>'code', v::text); END IF;

  -- 5. off: no new top-up, either side
  v_caught := false;
  BEGIN
    INSERT INTO public.driver_insurance_topups(driver_id, amount, requested_by) VALUES (d1, 500, du);
  EXCEPTION WHEN OTHERS THEN v_caught := (SQLERRM LIKE '%INSURANCE_DISABLED%');
  END;
  IF NOT v_caught THEN RAISE EXCEPTION '853: a captain top-up got in while insurance is off'; END IF;
  v_caught := false;
  BEGIN
    INSERT INTO public.merchant_insurance_topups(merchant_id, amount, requested_by) VALUES (m1, 500, mu);
  EXCEPTION WHEN OTHERS THEN v_caught := (SQLERRM LIKE '%INSURANCE_DISABLED%');
  END;
  IF NOT v_caught THEN RAISE EXCEPTION '853: a merchant top-up got in while insurance is off'; END IF;

  -- 6. off with no money in the wallet: hidden. With money: visible, so he can get it out.
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.driver_insurance_overview();
  PERFORM set_config('role','none',true);
  IF (v->>'visible')::boolean THEN RAISE EXCEPTION '853: an empty captain wallet must be hidden while off: %', v::text; END IF;
  INSERT INTO public.driver_insurance_accounts(driver_id, balance, reserved) VALUES (d1, 300, 0)
    ON CONFLICT (driver_id) DO UPDATE SET balance = 300, reserved = 0;
  INSERT INTO public.merchant_insurance_accounts(merchant_id, balance) VALUES (m1, 250)
    ON CONFLICT (merchant_id) DO UPDATE SET balance = 250;
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.driver_insurance_overview();
  PERFORM set_config('role','none',true);
  IF NOT (v->>'visible')::boolean OR (v->>'enabled')::boolean THEN
    RAISE EXCEPTION '853: a captain with 300 inside must still see his wallet while off: %', v::text;
  END IF;
  PERFORM set_config('request.jwt.claim.sub', mu::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.merchant_insurance_overview();
  PERFORM set_config('role','none',true);
  IF NOT (v->>'visible')::boolean OR (v->>'balance')::numeric <> 250 THEN
    RAISE EXCEPTION '853: a merchant with 250 inside must still see his wallet while off: %', v::text;
  END IF;

  -- 7. the money is reachable while off: the settlement request goes through
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.request_insurance_settlement(now() + interval '1 day', '01000000853');
  PERFORM set_config('role','none',true);
  IF COALESCE((v->>'ok')::boolean,false) IS NOT TRUE OR (v->>'amount')::numeric <> 300 THEN
    RAISE EXCEPTION '853: a captain must be able to settle his 300 while insurance is off: %', v::text;
  END IF;

  -- 8. turning off with balances is a confirmed warning naming what stays reachable
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.set_platform_feature('insurance_captain', true, '853 on again');
  v := public.set_platform_feature('insurance_merchant', true, '853 on again: merchant');
  v := public.set_platform_feature('insurance_captain', false, '853 off with money');
  PERFORM set_config('role','none',true);
  -- 1170: each key now names only its own side, so the captain key reports the
  -- captain's holding (1 account with 300) instead of both sides added up.
  IF v->>'code' IS DISTINCT FROM 'CONFIRM_HOLDINGS' OR (v->'holdings'->>'captains')::integer < 1 THEN
    RAISE EXCEPTION '853: off with balances must ask for confirmation and name them: %', v::text;
  END IF;
  IF NOT public.platform_feature_enabled('insurance_captain') THEN RAISE EXCEPTION '853: the unconfirmed flip must change nothing'; END IF;
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.set_platform_feature('insurance_captain', false, '853 off confirmed', true);
  v := public.set_platform_feature('insurance_merchant', false, '853 off confirmed: merchant', true);
  PERFORM set_config('role','none',true);
  IF COALESCE((v->>'ok')::boolean,false) IS NOT TRUE OR public.platform_feature_enabled('insurance') OR public._merchant_insurance_enabled() THEN
    RAISE EXCEPTION '853: the confirmed flip off failed: %', v::text;
  END IF;

  -- 9. single-order shortfall acceptance (switch on): captain has 300 reserved 0, goods 500
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  PERFORM public.set_platform_feature('insurance_captain', true, '853 on for acceptance');
  PERFORM public.set_platform_feature('insurance_merchant', true, '853 on for acceptance: merchant');
  PERFORM set_config('role','none',true);
  INSERT INTO public.orders(id,user_id,merchant_id,merchant_name,status,payment_status,payment_method,subtotal,delivery_fee,total_amount)
    VALUES (o, cu, m1, '853 shop', 'pending', 'pending', 'cash', 500, 20, 520);
  UPDATE public.orders SET driver_id = d1 WHERE id = o;
  PERFORM set_config('request.jwt.claim.sub', mu::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.order_insurance_cover(o);
  PERFORM set_config('role','none',true);
  IF (v->>'applies')::boolean IS NOT TRUE OR (v->>'goods')::numeric <> 500 THEN
    RAISE EXCEPTION '853: cover read wrong: %', v::text;
  END IF;
  PERFORM set_config('request.jwt.claim.sub', mu::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.merchant_accept_order_shortfall(o);
  PERFORM set_config('role','none',true);
  IF COALESCE((v->>'ok')::boolean,false) IS NOT TRUE THEN RAISE EXCEPTION '853: acceptance failed: %', v::text; END IF;
  SELECT shortfall INTO v_bool FROM (SELECT (shortfall > 0) AS shortfall FROM public.order_insurance_acceptances WHERE order_id = o) s;
  IF v_bool IS NOT TRUE THEN RAISE EXCEPTION '853: the acceptance row is missing or has no shortfall'; END IF;
  SELECT count(*) INTO n FROM public.order_insurance_acceptances WHERE order_id = o AND shortfall = 500 - covered;
  IF n <> 1 THEN RAISE EXCEPTION '853: covered + shortfall must equal the goods'; END IF;
  -- a second accept is a no-op
  PERFORM set_config('request.jwt.claim.sub', mu::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.merchant_accept_order_shortfall(o);
  PERFORM set_config('role','none',true);
  IF (v->>'already')::boolean IS NOT TRUE THEN RAISE EXCEPTION '853: a second acceptance must be a no-op: %', v::text; END IF;
  SELECT count(*) INTO n FROM public.order_insurance_acceptances WHERE order_id = o;
  IF n <> 1 THEN RAISE EXCEPTION '853: acceptance recorded twice'; END IF;
  -- a stranger cannot accept for this merchant's order
  PERFORM set_config('request.jwt.claim.sub', zu::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.merchant_accept_order_shortfall(o);
  PERFORM set_config('role','none',true);
  IF COALESCE((v->>'ok')::boolean,false) THEN RAISE EXCEPTION '853: a non-merchant accepted a shortfall: %', v::text; END IF;

  RAISE NOTICE '853 ok: switch and 749 flag agree both ways, off blocks new top-ups but never strands a balance, off with money is a confirmed warning, every flip is logged, single-order shortfall is accepted once';
END $$;

ROLLBACK;
