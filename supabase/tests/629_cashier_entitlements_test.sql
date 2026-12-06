-- Run after 471, 612, 624 and 629. Synthetic fixtures, rolled back.
-- DISPOSABLE-DATABASE-ONLY.
BEGIN;
DO $$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_stranger uuid := gen_random_uuid();
  v_m uuid := gen_random_uuid();
  v_m2 uuid := gen_random_uuid();
  v_m3 uuid := gen_random_uuid();
  v_m4 uuid := gen_random_uuid();
  l jsonb; u jsonb; i integer;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (v_owner,'z538.owner@example.invalid'),
                                           (v_stranger,'z538.stranger@example.invalid');
  INSERT INTO public.merchants(id, name, owner_user_id, type, status,latitude,longitude) VALUES
    (v_m,  'z538-shop',   v_owner, 'food', 'active',30.0444,31.2357),
    (v_m2, 'z538-nolic',  v_owner, 'food', 'active',30.0444,31.2357),
    (v_m3, 'z538-trial',  v_owner, 'food', 'active',30.0444,31.2357),
    (v_m4, 'z538-norow',  v_owner, 'food', 'active',30.0444,31.2357);
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, status, grace_days) VALUES
    (v_m,  '629-K1', 'core_monthly', 'active', 3),
    (v_m3, '629-K3', 'trial',        'active', 3),
    (v_m4, '629-K4', 'core_bimonthly','active', 3);

  -- 538a: an explicit catalog row with NULL columns means unlimited.
  l := public._cashier_limits(v_m);
  ASSERT l->'devices' = 'null'::jsonb AND l->'staff' = 'null'::jsonb AND l->'branches' = 'null'::jsonb,
    '538a: NULL columns must mean unlimited';
  ASSERT l->>'plan' = 'core_monthly', '538a: plan name';
  PERFORM public._cashier_assert_room(v_m, 'devices');   -- no ceiling, must not raise

  -- 538a2: a MISSING catalog row denies (the v2 fail-open).
  DELETE FROM public.cashier_plans WHERE plan = 'core_bimonthly';
  l := public._cashier_limits(v_m4);
  ASSERT (l->>'devices')::int = 0 AND (l->>'staff')::int = 0 AND (l->>'branches')::int = 0,
    '538a2: a missing plan row must deny, not fail open: ' || l::text;
  BEGIN
    PERFORM public._cashier_assert_room(v_m4, 'devices');
    ASSERT false, '538a2: a shop with no plan row had room';
  EXCEPTION WHEN SQLSTATE 'P0001' THEN NULL; END;

  -- 538b: limits come from 624's catalog, nowhere else.
  UPDATE public.cashier_plans SET max_devices = 2, max_staff = 3, max_branches = 1 WHERE plan = 'core_monthly';
  l := public._cashier_limits(v_m);
  ASSERT (l->>'devices')::int = 2 AND (l->>'staff')::int = 3 AND (l->>'branches')::int = 1,
    '538b: limits read from cashier_plans';

  -- 538c: paid extras add to the plan.
  INSERT INTO public.cashier_entitlements(merchant_id, extra_devices) VALUES (v_m, 2);
  ASSERT (public._cashier_limits(v_m)->>'devices')::int = 4, '538c: extras add to plan';

  -- 538d: fill to the ceiling, then the next creation is refused.
  FOR i IN 1..4 LOOP
    INSERT INTO public.cashier_devices(merchant_id, name, secret_salt, secret_hash, status)
    VALUES (v_m, 'z538-dev-' || i, '\x00'::bytea, '\x00'::bytea, 'active');
  END LOOP;
  INSERT INTO public.cashier_devices(merchant_id, name, secret_salt, secret_hash, status)
  VALUES (v_m, 'z538-dev-off', '\x00'::bytea, '\x00'::bytea, 'disabled');   -- disabled does not count
  u := public._cashier_usage(v_m);
  ASSERT (u->>'devices')::int = 4, '538d: usage counts active devices only';
  BEGIN
    PERFORM public._cashier_assert_room(v_m, 'devices');
    ASSERT false, '538d: LIMIT_REACHED not raised';
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    ASSERT SQLERRM = 'LIMIT_REACHED:devices', '538d: wrong limit message: ' || SQLERRM;
  END;

  -- 538e: no live license -> zero of everything.
  l := public._cashier_limits(v_m2);
  ASSERT (l->>'devices')::int = 0 AND (l->>'staff')::int = 0 AND (l->>'branches')::int = 0,
    '538e: unlicensed shop is zero';
  BEGIN
    PERFORM public._cashier_assert_room(v_m2, 'devices');
    ASSERT false, '538e: unlicensed shop had room';
  EXCEPTION WHEN SQLSTATE 'P0001' THEN NULL; END;

  -- 538f: the trial ceiling is real: 1 device / 3 staff / 1 branch.
  l := public._cashier_limits(v_m3);
  ASSERT (l->>'devices')::int = 1 AND (l->>'staff')::int = 3 AND (l->>'branches')::int = 1,
    '538f: trial limits: ' || l::text;
  PERFORM public._cashier_assert_room(v_m3, 'staff');
  -- and it is not offered for sale
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(public.cashier_plan_catalog()->'plans') e
                      WHERE e->>'plan' IN ('trial','core_custom')),
    '538f: a non-sale plan leaked into the catalog';

  -- 538g: bad kind
  BEGIN
    PERFORM public._cashier_assert_room(v_m, 'bogus');
    ASSERT false, '538g: bad kind accepted';
  EXCEPTION WHEN invalid_parameter_value THEN NULL; END;

  -- 538h: owner reads own plan/limits/usage through the RPC.
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  l := public.cashier_my_entitlements(v_m);
  ASSERT (l->'limits'->>'devices')::int = 4 AND (l->'usage'->>'devices')::int = 4, '538h: rpc payload';

  -- 538i: a stranger gets nothing.
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_stranger, 'role', 'authenticated')::text, true);
  BEGIN
    PERFORM public.cashier_my_entitlements(v_m);
    ASSERT false, '538i: stranger read entitlements';
  EXCEPTION WHEN SQLSTATE '42501' OR SQLSTATE 'P0001' THEN NULL; END;

  -- 538j: clients cannot write extras or call the helpers; anon is shut out.
  ASSERT NOT has_table_privilege('authenticated','public.cashier_entitlements','INSERT'), '538j: client insert';
  ASSERT NOT has_table_privilege('authenticated','public.cashier_entitlements','UPDATE'), '538j: client update';
  ASSERT NOT has_function_privilege('authenticated','public._cashier_assert_room(uuid,text)','EXECUTE'), '538j: client assert_room';
  ASSERT NOT has_function_privilege('authenticated','public._cashier_limits(uuid)','EXECUTE'), '538j: client limits';
  ASSERT has_function_privilege('authenticated','public.cashier_my_entitlements(uuid,uuid,text)','EXECUTE'), '538j: read rpc';
  ASSERT NOT has_function_privilege('anon','public.cashier_my_entitlements(uuid,uuid,text)','EXECUTE'), '538j: anon read rpc';
  RAISE NOTICE '629 entitlements: all assertions passed';
END
$$;
ROLLBACK;
