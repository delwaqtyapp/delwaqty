-- Run after 442, 471 and 650. Synthetic fixtures, rolled back.
-- DISPOSABLE-DATABASE-ONLY.
--
-- 650: the resolver returns the auth email and staff id only for a person who
-- could sign in now, and nothing (NULL) for every other case. Not callable by
-- clients.
BEGIN;
DO $$
DECLARE
  v_owner uuid := gen_random_uuid(); v_s1 uuid := gen_random_uuid();
  v_s2 uuid := gen_random_uuid();    v_s3 uuid := gen_random_uuid();
  v_dup uuid := gen_random_uuid();
  v_m uuid := gen_random_uuid();     v_m2 uuid := gen_random_uuid();
  v_b uuid := gen_random_uuid();
  v_r jsonb;
BEGIN
  INSERT INTO auth.users(id, email) VALUES
    (v_owner,'z650.owner@example.invalid'),(v_s1,'z650.s1@example.invalid'),
    (v_s2,'z650.s2@example.invalid'),(v_s3,'z650.s3@example.invalid');
  INSERT INTO public.merchants(id, name, owner_user_id, type, status, latitude, longitude, address, delivery_fee, delivery_time_min) VALUES
    (v_m,'z650-shop',v_owner,'food','active',30.04,31.23,'z650',20,30);
  INSERT INTO public.branches(id, merchant_id, name, is_primary) VALUES (v_b, v_m, 'z650-b', true);
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, status, grace_days) VALUES
    (v_m,'650-K1','core_monthly','active',3);
  INSERT INTO public.merchant_staff(merchant_id,user_id,username,full_name,role,branch_id,must_change_password,permissions) VALUES
    (v_m,v_s1,'z650amal','Amal','cashier',v_b,false,'{}'),
    (v_m,v_s2,'z650off','Off','cashier',v_b,false,'{}'),
    (v_m,v_s3,'z650new','New','cashier',v_b,true,'{}');
  UPDATE public.merchant_staff SET is_active = false WHERE user_id = v_s2;

  -- flag off -> nothing
  UPDATE public.platform_settings SET feature_flags = feature_flags - 'staff_accounts' WHERE id = 'default';
  ASSERT public.cashier_staff_login_resolve(v_m, 'z650amal') IS NULL, '650A: flag off resolved';
  UPDATE public.platform_settings SET feature_flags = feature_flags || '{"staff_accounts":true}'::jsonb WHERE id = 'default';

  v_r := public.cashier_staff_login_resolve(v_m, ' Z650Amal ');
  ASSERT v_r->>'email' = 'z650.s1@example.invalid' AND (v_r->>'staff_id') IS NOT NULL, '650B: resolve: ' || COALESCE(v_r::text,'null');
  ASSERT public.cashier_staff_login_resolve(v_m, 'z650off') IS NULL, '650C: disabled staff resolved';
  -- 662 changed this: a first-password staff row now resolves (with must_change_password = true).
  ASSERT (public.cashier_staff_login_resolve(v_m, 'z650new')->>'must_change_password')::boolean IS TRUE, '650C: first-password row not flagged';
  ASSERT public.cashier_staff_login_resolve(v_m, 'nobody') IS NULL, '650C: unknown user resolved';
  ASSERT public.cashier_staff_login_resolve(gen_random_uuid(), 'z650amal') IS NULL, '650C: wrong shop resolved';
  ASSERT public.cashier_staff_login_resolve(v_m, '') IS NULL AND public.cashier_staff_login_resolve(NULL, 'a') IS NULL, '650C: empty input';

  UPDATE public.merchants SET status = 'suspended' WHERE id = v_m;
  ASSERT public.cashier_staff_login_resolve(v_m, 'z650amal') IS NULL, '650D: suspended shop resolved';
  UPDATE public.merchants SET status = 'active' WHERE id = v_m;
  DELETE FROM public.cashier_licenses WHERE merchant_id = v_m;
  ASSERT public.cashier_staff_login_resolve(v_m, 'z650amal') IS NULL, '650D: no license resolved';

  -- 650F: usernames are unique per shop ignoring case; another shop may reuse a name
  INSERT INTO auth.users(id, email) VALUES (v_dup,'z650.dup@example.invalid');
  BEGIN
    INSERT INTO public.merchant_staff(merchant_id,user_id,username,full_name,role,branch_id,must_change_password,permissions)
    VALUES (v_m, v_dup, 'Z650AMAL', 'Dup', 'cashier', v_b, false, '{}');
    ASSERT false, '650F: case-variant duplicate username was accepted';
  EXCEPTION WHEN unique_violation THEN NULL; END;

  ASSERT NOT has_function_privilege('anon','public.cashier_staff_login_resolve(uuid,text)','EXECUTE'), '650E: anon';
  ASSERT NOT has_function_privilege('authenticated','public.cashier_staff_login_resolve(uuid,text)','EXECUTE'), '650E: authenticated';
  ASSERT has_function_privilege('service_role','public.cashier_staff_login_resolve(uuid,text)','EXECUTE'), '650E: service_role';
  RAISE NOTICE '650 staff login resolve: all assertions passed';
END
$$;
ROLLBACK;
