-- Run after 471, 522, 629, 630. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
BEGIN;
DO $$
DECLARE
  v_owner uuid := gen_random_uuid(); v_cashier uuid := gen_random_uuid(); v_stranger uuid := gen_random_uuid();
  v_m uuid := gen_random_uuid(); v_b1 uuid := gen_random_uuid();
  r jsonb; a public.cashier_actor_t; v_n int; v_dev1 uuid; v_dev2 uuid;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (v_owner,'z541.owner@example.invalid'),(v_cashier,'z541.cashier@example.invalid'),(v_stranger,'z541.stranger@example.invalid');
  INSERT INTO public.merchants(id, name, owner_user_id, type, status,latitude,longitude) VALUES (v_m,'z541-shop',v_owner,'food','active',30.0444,31.2357);
  INSERT INTO public.branches(id, merchant_id, name, is_primary) VALUES (v_b1,v_m,'z541-b1',true);
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, status, grace_days) VALUES (v_m,'630-K1','core_monthly','active',3);
  INSERT INTO public.merchant_staff(merchant_id,user_id,username,full_name,role,branch_id,must_change_password)
    VALUES (v_m,v_cashier,'z541cashier','Z','cashier',v_b1,false);

  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  r := public.cashier_register_device(v_m, '  Till 1 ', NULL, '{}');
  ASSERT length(r->>'device_secret') = 64, '630 a: secret shape';
  v_dev1 := (r->>'device_id')::uuid;
  ASSERT public._cashier_device_verify(v_m, (r->>'device_id')::uuid, r->>'device_secret'), '630 b: secret verifies';
  ASSERT NOT public._cashier_device_verify(v_m, (r->>'device_id')::uuid, repeat('0', 64)), '630 c: wrong secret verifies';
  ASSERT NOT EXISTS (SELECT 1 FROM public.cashier_devices WHERE secret_hash = convert_to(r->>'device_secret','UTF8')), '630 d: secret stored raw';
  SELECT count(*) INTO v_n FROM public.cashier_audit_log WHERE merchant_id = v_m AND action = 'device.register';
  ASSERT v_n = 1, '630 e: audit row';

  -- limit: the ceiling comes from 624's plan catalog (629 reads it), so set it here
  UPDATE public.cashier_plans SET max_devices = 1 WHERE plan = 'core_monthly';
  BEGIN PERFORM public.cashier_register_device(v_m, 'Till 2', NULL, '{}'); ASSERT false, '630 f: over limit';
  EXCEPTION WHEN SQLSTATE 'P0001' THEN NULL; END;
  -- a paid extra seat lets a second till in
  INSERT INTO public.cashier_entitlements(merchant_id, extra_devices) VALUES (v_m, 1)
    ON CONFLICT (merchant_id) DO UPDATE SET extra_devices = 1;
  r := public.cashier_register_device(v_m, 'Till 2', NULL, '{}');
  ASSERT r->>'device_id' IS NOT NULL, '630 f2: a paid extra device must fit';
  -- take the seat away again: one live device and one seat, so the next is refused
  DELETE FROM public.cashier_entitlements WHERE merchant_id = v_m;
  BEGIN PERFORM public.cashier_register_device(v_m, 'Till 3', NULL, '{}'); ASSERT false, '630 f3: seat limit ignored';
  EXCEPTION WHEN SQLSTATE 'P0001' THEN NULL; END;

  -- disable the extra-seat till: it no longer verifies and its seat frees
  v_dev2 := (r->>'device_id')::uuid;
  PERFORM public.cashier_disable_device(v_m, v_dev2);
  ASSERT NOT public._cashier_device_verify(v_m, v_dev2, r->>'device_secret'), '630 g: disabled still verifies';
  -- Till 1 is still active under that name, so disable it before reusing the name
  PERFORM public.cashier_disable_device(v_m, v_dev1);
  r := public.cashier_register_device(v_m, 'Till 1', NULL, '{}');
  ASSERT r->>'device_id' IS NOT NULL, '630 g2: name not reusable after disable';

  -- disabling an already-disabled device is a retry, not a failure, and audits once
  SELECT count(*) INTO v_n FROM public.cashier_audit_log
   WHERE merchant_id = v_m AND action = 'device.disable';
  PERFORM public.cashier_disable_device(v_m, v_dev2);
  ASSERT (SELECT count(*) FROM public.cashier_audit_log
           WHERE merchant_id = v_m AND action = 'device.disable') = v_n,
    '630 g3: a no-op disable wrote a second audit row';

  -- cashier and stranger cannot register or disable
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_cashier, 'role', 'authenticated')::text, true);
  BEGIN PERFORM public.cashier_register_device(v_m, 'Evil', v_b1, '{}'); ASSERT false, '630 h: cashier registered';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_stranger, 'role', 'authenticated')::text, true);
  BEGIN PERFORM public.cashier_register_device(v_m, 'Evil', NULL, '{}'); ASSERT false, '630 i: stranger registered';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;

  -- anon cannot call
  ASSERT NOT has_function_privilege('anon','public.cashier_register_device(uuid,text,uuid,jsonb)','EXECUTE'), '630 j: anon';
  RAISE NOTICE '630 device registration: all assertions passed';
END
$$;
ROLLBACK;
