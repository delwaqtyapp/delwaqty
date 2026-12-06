-- Run after 194, 471, 522 and 633. Synthetic fixtures, rolled back.
-- DISPOSABLE-DATABASE-ONLY.
BEGIN;
DO $$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_cust uuid := gen_random_uuid();
  v_cashier uuid := gen_random_uuid();
  v_other uuid := gen_random_uuid();
  v_m uuid := gen_random_uuid();
  v_m2 uuid := gen_random_uuid();
  v_b1 uuid := gen_random_uuid();
  v_dev uuid := gen_random_uuid();
  v_secret text := repeat('ab', 32);
  v_salt bytea := '\x0102030405060708090a0b0c0d0e0f10'::bytea;
  o1 uuid := gen_random_uuid();   -- paid, searching ride  -> cancelled + refunded
  o2 uuid := gen_random_uuid();   -- unpaid, matched ride   -> cancelled by staff
  o3 uuid := gen_random_uuid();   -- delivered             -> NOT_CANCELLABLE
  o4 uuid := gen_random_uuid();   -- ride inTrip           -> IN_CUSTODY
  o5 uuid := gen_random_uuid();   -- no ride               -> NO_DELIVERY
  o6 uuid := gen_random_uuid();   -- another shop's order  -> NOT_ALLOWED
  o7 uuid := gen_random_uuid();   -- paid, stock held, coupon redeemed -> restock + release
  v_prod uuid := gen_random_uuid(); v_coupon uuid := gen_random_uuid();
  r jsonb; v_n int; v_bal numeric; v_stock int;
BEGIN
  INSERT INTO auth.users(id, email) VALUES
    (v_owner,'z633.owner@example.invalid'), (v_cust,'z633.cust@example.invalid'),
    (v_cashier,'z633.cashier@example.invalid'), (v_other,'z633.other@example.invalid');
  INSERT INTO public.users(id, email, role) VALUES
    (v_owner,'z633.owner@example.invalid','customer'), (v_cust,'z633.cust@example.invalid','customer'),
    (v_cashier,'z633.cashier@example.invalid','customer'), (v_other,'z633.other@example.invalid','customer')
  ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
  INSERT INTO public.merchants(id, name, owner_user_id, type, status,latitude,longitude) VALUES
    (v_m,'z633-shop',v_owner,'food','active',30.0444,31.2357), (v_m2,'z633-other',v_other,'food','active',30.0444,31.2357);
  INSERT INTO public.branches(id, merchant_id, name, is_primary) VALUES (v_b1, v_m, 'z633-b1', true);
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, status, grace_days)
    VALUES (v_m,'633-K1','core_monthly','active',3);
  INSERT INTO public.merchant_staff(merchant_id,user_id,username,full_name,role,branch_id,must_change_password,permissions)
    VALUES (v_m,v_cashier,'z633cashier','Z','cashier',v_b1,false,'{"can_cancel_delivery": true}'::jsonb);
  INSERT INTO public.cashier_devices(id, merchant_id, name, branch_id, secret_salt, secret_hash, status)
    VALUES (v_dev, v_m, 'z633-till', v_b1, v_salt,
            public._cashier_device_secret_hash(v_salt, v_secret), 'active');
  INSERT INTO public.wallets(user_id, balance) VALUES (v_cust, 0);

  INSERT INTO public.orders(id,user_id,merchant_id,status,payment_status,subtotal,total_amount,dispatch_status) VALUES
    (o1,v_cust,v_m, 'preparing','paid',   100,100,'OFFERED'),
    (o2,v_cust,v_m, 'preparing','pending', 50, 50,'OFFERED'),
    (o3,v_cust,v_m, 'delivered','paid',    70, 70,'ACCEPTED'),
    (o4,v_cust,v_m, 'delivering','paid',   80, 80,'ACCEPTED'),
    (o5,v_cust,v_m, 'preparing','pending', 40, 40,'PENDING_DISPATCH'),
    (o6,v_cust,v_m2,'preparing','paid',    60, 60,'OFFERED');
  -- 633j fixtures: stock already decremented and a coupon already redeemed
  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (v_prod, v_m, 'z633 item', 20, true, 10);
  INSERT INTO public.coupons(id, code, discount_type, discount_value, used_count, merchant_id)
    VALUES (v_coupon, 'Z633', 'fixed', 10, 1, v_m);
  INSERT INTO public.orders(id,user_id,merchant_id,status,payment_status,subtotal,total_amount,dispatch_status,
                            stock_decremented,coupon_id)
    VALUES (o7,v_cust,v_m,'preparing','paid',100,100,'OFFERED',true,v_coupon);
  INSERT INTO public.coupon_redemptions(coupon_id, user_id, order_id) VALUES (v_coupon, v_cust, o7);
  INSERT INTO public.order_items(order_id, product_id, quantity, unit_price, total_price)
    VALUES (o7, v_prod, 5, 20, 100);
  INSERT INTO public.rides(rider_id, merchant_id, order_id, status, pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude) VALUES
    (v_cust, v_m, o7, 'searching', 30.0, 31.2, 30.1, 31.3),
    (v_cust, v_m, o1, 'searching', 30.0, 31.2, 30.1, 31.3),
    (v_cust, v_m, o2, 'matched',   30.0, 31.2, 30.1, 31.3),
    (v_cust, v_m, o3, 'completed', 30.0, 31.2, 30.1, 31.3),
    (v_cust, v_m, o4, 'inTrip',    30.0, 31.2, 30.1, 31.3),
    (v_cust, v_m2,o6, 'searching', 30.0, 31.2, 30.1, 31.3);

  -- 633a: the owner cancels a paid delivery: order closed, money returned, ride closed.
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  r := public.cashier_cancel_delivery(o1, 'customer unreachable');
  ASSERT (r->>'ok')::boolean, '633a: owner cancel failed: ' || r::text;
  ASSERT r->>'status' = 'cancelled', '633a: status';
  ASSERT (r->>'refunded')::boolean, '633a: paid order must be refunded';
  ASSERT (SELECT status FROM public.orders WHERE id = o1) = 'cancelled', '633a: order row';
  ASSERT (SELECT cancelled_by FROM public.orders WHERE id = o1) = 'merchant', '633a: cancelled_by';
  ASSERT (SELECT payment_status FROM public.orders WHERE id = o1) = 'refunded', '633a: payment_status';
  ASSERT (SELECT dispatch_status FROM public.orders WHERE id = o1) = 'EXPIRED', '633a: dispatch marker';
  ASSERT (SELECT status FROM public.rides WHERE order_id = o1) = 'cancelled', '633a: ride closed';
  ASSERT (SELECT balance FROM public.wallets WHERE user_id = v_cust) = 100, '633a: refund landed in the wallet';
  SELECT count(*) INTO v_n FROM public.cashier_audit_log WHERE merchant_id = v_m AND action = 'order.cancel_delivery';
  ASSERT v_n = 1, '633a: audit row';

  -- 633b: a cashier holding the flag, on a registered device.
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_cashier, 'role', 'authenticated')::text, true);
  r := public.cashier_cancel_delivery(o2, 'kitchen closed', v_dev, v_secret);
  ASSERT (r->>'ok')::boolean AND NOT (r->>'refunded')::boolean, '633b: staff cancel unpaid';
  ASSERT (SELECT status FROM public.orders WHERE id = o2) = 'cancelled', '633b: order row';

  -- 633c: the same cashier without the device.
  BEGIN PERFORM public.cashier_cancel_delivery(o3, 'x'); ASSERT false, '633c: no device accepted';
  EXCEPTION WHEN SQLSTATE 'P0001' THEN ASSERT SQLERRM = 'DEVICE_REQUIRED', '633c: wrong error: ' || SQLERRM; END;

  -- 633d: the flag is what grants it - clear it and the cashier is refused.
  UPDATE public.merchant_staff SET permissions = '{}'::jsonb WHERE user_id = v_cashier AND merchant_id = v_m;
  BEGIN PERFORM public.cashier_cancel_delivery(o3, 'x', v_dev, v_secret); ASSERT false, '633d: unpermitted staff cancelled';
  EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
  UPDATE public.merchant_staff SET permissions = '{"can_cancel_delivery": true}'::jsonb WHERE user_id = v_cashier AND merchant_id = v_m;

  -- 633e: a delivered order is not cancellable, and the refusal is audited.
  r := public.cashier_cancel_delivery(o3, 'x', v_dev, v_secret);
  ASSERT NOT (r->>'ok')::boolean AND r->>'reason' = 'NOT_CANCELLABLE', '633e: delivered order: ' || r::text;
  ASSERT (SELECT status FROM public.orders WHERE id = o3) = 'delivered', '633e: order must be untouched';
  SELECT count(*) INTO v_n FROM public.cashier_audit_log
   WHERE merchant_id = v_m AND action = 'order.cancel_delivery' AND (details->>'ok')::boolean = false;
  ASSERT v_n >= 1, '633e: refusal must be audited';

  -- 633f: goods already with the driver are an incident, not a cancel.
  r := public.cashier_cancel_delivery(o4, 'x', v_dev, v_secret);
  ASSERT NOT (r->>'ok')::boolean AND r->>'reason' = 'IN_CUSTODY', '633f: inTrip ride: ' || r::text;
  ASSERT (SELECT status FROM public.orders WHERE id = o4) = 'delivering', '633f: in-custody order must be untouched';

  -- 633g: nothing to cancel.
  r := public.cashier_cancel_delivery(o5, 'x', v_dev, v_secret);
  ASSERT NOT (r->>'ok')::boolean AND r->>'reason' = 'NO_DELIVERY', '633g: pickup order: ' || r::text;

  -- 633h: another shop's order and a made-up id are both NOT_ALLOWED (no oracle).
  BEGIN PERFORM public.cashier_cancel_delivery(o6, 'x', v_dev, v_secret); ASSERT false, '633h: foreign order';
  EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
  BEGIN PERFORM public.cashier_cancel_delivery(gen_random_uuid(), 'x', v_dev, v_secret); ASSERT false, '633h: unknown order';
  EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
  ASSERT (SELECT status FROM public.orders WHERE id = o6) = 'preparing', '633h: foreign order untouched';

  -- 633j: restock and coupon release through this path
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  r := public.cashier_cancel_delivery(o7, 'out of stock');
  ASSERT (r->>'ok')::boolean AND (r->>'refunded')::boolean, '633j: cancel failed: ' || r::text;
  SELECT stock_quantity INTO v_stock FROM public.products WHERE id = v_prod;
  ASSERT v_stock = 15, '633j: stock not restocked (got ' || v_stock || ')';
  ASSERT (SELECT used_count FROM public.coupons WHERE id = v_coupon) = 0, '633j: coupon not released';
  ASSERT NOT EXISTS (SELECT 1 FROM public.coupon_redemptions WHERE order_id = o7), '633j: redemption kept';
  ASSERT (SELECT stock_decremented FROM public.orders WHERE id = o7) = false, '633j: stock_decremented kept';

  -- 633k: a second cancel is refused and moves no money
  SELECT balance INTO v_bal FROM public.wallets WHERE user_id = v_cust;
  r := public.cashier_cancel_delivery(o7, 'again');
  ASSERT NOT (r->>'ok')::boolean AND r->>'reason' = 'NOT_CANCELLABLE', '633k: double cancel: ' || r::text;
  ASSERT (SELECT balance FROM public.wallets WHERE user_id = v_cust) = v_bal, '633k: double cancel moved money';
  ASSERT (SELECT count(*) FROM public.cashier_audit_log
           WHERE merchant_id = v_m AND action = 'order.cancel_delivery'
             AND (details->>'ok')::boolean = false) >= 3,
    '633k: refusals not audited';

  -- 633i: grants.
  ASSERT NOT has_function_privilege('anon','public.cashier_cancel_delivery(uuid,text,uuid,text)','EXECUTE'), '633i: anon';
  ASSERT has_function_privilege('authenticated','public.cashier_cancel_delivery(uuid,text,uuid,text)','EXECUTE'), '633i: authenticated';
  ASSERT NOT has_function_privilege('authenticated','public._cashier_cancel_delivery_core(uuid,text)','EXECUTE'), '633i: core';
  RAISE NOTICE '633 cancel delivery: all assertions passed';
END
$$;
ROLLBACK;
