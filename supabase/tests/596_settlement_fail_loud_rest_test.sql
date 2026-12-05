-- 596: settlement fail-loud, the remaining writers (rest of 595). Transaction-wrapped;
-- every fixture and resulting row rolls back.
-- Verifies:
--  * provider completion with NO matching rule raises COMMISSION_RATE_MISSING (P0001)
--    and the status change rolls back with it;
--  * an explicit 0% provider rule is a rate: completion proceeds, a 0 row is recorded;
--  * pos_create_sale with NO merchant rule settles at 3% recorded at level default;
--  * pos_create_sale with an explicit 0% rule succeeds with no commission row;
--  * cashier_sync_push with NO merchant rule does NOT raise (the sale already happened
--    at the till): the sale is kept and settles at the owner's stated 3% at level
--    default (888), with no 'commission_missing' flag - 837's ruling is that only
--    level none fails loud, and a vanished configured row is caught by the
--    reconciliation check (889), not by this flag;
--  * cashier_sync_push with a matching rule records the commission and flags nothing.
-- The CI seed adds account_type rules (merchant 3, driver 7, provider 7); the no-rule
-- cases deactivate the relevant one inside this transaction.
BEGIN;
DO $$
DECLARE
  c uuid := gen_random_uuid();
  p1 uuid := gen_random_uuid(); sp1 uuid := gen_random_uuid(); b1 uuid := gen_random_uuid();
  p2 uuid := gen_random_uuid(); sp2 uuid := gen_random_uuid(); b2 uuid := gen_random_uuid();
  u1 uuid := gen_random_uuid(); m1 uuid := gen_random_uuid(); pr1 uuid := gen_random_uuid();
  u2 uuid := gen_random_uuid(); m2 uuid := gen_random_uuid(); pr2 uuid := gen_random_uuid();
  u3 uuid := gen_random_uuid(); m3 uuid := gen_random_uuid();
  v_op1 uuid := gen_random_uuid(); v_op2 uuid := gen_random_uuid();
  a jsonb; v_r jsonb; v_err text; v_state text; v_sid uuid;
  v_row public.platform_commissions%ROWTYPE;
BEGIN
  -- No matching rule for our fixtures: deactivate the seeded defaults in-transaction.
  UPDATE public.commission_rules SET is_active = false
   WHERE (entity_type = 'account_type' AND entity_key IN ('provider','merchant'))
      OR (entity_type = 'service_category' AND entity_key = 'plumbing');

  -- ── A: provider completion with NO rule raises, status rolls back ──
  INSERT INTO auth.users(id,email) VALUES (c,c::text||'@example.invalid'),(p1,p1::text||'@example.invalid');
  INSERT INTO public.users(id,email) VALUES (c,c::text||'@example.invalid'),(p1,p1::text||'@example.invalid')
    ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.service_providers(id,user_id,name,category_type)
    VALUES (sp1,p1,'Synthetic provider','plumbing');
  INSERT INTO public.service_bookings(id,user_id,provider_id,provider_name,category_type,status,scheduled_date,scheduled_time,address,estimated_price)
    VALUES (b1,c,sp1,'Synthetic provider','plumbing','pending',CURRENT_DATE,'18:00','Synthetic address',200);

  PERFORM set_config('request.jwt.claim.sub', p1::text, true);
  PERFORM set_config('role','authenticated',true);
  -- trg_service_bookings_normalize_insert forces new bookings to 'pending'; step
  -- through the provider matrix (pending -> confirmed -> inProgress) first.
  a := public.update_service_booking_status(b1, 'confirmed');
  ASSERT (a->>'ok')::boolean IS TRUE, '596A setup: confirm failed: ' || a::text;
  a := public.update_service_booking_status(b1, 'inProgress');
  ASSERT (a->>'ok')::boolean IS TRUE, '596A setup: start failed: ' || a::text;
  v_err := NULL; v_state := NULL; a := NULL;
  BEGIN
    a := public.update_service_booking_status(b1, 'completed');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; v_state := SQLSTATE; END;
  PERFORM set_config('role','none',true);
  ASSERT v_err = 'COMMISSION_RATE_MISSING provider' AND v_state = 'P0001',
    '596A: completion without a rule did not raise fail-loud: err=' || COALESCE(v_err,'<no error>')
      || ' state=' || COALESCE(v_state,'') || ' ret=' || COALESCE(a::text,'<null>');
  ASSERT (SELECT status FROM public.service_bookings WHERE id = b1) = 'inProgress',
    '596A: status changed despite the raise';
  ASSERT NOT EXISTS (SELECT 1 FROM public.platform_commissions
                      WHERE reference_type='service_booking' AND reference_id=b1),
    '596A: commission row left after the raise';

  -- ── B: an explicit 0% provider rule is a rate, not "missing" ──
  INSERT INTO auth.users(id,email) VALUES (p2,p2::text||'@example.invalid');
  INSERT INTO public.users(id,email) VALUES (p2,p2::text||'@example.invalid') ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.service_providers(id,user_id,name,category_type)
    VALUES (sp2,p2,'Synthetic provider 2','plumbing');
  INSERT INTO public.service_bookings(id,user_id,provider_id,provider_name,category_type,status,scheduled_date,scheduled_time,address,estimated_price)
    VALUES (b2,c,sp2,'Synthetic provider 2','plumbing','pending',CURRENT_DATE,'18:00','Synthetic address',200);
  INSERT INTO public.commission_rules(entity_type,entity_key,rate,currency,effective_from,is_active,description)
    VALUES ('account', p2::text, 0, 'EGP', date '2026-01-01', true, '596 test explicit zero');

  PERFORM set_config('request.jwt.claim.sub', p2::text, true);
  PERFORM set_config('role','authenticated',true);
  a := public.update_service_booking_status(b2, 'confirmed');
  ASSERT (a->>'ok')::boolean IS TRUE, '596B setup: confirm failed: ' || a::text;
  a := public.update_service_booking_status(b2, 'inProgress');
  ASSERT (a->>'ok')::boolean IS TRUE, '596B setup: start failed: ' || a::text;
  a := public.update_service_booking_status(b2, 'completed');
  PERFORM set_config('role','none',true);
  ASSERT (a->>'ok')::boolean IS TRUE, '596B: completion with explicit 0% rule failed: ' || a::text;
  SELECT * INTO v_row FROM public.platform_commissions
   WHERE reference_type='service_booking' AND reference_id=b2 AND member_id=p2;
  ASSERT FOUND, '596B: no commission row for explicit 0% rate';
  ASSERT v_row.commission_rate = 0 AND v_row.commission_amount = 0
     AND v_row.gross_amount = 200 AND v_row.net_amount = 200 AND v_row.status = 'computed',
    '596B: 0% commission row wrong: ' || v_row::text;

  -- ── C: pos_create_sale with NO merchant rule charges the stated 3% ──
  -- 888: a merchant with no configured rule falls back to the owner's stated
  -- 3% at the default level. It is never 0 and never null, and the sale is not
  -- refused; the level is what says the rate was not configured.
  INSERT INTO auth.users(id,email) VALUES (u1,u1::text||'@x.i');
  INSERT INTO public.users(id,email,role) VALUES (u1,u1::text||'@x.i','merchant') ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id,owner_user_id,name,type) VALUES (m1,u1,'596-C','grocery');
  INSERT INTO public.products(id,name,price,merchant_id,stock_quantity) VALUES (pr1,'596 item',5,m1,10);
  INSERT INTO public.cashier_licenses(merchant_id,license_key,plan,status,grace_days)
    VALUES (m1,'596-K1','trial','active',7);
  DELETE FROM public.commission_rates WHERE entity_type IN ('merchant','driver');
  UPDATE public.commission_rules SET is_active = false WHERE entity_type = 'account_type' AND entity_key = 'merchant';

  PERFORM set_config('request.jwt.claim.sub', u1::text, true);
  PERFORM set_config('role','authenticated',true);
  v_err := NULL; v_state := NULL; v_r := NULL;
  BEGIN
    v_r := public.pos_create_sale(m1,
      jsonb_build_array(jsonb_build_object('product_id', pr1, 'qty', 2)),
      0, 'cash', NULL, NULL, '596-C');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; v_state := SQLSTATE; END;
  PERFORM set_config('role','none',true);
  ASSERT v_err IS NULL,
    '596C: a sale without a configured rule must not fail: ' || COALESCE(v_err,'<no error>') || ' ' || COALESCE(v_state,'');
  ASSERT (v_r->>'ok')::boolean IS TRUE, '596C: sale not created: ' || COALESCE(v_r::text,'<null>');
  ASSERT EXISTS (SELECT 1 FROM public.pos_sales WHERE merchant_id=m1 AND idempotency_key='596-C'),
    '596C: the sale row is missing';
  v_sid := (v_r->>'sale_id')::uuid;
  SELECT * INTO v_row FROM public.platform_commissions
   WHERE reference_type = 'pos_sale' AND reference_id = v_sid;
  ASSERT FOUND, '596C: no commission row for the sale';
  ASSERT v_row.commission_rate = 3, '596C: a missing merchant rule must record the stated 3%, got ' || COALESCE(v_row.commission_rate::text,'null');
  ASSERT public._commission_rate_resolution('merchant', NULL, NULL, u1, NULL)->>'level' = 'default',
    '596C: the merchant rate must be reported at the default level, got '
      || COALESCE(public._commission_rate_resolution('merchant', NULL, NULL, u1, NULL)->>'level','null');

  -- ── D: pos_create_sale with an explicit 0% rule succeeds, no commission row ──
  INSERT INTO auth.users(id,email) VALUES (u2,u2::text||'@x.i');
  INSERT INTO public.users(id,email,role) VALUES (u2,u2::text||'@x.i','merchant') ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id,owner_user_id,name,type) VALUES (m2,u2,'596-D','grocery');
  INSERT INTO public.products(id,name,price,merchant_id,stock_quantity) VALUES (pr2,'596 item',5,m2,10);
  -- 691: pos_create_sale now requires an eligible cashier license; without
  -- this row the unguarded sale below would raise CASHIER_LICENSE_REQUIRED
  -- instead of succeeding (mirrors cases C and F).
  INSERT INTO public.cashier_licenses(merchant_id,license_key,plan,status,grace_days)
    VALUES (m2,'596-K2','trial','active',7);
  INSERT INTO public.commission_rules(entity_type,entity_key,rate,currency,effective_from,is_active,description)
    VALUES ('account', u2::text, 0, 'EGP', date '2026-01-01', true, '596 test explicit zero');

  PERFORM set_config('request.jwt.claim.sub', u2::text, true);
  PERFORM set_config('role','authenticated',true);
  v_r := public.pos_create_sale(m2,
    jsonb_build_array(jsonb_build_object('product_id', pr2, 'qty', 2)),
    0, 'cash', NULL, NULL, '596-D');
  PERFORM set_config('role','none',true);
  ASSERT (v_r->>'ok')::boolean IS TRUE, '596D: sale with explicit 0% rule failed: ' || v_r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM public.platform_commissions
                      WHERE reference_type='pos_sale' AND reference_id=(v_r->>'sale_id')::uuid),
    '596D: commission row recorded for an explicit 0% rate';

  -- ── E: cashier_sync_push with NO rule keeps the sale and settles at 3/default ──
  -- 888: the rate is never null for a merchant, so 837's flag (only level none
  -- fails loud) cannot fire here. The sale is kept and the commission is
  -- recorded at the owner's stated 3%, at level default. A configured row that
  -- vanishes is caught by 889's reconciliation query, not by this flag.
  PERFORM set_config('request.jwt.claim.sub', u1::text, true);
  PERFORM set_config('role','authenticated',true);
  v_r := public.cashier_sync_push(m1, jsonb_build_array(
    jsonb_build_object('type','sale','op_id',v_op1,'created_offline_at',now(),
      'payload', jsonb_build_object(
        'items', jsonb_build_array(jsonb_build_object('product_id',NULL,'qty',2,'unit_price',10,'name','X','discount_amount',0,'is_weight_based',false)),
        'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',20))))));
  PERFORM set_config('role','none',true);
  ASSERT (v_r->>'ok')::boolean IS TRUE, '596E: batch call failed: ' || v_r::text;
  ASSERT (v_r->'results'->0->>'ok')::boolean IS TRUE,
    '596E: sale op failed instead of being kept: ' || v_r::text;
  ASSERT (v_r->'results'->0->>'commission_missing')::boolean IS FALSE,
    '596E: op flagged commission_missing at level default: ' || v_r::text;
  v_sid := (v_r->'results'->0->>'sale_id')::uuid;
  ASSERT v_sid IS NOT NULL, '596E: no sale id returned';
  ASSERT v_r->'commission_missing' = '[]'::jsonb,
    '596E: top-level commission_missing not empty: ' || v_r::text;
  ASSERT EXISTS (SELECT 1 FROM public.pos_sales WHERE id = v_sid AND merchant_id = m1),
    '596E: sale row missing';
  SELECT * INTO v_row FROM public.platform_commissions
   WHERE reference_type='pos_sale' AND reference_id=v_sid;
  ASSERT FOUND, '596E: no commission row at level default';
  ASSERT v_row.commission_rate = 3 AND v_row.commission_amount = 0.60 AND v_row.net_amount = 19.40,
    '596E: default commission row wrong: ' || v_row::text;
  ASSERT public._commission_rate_resolution('merchant', NULL, NULL, u1, NULL)->>'level' = 'default',
    '596E: the merchant rate must be reported at the default level, got '
      || COALESCE(public._commission_rate_resolution('merchant', NULL, NULL, u1, NULL)->>'level','null');
  ASSERT NOT EXISTS (SELECT 1 FROM public.audit_log
                      WHERE action='COMMISSION_MISSING' AND resource='pos_sale' AND resource_id=v_sid::text),
    '596E: a COMMISSION_MISSING audit row was written at level default';

  -- ── F: cashier_sync_push with a rule records the commission, flags nothing ──
  INSERT INTO auth.users(id,email) VALUES (u3,u3::text||'@x.i');
  INSERT INTO public.users(id,email,role) VALUES (u3,u3::text||'@x.i','merchant') ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id,owner_user_id,name,type) VALUES (m3,u3,'596-F','grocery');
  INSERT INTO public.cashier_licenses(merchant_id,license_key,plan,status,grace_days)
    VALUES (m3,'596-K3','trial','active',7);
  INSERT INTO public.commission_rules(entity_type,entity_key,rate,currency,effective_from,is_active,description)
    VALUES ('account', u3::text, 3, 'EGP', date '2026-01-01', true, '596 test rule');

  PERFORM set_config('request.jwt.claim.sub', u3::text, true);
  PERFORM set_config('role','authenticated',true);
  v_r := public.cashier_sync_push(m3, jsonb_build_array(
    jsonb_build_object('type','sale','op_id',v_op2,'created_offline_at',now(),
      'payload', jsonb_build_object(
        'items', jsonb_build_array(jsonb_build_object('product_id',NULL,'qty',2,'unit_price',10,'name','X','discount_amount',0,'is_weight_based',false)),
        'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',20))))));
  PERFORM set_config('role','none',true);
  ASSERT (v_r->'results'->0->>'ok')::boolean IS TRUE, '596F: sale op failed: ' || v_r::text;
  ASSERT (v_r->'results'->0->>'commission_missing')::boolean IS FALSE,
    '596F: op wrongly flagged commission_missing: ' || v_r::text;
  ASSERT v_r->'commission_missing' = '[]'::jsonb,
    '596F: top-level commission_missing not empty: ' || v_r::text;
  v_sid := (v_r->'results'->0->>'sale_id')::uuid;
  SELECT * INTO v_row FROM public.platform_commissions
   WHERE reference_type='pos_sale' AND reference_id=v_sid AND member_id=u3;
  ASSERT FOUND, '596F: no commission row with a rule in place';
  ASSERT v_row.gross_amount = 20 AND v_row.commission_rate = 3
     AND v_row.commission_amount = 0.60 AND v_row.net_amount = 19.40
     AND v_row.status = 'computed',
    '596F: commission row wrong: ' || v_row::text;
END $$;
SELECT '596 settlement fail-loud (rest) passed' AS result;
ROLLBACK;
