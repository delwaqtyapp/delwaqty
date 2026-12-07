-- MEASUREMENT ONLY, NEVER MERGE: the two shapes 1120's case N and the deferred bound cover,
-- pushed through the body 1120 replaces. If the old body accepts both, the two cases are
-- proven to depend on the new guard; if it refuses either, that case is not testing the guard.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
DO $t$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_m uuid := gen_random_uuid();
  v_p uuid := gen_random_uuid();
  v_s uuid := gen_random_uuid();
  v_cust uuid := gen_random_uuid();
  v_r jsonb;
  v_out text := '';
  v_sale uuid;
  v_debt numeric;
  v_total numeric;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (v_owner, 'zznd.owner@example.invalid');
  INSERT INTO public.merchants(id, name, owner_user_id, type, status)
    VALUES (v_m, 'zznd-shop', v_owner, 'food', 'active');
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, pro, status, grace_days)
    VALUES (v_m, 'ZZND-K1', 'core_monthly', true, 'active', 3);
  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity)
    VALUES (v_p, v_m, 'widget', 100, 100);
  INSERT INTO public.pos_shifts(id, merchant_id, opened_by, opened_at, opening_float)
    VALUES (v_s, v_m, v_owner, now() - interval '1 hour', 0);
  INSERT INTO public.pos_customers(id, merchant_id, client_op_id, name)
    VALUES (v_cust, v_m, gen_random_uuid(), 'zznd customer');
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);

  -- N: cash 300 and cash -100 on a 200 sale. The sum is exactly 200.
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',gen_random_uuid(),'created_offline_at',now(),
    'payload', jsonb_build_object('shift_id', v_s,
      'items', jsonb_build_array(jsonb_build_object('product_id',v_p,'qty',2,'unit_price',100)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',300),
                                    jsonb_build_object('method','cash','amount',-100))))));
  v_out := v_out || ' [N 300 + -100 on 200] ' || v_r::text;
  IF (v_r->'results'->0->>'ok')::boolean THEN
    v_sale := (v_r->'results'->0->>'sale_id')::uuid;
    SELECT total_amount INTO v_total FROM public.pos_sales WHERE id = v_sale;
    v_out := v_out || ' | row total=' || v_total
          || ' payment_rows=' || (SELECT count(*) FROM public.pos_sale_payments WHERE sale_id = v_sale)
          || ' payment_sum=' || (SELECT COALESCE(sum(amount),0) FROM public.pos_sale_payments WHERE sale_id = v_sale);
  END IF;

  -- DEF: cash 100 and deferred 300 on a 200 sale, with a real customer so the customer
  -- check cannot stop it before the money is booked.
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',gen_random_uuid(),'created_offline_at',now(),
    'payload', jsonb_build_object('shift_id', v_s, 'customer_id', v_cust::text,
      'items', jsonb_build_array(jsonb_build_object('product_id',v_p,'qty',2,'unit_price',100)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',100),
                                    jsonb_build_object('method','deferred','amount',300))))));
  v_out := v_out || ' || [DEF deferred 300 > total 200] ' || v_r::text;
  IF (v_r->'results'->0->>'ok')::boolean THEN
    v_sale := (v_r->'results'->0->>'sale_id')::uuid;
    SELECT COALESCE(sum(amount),0) INTO v_debt FROM public.pos_debt_ledger WHERE sale_id = v_sale;
    SELECT total_amount INTO v_total FROM public.pos_sales WHERE id = v_sale;
    v_out := v_out || ' | row total=' || v_total || ' debt_booked=' || v_debt;
  END IF;
  ASSERT false, 'N/DEF: ' || v_out;
END
$t$;
ROLLBACK;
