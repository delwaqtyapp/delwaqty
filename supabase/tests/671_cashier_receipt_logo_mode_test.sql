-- Run after 471, 522, 629, 669 and 671. Synthetic fixtures, rolled back.
-- DISPOSABLE-DATABASE-ONLY.
BEGIN;
DO $$
DECLARE
  v_owner uuid := gen_random_uuid(); v_cashier uuid := gen_random_uuid();
  v_m uuid := gen_random_uuid(); v_m2 uuid := gen_random_uuid(); v_owner2 uuid := gen_random_uuid();
  v_b1 uuid := gen_random_uuid();
  v jsonb; v_err text;
BEGIN
  INSERT INTO auth.users(id, email) VALUES
    (v_owner,'z671.owner@example.invalid'),
    (v_cashier,'z671.cashier@example.invalid'),
    (v_owner2,'z671.owner2@example.invalid');
  UPDATE public.users SET full_name = 'Z Owner' WHERE id = v_owner;
  INSERT INTO public.merchants(id, name, owner_user_id, type, status, phone, address, logo_url,latitude,longitude)
    VALUES (v_m,'z671-shop',v_owner,'food','active','01000000000','z671 street','https://x/z671.png',30.0444,31.2357);
  -- A shop that never uploaded a logo.
  INSERT INTO public.merchants(id, name, owner_user_id, type, status, phone, address,latitude,longitude)
    VALUES (v_m2,'z671-nologo',v_owner2,'food','active','01000000001','z671 street 2',30.0444,31.2357);
  INSERT INTO public.branches(id, merchant_id, name, is_primary) VALUES (v_b1,v_m,'z671-b1',true);
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, status, grace_days)
    VALUES (v_m,'671-K1','core_monthly','active',3), (v_m2,'671-K2','core_monthly','active',3);
  INSERT INTO public.merchant_staff(merchant_id,user_id,username,full_name,role,branch_id,must_change_password)
    VALUES (v_m,v_cashier,'z671cashier','Z Cashier','cashier',v_b1,false);

  -- 671a: nothing chosen is auto: a shop with an uploaded logo keeps it, a shop without
  -- one gets the Delwaqty logo. Neither has a stored choice.
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  v := public.cashier_receipt_profile(v_m, NULL, NULL);
  ASSERT v->>'logo_mode' = 'own', '671a: a shop with a logo lost it';
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_owner2, 'role', 'authenticated')::text, true);
  v := public.cashier_receipt_profile(v_m2, NULL, NULL);
  ASSERT v->>'logo_mode' = 'delwaqty', '671a: a shop without a logo is not delwaqty';
  ASSERT NOT EXISTS (SELECT 1 FROM public.cashier_receipt_settings WHERE merchant_id IN (v_m, v_m2) AND logo_mode IS NOT NULL),
    '671a: a mode was stored without a choice';
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);

  -- 671a2: an explicit delwaqty wins over an uploaded logo.
  v := public.cashier_receipt_logo_mode_set(v_m, 'delwaqty');
  v := public.cashier_receipt_profile(v_m, NULL, NULL);
  ASSERT v->>'logo_mode' = 'delwaqty', '671a2: an explicit delwaqty did not win over the logo';

  -- 671b: none stays none, even though the shop has a logo (no fallback).
  v := public.cashier_receipt_logo_mode_set(v_m, 'none');
  ASSERT (v->>'ok')::boolean AND v->>'logo_mode' = 'none', '671b: set refused';
  v := public.cashier_receipt_profile(v_m, NULL, NULL);
  ASSERT v->>'logo_mode' = 'none', '671b: none fell back';

  -- 671c: own with an uploaded logo reads back as own.
  v := public.cashier_receipt_logo_mode_set(v_m, ' OWN ');
  ASSERT (v->>'ok')::boolean AND v->>'logo_mode' = 'own', '671c: own refused';
  v := public.cashier_receipt_profile(v_m, NULL, NULL);
  ASSERT v->>'logo_mode' = 'own', '671c: own not returned';

  -- 671d: own with nothing uploaded falls back to the Delwaqty logo, never to none.
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_owner2, 'role', 'authenticated')::text, true);
  v := public.cashier_receipt_logo_mode_set(v_m2, 'own');
  ASSERT (v->>'ok')::boolean, '671d: own refused';
  v := public.cashier_receipt_profile(v_m2, NULL, NULL);
  ASSERT v->>'logo_mode' = 'delwaqty', '671d: own without a logo did not fall back to delwaqty';

  -- 671e: a value outside the three is refused and changes nothing.
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  v := public.cashier_receipt_logo_mode_set(v_m, 'banner');
  ASSERT (v->>'ok')::boolean = false AND v->>'error' = 'bad_mode', '671e: a bad mode was accepted';
  v := public.cashier_receipt_profile(v_m, NULL, NULL);
  ASSERT v->>'logo_mode' = 'own', '671e: a refused value changed the setting';

  -- 671f: a cashier cannot change the owner's choice, nor can another shop's owner.
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_cashier, 'role', 'authenticated')::text, true);
  BEGIN
    PERFORM public.cashier_receipt_logo_mode_set(v_m, 'none');
    v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := 'DENIED'; END;
  ASSERT v_err = 'DENIED', '671f: a cashier changed the header';
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_owner2, 'role', 'authenticated')::text, true);
  BEGIN
    PERFORM public.cashier_receipt_logo_mode_set(v_m, 'none');
    v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := 'DENIED'; END;
  ASSERT v_err = 'DENIED', '671f: another shop owner changed the header';

  -- 671g: anon cannot execute the setter; nothing drifted.
  ASSERT NOT has_function_privilege('anon', 'public.cashier_receipt_logo_mode_set(uuid,text)', 'EXECUTE'),
    '671g: anon can set the header';
  ASSERT NOT EXISTS (SELECT 1 FROM public.cashier_policy_pin_drift()), '671g: pin drift';
END $$;
ROLLBACK;
