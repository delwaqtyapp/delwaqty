-- 1120: cashier_sync_push compares the payments to the sale total and refuses a sale whose
-- payments do not equal it. Eight cases, in the order the ruling gave them, with the legacy
-- web-POS sale first because it proves the guard knows what it is NOT for.
--
--   L  legacy: no payments key at all, payment_method only -> accepted, no payment rows
--   A  exact match 200/200                                  -> accepted
--   B  underpay 100/200                                     -> PAYMENT_SUM_SHORT, no sale row
--   C  overpay 300/200                                      -> PAYMENT_SUM_OVER, no sale row
--   D  split cash 100 + card 100                            -> accepted, two rows
--   E  partly deferred, deferred INSIDE the array           -> accepted, debt booked = deferred
--   F  explicitly empty array on a 200 sale                 -> PAYMENT_SUM_SHORT, no sale row
--   N  cash 300 + -100 on a 200 sale                        -> PAYMENT_NEGATIVE_AMOUNT, no row
--
-- Case N is beyond the ruling that named two codes, and it is honest about what it proves:
-- MEASURED on the body this migration replaces (PR 1218, head e6f3b43c), a sale carrying
-- cash 300 and cash -100 is already REFUSED there, by pos_sale_payments_amount_check. So
-- case N does NOT prove the guard prevents money moving - the constraint does that. It
-- proves the shape of the refusal: the constraint names a column, the guard names the line,
-- and only one of those is something a cashier can act on. Same call as 1080's case G.
--
-- Nothing is stubbed: the real function runs against real pos_sales, pos_sale_payments,
-- pos_debt_ledger and pos_customers rows. Every refusal case counts rows rather than
-- trusting the reason alone, because a reason with a written row behind it is not a refusal.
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
  v_reason text;
  v_sale uuid;
  v_n int;
  v_before int;
  v_total numeric;
  v_debt numeric;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (v_owner, 'z1120.owner@example.invalid');
  INSERT INTO public.merchants(id, name, owner_user_id, type, status)
    VALUES (v_m, 'z1120-shop', v_owner, 'food', 'active');
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, pro, status, grace_days)
    VALUES (v_m, '1120-K1', 'core_monthly', true, 'active', 3);
  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity)
    VALUES (v_p, v_m, 'widget', 100, 100);
  INSERT INTO public.pos_shifts(id, merchant_id, opened_by, opened_at, opening_float)
    VALUES (v_s, v_m, v_owner, now() - interval '1 hour', 0);
  INSERT INTO public.pos_customers(id, merchant_id, client_op_id, name)
    VALUES (v_cust, v_m, gen_random_uuid(), 'z1120 customer');
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);

  -- L: the legacy web-POS sale. payment_method only, NO payments key.
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',gen_random_uuid(),'created_offline_at',now(),
    'payload', jsonb_build_object('shift_id', v_s, 'payment_method','cash',
      'items', jsonb_build_array(jsonb_build_object('product_id',v_p,'qty',2,'unit_price',100))))));
  ASSERT (v_r->'results'->0->>'ok')::boolean,
    '1120 L: a legacy sale with no payments key must still be accepted: ' || v_r::text;
  v_sale := (v_r->'results'->0->>'sale_id')::uuid;
  SELECT count(*) INTO v_n FROM public.pos_sale_payments WHERE sale_id = v_sale;
  ASSERT v_n = 0, '1120 L: the legacy sale must write no payment rows, found ' || v_n;
  SELECT total_amount INTO v_total FROM public.pos_sales WHERE id = v_sale;
  ASSERT v_total = 200, '1120 L: the legacy sale must record 200, got ' || v_total;

  -- A: exact match.
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',gen_random_uuid(),'created_offline_at',now(),
    'payload', jsonb_build_object('shift_id', v_s,
      'items', jsonb_build_array(jsonb_build_object('product_id',v_p,'qty',2,'unit_price',100)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',200))))));
  ASSERT (v_r->'results'->0->>'ok')::boolean,
    '1120 A: a sale paid in full must be accepted: ' || v_r::text;
  v_sale := (v_r->'results'->0->>'sale_id')::uuid;
  SELECT count(*) INTO v_n FROM public.pos_sale_payments WHERE sale_id = v_sale;
  ASSERT v_n = 1, '1120 A: the accepted sale must carry one payment row, found ' || v_n;

  -- B: underpay.
  SELECT count(*) INTO v_before FROM public.pos_sales WHERE merchant_id = v_m;
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',gen_random_uuid(),'created_offline_at',now(),
    'payload', jsonb_build_object('shift_id', v_s,
      'items', jsonb_build_array(jsonb_build_object('product_id',v_p,'qty',2,'unit_price',100)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',100))))));
  ASSERT NOT (v_r->'results'->0->>'ok')::boolean,
    '1120 B: a 100 payment against a 200 sale was accepted: ' || v_r::text;
  v_reason := v_r->'results'->0->>'reason';
  ASSERT split_part(v_reason, ':', 1) = 'PAYMENT_SUM_SHORT',
    '1120 B: the refusal must be PAYMENT_SUM_SHORT, got ' || COALESCE(v_reason,'null');
  SELECT count(*) INTO v_n FROM public.pos_sales WHERE merchant_id = v_m;
  ASSERT v_n = v_before, '1120 B: a refused sale wrote a row, ' || (v_n - v_before) || ' of them';

  -- C: overpay.
  SELECT count(*) INTO v_before FROM public.pos_sales WHERE merchant_id = v_m;
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',gen_random_uuid(),'created_offline_at',now(),
    'payload', jsonb_build_object('shift_id', v_s,
      'items', jsonb_build_array(jsonb_build_object('product_id',v_p,'qty',2,'unit_price',100)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',300))))));
  ASSERT NOT (v_r->'results'->0->>'ok')::boolean,
    '1120 C: a 300 payment against a 200 sale was accepted: ' || v_r::text;
  v_reason := v_r->'results'->0->>'reason';
  ASSERT split_part(v_reason, ':', 1) = 'PAYMENT_SUM_OVER',
    '1120 C: the refusal must be PAYMENT_SUM_OVER, got ' || COALESCE(v_reason,'null');
  SELECT count(*) INTO v_n FROM public.pos_sales WHERE merchant_id = v_m;
  ASSERT v_n = v_before, '1120 C: a refused sale wrote a row, ' || (v_n - v_before) || ' of them';

  -- D: a split that sums.
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',gen_random_uuid(),'created_offline_at',now(),
    'payload', jsonb_build_object('shift_id', v_s,
      'items', jsonb_build_array(jsonb_build_object('product_id',v_p,'qty',2,'unit_price',100)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',100),
                                    jsonb_build_object('method','card','amount',100))))));
  ASSERT (v_r->'results'->0->>'ok')::boolean,
    '1120 D: a split that sums to the total must be accepted: ' || v_r::text;
  v_sale := (v_r->'results'->0->>'sale_id')::uuid;
  SELECT count(*) INTO v_n FROM public.pos_sale_payments WHERE sale_id = v_sale;
  ASSERT v_n = 2, '1120 D: the split sale must carry two payment rows, found ' || v_n;

  -- E: partly deferred, deferred INSIDE the array, sum equal.
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',gen_random_uuid(),'created_offline_at',now(),
    'payload', jsonb_build_object('shift_id', v_s, 'customer_id', v_cust::text,
      'items', jsonb_build_array(jsonb_build_object('product_id',v_p,'qty',2,'unit_price',100)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',100),
                                    jsonb_build_object('method','deferred','amount',100))))));
  ASSERT (v_r->'results'->0->>'ok')::boolean,
    '1120 E: a partly deferred sale whose payments sum to the total must be accepted - if this fails, the guard was written as sum(payments) + v_deferred: ' || v_r::text;
  v_sale := (v_r->'results'->0->>'sale_id')::uuid;
  SELECT COALESCE(sum(amount),0) INTO v_debt FROM public.pos_debt_ledger WHERE sale_id = v_sale;
  ASSERT v_debt = 100, '1120 E: the debt booked must equal the deferred portion 100, got ' || v_debt;
  SELECT total_amount INTO v_total FROM public.pos_sales WHERE id = v_sale;
  ASSERT v_total = 200, '1120 E: the partly deferred sale must record 200, got ' || v_total;

  -- F: an explicitly empty array on a sale worth money.
  SELECT count(*) INTO v_before FROM public.pos_sales WHERE merchant_id = v_m;
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',gen_random_uuid(),'created_offline_at',now(),
    'payload', jsonb_build_object('shift_id', v_s,
      'items', jsonb_build_array(jsonb_build_object('product_id',v_p,'qty',2,'unit_price',100)),
      'payments', jsonb_build_array()))));
  ASSERT NOT (v_r->'results'->0->>'ok')::boolean,
    '1120 F: a sale with an empty payments array was accepted: ' || v_r::text;
  v_reason := v_r->'results'->0->>'reason';
  ASSERT split_part(v_reason, ':', 1) = 'PAYMENT_SUM_SHORT',
    '1120 F: an empty array must be refused as SHORT, got ' || COALESCE(v_reason,'null');
  SELECT count(*) INTO v_n FROM public.pos_sales WHERE merchant_id = v_m;
  ASSERT v_n = v_before, '1120 F: a refused sale wrote a row, ' || (v_n - v_before) || ' of them';

  -- N: a negative row that makes the sum equal the total.
  SELECT count(*) INTO v_before FROM public.pos_sales WHERE merchant_id = v_m;
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',gen_random_uuid(),'created_offline_at',now(),
    'payload', jsonb_build_object('shift_id', v_s,
      'items', jsonb_build_array(jsonb_build_object('product_id',v_p,'qty',2,'unit_price',100)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',300),
                                    jsonb_build_object('method','cash','amount',-100))))));
  ASSERT NOT (v_r->'results'->0->>'ok')::boolean,
    '1120 N: 300 and -100 sum to 200 and were accepted on a 200 sale: ' || v_r::text;
  v_reason := v_r->'results'->0->>'reason';
  ASSERT split_part(v_reason, ':', 1) = 'PAYMENT_NEGATIVE_AMOUNT',
    '1120 N: the refusal must be PAYMENT_NEGATIVE_AMOUNT, got ' || COALESCE(v_reason,'null');
  SELECT count(*) INTO v_n FROM public.pos_sales WHERE merchant_id = v_m;
  ASSERT v_n = v_before, '1120 N: a refused sale wrote a row, ' || (v_n - v_before) || ' of them';
END
$t$;
ROLLBACK;
