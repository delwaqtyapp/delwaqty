-- Run after 479. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
BEGIN;
DO $$
DECLARE
  u uuid := gen_random_uuid(); m uuid; t uuid;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (u, 'z479.m@example.invalid');
  UPDATE public.users SET role = 'merchant', user_type = 'merchant', verification_status = 'approved' WHERE id = u;
  INSERT INTO public.merchants(owner_user_id, name, email, type, status, is_open, delivery_fee, min_order, delivery_time_min, rating,latitude,longitude)
    VALUES (u, 'z479 shop', 'z479.m@example.invalid', 'restaurant', 'active', true, 15, 50, 30, 5.0,30.0444,31.2357) RETURNING id INTO m;
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
  PERFORM set_config('role', 'authenticated', true);
  ASSERT NOT public.is_admin(), '479 fixture: merchant must not be admin';

  -- allowed: own fields, and an unchanged resend of the guarded ones (what the app does on save)
  t := public.update_my_storefront(p_name := 'z479 renamed', p_is_open := true, p_description := 'd');
  ASSERT t = m, '479 a: save of own fields must work';
  t := public.update_my_storefront(p_name := 'z479 again', p_is_open := false, p_type := 'restaurant', p_delivery_fee := 15, p_min_order := 50, p_delivery_time_min := 30);
  ASSERT t = m, '479 b: 13-arg save with unchanged guarded values must work';

  -- blocked: changed fee / min order / time / type, on both overloads
  BEGIN PERFORM public.update_my_storefront(p_is_open := true, p_delivery_fee := 0); ASSERT false, '479 c: fee change must fail';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM public.update_my_storefront(p_is_open := true, p_min_order := 0); ASSERT false, '479 d: min_order change must fail';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM public.update_my_storefront(p_is_open := true, p_delivery_time_min := 1); ASSERT false, '479 e: time change must fail';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM public.update_my_storefront(p_name := 'x', p_is_open := true, p_type := 'grocery'); ASSERT false, '479 f: type change must fail';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM public.update_my_storefront(p_name := 'x', p_is_open := true, p_delivery_fee := 1); ASSERT false, '479 g: fee change via 13-arg must fail';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;

  PERFORM set_config('role', 'postgres', true);
  ASSERT (SELECT delivery_fee = 15 AND min_order = 50 AND delivery_time_min = 30 AND type = 'restaurant' FROM public.merchants WHERE id = m),
    '479 h: guarded values must be unchanged';
  PERFORM set_config('request.jwt.claim.sub', '', true);
END $$;
ROLLBACK;
