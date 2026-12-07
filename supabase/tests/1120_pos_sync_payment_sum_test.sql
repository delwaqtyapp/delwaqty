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
--   W1 0.5 kg at 10.01, paid 5.01 (the till's own figure)   -> accepted, total and line_total 5.01
--   W2 two 0.5 kg lines at 10.01, paid 10.02                -> accepted, total 10.02
--   W3 0.5 kg at 10.01, paid 5.02                           -> PAYMENT_SUM_OVER, no sale row
--
-- The three W cases are weight sales, which are a normal shop and not an edge: the till's
-- quick-line prompt asks for kilos in so many words, and the till rounds each line total to
-- 2dp before it sums them. They exist because the guard as first written compared payments
-- to an unrounded v_total, which refused 5.01 against 5.005 and 10.02 against 10.010.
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
  v_p2 uuid := gen_random_uuid();
  v_r jsonb;
  v_reason text;
  v_sale uuid;
  v_n int;
  v_before int;
  v_total numeric;
  v_debt numeric;
  v_line numeric;
  v_bad text[] := ARRAY[]::text[];
BEGIN
  INSERT INTO auth.users(id, email) VALUES (v_owner, 'z1120.owner@example.invalid');
  INSERT INTO public.merchants(id, name, owner_user_id, type, status)
    VALUES (v_m, 'z1120-shop', v_owner, 'food', 'active');
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, pro, status, grace_days)
    VALUES (v_m, '1120-K1', 'core_monthly', true, 'active', 3);
  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity)
    VALUES (v_p, v_m, 'widget', 100, 100);
  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity)
    VALUES (v_p2, v_m, 'weighted widget', 10.01, 100);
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

  -- W: weight-based lines, which are a normal shop, not an edge. The till's quick-line
  -- prompt asks for kilos in so many words ("الكمية (للوزن: بالكيلو مثل 0.5)",
  -- MainWindow.xaml.cs:393), sends the fractional qty as typed (OutboxOp.cs:88), and
  -- SaleBuilder.cs rounds EACH line total to 2dp (:23) before summing the subtotal (:100),
  -- then rounds every payment to 2dp (:83). So the till's payment equals a per-line 2dp
  -- total by construction, and the server only agrees with it if the server rounds per
  -- line too. These cases collect their failures and report them together, so one red run
  -- names every case instead of stopping at the first: a fix that satisfies only the first
  -- one cannot look green.
  BEGIN
    -- W1: one 0.5 kg line at 10.01 is 5.005 raw. The till rounds the line to 5.01 and
    -- auto-balances a 5.01 cash payment (SaleBuilder.Close), so 5.01 is what it sends.
    v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
      'type','sale','op_id',gen_random_uuid(),'created_offline_at',now(),
      'payload', jsonb_build_object('shift_id', v_s,
        'items', jsonb_build_array(jsonb_build_object('product_id',v_p2,'qty',0.5,
          'unit_price',10.01,'is_weight_based',true)),
        'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',5.01))))));
    IF NOT COALESCE((v_r->'results'->0->>'ok')::boolean, false) THEN
      v_bad := v_bad || ('W1 refused a weight sale the till can ring: '
        || COALESCE(v_r->'results'->0->>'reason', v_r::text));
    ELSE
      v_sale := (v_r->'results'->0->>'sale_id')::uuid;
      SELECT total_amount, (items->0->>'line_total')::numeric INTO v_total, v_line
        FROM public.pos_sales WHERE id = v_sale;
      IF v_total <> 5.01 THEN
        v_bad := v_bad || ('W1 recorded a total of ' || v_total || ', not the 5.01 the till charged');
      END IF;
      IF v_line <> 5.01 THEN
        v_bad := v_bad || ('W1 stored a line_total of ' || v_line || ', not the 5.01 the paper shows');
      END IF;
    END IF;
  EXCEPTION WHEN OTHERS THEN
    v_bad := v_bad || ('W1 raised: ' || SQLERRM);
  END;

  BEGIN
    -- W2: two 0.5 kg lines at 10.01. The till rounds each line and sends 5.01 + 5.01 =
    -- 10.02. A server that rounds only the summed 10.010 answers OVER on the till's own
    -- payment - this is the case that says the rounding has to be per line.
    v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
      'type','sale','op_id',gen_random_uuid(),'created_offline_at',now(),
      'payload', jsonb_build_object('shift_id', v_s,
        'items', jsonb_build_array(
          jsonb_build_object('product_id',v_p2,'qty',0.5,'unit_price',10.01,'is_weight_based',true),
          jsonb_build_object('product_id',v_p2,'qty',0.5,'unit_price',10.01,'is_weight_based',true)),
        'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',10.02))))));
    IF NOT COALESCE((v_r->'results'->0->>'ok')::boolean, false) THEN
      v_bad := v_bad || ('W2 refused two weight lines the till can ring: '
        || COALESCE(v_r->'results'->0->>'reason', v_r::text));
    ELSE
      v_sale := (v_r->'results'->0->>'sale_id')::uuid;
      SELECT total_amount INTO v_total FROM public.pos_sales WHERE id = v_sale;
      IF v_total <> 10.02 THEN
        v_bad := v_bad || ('W2 recorded a total of ' || v_total || ', not the 10.02 the till charged');
      END IF;
    END IF;
  EXCEPTION WHEN OTHERS THEN
    v_bad := v_bad || ('W2 raised: ' || SQLERRM);
  END;

  BEGIN
    -- W3: the guard must still bite after the rounding. On a 5.01 weight sale, 5.02 is a
    -- piastre over, not a rounding artefact, and it must still be refused with no row.
    SELECT count(*) INTO v_before FROM public.pos_sales WHERE merchant_id = v_m;
    v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
      'type','sale','op_id',gen_random_uuid(),'created_offline_at',now(),
      'payload', jsonb_build_object('shift_id', v_s,
        'items', jsonb_build_array(jsonb_build_object('product_id',v_p2,'qty',0.5,
          'unit_price',10.01,'is_weight_based',true)),
        'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',5.02))))));
    IF COALESCE((v_r->'results'->0->>'ok')::boolean, false) THEN
      v_bad := v_bad || 'W3 accepted a 5.02 payment on a 5.01 weight sale';
    ELSE
      IF split_part(COALESCE(v_r->'results'->0->>'reason',''), ':', 1) <> 'PAYMENT_SUM_OVER' THEN
        v_bad := v_bad || ('W3 refused with ' || COALESCE(v_r->'results'->0->>'reason','null')
          || ', not PAYMENT_SUM_OVER');
      END IF;
      SELECT count(*) INTO v_n FROM public.pos_sales WHERE merchant_id = v_m;
      IF v_n <> v_before THEN
        v_bad := v_bad || ('W3 wrote a row for a refused sale, ' || (v_n - v_before) || ' of them');
      END IF;
    END IF;
  EXCEPTION WHEN OTHERS THEN
    v_bad := v_bad || ('W3 raised: ' || SQLERRM);
  END;

  ASSERT COALESCE(array_length(v_bad, 1), 0) = 0,
    '1120 weight cases: ' || array_to_string(v_bad, ' | ');
END
$t$;
ROLLBACK;
