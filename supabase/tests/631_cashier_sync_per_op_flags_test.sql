-- Run after 471, 522 and 631. Synthetic fixtures, rolled back.
-- DISPOSABLE-DATABASE-ONLY.
--
-- 631: per-op flags with accept-and-quarantine, and the same actor on the
-- shift close. Proves: the owner path is unchanged, staff need a device, an op
-- that already happened is accepted with perm_violation (never refused, never
-- left pending), only no-effect ops are refused, the flag lands on the row, the
-- shift close counts quarantined sales, and 419's license behavior survives.
BEGIN;
DO $$
DECLARE
  v_owner uuid := gen_random_uuid();   v_cashier uuid := gen_random_uuid();
  v_kitchen uuid := gen_random_uuid(); v_off uuid := gen_random_uuid();
  v_stranger uuid := gen_random_uuid(); v_admin uuid := gen_random_uuid();
  v_cust uuid := gen_random_uuid(); v_nolic_staff uuid := gen_random_uuid();
  v_m uuid := gen_random_uuid();       v_m_locked uuid := gen_random_uuid();
  v_m_nolic uuid := gen_random_uuid();
  v_b1 uuid := gen_random_uuid();      v_b2 uuid := gen_random_uuid();
  v_prod uuid := gen_random_uuid();
  v_custop uuid := gen_random_uuid();  v_shiftop uuid := gen_random_uuid();
  v_dev uuid := gen_random_uuid();     v_dev_bad uuid := gen_random_uuid();
  v_salt bytea; v_secret text;
  v_r jsonb; v_err text; v_n int; v_status text;
  v_owner_sale uuid; v_locked_sale uuid; v_shift uuid; v_owner_saleop uuid;
  v_sale uuid; v_void uuid; v_saleop jsonb; v_voidop jsonb;
  v_pv jsonb; v_cash numeric;
  v_price_before int; v_hist_before int;
BEGIN
  -- ── fixtures ──────────────────────────────────────────────────────────
  INSERT INTO auth.users(id, email) VALUES
    (v_owner,'z631.owner@example.invalid'),(v_cashier,'z631.cashier@example.invalid'),
    (v_kitchen,'z631.kitchen@example.invalid'),(v_off,'z631.off@example.invalid'),
    (v_stranger,'z631.stranger@example.invalid'),(v_admin,'z631.admin@example.invalid'),
    (v_cust,'z631.cust@example.invalid'),(v_nolic_staff,'z631.nolicstaff@example.invalid');
  INSERT INTO public.merchants(id, name, owner_user_id, type, status) VALUES
    (v_m,'z631-shop',v_owner,'food','active'),
    (v_m_locked,'z631-locked',v_owner,'food','active'),
    (v_m_nolic,'z631-nolic',v_owner,'food','active');
  INSERT INTO public.branches(id, merchant_id, name, is_primary) VALUES
    (v_b1,v_m,'z631-b1',true), (v_b2,v_m_nolic,'z631-b2',true);
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, pro, status, grace_days) VALUES
    (v_m,'631-K1','core_monthly',true,'active',3),
    (v_m_locked,'631-K2','core_monthly',true,'suspended',3);
  INSERT INTO public.merchant_staff(merchant_id,user_id,username,full_name,role,branch_id,must_change_password,permissions) VALUES
    (v_m,v_cashier,'z631cashier','Z Cashier','cashier',v_b1,false,'{"can_discount_pct":5}'),
    (v_m,v_kitchen,'z631kitchen','Z Kitchen','kitchen',v_b1,false,'{}'),
    (v_m,v_off,'z631off','Z Off','cashier',v_b1,false,'{}'),
    (v_m_nolic,v_nolic_staff,'z631cn','Z Cashier NL','cashier',v_b2,false,'{}');
  UPDATE public.merchant_staff SET is_active = false WHERE user_id = v_off;
  UPDATE public.users SET role = 'admin' WHERE id = v_admin;
  INSERT INTO public.products(id, merchant_id, name, price, is_available)
    VALUES (v_prod, v_m, 'z631 apple', 10, true);
  v_salt := extensions.gen_random_bytes(16);
  v_secret := encode(extensions.gen_random_bytes(32),'hex');
  INSERT INTO public.cashier_devices(id, merchant_id, name, branch_id, secret_salt, secret_hash, permissions) VALUES
    (v_dev, v_m, 'z631 counter', NULL, v_salt, public._cashier_device_secret_hash(v_salt, v_secret), '{}'),
    (v_dev_bad, v_m, 'z631 spare', NULL, v_salt, public._cashier_device_secret_hash(v_salt, 'unused'), '{}');

  -- ── 631A: signatures and grants ───────────────────────────────────────
  --
  -- These IS NULL checks are exact-identity lookups, not "is there a function I
  -- could call with two arguments": to_regprocedure matches the identity argument
  -- list, and a defaulted parameter does not shorten it. So a NULL here means the
  -- OLD function of that exact identity is gone, which is what 631 did
  -- (631_cashier_sync_per_op_flags.sql:87 and :89 drop the two- and three-argument
  -- forms before installing the four-argument ones).
  --
  -- Each absence is paired with a presence assertion, because an absence alone
  -- cannot tell "dropped" from "never existed": it would pass on a database where
  -- 340 never ran.
  ASSERT to_regprocedure('public.cashier_sync_push(uuid,jsonb)') IS NULL,
    '631A: the 2-arg sync_push survived';
  ASSERT to_regprocedure('public.cashier_sync_push(uuid,jsonb,uuid,text)') IS NOT NULL,
    '631A: the 4-arg sync_push is missing';
  ASSERT to_regprocedure('public.cashier_daily_close(uuid,uuid,numeric)') IS NULL,
    '631A: the 3-arg daily_close survived';
  -- 837 added a trailing defaulted p_opening_float and dropped the 5-arg form, so a
  -- call with five arguments still resolves, to the one function.
  ASSERT to_regprocedure('public.cashier_daily_close(uuid,uuid,numeric,uuid,text,numeric)') IS NOT NULL,
    '631A: the daily_close is missing';
  ASSERT NOT has_function_privilege('anon','public.cashier_sync_push(uuid,jsonb,uuid,text)','EXECUTE'),
    '631A: anon can sync';
  ASSERT NOT has_function_privilege('authenticated','public._cashier_actor(uuid,text,uuid,text,boolean)','EXECUTE'),
    '631A: clients can call the actor helper';

  -- ── 631B: owner, no device, client-priced line (old 2-arg call) ────────
  -- 1115: a sale resolves to a shift. The shift this file opens later is opened by a
  -- different cashier in a later call, so the owner's sale needs one of its own here;
  -- nothing in 631B is about shifts.
  INSERT INTO public.pos_shifts(merchant_id, opened_by, opened_at, opening_float)
    VALUES (v_m, v_owner, now() - interval '1 hour', 0);
  -- ── 631B: owner, no device, client-priced line (old 2-arg call) ────────
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_owner,'role','authenticated')::text, true);
  v_owner_saleop := gen_random_uuid();   -- the OP id, which is what the client sends
  v_saleop := jsonb_build_object('type','sale','op_id',v_owner_saleop,'created_offline_at',now(),
    'payload', jsonb_build_object(
      'items', jsonb_build_array(jsonb_build_object('product_id',NULL,'qty',1,'unit_price',10,
                                                    'name','X','discount_amount',0,'is_weight_based',false)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',10))));
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(v_saleop));
  ASSERT (v_r->'results'->0->>'ok')::boolean, '631B: owner sale refused: ' || v_r::text;
  ASSERT v_r->'results'->0->'perm_violation' = 'null'::jsonb, '631B: owner sale flagged: ' || v_r::text;
  v_owner_sale := (v_r->'results'->0->>'sale_id')::uuid;
  ASSERT v_owner_sale IS NOT NULL, '631B: owner sale not written';

  -- ── 631C: cashier with a verified device sells clean ──────────────────
  -- 1115: a sale resolves to a shift; the cashier needs one of their own.
  INSERT INTO public.pos_shifts(merchant_id, opened_by, opened_at, opening_float)
    VALUES (v_m, v_cashier, now() - interval '1 hour', 0);
  -- ── 631C: cashier with a verified device sells clean ──────────────────
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_cashier,'role','authenticated')::text, true);
  v_sale := gen_random_uuid();
  v_saleop := jsonb_build_object('type','sale','op_id',v_sale,'created_offline_at',now(),
    'payload', jsonb_build_object(
      'items', jsonb_build_array(jsonb_build_object('product_id',v_prod,'qty',1,'unit_price',10,
                                                    'name','apple','discount_amount',0,'is_weight_based',false)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',10))));
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(v_saleop), v_dev, v_secret);
  ASSERT (v_r->'results'->0->>'ok')::boolean, '631C: cashier sale refused: ' || v_r::text;
  ASSERT v_r->'results'->0->'perm_violation' = 'null'::jsonb, '631C: clean sale flagged: ' || v_r::text;

  -- ── 631D: staff are device-bound ──────────────────────────────────────
  BEGIN
    v_r := public.cashier_sync_push(v_m, jsonb_build_array(v_saleop));
    v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'DEVICE_REQUIRED', '631D: staff without a device: ' || v_err;
  BEGIN
    v_r := public.cashier_sync_push(v_m, jsonb_build_array(v_saleop), v_dev_bad, 'wrong-secret-0123456789abcdefghij');
    v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'NOT_ALLOWED', '631D: wrong device secret: ' || v_err;

  -- ── 631E: a cashier void is quarantined, not refused ──────────────────
  v_void := gen_random_uuid();
  v_voidop := jsonb_build_object('type','sale_void','op_id',v_void,'created_offline_at',now(),
    'payload', jsonb_build_object('sale_op_id', v_owner_saleop::text, 'reason','631 void'));
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(v_voidop), v_dev, v_secret);
  ASSERT (v_r->'results'->0->>'ok')::boolean, '631E: cashier void refused: ' || v_r::text;
  v_pv := v_r->'results'->0->'perm_violation';
  ASSERT v_pv = '["can_void"]'::jsonb, '631E: void flag: ' || v_r::text;
  SELECT status INTO v_status FROM public.pos_sales WHERE id = v_owner_sale;
  ASSERT v_status = 'voided', '631E: void did not apply: ' || v_status;
  SELECT perm_violation INTO v_pv FROM public.pos_sales WHERE id = v_owner_sale;
  ASSERT v_pv = '["can_void"]'::jsonb, '631E: flag not on the voided row: ' || v_pv::text;
  -- 631E2: the outbox resends the same void after a dropped response.
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(v_voidop), v_dev, v_secret);
  ASSERT (v_r->'results'->0->>'ok')::boolean, '631E2: replayed void reported failure: ' || v_r::text;
  ASSERT (v_r->'results'->0->>'sale_id')::uuid = v_owner_sale, '631E2: wrong sale id: ' || v_r::text;
  SELECT perm_violation INTO v_pv FROM public.pos_sales WHERE id = v_owner_sale;
  ASSERT v_pv = '["can_void"]'::jsonb, '631E2: replay changed the flag list: ' || v_pv::text;
  SELECT count(*) INTO v_n FROM public.pos_stock_moves
   WHERE merchant_id = v_m AND kind = 'void_restore' AND note = 'void of sale ' || v_owner_sale::text;
  ASSERT v_n = 1, '631E2: replay voided twice: ' || v_n;

  -- ── 631F: one quarantined op never aborts the batch ───────────────────
  v_sale := gen_random_uuid();
  v_saleop := jsonb_build_object('type','sale','op_id',v_sale,'created_offline_at',now(),
    'payload', jsonb_build_object(
      'items', jsonb_build_array(jsonb_build_object('product_id',v_prod,'qty',1,'unit_price',10,
                                                    'name','apple','discount_amount',0,'is_weight_based',false)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',10))));
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(v_voidop, v_saleop), v_dev, v_secret);
  ASSERT jsonb_array_length(v_r->'results') = 2, '631F: batch lost an op: ' || v_r::text;
  ASSERT (v_r->'results'->0->>'ok')::boolean, '631F: first op: ' || v_r::text;
  ASSERT (v_r->'results'->1->>'ok')::boolean, '631F: second op: ' || v_r::text;

  -- ── 631G: discount over the granted percent is quarantined ────────────
  v_sale := gen_random_uuid();
  v_saleop := jsonb_build_object('type','sale','op_id',v_sale,'created_offline_at',now(),
    'payload', jsonb_build_object(
      'items', jsonb_build_array(jsonb_build_object('product_id',v_prod,'qty',1,'unit_price',10,
                                                    'name','apple','discount_amount',2,'is_weight_based',false)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',8))));
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(v_saleop), v_dev, v_secret);
  ASSERT (v_r->'results'->0->>'ok')::boolean, '631G: 20% sale refused: ' || v_r::text;
  ASSERT v_r->'results'->0->'perm_violation' = '["can_discount_pct"]'::jsonb,
    '631G: discount flag: ' || v_r::text;
  SELECT perm_violation INTO v_pv FROM public.pos_sales
   WHERE merchant_id = v_m AND idempotency_key = v_sale::text;
  ASSERT v_pv = '["can_discount_pct"]'::jsonb, '631G: flag not on the row: ' || v_pv::text;

  -- 631H dropped: the shipped client has no return flow beyond sale_void
  -- (SaleBuilder rejects Qty <= 0), so can_return is covered by the void
  -- cases above. A partial-return op type is future work.

  -- ── 631I: a client-priced line is quarantined ─────────────────────────
  v_sale := gen_random_uuid();
  v_saleop := jsonb_build_object('type','sale','op_id',v_sale,'created_offline_at',now(),
    'payload', jsonb_build_object(
      'items', jsonb_build_array(jsonb_build_object('product_id',NULL,'qty',1,'unit_price',10,
                                                    'name','unknown','discount_amount',0,'is_weight_based',false)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',10))));
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(v_saleop), v_dev, v_secret);
  ASSERT v_r->'results'->0->'perm_violation' = '["can_change_price"]'::jsonb,
    '631I: client-priced flag: ' || v_r::text;

  -- ── 631J: price_change and stock_count are refused outright ──────────
  SELECT count(*) INTO v_n FROM public.pos_stock_moves WHERE merchant_id = v_m;
  v_price_before := v_n;
  SELECT count(*) INTO v_n FROM public.pos_price_history WHERE merchant_id = v_m;
  v_hist_before := v_n;
  -- the cashier role holds can_stock_count by default, so the refusal needs a
  -- cashier with that one flag switched off (restored right after the push).
  UPDATE public.merchant_staff SET permissions = permissions || '{"can_stock_count": false}'::jsonb
   WHERE merchant_id = v_m AND user_id = v_cashier;
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(
    jsonb_build_object('type','price_change','op_id',gen_random_uuid(),'created_offline_at',now(),
      'payload', jsonb_build_object('product_id',v_prod,'new_price',12)),
    jsonb_build_object('type','stock_count','op_id',gen_random_uuid(),'created_offline_at',now(),
      'payload', jsonb_build_object('product_id',v_prod,'counted',50))), v_dev, v_secret);
  UPDATE public.merchant_staff SET permissions = permissions - 'can_stock_count'
   WHERE merchant_id = v_m AND user_id = v_cashier;
  ASSERT NOT (v_r->'results'->0->>'ok')::boolean, '631J: price change accepted: ' || v_r::text;
  ASSERT v_r->'results'->0->>'reason' = 'PERM_can_change_price', '631J: price reason: ' || v_r::text;
  ASSERT NOT (v_r->'results'->1->>'ok')::boolean, '631J: stock count accepted: ' || v_r::text;
  ASSERT v_r->'results'->1->>'reason' = 'PERM_can_stock_count', '631J: count reason: ' || v_r::text;
  SELECT count(*) INTO v_n FROM public.pos_price_history WHERE merchant_id = v_m;
  ASSERT v_n = v_hist_before, '631J: a refused price change still wrote history';
  SELECT count(*) INTO v_n FROM public.pos_stock_moves WHERE merchant_id = v_m;
  ASSERT v_n = v_price_before, '631J: a refused stock count still moved stock';

  -- ── 631K: kitchen: shift_open and customer are both quarantined ───────
  -- #1337: the client blocks every sale while a shift_open has not synced, so
  -- refusing it would strand the till exactly like the customer op.
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_kitchen,'role','authenticated')::text, true);
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(
    jsonb_build_object('type','shift_open','op_id',v_shiftop,'created_offline_at',now(),
      'payload', jsonb_build_object('opening_float', 100)),
    jsonb_build_object('type','customer','op_id',v_custop,'created_offline_at',now(),
      'payload', jsonb_build_object('name','z631 walk-in'))), v_dev, v_secret);
  ASSERT (v_r->'results'->0->>'ok')::boolean, '631K: shift_open refused: ' || v_r::text;
  ASSERT v_r->'results'->0->'perm_violation' = '["can_close_shift"]'::jsonb,
    '631K: shift flag: ' || v_r::text;
  SELECT id INTO v_shift FROM public.pos_shifts
   WHERE merchant_id = v_m AND client_op_id = v_shiftop;
  ASSERT v_shift IS NOT NULL, '631K: shift not written';
  ASSERT (SELECT perm_violation FROM public.pos_shifts WHERE id = v_shift) = '["can_close_shift"]'::jsonb,
    '631K: shift flag not on the row';
  -- #1327: the customer op is accepted with the flag, never left pending.
  ASSERT (v_r->'results'->1->>'ok')::boolean, '631K: customer refused: ' || v_r::text;
  ASSERT v_r->'results'->1->'perm_violation' = '["can_sell"]'::jsonb,
    '631K: customer flag: ' || v_r::text;
  SELECT count(*) INTO v_n FROM public.cashier_audit_log
   WHERE merchant_id = v_m AND action = 'sync.customer_quarantined';
  ASSERT v_n = 1, '631K: quarantined customer not audited';
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_cashier,'role','authenticated')::text, true);

  -- ── 631L: bulk_price_pct refused, debt_payment quarantined ────────────
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(
    jsonb_build_object('type','bulk_price_pct','op_id',gen_random_uuid(),'created_offline_at',now(),
      'payload', jsonb_build_object('pct', 10))), v_dev, v_secret);
  ASSERT NOT (v_r->'results'->0->>'ok')::boolean, '631L: bulk accepted: ' || v_r::text;
  ASSERT v_r->'results'->0->>'reason' = 'PERM_can_change_price', '631L: bulk reason: ' || v_r::text;
  SELECT count(*) INTO v_n FROM public.pos_price_history WHERE merchant_id = v_m;
  ASSERT v_n = v_hist_before, '631L: a refused bulk change still wrote rows';
  -- actor check: the kitchen login has the kitchen role and no can_sell grant
  ASSERT EXISTS (SELECT 1 FROM public.merchant_staff WHERE merchant_id = v_m AND user_id = v_kitchen
                  AND role = 'kitchen' AND permissions->>'can_sell' IS NULL),
    '631L: fixture actor is not a plain kitchen login';
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_kitchen,'role','authenticated')::text, true);
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(
    jsonb_build_object('type','debt_payment','op_id',gen_random_uuid(),'created_offline_at',now(),
      'payload', jsonb_build_object('customer_id', v_custop::text, 'amount', 25))), v_dev, v_secret);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_cashier,'role','authenticated')::text, true);
  ASSERT (v_r->'results'->0->>'ok')::boolean, '631L: debt payment refused: ' || v_r::text;
  ASSERT v_r->'results'->0->'perm_violation' = '["can_sell"]'::jsonb,
    '631L: debt flag: ' || v_r::text;
  SELECT count(*) INTO v_n FROM public.pos_debt_ledger
   WHERE merchant_id = v_m AND perm_violation = '["can_sell"]'::jsonb;
  ASSERT v_n = 1, '631L: debt payment not flagged on the row';

  -- ── 631M: the cashier closes the shift; the quarantined sale counts ───
  ASSERT EXISTS (SELECT 1 FROM public.merchant_staff WHERE merchant_id = v_m AND user_id = v_cashier
                  AND role = 'cashier' AND (permissions->>'can_discount_pct')::int = 5
                  AND permissions->>'can_stock_count' IS NULL),
    '631M: fixture actor is not the 5%-discount cashier';
  v_sale := gen_random_uuid();
  v_saleop := jsonb_build_object('type','sale','op_id',v_sale,'created_offline_at',now(),
    'payload', jsonb_build_object(
      'shift_id', v_shift,
      'items', jsonb_build_array(jsonb_build_object('product_id',v_prod,'qty',1,'unit_price',10,
                                                    'name','apple','discount_amount',2,'is_weight_based',false)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',8))));
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(v_saleop), v_dev, v_secret);
  ASSERT v_r->'results'->0->'perm_violation' = '["can_discount_pct"]'::jsonb,
    '631M: shift sale flag: ' || v_r::text;
  v_r := public.cashier_daily_close(v_m, v_shift, 108, v_dev, v_secret);
  ASSERT COALESCE((v_r->>'ok')::boolean,false), '631M: cashier close failed: ' || v_r::text;
  ASSERT (v_r->>'sale_count')::int = 1, '631M: quarantined sale not counted: ' || v_r::text;
  ASSERT (v_r->>'sales_total')::numeric
         = (SELECT s.total_amount FROM public.pos_sales s WHERE s.idempotency_key = v_sale::text),
    '631M: quarantined total: ' || v_r::text;
  -- 631 / #1339: the close carries every quarantined op type in the shift,
  -- with a true total that is not capped by the 20-row detail sample.
  ASSERT (v_r->>'quarantined_count')::int >= 4, '631M: close undercounted quarantined ops: ' || v_r::text;
  ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(v_r->'quarantined') e WHERE e->>'kind' = 'shift_open'),
    '631M: shift_open missing from the close: ' || v_r::text;
  ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(v_r->'quarantined') e WHERE e->>'kind' = 'sale'),
    '631M: sale missing from the close: ' || v_r::text;
  ASSERT (SELECT (totals->>'quarantined_count')::int FROM public.pos_shifts WHERE id = v_shift)
         = (v_r->>'quarantined_count')::int,
    '631M: shift totals lost the quarantine count';

  -- ── 631N: kitchen cannot close the shift ──────────────────────────────
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_kitchen,'role','authenticated')::text, true);
  BEGIN
    v_r := public.cashier_daily_close(v_m, v_shift, 0, v_dev, v_secret);
    v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'NOT_ALLOWED', '631N: kitchen closed the shift: ' || v_err;

  -- ── 631O: inactive staff and strangers are refused ────────────────────
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_off,'role','authenticated')::text, true);
  BEGIN
    v_r := public.cashier_sync_push(v_m, jsonb_build_array(v_saleop), v_dev, v_secret);
    v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'NOT_ALLOWED', '631O: inactive staff passed: ' || v_err;
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_stranger,'role','authenticated')::text, true);
  BEGIN
    v_r := public.cashier_sync_push(v_m, jsonb_build_array(v_saleop), v_dev, v_secret);
    v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'NOT_ALLOWED', '631O: stranger passed: ' || v_err;
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_admin,'role','authenticated')::text, true);
  BEGIN
    v_r := public.cashier_sync_push(v_m, jsonb_build_array(v_saleop), v_dev, v_secret);
    v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'NOT_ALLOWED', '631O: admin passed: ' || v_err;

  -- ── 631P: staff on an unentitled shop ─────────────────────────────────
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_cashier,'role','authenticated')::text, true);
  BEGIN
    v_r := public.cashier_sync_push(v_m_nolic, jsonb_build_array(v_saleop), v_dev, v_secret);
    v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'NOT_ALLOWED', '631P: unentitled shop admitted: ' || v_err;

  -- ── 631Q: 419 kept on a locked shop (owner) ───────────────────────────
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_owner,'role','authenticated')::text, true);
  v_locked_sale := gen_random_uuid();
  INSERT INTO public.pos_sales(id, merchant_id, cashier_user_id, items, subtotal, discount,
                               total_amount, payment_method, idempotency_key, status)
  VALUES (v_locked_sale, v_m_locked, v_owner, '[]'::jsonb, 5, 0, 5, 'cash', v_locked_sale::text, 'completed');
  v_sale := gen_random_uuid();
  v_saleop := jsonb_build_object('type','sale','op_id',v_sale,'created_offline_at',now(),
    'payload', jsonb_build_object(
      'items', jsonb_build_array(jsonb_build_object('product_id',NULL,'qty',1,'unit_price',10,
                                                    'name','X','discount_amount',0,'is_weight_based',false)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',10))));
  v_voidop := jsonb_build_object('type','sale_void','op_id',gen_random_uuid(),'created_offline_at',now(),
    'payload', jsonb_build_object('sale_op_id', v_locked_sale::text, 'reason','631 recovery'));
  v_r := public.cashier_sync_push(v_m_locked, jsonb_build_array(v_saleop, v_voidop));
  ASSERT v_r->'results'->0->>'reason' = 'LICENSE_SUSPENDED', '631Q: locked sale not refused: ' || v_r::text;
  ASSERT (v_r->'results'->1->>'ok')::boolean, '631Q: recovery op blocked: ' || v_r::text;

  -- ── 631S: a void that cannot find its sale is NOT silently dropped ────
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_cashier,'role','authenticated')::text, true);
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(
    jsonb_build_object('type','sale_void','op_id',gen_random_uuid(),'created_offline_at',now(),
      'payload', jsonb_build_object('sale_op_id', gen_random_uuid()::text, 'reason','631 ghost'))),
    v_dev, v_secret);
  ASSERT NOT (v_r->'results'->0->>'ok')::boolean, '631S: an unresolved void reported success: ' || v_r::text;
  ASSERT v_r->'results'->0->>'reason' = 'SALE_NOT_FOUND', '631S: wrong reason: ' || v_r::text;
  ASSERT v_r->'results'->0->'perm_violation' = '["can_void"]'::jsonb,
    '631S: the missing flag was not recorded: ' || v_r::text;
  SELECT count(*) INTO v_n FROM public.cashier_audit_log
   WHERE merchant_id = v_m AND action = 'sync.sale_void_unresolved';
  ASSERT v_n = 1, '631S: unresolved void not audited';

  -- ── 631R: the owner reads the quarantined ops ─────────────────────────
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_owner,'role','authenticated')::text, true);
  v_r := public.cashier_perm_violations(v_m);
  ASSERT (v_r->>'ok')::boolean, '631R: reader failed: ' || v_r::text;
  ASSERT (v_r->>'count')::int >= 3, '631R: reader missed rows: ' || v_r::text;
  ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(v_r->'rows') e WHERE e->>'kind' = 'sale'),
    '631R: no quarantined sale in the report';
  ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(v_r->'rows') e WHERE e->>'kind' = 'debt_payment'),
    '631R: no quarantined debt payment in the report';
  ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(v_r->'rows') e WHERE e->>'kind' = 'customer'),
    '631R: no quarantined customer in the report';
  -- kitchen has no can_see_reports
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_kitchen,'role','authenticated')::text, true);
  BEGIN
    v_r := public.cashier_perm_violations(v_m);
    v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'NOT_ALLOWED', '631R: kitchen read the report: ' || v_err;
  ASSERT NOT has_function_privilege('anon','public.cashier_perm_violations(uuid,timestamptz,integer)','EXECUTE'),
    '631R: anon can read the report';

  PERFORM set_config('request.jwt.claims', '', true);
  RAISE NOTICE '631 per-op flags + quarantine: all assertions passed';
END
$$;
ROLLBACK;
