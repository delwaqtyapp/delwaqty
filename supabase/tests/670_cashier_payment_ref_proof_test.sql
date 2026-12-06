-- Run after 340, 471, 522 and 669. Synthetic fixtures, rolled back.
-- DISPOSABLE-DATABASE-ONLY.
BEGIN;
DO $$
DECLARE
  v_owner uuid := gen_random_uuid(); v_cashier uuid := gen_random_uuid();
  v_other uuid := gen_random_uuid();
  v_m uuid := gen_random_uuid(); v_m2 uuid := gen_random_uuid();
  v_b1 uuid := gen_random_uuid();
  v_sale uuid := gen_random_uuid();
  v jsonb; v_sale2 uuid; v_err text; v_rows int; v_ref text; v_path text;
  v_dev2 uuid := gen_random_uuid(); v_salt2 bytea := decode(md5(random()::text), 'hex');
  v_secret2 text := repeat('q7zx', 12);
  v_dev uuid := gen_random_uuid(); v_salt bytea := decode(md5(random()::text), 'hex');
  v_secret text := repeat('p4ss', 12);   -- 48 chars: inside the 32..200 the verifier accepts
BEGIN
  INSERT INTO auth.users(id, email) VALUES
    (v_owner,'z670.owner@example.invalid'),
    (v_cashier,'z670.cashier@example.invalid'),
    (v_other,'z670.other@example.invalid');
  -- The auth trigger already created these profiles; name them, do not insert again.
  UPDATE public.users SET full_name = 'Z670 Owner'   WHERE id = v_owner;
  UPDATE public.users SET full_name = 'Z670 Cashier' WHERE id = v_cashier;
  UPDATE public.users SET full_name = 'Z670 Other'   WHERE id = v_other;

  INSERT INTO public.merchants(id, name, owner_user_id, type, status, phone, address,latitude,longitude)
    VALUES (v_m,'z670-shop',v_owner,'food','active','01000000000','z670 street',30.0444,31.2357),
           (v_m2,'z670-other-shop',v_other,'food','active','01000000001','z670 other street',30.0444,31.2357);
  INSERT INTO public.branches(id, merchant_id, name, is_primary) VALUES (v_b1,v_m,'z670-b1',true);
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, status, grace_days)
    VALUES (v_m,'670-K1','core_monthly','active',3),
           (v_m2,'670-K2','core_monthly','active',3);
  INSERT INTO public.cashier_devices(id, merchant_id, name, secret_salt, secret_hash, status)
    VALUES (v_dev2, v_m2, 'كاشير 670 ب', v_salt2, public._cashier_device_secret_hash(v_salt2, v_secret2), 'active');
  -- The till the reference is recorded from: the RPC requires a live device.
  INSERT INTO public.cashier_devices(id, merchant_id, name, secret_salt, secret_hash, status)
    VALUES (v_dev, v_m, 'كاشير 670', v_salt, public._cashier_device_secret_hash(v_salt, v_secret), 'active');
  INSERT INTO public.merchant_staff(merchant_id,user_id,username,full_name,role,branch_id,must_change_password)
    VALUES (v_m,v_cashier,'z670cashier','Z670 Cashier','cashier',v_b1,false);

  -- One synced InstaPay sale with its payment row.
  INSERT INTO public.pos_sales(id, merchant_id, cashier_user_id, items, subtotal, total_amount,
                               payment_method, status, idempotency_key)
    VALUES (v_sale, v_m, v_owner, '[]'::jsonb, 120, 120, 'instapay', 'completed', 'op-670-a');
  INSERT INTO public.pos_sale_payments(sale_id, method, amount) VALUES (v_sale, 'instapay', 120);

  v_path := v_m::text || '/op-670-a/proof-0.jpg';

  -- 670a: the owner records the transfer number and the picture.
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  v := public.cashier_payment_proof_set(v_m, 'op-670-a', 'instapay', 120,
                                       ' 123456789012 ', v_path, v_dev, v_secret);
  ASSERT (v->>'ok')::boolean, '670a: owner call refused: ' || COALESCE(v->>'error','?');
  SELECT transfer_ref, proof_path INTO v_ref, v_path FROM public.pos_sale_payments WHERE sale_id = v_sale;
  ASSERT v_ref = '123456789012', '670a: reference not stored or not trimmed';
  ASSERT v_path = v_m::text || '/op-670-a/proof-0.jpg', '670a: proof path not stored';
  ASSERT EXISTS (SELECT 1 FROM public.cashier_audit_log
                  WHERE merchant_id = v_m AND action = 'payment.meta_set'),
    '670a: no audit row for the reference';

  -- 670b: a retried call never overwrites what the cashier already recorded.
  v := public.cashier_payment_proof_set(v_m, 'op-670-a', 'instapay', 120, '999999999999', NULL, v_dev, v_secret);
  ASSERT (v->>'ok')::boolean, '670b: retry refused';
  SELECT transfer_ref INTO v_ref FROM public.pos_sale_payments WHERE sale_id = v_sale;
  ASSERT v_ref = '123456789012', '670b: a retry overwrote the recorded reference';

  -- 670c: a picture outside the shop's own folder is refused.
  v := public.cashier_payment_proof_set(v_m, 'op-670-a', 'instapay', 120, NULL,
                                       gen_random_uuid()::text || '/proof-0.jpg', v_dev, v_secret);
  ASSERT (v->>'ok')::boolean = false AND v->>'error' = 'bad_proof_path',
    '670c: a foreign folder was accepted';

  -- 670d: only the two transfer methods carry a reference.
  v := public.cashier_payment_proof_set(v_m, 'op-670-a', 'cash', 120, '123456789012', NULL, v_dev, v_secret);
  ASSERT (v->>'ok')::boolean = false AND v->>'error' = 'method_not_transfer',
    '670d: cash accepted a transfer reference';

  -- 670j: a picture path for another sale's op id, or another payment's index, is refused.
  v := public.cashier_payment_proof_set(v_m, 'op-670-a', 'instapay', 120, NULL,
                                       v_m::text || '/op-other/proof-0.jpg', v_dev, v_secret);
  ASSERT (v->>'ok')::boolean = false AND v->>'error' = 'bad_proof_path', '670j: another op id was accepted';
  v := public.cashier_payment_proof_set(v_m, 'op-670-a', 'instapay', 120, NULL,
                                       v_m::text || '/op-670-a/proof-1.jpg', v_dev, v_secret, 0);
  ASSERT (v->>'ok')::boolean = false AND v->>'error' = 'bad_proof_path', '670j: another index was accepted';
  v := public.cashier_payment_proof_set(v_m, 'op-670-a', 'instapay', 120, NULL,
                                       v_m::text || '/op-670-a/proof-0/x.jpg', v_dev, v_secret);
  ASSERT (v->>'ok')::boolean = false AND v->>'error' = 'bad_proof_path', '670j: a deeper path was accepted';

  -- 670k: two alike transfers on one sale are two rows, each keeps its own reference.
  INSERT INTO public.pos_sales(id, merchant_id, cashier_user_id, items, subtotal, total_amount,
                               payment_method, status, idempotency_key)
    VALUES (gen_random_uuid(), v_m, v_owner, '[]'::jsonb, 100, 100, 'instapay', 'completed', 'op-670-b')
    RETURNING id INTO v_sale2;
  INSERT INTO public.pos_sale_payments(sale_id, method, amount) VALUES (v_sale2, 'instapay', 50);
  INSERT INTO public.pos_sale_payments(sale_id, method, amount) VALUES (v_sale2, 'instapay', 50);
  v := public.cashier_payment_proof_set(v_m, 'op-670-b', 'instapay', 50, '111111111111', NULL, v_dev, v_secret, 0);
  ASSERT (v->>'ok')::boolean, '670k: first alike payment refused';
  v := public.cashier_payment_proof_set(v_m, 'op-670-b', 'instapay', 50, '222222222222',
                                       v_m::text || '/op-670-b/proof-1.png', v_dev, v_secret, 1);
  ASSERT (v->>'ok')::boolean, '670k: second alike payment refused';
  ASSERT (SELECT count(*) FROM public.pos_sale_payments WHERE sale_id = v_sale2
           AND transfer_ref = '111111111111' AND proof_path IS NULL) = 1, '670k: first row wrong';
  ASSERT (SELECT count(*) FROM public.pos_sale_payments WHERE sale_id = v_sale2
           AND transfer_ref = '222222222222' AND proof_path = v_m::text || '/op-670-b/proof-1.png') = 1,
    '670k: second row wrong';
  v := public.cashier_payment_proof_set(v_m, 'op-670-b', 'instapay', 70, '333333333333', NULL, v_dev, v_secret, 1);
  ASSERT (v->>'ok')::boolean = false AND v->>'error' = 'payment_not_found', '670k: a wrong amount matched';

  -- 670e: another shop's owner cannot reach this shop's sale. Called as shop 2's owner,
  -- so the refusal is about the sale, not about who is calling.
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_other, 'role', 'authenticated')::text, true);
  v := public.cashier_payment_proof_set(v_m2, 'op-670-a', 'instapay', 120, '123456789012', NULL, v_dev2, v_secret2);
  ASSERT (v->>'ok')::boolean = false AND v->>'error' = 'sale_not_found',
    '670e: another shop''s sale was reachable';

  -- 670f: a staff member without the till's device credential cannot call it.
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_cashier, 'role', 'authenticated')::text, true);
  BEGIN
    PERFORM public.cashier_payment_proof_set(v_m, 'op-670-a', 'instapay', 120, '123456789012', NULL);
    v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := 'DENIED'; END;
  ASSERT v_err = 'DENIED', '670f: a staff call without a device was accepted';

  -- 670g: a client role cannot write the columns directly; only the RPC can. The
  -- update runs AS the staff member, so RLS decides it - as the owner of this DO block
  -- it would have succeeded and proved nothing.
  EXECUTE 'SET LOCAL ROLE authenticated';
  BEGIN
    UPDATE public.pos_sale_payments SET transfer_ref = '777777777777' WHERE sale_id = v_sale;
    GET DIAGNOSTICS v_rows = ROW_COUNT;
  EXCEPTION WHEN insufficient_privilege THEN
    v_rows := 0;   -- no UPDATE privilege at all: refused, which is the point
  END;
  EXECUTE 'RESET ROLE';
  ASSERT v_rows = 0, '670g: a staff session wrote pos_sale_payments directly';
  SELECT transfer_ref INTO v_ref FROM public.pos_sale_payments WHERE sale_id = v_sale;
  ASSERT v_ref = '123456789012', '670g: the direct write changed the reference';

  -- 670i: a live staff member may attach a picture, but only in the shop's own folder,
  -- and can never replace or delete one.
  EXECUTE 'SET LOCAL ROLE authenticated';
  INSERT INTO storage.objects(bucket_id, name)
    VALUES ('cashier-payment-proofs', v_m::text || '/op-670-a/staff.jpg');
  BEGIN
    INSERT INTO storage.objects(bucket_id, name)
      VALUES ('cashier-payment-proofs', v_m2::text || '/op-670-a/staff.jpg');
    v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := 'DENIED'; END;
  ASSERT v_err = 'DENIED', '670i: staff wrote into another shop folder';
  BEGIN
    INSERT INTO storage.objects(bucket_id, name)
      VALUES ('cashier-payment-proofs', v_m::text || '/op-670-a/deep/staff.jpg');
    v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := 'DENIED'; END;
  ASSERT v_err = 'DENIED', '670i: staff wrote a deeper path';
  BEGIN
    INSERT INTO storage.objects(bucket_id, name)
      VALUES ('cashier-payment-proofs', v_m::text || '/op-670-a/staff.exe');
    v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := 'DENIED'; END;
  ASSERT v_err = 'DENIED', '670i: staff wrote a non-image name';
  UPDATE storage.objects SET name = v_m::text || '/op-670-a/staff2.jpg'
   WHERE bucket_id = 'cashier-payment-proofs' AND name = v_m::text || '/op-670-a/staff.jpg';
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  ASSERT v_rows = 0, '670i: staff replaced a proof picture';
  BEGIN
    DELETE FROM storage.objects
     WHERE bucket_id = 'cashier-payment-proofs' AND name = v_m::text || '/op-670-a/staff.jpg';
    GET DIAGNOSTICS v_rows = ROW_COUNT;
  EXCEPTION WHEN OTHERS THEN
    v_rows := 0;   -- storage.protect_delete raises before RLS on prod: refused as well
  END;
  ASSERT v_rows = 0, '670i: staff deleted a proof picture';
  EXECUTE 'RESET ROLE';

  -- 670l: the new columns did not leave the pinned table drifting.
  ASSERT NOT EXISTS (SELECT 1 FROM public.cashier_policy_pin_drift()), '670l: policy pin drift after 670';

  -- 670h: the bucket and its policies exist, and anon cannot execute the RPC.
  ASSERT EXISTS (SELECT 1 FROM storage.buckets WHERE id = 'cashier-payment-proofs' AND public = false),
    '670h: the proofs bucket is missing or public';
  ASSERT EXISTS (SELECT 1 FROM pg_policies
                  WHERE schemaname = 'storage' AND tablename = 'objects'
                    AND policyname = 'cashier_payment_proofs_read_shop'),
    '670h: the shop read policy is missing';
  ASSERT NOT has_function_privilege('anon',
    'public.cashier_payment_proof_set(uuid,text,text,numeric,text,text,uuid,text,integer)', 'EXECUTE'),
    '670h: anon can execute the RPC';
END
$$;
ROLLBACK;
