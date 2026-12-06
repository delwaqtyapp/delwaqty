-- 921: two insurance switches, captain and merchant, moving independently.
--
-- Proves: the merchant column and the two keys agree with the value the single
-- switch held at apply time (the copy is 921's `SET merchant_insurance_enabled =
-- insurance_enabled`; this test can only assert agreement with whatever the
-- source holds on the database it runs against, which on a fresh CI database is
-- false - the copy-from-true case is proved by measurement, not here, and the
-- migration header says so); the captain key drives insurance_settings.
-- insurance_enabled (the flag 749 reads) and the merchant key drives its own;
-- the legacy 'insurance' row follows the captain switch, cannot be flipped
-- directly, and is no longer returned by get_platform_features; a flip through
-- set_platform_feature is recorded in platform_feature_log and a flip through
-- 749's owner_set_insurance_enabled is recorded in activity_logs as
-- INSURANCE_TOGGLE (749's setter does not write platform_feature_log); a country
-- admin who is not the owner cannot flip anything; a top-up on each side is
-- refused with INSURANCE_DISABLED while its own switch is off and accepted while
-- it is on, independently; accepting an order shortfall is refused with
-- CAPTAIN_INSURANCE_OFF while the captain switch is off, because the hold it
-- takes comes out of the captain's cover; 749's merchant refund follows the
-- merchant switch, proved with the two switches set differently in both
-- directions; and the holdings prompt counts each side's money separately.
-- Fixtures rolled back.
BEGIN;

DO $$
DECLARE
  ow uuid := gen_random_uuid();   -- owner
  au uuid := gen_random_uuid();   -- country admin, not the owner
  u1 uuid := gen_random_uuid();   -- captain's user
  u2 uuid := gen_random_uuid();   -- shop owner's user
  d1 uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid();
  v jsonb; n integer; n2 integer; v_caught boolean; v_src boolean; v_cap boolean; v_msg text;
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[ow,au,u1,u2]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid', 'customer', '921 fixture',
           '+2010921'||lpad((row_number() over ())::text,5,'0')
      FROM unnest(ARRAY[ow,au,u1,u2]) x ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role='owner' WHERE id=ow;
  UPDATE public.users SET role='admin' WHERE id=au;
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES (d1,u1,'921 captain','approved',true,true,true,ARRAY['parcel']::text[],15,20);
  -- owner_user_id is a real fixture user: merchants_owner_user_id_fkey -> users(id).
  INSERT INTO public.merchants(id, owner_user_id, name, status, is_open, delivery_fee, min_order)
    VALUES (m1, u2, '921 shop', 'active', true, 20, 20);

  -- ── 1. the split agrees with the value the single switch held ─────────────
  -- Not "it is on": on a fresh database the single switch is off, and a copy
  -- from a false source is indistinguishable from a hardcoded false. What is
  -- asserted here is agreement with the source, which is what the copy makes.
  SELECT insurance_enabled INTO v_src FROM public.insurance_settings WHERE id = 1;
  ASSERT (SELECT merchant_insurance_enabled FROM public.insurance_settings WHERE id = 1) = v_src,
    'the merchant switch must hold the value the single switch held at apply time';
  ASSERT (SELECT enabled FROM public.platform_features WHERE key = 'insurance_captain') = v_src,
    'the captain key must start at the value the single switch had';
  ASSERT (SELECT enabled FROM public.platform_features WHERE key = 'insurance_merchant') = v_src,
    'the merchant key must start at the value the single switch had';
  ASSERT (SELECT count(*) FROM public.platform_features WHERE key IN ('insurance','insurance_captain','insurance_merchant')) = 3,
    'the legacy row stays beside the two new ones';

  -- Arrange ON through the owner RPC: the rest of this test needs a known state.
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.set_platform_feature('insurance_captain', true, 'arrange captain on', false);
  ASSERT (v->>'ok')::boolean, 'the owner must be able to turn the captain switch on, got '||v::text;
  v := public.set_platform_feature('insurance_merchant', true, 'arrange merchant on', false);
  ASSERT (v->>'ok')::boolean, 'the owner must be able to turn the merchant switch on, got '||v::text;

  -- ── 2. the legacy key cannot be flipped directly ──────────────────────────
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

  -- ── 4. the captain switch moves the flag 749 reads, and only that ─────────
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  v := public.set_platform_feature('insurance_captain', false, 'captain cover stops', true);
  ASSERT (v->>'ok')::boolean, 'the owner must be able to flip the captain switch, got '||v::text;
  PERFORM set_config('role','none',true);
  ASSERT NOT (SELECT insurance_enabled FROM public.insurance_settings WHERE id = 1),
    'the captain key must drive insurance_enabled';
  ASSERT (SELECT merchant_insurance_enabled FROM public.insurance_settings WHERE id = 1),
    'the merchant switch must not move when the captain switch moves';
  ASSERT NOT (SELECT enabled FROM public.platform_features WHERE key = 'insurance'),
    'the legacy row must follow the captain switch';
  ASSERT (SELECT enabled FROM public.platform_features WHERE key = 'insurance_merchant'),
    'the merchant key must not move when the captain key moves';
  SELECT count(*) INTO n FROM public.platform_feature_log
   WHERE feature_key = 'insurance_captain' AND enabled = false
     AND reason = 'captain cover stops' AND actor_id = ow;
  ASSERT n = 1, 'the captain flip must be recorded once with its reason and actor, found '||n;

  -- ── 5. the merchant switch moves its own flag, and only that ──────────────
  SELECT public._insurance_enabled() INTO v_cap;
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.set_platform_feature('insurance_merchant', false, 'merchant cover stops', true);
  ASSERT (v->>'ok')::boolean, 'the owner must be able to flip the merchant switch, got '||v::text;
  PERFORM set_config('role','none',true);
  ASSERT NOT (SELECT merchant_insurance_enabled FROM public.insurance_settings WHERE id = 1),
    'the merchant key must drive merchant_insurance_enabled';
  ASSERT public._insurance_enabled() = v_cap, 'the captain flag must not move when the merchant key moves';
  SELECT count(*) INTO n FROM public.platform_feature_log
   WHERE feature_key = 'insurance_merchant' AND enabled = false AND reason = 'merchant cover stops' AND actor_id = ow;
  ASSERT n = 1, 'the merchant flip must be recorded once with its reason, found '||n;

  -- ── 6. off means no new money in, per side, independently ─────────────────
  -- Both switches are off here. The top-up tables are revoked from client roles,
  -- so these inserts run as the test session; what is being tested is the
  -- BEFORE INSERT trigger, and it fires whatever the role. Each refusal must be
  -- the switch's own error, not a permission or constraint error.
  v_caught := false; v_msg := NULL;
  BEGIN
    INSERT INTO public.driver_insurance_topups (driver_id, amount, requested_by) VALUES (d1, 100, u1);
  EXCEPTION WHEN OTHERS THEN v_caught := true; GET STACKED DIAGNOSTICS v_msg = MESSAGE_TEXT; END;
  ASSERT v_caught AND v_msg = 'INSURANCE_DISABLED',
    'a captain top-up must be refused by the captain switch while it is off, got '||COALESCE(v_msg,'no error');
  v_caught := false; v_msg := NULL;
  BEGIN
    INSERT INTO public.merchant_insurance_topups (merchant_id, amount, requested_by) VALUES (m1, 100, u2);
  EXCEPTION WHEN OTHERS THEN v_caught := true; GET STACKED DIAGNOSTICS v_msg = MESSAGE_TEXT; END;
  ASSERT v_caught AND v_msg = 'INSURANCE_DISABLED',
    'a merchant top-up must be refused by the merchant switch while it is off, got '||COALESCE(v_msg,'no error');

  -- captain on, merchant still off
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.set_platform_feature('insurance_captain', true, 'captain cover returns', false);
  ASSERT (v->>'ok')::boolean, 'the captain switch must come back on, got '||v->>'code';
  PERFORM set_config('role','none',true);
  INSERT INTO public.driver_insurance_topups (driver_id, amount, requested_by) VALUES (d1, 100, u1);
  v_caught := false; v_msg := NULL;
  BEGIN
    INSERT INTO public.merchant_insurance_topups (merchant_id, amount, requested_by) VALUES (m1, 100, u2);
  EXCEPTION WHEN OTHERS THEN v_caught := true; GET STACKED DIAGNOSTICS v_msg = MESSAGE_TEXT; END;
  ASSERT v_caught AND v_msg = 'INSURANCE_DISABLED',
    'the merchant top-up must still be refused by its own switch, got '||COALESCE(v_msg,'no error');

  -- merchant on: both accepted
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.set_platform_feature('insurance_merchant', true, 'merchant cover returns', false);
  ASSERT (v->>'ok')::boolean, 'the merchant switch must come back on, got '||v->>'code';
  PERFORM set_config('role','none',true);
  INSERT INTO public.merchant_insurance_topups (merchant_id, amount, requested_by) VALUES (m1, 100, u2);

  -- ── 6b. shortfall acceptance takes the captain's cover, so the captain
  --        switch decides it, even though the merchant switch is the caller's ─
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.set_platform_feature('insurance_captain', false, 'captain cover stops again', true);
  ASSERT (v->>'ok')::boolean, 'the captain switch must go off again, got '||v::text;
  PERFORM set_config('request.jwt.claim.sub', u2::text, true);
  v := public.merchant_accept_order_shortfall(gen_random_uuid());
  ASSERT (v->>'code') = 'CAPTAIN_INSURANCE_OFF',
    'accepting a shortfall must be refused while the captain switch is off, got '||v::text;
  -- The guard is the switch and not the missing order: with the captain switch
  -- back on, the same call reaches the order lookup and says NOT_FOUND.
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  v := public.set_platform_feature('insurance_captain', true, 'captain cover returns again', false);
  ASSERT (v->>'ok')::boolean, 'the captain switch must come back on again, got '||v::text;
  PERFORM set_config('request.jwt.claim.sub', u2::text, true);
  v := public.merchant_accept_order_shortfall(gen_random_uuid());
  ASSERT (v->>'code') = 'NOT_FOUND',
    'with the captain switch on the shortfall call must reach the order lookup, got '||v::text;

  -- ── 7. 749's own setter is still a real path, and it is recorded ──────────
  -- 749's setter writes activity_logs (INSURANCE_TOGGLE), not
  -- platform_feature_log: only set_platform_feature writes that table.
  PERFORM set_config('role','none',true);
  SELECT count(*) INTO n2 FROM public.activity_logs WHERE action = 'INSURANCE_TOGGLE';
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.owner_set_insurance_enabled(false, 'owner stops captain cover directly');
  ASSERT (v->>'ok')::boolean, 'owner_set_insurance_enabled must still work, got '||v::text;
  PERFORM set_config('role','none',true);
  SELECT count(*) INTO n FROM public.activity_logs
   WHERE action = 'INSURANCE_TOGGLE' AND user_id = ow::text
     AND (details->>'enabled')::boolean = false
     AND details->>'reason' = 'owner stops captain cover directly';
  ASSERT n = 1, 'the 749 setter must record its own audit row, found '||n;
  ASSERT (SELECT count(*) FROM public.activity_logs WHERE action = 'INSURANCE_TOGGLE') = n2 + 1,
    'the 749 setter must add exactly one audit row';
  ASSERT NOT (SELECT enabled FROM public.platform_features WHERE key = 'insurance_captain'),
    'the captain key must follow insurance_enabled when 749 sets it';
  ASSERT NOT (SELECT enabled FROM public.platform_features WHERE key = 'insurance'),
    'the legacy row must follow it too';
  ASSERT (SELECT enabled FROM public.platform_features WHERE key = 'insurance_merchant'),
    'the merchant key must not move when 749 sets the captain flag';

  -- ── 8. holdings are counted per side, and the legacy row is out of the reader ─
  -- _platform_feature_holdings is internal: revoked from every client role, so
  -- it is read here the way get_platform_features reads it, as the definer.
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

  -- The legacy row is gone from the reader (the switch page renders every row it
  -- is given, so a derived row there is a button that cannot work), but it stays
  -- in the table because the captain trigger writes it.
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.get_platform_features();
  ASSERT (v->>'ok')::boolean, 'get_platform_features must answer the owner, got '||v::text;
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v->'features') e WHERE e->>'key' = 'insurance'),
    'the derived legacy row must not be returned by get_platform_features';
  ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(v->'features') e WHERE e->>'key' = 'insurance_captain'),
    'the captain switch must be returned';
  ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(v->'features') e WHERE e->>'key' = 'insurance_merchant'),
    'the merchant switch must be returned';
  PERFORM set_config('role','none',true);
  ASSERT (SELECT count(*) FROM public.platform_features WHERE key = 'insurance') = 1,
    'the legacy row itself must survive in the table';

  -- ── 9. THE SPLIT, PROVED: with the two switches set differently, each money
  --        path follows its own and ignores the other. This is the section that
  --        makes the two-switch design a design and not a coincidence.
  --        Step 7 left captain OFF and merchant ON.
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.admin_settle_customer_refund_from_merchant_insurance(gen_random_uuid(), 10, 'split check');
  ASSERT (v->>'code') = 'NOT_FOUND',
    'captain off / merchant on: the merchant refund must pass its own switch and stop at the order, got '||v::text;
  PERFORM set_config('role','none',true);
  v_caught := false; v_msg := NULL;
  BEGIN
    INSERT INTO public.driver_insurance_topups (driver_id, amount, requested_by) VALUES (d1, 50, u1);
  EXCEPTION WHEN OTHERS THEN v_caught := true; GET STACKED DIAGNOSTICS v_msg = MESSAGE_TEXT; END;
  ASSERT v_caught AND v_msg = 'INSURANCE_DISABLED',
    'captain off / merchant on: the captain path must still follow the captain switch, got '||COALESCE(v_msg,'no error');

  -- the mirror image: captain ON, merchant OFF
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.set_platform_feature('insurance_captain', true, 'split check: captain on', false);
  ASSERT (v->>'ok')::boolean, 'the captain switch must go on for the split check, got '||v::text;
  v := public.set_platform_feature('insurance_merchant', false, 'split check: merchant off', true);
  ASSERT (v->>'ok')::boolean, 'the merchant switch must go off for the split check, got '||v::text;
  v := public.admin_settle_customer_refund_from_merchant_insurance(gen_random_uuid(), 10, 'split check');
  -- 925 changed this answer from ok=true insurance_disabled=true to a refusal:
  -- the merchant asked for a refund and did not get one, so the answer must not
  -- render as success. The switch that stopped it is still the merchant one.
  ASSERT COALESCE((v->>'ok')::boolean, true) IS FALSE AND (v->>'code') = 'MERCHANT_INSURANCE_OFF',
    'captain on / merchant off: the merchant refund must be refused by the merchant switch with MERCHANT_INSURANCE_OFF, got '||v::text;
  PERFORM set_config('role','none',true);
  INSERT INTO public.driver_insurance_topups (driver_id, amount, requested_by) VALUES (d1, 50, u1);
  ASSERT NOT public._merchant_insurance_enabled(), 'the merchant switch stays off for the next reader';

  PERFORM set_config('role','none',true);
  RAISE NOTICE '921 test: all assertions passed';
END $$;

ROLLBACK;
