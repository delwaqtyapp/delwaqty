-- MEASUREMENT ONLY, NEVER MERGE: what the current cashier_sync_push body does with seven
-- payment payload shapes, at master 6c0fa97c. This file asserts nothing about the guard -
-- it dumps what the old body does so the guard can be written against measured behaviour
-- rather than an assumption about which shapes the clients send.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
DO $t$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_m uuid := gen_random_uuid();
  v_p uuid := gen_random_uuid();
  v_s uuid := gen_random_uuid();
  v_r jsonb;
  v_out text := '';
  v_n int;
  v_sum numeric;
  v_total numeric;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (v_owner, 'zzshape.owner@example.invalid');
  INSERT INTO public.merchants(id, name, owner_user_id, type, status)
    VALUES (v_m, 'zzshape-shop', v_owner, 'food', 'active');
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, pro, status, grace_days)
    VALUES (v_m, 'ZZSHAPE-K1', 'core_monthly', true, 'active', 3);
  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity)
    VALUES (v_p, v_m, 'widget', 100, 100);
  INSERT INTO public.pos_shifts(id, merchant_id, opened_by, opened_at, opening_float)
    VALUES (v_s, v_m, v_owner, now() - interval '1 hour', 0);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);

  -- 1 legacy: payment_method at the top of the payload, no payments key at all
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',gen_random_uuid(),'created_offline_at',now(),
    'payload', jsonb_build_object('shift_id', v_s, 'payment_method','cash',
      'items', jsonb_build_array(jsonb_build_object('product_id',v_p,'qty',2,'unit_price',100))))));
  v_out := v_out || ' [1 legacy no-key] ' || v_r::text;

  -- 2 exact: one cash row equal to the total
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',gen_random_uuid(),'created_offline_at',now(),
    'payload', jsonb_build_object('shift_id', v_s,
      'items', jsonb_build_array(jsonb_build_object('product_id',v_p,'qty',2,'unit_price',100)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',200))))));
  v_out := v_out || ' [2 exact 200/200] ' || v_r::text;

  -- 3 underpay: 100 against a 200 sale
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',gen_random_uuid(),'created_offline_at',now(),
    'payload', jsonb_build_object('shift_id', v_s,
      'items', jsonb_build_array(jsonb_build_object('product_id',v_p,'qty',2,'unit_price',100)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',100))))));
  v_out := v_out || ' [3 underpay 100/200] ' || v_r::text;

  -- 4 overpay: 300 against a 200 sale
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',gen_random_uuid(),'created_offline_at',now(),
    'payload', jsonb_build_object('shift_id', v_s,
      'items', jsonb_build_array(jsonb_build_object('product_id',v_p,'qty',2,'unit_price',100)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',300))))));
  v_out := v_out || ' [4 overpay 300/200] ' || v_r::text;

  -- 5 split: cash 100 + card 100
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',gen_random_uuid(),'created_offline_at',now(),
    'payload', jsonb_build_object('shift_id', v_s,
      'items', jsonb_build_array(jsonb_build_object('product_id',v_p,'qty',2,'unit_price',100)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',100),
                                    jsonb_build_object('method','card','amount',100))))));
  v_out := v_out || ' [5 split 100+100] ' || v_r::text;

  -- 6 partly deferred, deferred INSIDE the array, sum equal
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',gen_random_uuid(),'created_offline_at',now(),
    'payload', jsonb_build_object('shift_id', v_s,
      'items', jsonb_build_array(jsonb_build_object('product_id',v_p,'qty',2,'unit_price',100)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',100),
                                    jsonb_build_object('method','deferred','amount',100))))));
  v_out := v_out || ' [6 deferred-inside 100+100] ' || v_r::text;

  -- 7 empty payments array
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',gen_random_uuid(),'created_offline_at',now(),
    'payload', jsonb_build_object('shift_id', v_s,
      'items', jsonb_build_array(jsonb_build_object('product_id',v_p,'qty',2,'unit_price',100)),
      'payments', jsonb_build_array()))));
  v_out := v_out || ' [7 empty array] ' || v_r::text;

  SELECT count(*), COALESCE(sum(total_amount),0) INTO v_n, v_total FROM public.pos_sales WHERE merchant_id = v_m;
  SELECT count(*), COALESCE(sum(amount),0) INTO v_n, v_sum FROM public.pos_sale_payments p
    JOIN public.pos_sales s ON s.id = p.sale_id WHERE s.merchant_id = v_m;
  v_out := v_out || ' || rows: sales=' || (SELECT count(*) FROM public.pos_sales WHERE merchant_id = v_m)
        || ' payments=' || (SELECT count(*) FROM public.pos_sale_payments p JOIN public.pos_sales s ON s.id=p.sale_id WHERE s.merchant_id=v_m)
        || ' payment_sum=' || v_sum
        || ' debt=' || (SELECT COALESCE(sum(amount),0) FROM public.pos_debt_ledger WHERE merchant_id = v_m)
        || ' commission=' || (SELECT count(*) FROM public.platform_commissions WHERE member_id = v_owner);
  ASSERT false, 'SHAPES: ' || v_out;
END
$t$;
ROLLBACK;
