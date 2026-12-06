-- Run after 471, 522, 629 and 669. Synthetic fixtures, rolled back.
-- DISPOSABLE-DATABASE-ONLY.
BEGIN;
DO $$
DECLARE
  v_owner uuid := gen_random_uuid(); v_cashier uuid := gen_random_uuid();
  v_outsider uuid := gen_random_uuid();
  v_m uuid := gen_random_uuid(); v_b1 uuid := gen_random_uuid();
  v jsonb; v_err text; v_n int; v_path text := v_m::text || '/instapay-qr.png';
  v_dev uuid := gen_random_uuid(); v_salt bytea := decode(md5(random()::text), 'hex');
  v_secret text := repeat('s3cret', 8);   -- 48 chars: inside the 32..200 the verifier accepts
BEGIN
  INSERT INTO auth.users(id, email) VALUES
    (v_owner,'z669.owner@example.invalid'),
    (v_cashier,'z669.cashier@example.invalid'),
    (v_outsider,'z669.outsider@example.invalid');
  -- The auth trigger already created these profiles; name them, do not insert again.
  UPDATE public.users SET full_name = 'Z Owner'    WHERE id = v_owner;
  UPDATE public.users SET full_name = 'Z Cashier'  WHERE id = v_cashier;
  UPDATE public.users SET full_name = 'Z Outsider' WHERE id = v_outsider;
  INSERT INTO public.merchants(id, name, owner_user_id, type, status, phone, address, logo_url,latitude,longitude)
    VALUES (v_m,'z669-shop',v_owner,'food','active','01000000000','z669 street','https://x/z669.png',30.0444,31.2357);
  INSERT INTO public.branches(id, merchant_id, name, is_primary) VALUES (v_b1,v_m,'z669-b1',true);
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, status, grace_days)
    VALUES (v_m,'669-K1','core_monthly','active',3);
  INSERT INTO public.merchant_staff(merchant_id,user_id,username,full_name,role,branch_id,must_change_password)
    VALUES (v_m,v_cashier,'z669cashier','Z Cashier','cashier',v_b1,false);

  -- The picture the owner uploaded to his own folder.
  INSERT INTO storage.objects(bucket_id, name) VALUES ('cashier-receipts', v_path);

  -- 669a: the owner reads the shop profile, QR path included, app QR off by default.
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  v := public.cashier_receipt_profile(v_m, NULL, NULL);
  ASSERT (v->>'ok')::boolean, '669a: owner profile refused';
  ASSERT v->>'store_name' = 'z669-shop', '669a: store name';
  ASSERT v->>'owner_name' = 'Z Owner', '669a: owner name';
  ASSERT v->>'logo_url' = 'https://x/z669.png', '669a: logo';
  ASSERT (v->>'app_qr_enabled')::boolean = false, '669a: app QR must default off';
  ASSERT v->>'actor_kind' = 'owner', '669a: actor kind';

  -- 669b: the owner records his picture; only inside his own folder.
  v := public.cashier_receipt_set_instapay_qr(v_m, v_path);
  ASSERT v->>'instapay_qr_path' = v_path, '669b: path not stored';
  v := public.cashier_receipt_profile(v_m, NULL, NULL);
  ASSERT v->>'instapay_qr_path' = v_path, '669b: path not in the profile';
  ASSERT EXISTS (SELECT 1 FROM public.cashier_audit_log
                  WHERE merchant_id = v_m AND action = 'receipt.instapay_qr_set'),
    '669b: no audit row for the picture';
  BEGIN
    PERFORM public.cashier_receipt_set_instapay_qr(v_m, gen_random_uuid()::text || '/instapay-qr.png');
    v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := 'DENIED'; END;
  ASSERT v_err = 'DENIED', '669b: a path outside the shop folder was accepted';
  -- A parent segment would let the bucket policies read the wrong shop's folder.
  BEGIN
    PERFORM public.cashier_receipt_set_instapay_qr(v_m, v_m::text || '/../' || gen_random_uuid()::text || '/qr.png');
    v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := 'DENIED'; END;
  ASSERT v_err = 'DENIED', '669b: a parent segment in the picture path was accepted';

  -- 669b2: with a real device credential the till's own name comes back, which is what
  -- the receipt prints under the seller.
  INSERT INTO public.cashier_devices(id, merchant_id, name, secret_salt, secret_hash, status)
  VALUES (v_dev, v_m, 'كاشير 1', v_salt, public._cashier_device_secret_hash(v_salt, v_secret), 'active');
  v := public.cashier_receipt_profile(v_m, v_dev, v_secret);
  ASSERT v->>'device_name' = 'كاشير 1', '669b2: device name missing from the profile';
  BEGIN
    PERFORM public.cashier_receipt_profile(v_m, v_dev, 'wrong-secret-but-long-enough-to-pass-length');
    v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := 'DENIED'; END;
  ASSERT v_err = 'DENIED', '669b2: a wrong device secret was accepted';

  -- 669c: a staff session prints the same paper.
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_cashier, 'role', 'authenticated')::text, true);
  v := public.cashier_receipt_profile(v_m, NULL, NULL);
  ASSERT v->>'instapay_qr_path' = v_path, '669c: staff could not read the path';
  ASSERT v->>'actor_kind' = 'staff', '669c: staff actor kind';

  -- 669d: staff cannot change it; the app QR is the owner's too.
  BEGIN PERFORM public.cashier_receipt_set_instapay_qr(v_m, NULL); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := 'DENIED'; END;
  ASSERT v_err = 'DENIED', '669d: staff replaced the picture';
  BEGIN PERFORM public.cashier_receipt_settings_set(v_m, true); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := 'DENIED'; END;
  ASSERT v_err = 'DENIED', '669d: staff flipped the app QR';

  -- 669e: the storage object is readable by this shop only.
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO v_n FROM storage.objects WHERE bucket_id = 'cashier-receipts' AND name = v_path;
  ASSERT v_n = 1, '669e: staff could not read the shop picture';
  RESET ROLE;

  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_outsider, 'role', 'authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO v_n FROM storage.objects WHERE bucket_id = 'cashier-receipts' AND name = v_path;
  ASSERT v_n = 0, '669e: an outsider read the shop picture';
  BEGIN
    INSERT INTO storage.objects(bucket_id, name) VALUES ('cashier-receipts', v_m::text || '/x.png');
    v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := 'DENIED'; END;
  ASSERT v_err = 'DENIED', '669e: an outsider wrote into the shop folder';
  RESET ROLE;

  -- 669f: an unrelated account gets no profile at all.
  BEGIN PERFORM public.cashier_receipt_profile(v_m, NULL, NULL); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := 'DENIED'; END;
  ASSERT v_err = 'DENIED', '669f: an outsider read the shop profile';

  -- 669g: the app QR toggle, owner only, and it reaches the profile.
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  v := public.cashier_receipt_settings_set(v_m, true);
  ASSERT (v->>'app_qr_enabled')::boolean, '669g: owner could not flip it';
  v := public.cashier_receipt_profile(v_m, NULL, NULL);
  ASSERT (v->>'app_qr_enabled')::boolean, '669g: the flip did not reach the profile';
  ASSERT EXISTS (SELECT 1 FROM public.cashier_audit_log
                  WHERE merchant_id = v_m AND action = 'receipt.app_qr_toggled'),
    '669g: no audit row for the toggle';

  -- 669h: no client role touches the settings table directly, and RLS is on.
  ASSERT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.cashier_receipt_settings'::regclass),
    '669h: RLS must be enabled on cashier_receipt_settings';
  ASSERT NOT has_table_privilege('authenticated', 'public.cashier_receipt_settings', 'SELECT'), '669h: client select';
  ASSERT NOT has_table_privilege('authenticated', 'public.cashier_receipt_settings', 'INSERT'), '669h: client insert';
  ASSERT NOT has_table_privilege('anon', 'public.cashier_receipt_settings', 'SELECT'), '669h: anon select';
  ASSERT NOT has_function_privilege('anon', 'public.cashier_receipt_profile(uuid,uuid,text)', 'EXECUTE'),
    '669h: anon profile';
  ASSERT NOT has_function_privilege('anon', 'public.cashier_receipt_set_instapay_qr(uuid,text)', 'EXECUTE'),
    '669h: anon setter';
  ASSERT NOT has_function_privilege('anon', 'public.cashier_receipt_settings_set(uuid,boolean)', 'EXECUTE'),
    '669h: anon toggle';

  RAISE NOTICE '669 receipt profile: all assertions passed';
END
$$;
ROLLBACK;
