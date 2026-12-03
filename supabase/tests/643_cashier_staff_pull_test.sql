-- Run after 442, 471 and 643. Synthetic fixtures, rolled back.
-- DISPOSABLE-DATABASE-ONLY.
--
-- 643: cashier staff pull. Proves the roster is empty while the staff_accounts
-- flag is off, returns only the caller's shop, scopes to the device branch,
-- never exposes user_id/phone, and refuses every bad caller with NOT_ALLOWED.
BEGIN;
DO $$
DECLARE
  v_owner uuid := gen_random_uuid();   v_owner2 uuid := gen_random_uuid();
  v_cashier uuid := gen_random_uuid(); v_c2 uuid := gen_random_uuid();
  v_mgr uuid := gen_random_uuid();     v_other uuid := gen_random_uuid();
  v_stranger uuid := gen_random_uuid();
  v_m uuid := gen_random_uuid();       v_m2 uuid := gen_random_uuid();
  v_b1 uuid := gen_random_uuid();      v_b2 uuid := gen_random_uuid();
  v_b3 uuid := gen_random_uuid();
  v_dev uuid := gen_random_uuid();     v_dev_b1 uuid := gen_random_uuid();
  v_dev2 uuid := gen_random_uuid();
  v_salt bytea; v_secret text;
  v_r jsonb; v_err text; v_n int;
BEGIN
  INSERT INTO auth.users(id, email) VALUES
    (v_owner,'z643.owner@example.invalid'),(v_owner2,'z643.owner2@example.invalid'),
    (v_cashier,'z643.cashier@example.invalid'),(v_c2,'z643.c2@example.invalid'),
    (v_mgr,'z643.mgr@example.invalid'),(v_other,'z643.other@example.invalid'),
    (v_stranger,'z643.stranger@example.invalid');
  INSERT INTO public.merchants(id, name, owner_user_id, type, status, latitude, longitude, address, delivery_fee, delivery_time_min) VALUES
    (v_m,'z643-shop',v_owner,'food','active',30.0444,31.2357,'z643 a',20,30),
    (v_m2,'z643-other',v_owner2,'food','active',30.05,31.24,'z643 b',20,30);
  INSERT INTO public.branches(id, merchant_id, name, is_primary) VALUES
    (v_b1, v_m, 'z643-b1', true), (v_b2, v_m, 'z643-b2', false), (v_b3, v_m2, 'z643-b3', true);
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, status, grace_days) VALUES
    (v_m,'643-K1','core_monthly','active',3), (v_m2,'643-K2','core_monthly','active',3);
  INSERT INTO public.merchant_staff(merchant_id,user_id,username,full_name,phone,role,branch_id,must_change_password,permissions) VALUES
    (v_m,v_cashier,'z643cash','A Cashier','01000000001','cashier',v_b1,false,'{}'),
    (v_m,v_c2,'z643cash2','B Cashier','01000000002','cashier',v_b2,false,'{}'),
    (v_m,v_mgr,'z643mgr','C Manager',NULL,'branch_manager',NULL,false,'{}'),
    (v_m2,v_other,'z643other','Other Shop Staff',NULL,'cashier',v_b3,false,'{}');
  v_salt := extensions.gen_random_bytes(16);
  v_secret := encode(extensions.gen_random_bytes(32),'hex');
  INSERT INTO public.cashier_devices(id, merchant_id, name, branch_id, secret_salt, secret_hash, permissions) VALUES
    (v_dev, v_m, 'z643 counter', NULL, v_salt, public._cashier_device_secret_hash(v_salt, v_secret), '{}'),
    (v_dev_b1, v_m, 'z643 b1 counter', v_b1, v_salt, public._cashier_device_secret_hash(v_salt, v_secret), '{}'),
    (v_dev2, v_m2, 'z643 other counter', NULL, v_salt, public._cashier_device_secret_hash(v_salt, v_secret), '{}');

  -- 643A: flag off -> empty list, not an error
  UPDATE public.platform_settings
     SET feature_flags = feature_flags - 'staff_accounts' WHERE id = 'default';
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_owner,'role','authenticated')::text, true);
  v_r := public.cashier_staff_pull(v_m, v_dev, v_secret);
  ASSERT (v_r->>'enabled')::boolean IS FALSE AND jsonb_array_length(v_r->'staff') = 0, '643A: flag off: ' || v_r::text;

  PERFORM set_config('request.jwt.claims', '', true);
  UPDATE public.platform_settings
     SET feature_flags = feature_flags || '{"staff_accounts":true}'::jsonb WHERE id = 'default';

  -- 643B: owner, unbound device -> the three own-shop staff, nobody else
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_owner,'role','authenticated')::text, true);
  v_r := public.cashier_staff_pull(v_m, v_dev, v_secret);
  ASSERT jsonb_array_length(v_r->'staff') = 3, '643B: owner roster size: ' || v_r::text;
  ASSERT NOT (v_r::text LIKE '%z643other%'), '643B: another shop leaked';

  -- 643C: no user_id, phone or email in the payload
  ASSERT NOT (v_r::text LIKE '%user_id%') AND NOT (v_r::text LIKE '%01000000001%')
         AND NOT (v_r::text LIKE '%@example.invalid%'), '643C: private field leaked: ' || v_r::text;
  ASSERT (v_r->'staff'->0) ? 'flags' AND NOT ((v_r->'staff'->0) ? 'permissions'), '643C: shape';

  -- 643D: branch-bound device -> that branch + all-branch managers
  v_r := public.cashier_staff_pull(v_m, v_dev_b1, v_secret);
  ASSERT jsonb_array_length(v_r->'staff') = 2, '643D: branch roster size: ' || v_r::text;
  ASSERT v_r::text LIKE '%z643cash"%' AND v_r::text LIKE '%z643mgr%' AND NOT (v_r::text LIKE '%z643cash2%'),
    '643D: branch scoping: ' || v_r::text;

  -- 643E: a live cashier of the shop may read the roster
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_cashier,'role','authenticated')::text, true);
  v_r := public.cashier_staff_pull(v_m, v_dev_b1, v_secret);
  ASSERT jsonb_array_length(v_r->'staff') = 2, '643E: cashier roster: ' || v_r::text;

  -- 643F: refusals, all NOT_ALLOWED
  -- stranger, foreign shop, wrong secret, foreign device, unknown shop, no device
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_stranger,'role','authenticated')::text, true);
  BEGIN PERFORM public.cashier_staff_pull(v_m, v_dev, v_secret); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'NOT_ALLOWED', '643F: stranger: ' || v_err;

  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_owner,'role','authenticated')::text, true);
  BEGIN PERFORM public.cashier_staff_pull(v_m2, v_dev2, v_secret); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'NOT_ALLOWED', '643F: foreign shop: ' || v_err;
  BEGIN PERFORM public.cashier_staff_pull(v_m, v_dev, 'wrong'); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'NOT_ALLOWED', '643F: wrong secret: ' || v_err;
  BEGIN PERFORM public.cashier_staff_pull(v_m, v_dev2, v_secret); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'NOT_ALLOWED', '643F: foreign device: ' || v_err;
  BEGIN PERFORM public.cashier_staff_pull(gen_random_uuid(), v_dev, v_secret); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'NOT_ALLOWED', '643F: unknown shop: ' || v_err;
  BEGIN PERFORM public.cashier_staff_pull(v_m, NULL, NULL); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'NOT_ALLOWED', '643F: no device: ' || v_err;

  -- 643G: missing plan row denies
  DELETE FROM public.cashier_licenses WHERE merchant_id = v_m;
  BEGIN PERFORM public.cashier_staff_pull(v_m, v_dev, v_secret); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'NOT_ALLOWED', '643G: no license row: ' || v_err;

  -- 643G2: suspended shop and forced password change both deny
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, status, grace_days) VALUES (v_m,'643-K3','core_monthly','active',3);
  UPDATE public.merchants SET status='suspended' WHERE id = v_m;
  BEGIN PERFORM public.cashier_staff_pull(v_m, v_dev, v_secret); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'NOT_ALLOWED', '643G2: suspended shop: ' || v_err;
  UPDATE public.merchants SET status='active' WHERE id = v_m;
  UPDATE public.merchant_staff SET must_change_password = true WHERE user_id = v_cashier;
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_cashier,'role','authenticated')::text, true);
  BEGIN PERFORM public.cashier_staff_pull(v_m, v_dev, v_secret); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'NOT_ALLOWED', '643G2: must_change_password staff: ' || v_err;

  -- 643H: grants
  ASSERT NOT has_function_privilege('anon','public.cashier_staff_pull(uuid,uuid,text)','EXECUTE'), '643H: anon';
  ASSERT has_function_privilege('authenticated','public.cashier_staff_pull(uuid,uuid,text)','EXECUTE'), '643H: authenticated';

  PERFORM set_config('request.jwt.claims', '', true);
  RAISE NOTICE '643 staff pull: all assertions passed';
END
$$;
ROLLBACK;
