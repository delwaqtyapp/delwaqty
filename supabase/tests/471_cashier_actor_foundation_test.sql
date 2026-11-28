-- Run after 471. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
-- Every expected refusal asserts the intended error, not just "an error".
BEGIN;

DO $$
DECLARE
  v_owner uuid := gen_random_uuid();  v_cashier uuid := gen_random_uuid();
  v_kitchen uuid := gen_random_uuid(); v_pw uuid := gen_random_uuid();
  v_stranger uuid := gen_random_uuid(); v_admin uuid := gen_random_uuid();
  v_off uuid := gen_random_uuid();
  v_m uuid := gen_random_uuid(); v_m_nolic uuid := gen_random_uuid();
  v_b1 uuid := gen_random_uuid(); v_b2 uuid := gen_random_uuid();
  v_dev uuid := gen_random_uuid(); v_dev_b2 uuid := gen_random_uuid(); v_dev_off uuid := gen_random_uuid();
  v_salt bytea; v_secret text; v_secret_b2 text; v_secret_off text;
  a public.cashier_actor_t;
  v_msg text; v_n int; v_sqlstate text;
BEGIN
  -- fixtures (as the migration role)
  INSERT INTO auth.users(id, email) VALUES
    (v_owner,'z471.owner@example.invalid'),(v_cashier,'z471.cashier@example.invalid'),
    (v_kitchen,'z471.kitchen@example.invalid'),(v_pw,'z471.pw@example.invalid'),
    (v_stranger,'z471.stranger@example.invalid'),(v_admin,'z471.admin@example.invalid'),
    (v_off,'z471.off@example.invalid');
  INSERT INTO public.merchants(id, name, owner_user_id, type, status) VALUES
    (v_m,'z471-shop',v_owner,'food','active'),(v_m_nolic,'z471-nolic',v_owner,'food','active');
  INSERT INTO public.branches(id, merchant_id, name, is_primary) VALUES
    (v_b1,v_m,'z471-b1',true),(v_b2,v_m,'z471-b2',false);
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, status, grace_days)
    VALUES (v_m,'471-K1','core_monthly','active',3);
  INSERT INTO public.merchant_staff(merchant_id,user_id,username,full_name,role,branch_id,must_change_password) VALUES
    (v_m,v_cashier,'z471cashier','Z Cashier','cashier',v_b1,false),
    (v_m,v_kitchen,'z471kitchen','Z Kitchen','kitchen',v_b1,false),
    (v_m,v_pw,'z471pw','Z Pw','cashier',v_b1,true),
    (v_m,v_off,'z471off','Z Off','cashier',v_b1,false);
  UPDATE public.merchant_staff SET is_active = false WHERE user_id = v_off;
  UPDATE public.users SET role = 'admin' WHERE id = v_admin;

  -- 1) catalog and ceiling are exhaustive and fail closed
  SELECT count(*) INTO v_n FROM public.cashier_permission_catalog;
  ASSERT v_n >= 17, '471 a: catalog size ' || v_n;
  SELECT count(*) INTO v_n FROM public.cashier_role_ceiling;
  ASSERT v_n = 3 * (SELECT count(*) FROM public.cashier_permission_catalog), '471 b: ceiling not exhaustive';
  ASSERT NOT (SELECT allowed FROM public.cashier_role_ceiling WHERE role='cashier' AND flag='can_void'), '471 c: cashier can void';
  ASSERT NOT (SELECT allowed FROM public.cashier_role_ceiling WHERE role='cashier' AND flag='can_change_price'), '471 d: cashier can change price';
  ASSERT NOT EXISTS (SELECT 1 FROM public.cashier_role_ceiling WHERE role='kitchen' AND allowed AND flag <> 'can_manage_orders'), '471 e: kitchen too wide';
  ASSERT NOT EXISTS (SELECT 1 FROM public.cashier_role_ceiling WHERE role='branch_manager' AND flag='can_manage_devices' AND allowed), '471 f: manager manages devices';

  -- 2) permission validation (trigger on merchant_staff)
  BEGIN
    UPDATE public.merchant_staff SET permissions = '{"can_fly":true}' WHERE user_id = v_cashier;
    RAISE EXCEPTION 'z471 sentinel: unknown key accepted';
  EXCEPTION WHEN SQLSTATE '22023' THEN GET STACKED DIAGNOSTICS v_msg = MESSAGE_TEXT;
    ASSERT v_msg LIKE 'unknown permission%', '471 g: ' || v_msg; END;
  BEGIN
    UPDATE public.merchant_staff SET permissions = '{"can_sell":"yes"}' WHERE user_id = v_cashier;
    RAISE EXCEPTION 'z471 sentinel: wrong type accepted';
  EXCEPTION WHEN SQLSTATE '22023' THEN GET STACKED DIAGNOSTICS v_msg = MESSAGE_TEXT;
    ASSERT v_msg LIKE 'permission can_sell must be%', '471 h: ' || v_msg; END;
  BEGIN
    UPDATE public.merchant_staff SET permissions = '{"can_discount_pct":101}' WHERE user_id = v_cashier;
    RAISE EXCEPTION 'z471 sentinel: discount 101 accepted';
  EXCEPTION WHEN SQLSTATE '22023' THEN GET STACKED DIAGNOSTICS v_msg = MESSAGE_TEXT;
    ASSERT v_msg LIKE '%out of range%', '471 i: ' || v_msg; END;
  BEGIN
    UPDATE public.merchant_staff SET permissions = '{"can_void":true}' WHERE user_id = v_cashier;
    RAISE EXCEPTION 'z471 sentinel: cashier void accepted';
  EXCEPTION WHEN SQLSTATE '42501' THEN GET STACKED DIAGNOSTICS v_msg = MESSAGE_TEXT;
    ASSERT v_msg LIKE 'role cashier cannot hold can_void%', '471 j: ' || v_msg; END;
  BEGIN
    UPDATE public.merchant_staff SET permissions = '{"can_discount_pct":11}' WHERE user_id = v_cashier;
    RAISE EXCEPTION 'z471 sentinel: discount above ceiling accepted';
  EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;

  -- 3) F7: a staff user is never a merchant id or the owner
  BEGIN
    INSERT INTO public.merchants(id, name, owner_user_id, type, status) VALUES (v_stranger,'z471-self',NULL,'food','active');
    INSERT INTO public.merchant_staff(merchant_id,user_id,username,full_name,role,branch_id)
      VALUES (v_m, v_stranger, 'z471f7', 'F7', 'cashier', v_b1);
    RAISE EXCEPTION 'z471 sentinel: merchant id accepted as staff';
  EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
  DELETE FROM public.merchants WHERE id = v_stranger;

  -- 4) clients cannot write the new tables or read secrets
  PERFORM set_config('role','authenticated',true);
  BEGIN
    INSERT INTO public.cashier_devices(merchant_id,name,secret_salt,secret_hash) VALUES (v_m,'x','\x00','\x00');
    RAISE EXCEPTION 'z471 sentinel: client wrote cashier_devices';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN
    PERFORM secret_hash FROM public.cashier_devices;
    RAISE EXCEPTION 'z471 sentinel: client read secret_hash';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN
    UPDATE public.merchant_staff SET permissions = '{}' WHERE user_id = v_cashier;
    RAISE EXCEPTION 'z471 sentinel: client wrote merchant_staff';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  PERFORM set_config('role','postgres',true);

  -- devices (server side registration shape: random secret, salted hash)
  v_salt := extensions.gen_random_bytes(16);
  v_secret := encode(extensions.gen_random_bytes(32),'hex');
  v_secret_b2 := encode(extensions.gen_random_bytes(32),'hex');
  v_secret_off := encode(extensions.gen_random_bytes(32),'hex');
  INSERT INTO public.cashier_devices(id,merchant_id,name,branch_id,secret_salt,secret_hash,permissions) VALUES
    (v_dev, v_m, 'Counter 1', v_b1, v_salt, public._cashier_device_secret_hash(v_salt, v_secret), '{}'),
    (v_dev_b2, v_m, 'Counter 2', v_b2, v_salt, public._cashier_device_secret_hash(v_salt, v_secret_b2), '{}'),
    (v_dev_off, v_m, 'Old PC', v_b1, v_salt, public._cashier_device_secret_hash(v_salt, v_secret_off), '{}');
  UPDATE public.cashier_devices SET status='disabled', disabled_at=now() WHERE id = v_dev_off;

  -- 5) the actor helper
  PERFORM set_config('role','authenticated',true);
  -- owner
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  a := public._cashier_actor(v_m, 'can_void', v_dev, v_secret);
  ASSERT a.actor_kind = 'owner' AND a.user_id = v_owner AND a.flag_value = 1, '471 k: owner';
  ASSERT (a.flags->>'can_discount_pct')::int = 100, '471 l: owner discount max';
  -- owner without a device when a device is required
  BEGIN PERFORM public._cashier_actor(v_m, 'can_sell');
    RAISE EXCEPTION 'z471 sentinel: no device accepted';
  EXCEPTION WHEN insufficient_privilege THEN GET STACKED DIAGNOSTICS v_msg = MESSAGE_TEXT; ASSERT v_msg = 'NOT_ALLOWED', '471 m: ' || v_msg; END;
  a := public._cashier_actor(v_m, 'can_sell', NULL, NULL, false);
  ASSERT a.actor_kind = 'owner', '471 n: owner no-device mode';
  -- wrong secret, wrong device, disabled device
  BEGIN PERFORM public._cashier_actor(v_m, 'can_sell', v_dev, v_secret_b2);
    RAISE EXCEPTION 'z471 sentinel: wrong secret accepted';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM public._cashier_actor(v_m, 'can_sell', v_dev_off, v_secret_off);
    RAISE EXCEPTION 'z471 sentinel: disabled device accepted';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  -- merchant without a license
  BEGIN PERFORM public._cashier_actor(v_m_nolic, 'can_sell', NULL, NULL, false);
    RAISE EXCEPTION 'z471 sentinel: unlicensed accepted';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  -- stranger, admin, password-pending, disabled staff
  FOREACH v_msg IN ARRAY ARRAY[v_stranger::text, v_admin::text, v_pw::text, v_off::text] LOOP
    PERFORM set_config('request.jwt.claim.sub', v_msg, true);
    BEGIN PERFORM public._cashier_actor(v_m, 'can_sell', v_dev, v_secret);
      RAISE EXCEPTION 'z471 sentinel: user % accepted', v_msg;
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  END LOOP;
  -- unauthenticated
  PERFORM set_config('request.jwt.claim.sub', '', true);
  BEGIN PERFORM public._cashier_actor(v_m, 'can_sell', v_dev, v_secret);
    RAISE EXCEPTION 'z471 sentinel: anonymous accepted';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;

  -- cashier staff
  PERFORM set_config('request.jwt.claim.sub', v_cashier::text, true);
  a := public._cashier_actor(v_m, 'can_sell', v_dev, v_secret);
  ASSERT a.actor_kind = 'staff' AND a.staff_id IS NOT NULL AND a.branch_id = v_b1 AND a.device_id = v_dev, '471 o: cashier sell';
  a := public._cashier_actor(v_m, 'can_request_delivery', v_dev, v_secret);
  a := public._cashier_actor(v_m, 'can_add_product', v_dev, v_secret);
  a := public._cashier_actor(v_m, 'can_stock_count', v_dev, v_secret);
  FOREACH v_msg IN ARRAY ARRAY['can_void','can_change_price','can_discount_pct','can_see_reports','can_manage_devices'] LOOP
    BEGIN PERFORM public._cashier_actor(v_m, v_msg, v_dev, v_secret);
      RAISE EXCEPTION 'z471 sentinel: cashier got %', v_msg;
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  END LOOP;
  -- staff on a device of another branch
  BEGIN PERFORM public._cashier_actor(v_m, 'can_sell', v_dev_b2, v_secret_b2);
    RAISE EXCEPTION 'z471 sentinel: cross-branch device accepted';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  -- kitchen: only orders
  PERFORM set_config('request.jwt.claim.sub', v_kitchen::text, true);
  a := public._cashier_actor(v_m, 'can_manage_orders', v_dev, v_secret);
  BEGIN PERFORM public._cashier_actor(v_m, 'can_sell', v_dev, v_secret);
    RAISE EXCEPTION 'z471 sentinel: kitchen sells';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;

  -- owner raises the cashier's discount, device narrows
  PERFORM set_config('role','postgres',true);
  UPDATE public.merchant_staff SET permissions = '{"can_discount_pct":8}' WHERE user_id = v_cashier;
  PERFORM set_config('role','authenticated',true);
  PERFORM set_config('request.jwt.claim.sub', v_cashier::text, true);
  a := public._cashier_actor(v_m, 'can_discount_pct', v_dev, v_secret);
  ASSERT a.flag_value = 8, '471 p: discount ' || a.flag_value;
  PERFORM set_config('role','postgres',true);
  UPDATE public.cashier_devices SET permissions = '{"can_discount_pct":5,"can_sell":false}' WHERE id = v_dev;
  PERFORM set_config('role','authenticated',true);
  a := public._cashier_actor(v_m, 'can_discount_pct', v_dev, v_secret);
  ASSERT a.flag_value = 5, '471 q: device did not narrow: ' || a.flag_value;
  BEGIN PERFORM public._cashier_actor(v_m, 'can_sell', v_dev, v_secret);
    RAISE EXCEPTION 'z471 sentinel: device flag ignored';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  BEGIN PERFORM public._cashier_actor(v_m, 'can_sell', v_dev, v_secret);
    RAISE EXCEPTION 'z471 sentinel: device flag ignored for owner';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  -- anon cannot call the helper at all
  PERFORM set_config('role','anon',true);
  BEGIN PERFORM public._cashier_actor(v_m, 'can_sell', v_dev, v_secret);
    RAISE EXCEPTION 'z471 sentinel: anon executed helper';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  PERFORM set_config('role','postgres',true);

  -- 6) policy pins: nothing drifted yet
  ASSERT NOT EXISTS (SELECT 1 FROM public.cashier_policy_pin_drift()), '471 r: policy pin drift at install';
END $$;

ROLLBACK;
