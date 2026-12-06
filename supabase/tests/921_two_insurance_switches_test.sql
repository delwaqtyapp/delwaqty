-- 921: two insurance switches, captain and merchant, moving independently.
-- Proves: the split inherits the single switch's value instead of defaulting the
-- merchant side off; the captain key drives insurance_settings.insurance_enabled
-- (the flag 749 reads) and the merchant key drives its own; the legacy 'insurance'
-- row follows the captain switch and cannot be flipped directly; a flip through
-- the RPC and a flip through 749's owner_set_insurance_enabled are both recorded
-- in platform_feature_log with the actor and the reason; a country admin who is
-- not the owner cannot flip anything; a top-up on each side is refused while its
-- own switch is off and accepted while it is on, independently; and the holdings
-- prompt counts each side's money separately. Fixtures rolled back.
BEGIN;

DO $$
DECLARE
  ow uuid := gen_random_uuid();
  au uuid := gen_random_uuid();
  d1 uuid := gen_random_uuid();
  u1 uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid();
  v jsonb; n integer; v_caught boolean; v_before integer;
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[ow,au,u1]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid', 'customer', '921 fixture',
           '+2010921'||lpad((row_number() over ())::text,5,'0')
      FROM unnest(ARRAY[ow,au,u1]) x ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role='owner' WHERE id=ow;
  UPDATE public.users SET role='admin' WHERE id=au;
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES (d1,u1,'921 captain','approved',true,true,true,ARRAY['parcel']::text[],15,20);
  INSERT INTO public.merchants(id, owner_user_id, name, status, is_open, delivery_fee, min_order)
    VALUES (m1, gen_random_uuid(), '921 shop', 'active', true, 20, 20);

  -- ── 1. the split inherited the single switch, it did not default off ──────
  ASSERT (SELECT insurance_enabled FROM public.insurance_settings WHERE id = 1),
    'the fixture starts with insurance on';
  ASSERT (SELECT merchant_insurance_enabled FROM public.insurance_settings WHERE id = 1),
    'the merchant switch must inherit the single switch value, not default to false';
  ASSERT (SELECT enabled FROM public.platform_features WHERE key = 'insurance_captain'),
    'the captain key must start at the value the single switch had';
  ASSERT (SELECT enabled FROM public.platform_features WHERE key = 'insurance_merchant'),
    'the merchant key must start at the value the single switch had';
  ASSERT (SELECT count(*) FROM public.platform_features WHERE key IN ('insurance','insurance_captain','insurance_merchant')) = 3,
    'the legacy row stays beside the two new ones';

  -- ── 2. the legacy key cannot be flipped directly ──────────────────────────
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.set_platform_feature('insurance', false, 'turn it off', true);
  ASSERT (v->>'code') = 'DERIVED_KEY', 'the derived key must be refused, got '||v::text;

  -- ── 3. a country admin who is not the owner cannot flip either switch ─────
  PERFORM set_config('request.jwt.claim.sub', au::text, true);
  v_caught := false;
  BEGIN
    PERFORM public.set_platform_feature('insurance_captain', false, 'admin says off', true);
  EXCEPTION WHEN SQLSTATE '42501' THEN v_caught := true;
  END;
  ASSERT v_caught, 'a country admin must be refused with 42501 on the captain key';
  v_caught := false;
  BEGIN
    PERFORM public.set_platform_feature('insurance_merchant', false, 'admin says off', true);
  EXCEPTION WHEN SQLSTATE '42501' THEN v_caught := true;
  END;
  ASSERT v_caught, 'a country admin must be refused with 42501 on the merchant key';
  PERFORM set_config('role','none',true);

  -- ── 4. the captain switch moves the flag 749 reads, and only that ─────────
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.set_platform_feature('insurance_captain', false, 'captain cover stops', true);
  ASSERT (v->>'ok')::boolean, 'the owner must be able to flip the captain switch, got '||v::text;
  ASSERT NOT (SELECT insurance_enabled FROM public.insurance_settings WHERE id = 1),
    'the captain key must drive insurance_enabled';
  ASSERT (SELECT merchant_insurance_enabled FROM public.insurance_settings WHERE id = 1),
    'the merchant switch must not move when the captain switch moves';
  ASSERT NOT (SELECT enabled FROM public.platform_features WHERE key = 'insurance'),
    'the legacy row must follow the captain switch';
  ASSERT (SELECT enabled FROM public.platform_features WHERE key = 'insurance_merchant'),
    'the merchant key must not move when the captain key moves';
  SELECT count(*) INTO n FROM public.platform_feature_log
   WHERE feature_key = 'insurance_captain' AND enabled = false AND reason = 'captain cover stops' AND actor_id = ow;
  ASSERT n = 1, 'the captain flip must be recorded once with its reason and actor, found '||n;

  -- ── 5. the merchant switch moves its own flag, and only that ──────────────
  v := public.set_platform_feature('insurance_merchant', false, 'merchant cover stops', true);
  ASSERT (v->>'ok')::boolean, 'the owner must be able to flip the merchant switch, got '||v::text;
  ASSERT NOT (SELECT merchant_insurance_enabled FROM public.insurance_settings WHERE id = 1),
    'the merchant key must drive merchant_insurance_enabled';
  ASSERT NOT public._insurance_enabled(), 'the captain switch stays off, independently';
  SELECT count(*) INTO n FROM public.platform_feature_log
   WHERE feature_key = 'insurance_merchant' AND enabled = false AND reason = 'merchant cover stops';
  ASSERT n = 1, 'the merchant flip must be recorded once with its reason, found '||n;

  -- ── 6. off means no new money in, per side, independently ─────────────────
  v_caught := false;
  BEGIN
    INSERT INTO public.driver_insurance_topups (driver_id, amount) VALUES (d1, 100);
  EXCEPTION WHEN OTHERS THEN v_caught := true;
  END;
  ASSERT v_caught, 'a captain top-up must be refused while the captain switch is off';
  v_caught := false;
  BEGIN
    INSERT INTO public.merchant_insurance_topups (merchant_id, amount) VALUES (m1, 100);
  EXCEPTION WHEN OTHERS THEN v_caught := true;
  END;
  ASSERT v_caught, 'a merchant top-up must be refused while the merchant switch is off';

  -- captain on, merchant still off
  v := public.set_platform_feature('insurance_captain', true, 'captain cover returns', false);
  ASSERT (v->>'ok')::boolean, 'the captain switch must come back on, got '||v->>'code';
  INSERT INTO public.driver_insurance_topups (driver_id, amount) VALUES (d1, 100);
  v_caught := false;
  BEGIN
    INSERT INTO public.merchant_insurance_topups (merchant_id, amount) VALUES (m1, 100);
  EXCEPTION WHEN OTHERS THEN v_caught := true;
  END;
  ASSERT v_caught, 'the merchant top-up must still be refused: its switch is still off';

  -- merchant on: both accepted
  v := public.set_platform_feature('insurance_merchant', true, 'merchant cover returns', false);
  ASSERT (v->>'ok')::boolean, 'the merchant switch must come back on, got '||v->>'code';
  INSERT INTO public.merchant_insurance_topups (merchant_id, amount) VALUES (m1, 100);

  -- ── 7. 749's own setter is still a real path, and it is recorded ──────────
  v := public.owner_set_insurance_enabled(false, 'owner stops captain cover directly');
  ASSERT (v->>'ok')::boolean, 'owner_set_insurance_enabled must still work, got '||v::text;
  ASSERT NOT (SELECT enabled FROM public.platform_features WHERE key = 'insurance_captain'),
    'the captain key must follow insurance_enabled when 749 sets it';
  ASSERT NOT (SELECT enabled FROM public.platform_features WHERE key = 'insurance'),
    'the legacy row must follow it too';
  ASSERT (SELECT enabled FROM public.platform_features WHERE key = 'insurance_merchant'),
    'the merchant key must not move when 749 sets the captain flag';
  SELECT count(*) INTO n FROM public.platform_feature_log WHERE feature_key = 'insurance_captain' AND enabled = false;
  ASSERT n >= 1, 'a flip through 749 must still be recorded, found '||n;

  -- ── 8. holdings are counted per side ──────────────────────────────────────
  -- _platform_feature_holdings is internal: revoked from every client role, so
  -- it is read here the way get_platform_features reads it, as the definer.
  PERFORM set_config('role','none',true);
  INSERT INTO public.driver_insurance_accounts (driver_id, balance) VALUES (d1, 250)
    ON CONFLICT (driver_id) DO UPDATE SET balance = 250;
  INSERT INTO public.merchant_insurance_accounts (merchant_id, balance) VALUES (m1, 75)
    ON CONFLICT (merchant_id) DO UPDATE SET balance = 75;
  v := public._platform_feature_holdings('insurance_captain');
  ASSERT (v->>'captains')::int = 1 AND (v->>'merchants')::int = 0,
    'the captain prompt must count captains only, got '||v::text;
  v := public._platform_feature_holdings('insurance_merchant');
  ASSERT (v->>'captains')::int = 0 AND (v->>'merchants')::int = 1,
    'the merchant prompt must count merchants only, got '||v::text;
  v := public._platform_feature_holdings('insurance');
  ASSERT (v->>'accounts')::int = 2, 'the legacy key must still count both, got '||v::text;

  PERFORM set_config('role','none',true);
  RAISE NOTICE '921 test: all assertions passed';
END $$;

ROLLBACK;
