-- Run after 442, 471, 650 and 662. Synthetic fixtures, rolled back.
-- DISPOSABLE-DATABASE-ONLY.
--
-- 662: the resolver now returns a must_change_password staff row WITH the flag,
-- still refuses every other non-signable case with NULL, keeps its service_role-only
-- ACL, and a must_change session stays useless to the cashier RPCs.
BEGIN;
DO $$
DECLARE
  v_owner uuid := gen_random_uuid(); v_s1 uuid := gen_random_uuid();
  v_s2 uuid := gen_random_uuid();    v_s3 uuid := gen_random_uuid();
  v_m uuid := gen_random_uuid();     v_b uuid := gen_random_uuid();
  v_dev uuid := gen_random_uuid();   v_salt bytea; v_secret text;
  v_r jsonb; v_err text;
BEGIN
  INSERT INTO auth.users(id, email) VALUES
    (v_owner,'z662.owner@example.invalid'),(v_s1,'z662.s1@example.invalid'),
    (v_s2,'z662.s2@example.invalid'),(v_s3,'z662.s3@example.invalid');
  INSERT INTO public.merchants(id, name, owner_user_id, type, status, latitude, longitude, address, delivery_fee, delivery_time_min) VALUES
    (v_m,'z662-shop',v_owner,'food','active',30.04,31.23,'z662',20,30);
  INSERT INTO public.branches(id, merchant_id, name, is_primary) VALUES (v_b, v_m, 'z662-b', true);
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, status, grace_days) VALUES
    (v_m,'662-K1','core_monthly','active',3);
  INSERT INTO public.merchant_staff(merchant_id,user_id,username,full_name,role,branch_id,must_change_password,permissions) VALUES
    (v_m,v_s1,'z662amal','Amal','cashier',v_b,false,'{}'),
    (v_m,v_s2,'z662off','Off','cashier',v_b,false,'{}'),
    (v_m,v_s3,'z662new','New','cashier',v_b,true,'{}');
  UPDATE public.merchant_staff SET is_active = false WHERE user_id = v_s2;
  v_salt := extensions.gen_random_bytes(16);
  v_secret := encode(extensions.gen_random_bytes(32),'hex');
  INSERT INTO public.cashier_devices(id, merchant_id, name, branch_id, secret_salt, secret_hash, permissions) VALUES
    (v_dev, v_m, 'z662 counter', NULL, v_salt, public._cashier_device_secret_hash(v_salt, v_secret), '{}');
  UPDATE public.platform_settings SET feature_flags = feature_flags || '{"staff_accounts":true}'::jsonb WHERE id = 'default';

  -- 662A: normal staff resolves with the flag false
  v_r := public.cashier_staff_login_resolve(v_m, 'z662amal');
  ASSERT v_r->>'email' = 'z662.s1@example.invalid' AND (v_r->>'must_change_password')::boolean IS FALSE,
    '662A: normal staff: ' || COALESCE(v_r::text,'null');

  -- 662B: first-password staff resolves with the flag true
  v_r := public.cashier_staff_login_resolve(v_m, 'z662new');
  ASSERT v_r->>'email' = 'z662.s3@example.invalid' AND (v_r->>'must_change_password')::boolean IS TRUE
         AND (v_r->>'staff_id') IS NOT NULL, '662B: first-password staff: ' || COALESCE(v_r::text,'null');

  -- 662C: every other non-signable case is still NULL
  ASSERT public.cashier_staff_login_resolve(v_m, 'z662off') IS NULL, '662C: disabled resolved';
  ASSERT public.cashier_staff_login_resolve(v_m, 'nobody') IS NULL, '662C: unknown resolved';
  ASSERT public.cashier_staff_login_resolve(gen_random_uuid(), 'z662new') IS NULL, '662C: wrong shop resolved';
  UPDATE public.merchants SET status = 'suspended' WHERE id = v_m;
  ASSERT public.cashier_staff_login_resolve(v_m, 'z662new') IS NULL, '662C: suspended shop resolved';
  UPDATE public.merchants SET status = 'active' WHERE id = v_m;
  UPDATE public.platform_settings SET feature_flags = feature_flags - 'staff_accounts' WHERE id = 'default';
  ASSERT public.cashier_staff_login_resolve(v_m, 'z662new') IS NULL, '662C: flag off resolved';
  UPDATE public.platform_settings SET feature_flags = feature_flags || '{"staff_accounts":true}'::jsonb WHERE id = 'default';

  -- 662D: a first-password session can do nothing on the till: the pull is refused
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_s3,'role','authenticated')::text, true);
  BEGIN PERFORM public.cashier_staff_pull(v_m, v_dev, v_secret); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'NOT_ALLOWED', '662D: first-password staff could pull the roster: ' || v_err;
  PERFORM set_config('request.jwt.claims', '', true);

  -- 662E: ACL unchanged
  ASSERT NOT has_function_privilege('anon','public.cashier_staff_login_resolve(uuid,text)','EXECUTE'), '662E: anon';
  ASSERT NOT has_function_privilege('authenticated','public.cashier_staff_login_resolve(uuid,text)','EXECUTE'), '662E: authenticated';
  ASSERT has_function_privilege('service_role','public.cashier_staff_login_resolve(uuid,text)','EXECUTE'), '662E: service_role';
  RAISE NOTICE '662 first-password resolver: all assertions passed';
END
$$;
ROLLBACK;
