-- 607: commissions residuals. Transaction-wrapped; every fixture and
-- resulting row rolls back.
-- Verifies:
--  * N5: a 596-flagged sale with no rule backfills to still_missing; once a
--    rule exists, admin_backfill_missing_commissions() (owner, PLATFORM_REVENUE)
--    inserts the platform row with the right amounts and an audit_log
--    COMMISSION_BACKFILLED row; a second call reports already_present;
--    explicit sale ids work; a voided sale is skipped; an explicit 0% rule
--    records no row; a non-owner/non-admin caller is refused.
--  * N6: get_member_ops_profile and get_my_financial_summary honour a
--    per-account override (9%) over the account_type default (3%);
--    my_commission_rate already did (590) and still does.
--  * Owner conflation: merchant_complete_order now gates on
--    _is_merchant_owner_only (prosrc) — a stranger gets FORBIDDEN, the
--    merchant owner completes, and the 600 fail-loud raise still fires
--    when the rate is missing (when the 600 body is live; on the baseline
--    body the same call completes at the silent 3%, asserted instead).
--  * Currency: every money table's currency default is 'EGP' (wallets was
--    the last 'SAR'), and no 'SAR' default remains.
-- The regional-admin case for the ownership swap is covered structurally
-- (the gate is the owner-only helper, which has no admin branch at all)
-- plus by 589's test of the helper itself; building a region-scoped admin
-- fixture needs geo fixtures (_point_region_id) that are out of scope here.
BEGIN;
DO $$
DECLARE
  o uuid := gen_random_uuid(); c uuid := gen_random_uuid();
  s uuid := gen_random_uuid();
  mo uuid := gen_random_uuid(); m1 uuid := gen_random_uuid();
  mm uuid := gen_random_uuid(); m2 uuid := gen_random_uuid();
  mh uuid := gen_random_uuid(); m3 uuid := gen_random_uuid();
  mn uuid := gen_random_uuid(); m4 uuid := gen_random_uuid();
  op1 uuid := gen_random_uuid(); op2 uuid := gen_random_uuid();
  op3 uuid := gen_random_uuid(); op4 uuid := gen_random_uuid();
  o1 uuid := gen_random_uuid(); o2 uuid := gen_random_uuid();
  ord1 uuid := gen_random_uuid();
  v_r jsonb; v_err text; v_sid uuid; v_rate numeric; v_row public.platform_commissions%ROWTYPE;
  v_src text; v_n int; v_def text;
BEGIN
  INSERT INTO auth.users(id,email)
    SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[o,c,s,mo,mm,mh,mn]) x;
  INSERT INTO public.users(id,email,role)
    SELECT x, x::text||'@example.invalid', 'customer' FROM unnest(ARRAY[o,c,s,mo,mm,mh,mn]) x
    ON CONFLICT(id) DO NOTHING;
  UPDATE public.users SET role='owner' WHERE id=o;
  INSERT INTO public.merchants(id,owner_user_id,name,type) VALUES
    (m1,mo, '607-A','grocery'), (m2,mm, '607-B','restaurant'),
    (m3,mh, '607-C','grocery'), (m4,mn, '607-D','grocery');
  INSERT INTO public.cashier_licenses(merchant_id,license_key,plan,status,grace_days)
    VALUES (m1, '607-K1','trial','active',7);
  -- 1115: a sale resolves to a shift; this file is about commissions, not shifts.
  INSERT INTO public.pos_shifts(merchant_id, opened_by, opened_at, opening_float)
    VALUES (m1, mo, now() - interval '1 hour', 0);
  -- No matching rule for our fixtures: deactivate the seeded defaults in-transaction.
  UPDATE public.commission_rules SET is_active = false
   WHERE entity_type = 'account_type' AND entity_key IN ('merchant','driver','provider');
  -- 901: the ladder reads commission_rates too, so the platform rows have to go
  -- with the rules, or the till would settle at the seeded rate and the flag
  -- this file asserts would never be written.
  DELETE FROM public.commission_rates WHERE entity_type IN ('merchant','driver','provider');

  -- ── N5a: flagged sale, still no rule → backfill reports still_missing ──
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role','authenticated',true);
  v_r := public.cashier_sync_push(m1, jsonb_build_array(
    jsonb_build_object('type','sale','op_id',op1,'created_offline_at',now(),
      'payload', jsonb_build_object(
        'items', jsonb_build_array(jsonb_build_object('product_id',NULL,'qty',2,'unit_price',10,'name','X','discount_amount',0,'is_weight_based',false)),
        'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',20))))));
  PERFORM set_config('role','none',true);
  ASSERT (v_r->'results'->0->>'commission_missing')::boolean IS TRUE, '607 setup: sale not flagged: ' || v_r::text;
  v_sid := (v_r->'results'->0->>'sale_id')::uuid;

  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  PERFORM set_config('role','authenticated',true);
  v_r := public.admin_backfill_missing_commissions();
  PERFORM set_config('role','none',true);
  ASSERT (v_r->>'ok')::boolean IS TRUE, '607: backfill failed: ' || v_r::text;
  ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements_text(v_r->'still_missing') e WHERE e = v_sid::text),
    '607: flagged sale not in still_missing: ' || v_r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM public.platform_commissions
                      WHERE reference_type='pos_sale' AND reference_id=v_sid),
    '607: commission row written without a rate';

  -- ── N5b: rule fixed → backfill inserts the row + audit, second call is a no-op ──
  INSERT INTO public.commission_rules(entity_type,entity_key,rate,currency,effective_from,is_active,description)
    VALUES ('account', mo::text, 3, 'EGP', date '2026-01-01', true, '607 test rule');
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  PERFORM set_config('role','authenticated',true);
  v_r := public.admin_backfill_missing_commissions();
  PERFORM set_config('role','none',true);
  ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements_text(v_r->'backfilled') e WHERE e = v_sid::text),
    '607: flagged sale not backfilled: ' || v_r::text;
  SELECT * INTO v_row FROM public.platform_commissions
   WHERE reference_type='pos_sale' AND reference_id=v_sid AND member_id=mo;
  ASSERT FOUND, '607: no commission row after backfill';
  ASSERT v_row.gross_amount = 20 AND v_row.commission_rate = 3
     AND v_row.commission_amount = 0.60 AND v_row.net_amount = 19.40
     AND v_row.currency = 'EGP' AND v_row.status = 'computed',
    '607: backfilled row wrong: ' || v_row::text;
  ASSERT EXISTS (SELECT 1 FROM public.audit_log
                  WHERE action='COMMISSION_BACKFILLED' AND resource='pos_sale' AND resource_id=v_sid::text),
    '607: no COMMISSION_BACKFILLED audit row';
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  PERFORM set_config('role','authenticated',true);
  v_r := public.admin_backfill_missing_commissions();
  PERFORM set_config('role','none',true);
  ASSERT v_r->'backfilled' = '[]'::jsonb, '607: second backfill was not a no-op: ' || v_r::text;
  ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements_text(v_r->'already_present') e WHERE e = v_sid::text),
    '607: second backfill did not report already_present: ' || v_r::text;

  -- ── N5c: explicit ids + voided sale skipped ──
  UPDATE public.commission_rules SET is_active = false WHERE entity_type='account' AND entity_key=mo::text;
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role','authenticated',true);
  v_r := public.cashier_sync_push(m1, jsonb_build_array(
    jsonb_build_object('type','sale','op_id',op2,'created_offline_at',now(),
      'payload', jsonb_build_object(
        'items', jsonb_build_array(jsonb_build_object('product_id',NULL,'qty',1,'unit_price',10,'name','X','discount_amount',0,'is_weight_based',false)),
        'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',10))))));
  PERFORM set_config('role','none',true);
  v_sid := (v_r->'results'->0->>'sale_id')::uuid;
  UPDATE public.pos_sales SET status='voided' WHERE id=v_sid;
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  PERFORM set_config('role','authenticated',true);
  v_r := public.admin_backfill_missing_commissions(ARRAY[v_sid]);
  PERFORM set_config('role','none',true);
  ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements_text(v_r->'skipped_void') e WHERE e = v_sid::text),
    '607: voided sale not skipped: ' || v_r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM public.platform_commissions
                      WHERE reference_type='pos_sale' AND reference_id=v_sid),
    '607: commission row written for a voided sale';

  -- ── N5d: explicit 0% rule records no row (mirrors 596-D) ──
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role','authenticated',true);
  v_r := public.cashier_sync_push(m1, jsonb_build_array(
    jsonb_build_object('type','sale','op_id',op3,'created_offline_at',now(),
      'payload', jsonb_build_object(
        'items', jsonb_build_array(jsonb_build_object('product_id',NULL,'qty',1,'unit_price',10,'name','X','discount_amount',0,'is_weight_based',false)),
        'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',10))))));
  PERFORM set_config('role','none',true);
  v_sid := (v_r->'results'->0->>'sale_id')::uuid;
  INSERT INTO public.commission_rules(entity_type,entity_key,rate,currency,effective_from,is_active,description)
    VALUES ('account', mo::text, 0, 'EGP', date '2026-01-01', true, '607 test explicit zero');
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  PERFORM set_config('role','authenticated',true);
  v_r := public.admin_backfill_missing_commissions(ARRAY[v_sid]);
  PERFORM set_config('role','none',true);
  ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements_text(v_r->'zero_rate') e WHERE e = v_sid::text),
    '607: 0%-rule sale not reported as zero_rate: ' || v_r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM public.platform_commissions
                      WHERE reference_type='pos_sale' AND reference_id=v_sid),
    '607: commission row recorded for an explicit 0% rate';

  -- ── N5e: a stranger (no PLATFORM_REVENUE) is refused ──
  PERFORM set_config('request.jwt.claim.sub', s::text, true);
  PERFORM set_config('role','authenticated',true);
  v_err := NULL;
  BEGIN
    v_r := public.admin_backfill_missing_commissions();
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  PERFORM set_config('role','none',true);
  ASSERT v_err = 'Not authorized', '607: stranger not refused: ' || COALESCE(v_err, '<no error>');

  -- ── N6a: member drawer honours the per-account override ──
  UPDATE public.commission_rules SET is_active = false WHERE entity_type='account' AND entity_key=mo::text;
  INSERT INTO public.commission_rules(entity_type,entity_key,rate,currency,effective_from,is_active)
    VALUES ('account_type','merchant',3,'EGP',CURRENT_DATE - 30,true);
  INSERT INTO public.commission_rules(entity_type,entity_key,rate,currency,effective_from,is_active)
    VALUES ('account', mm::text, 9, 'EGP', CURRENT_DATE - 30, true);
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, status, payment_status, payment_method, subtotal, delivery_fee, total_amount)
    VALUES (ord1, mm, m2, '607-B', 'delivered', 'paid', 'card', 100, 20, 120);
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  PERFORM set_config('role','authenticated',true);
  v_r := public.get_member_ops_profile(mm);
  PERFORM set_config('role','none',true);
  ASSERT v_r IS NOT NULL, '607: ops profile returned NULL for the owner';
  ASSERT (v_r->'financials'->>'commission_rate')::numeric = 9,
    '607: ops profile shows the default instead of the 9% override: ' || (v_r->'financials')::text;
  ASSERT (v_r->'financials'->>'commission_estimated')::numeric = 10.80,
    '607: ops profile estimate ignores the override: ' || (v_r->'financials')::text;

  -- ── N6b: my financial summary honours the caller's own override ──
  INSERT INTO public.commission_rules(entity_type,entity_key,rate,currency,effective_from,is_active)
    VALUES ('account', mh::text, 9, 'EGP', CURRENT_DATE - 30, true);
  PERFORM set_config('request.jwt.claim.sub', mh::text, true);
  PERFORM set_config('role','authenticated',true);
  v_r := public.get_my_financial_summary();
  PERFORM set_config('role','none',true);
  ASSERT (v_r->>'commission_rate')::numeric = 9,
    '607: own summary shows the default instead of the 9% override: ' || COALESCE(v_r::text, '<null>');

  -- ── N6c: my_commission_rate still honours the override (590, unchanged) ──
  PERFORM set_config('request.jwt.claim.sub', mh::text, true);
  PERFORM set_config('role','authenticated',true);
  v_r := public.my_commission_rate('merchant');
  PERFORM set_config('role','none',true);
  ASSERT (v_r->>'rate')::numeric = 9 AND (v_r->>'is_custom')::boolean IS TRUE,
    '607: my_commission_rate lost the override: ' || COALESCE(v_r::text, '<null>');
  PERFORM set_config('request.jwt.claim.sub', mn::text, true);
  PERFORM set_config('role','authenticated',true);
  v_r := public.my_commission_rate('merchant');
  PERFORM set_config('role','none',true);
  ASSERT (v_r->>'rate')::numeric = 3 AND (v_r->>'is_custom')::boolean IS FALSE,
    '607: merchant without an override does not see the 3% default: ' || COALESCE(v_r::text, '<null>');

  -- ── Owner conflation: gate is the owner-only helper ──
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = 'public.merchant_complete_order(uuid)'::regprocedure;
  ASSERT position('public.is_merchant_owner(' IN v_src) = 0,
    '607: merchant_complete_order still calls is_merchant_owner';
  ASSERT position('public._is_merchant_owner_only(' IN v_src) > 0,
    '607: merchant_complete_order does not call _is_merchant_owner_only';
  -- Stranger is refused; owner completes; missing rate still fails loud (600 N1 intact).
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, status, payment_status, payment_method, subtotal, delivery_fee, total_amount)
    VALUES (o1, c, m1, '607-A', 'ready', 'pending', 'card', 100, 20, 120);
  PERFORM set_config('request.jwt.claim.sub', s::text, true);
  PERFORM set_config('role','authenticated',true);
  v_r := public.merchant_complete_order(o1);
  PERFORM set_config('role','none',true);
  ASSERT (v_r->>'reason') = 'FORBIDDEN', '607: stranger not refused: ' || v_r::text;
  UPDATE public.commission_rules SET is_active = true WHERE entity_type='account' AND entity_key=mo::text AND rate = 0;
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role','authenticated',true);
  v_err := NULL;
  BEGIN
    v_r := public.merchant_complete_order(o1);
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  PERFORM set_config('role','none',true);
  -- The re-activated 0% account rule is a rate, so completion must succeed (explicit 0%).
  ASSERT v_err IS NULL AND (v_r->>'ok')::boolean IS TRUE,
    '607: owner completion failed with an explicit 0% rule: ' || COALESCE(v_err, v_r::text);
  SELECT status INTO v_src FROM public.orders WHERE id = o1;
  ASSERT v_src = 'delivered', '607: order not delivered: ' || COALESCE(v_src, '<null>');
  -- No rate at all: the 600 fail-loud raise fires when the 600 N1 body is
  -- live; on the baseline body (600 not yet landed) the same call completes
  -- at the silent 3%. Branch on the live body so this test passes in either
  -- landing order; 600's own test pins the fail-loud behaviour itself.
  UPDATE public.commission_rules SET is_active = false WHERE entity_type='account' AND entity_key=mo::text;
  UPDATE public.commission_rules SET is_active = false WHERE entity_type='account_type' AND entity_key='merchant';
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, status, payment_status, payment_method, subtotal, delivery_fee, total_amount)
    VALUES (o2, c, m1, '607-A', 'ready', 'pending', 'card', 100, 20, 120);
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role','authenticated',true);
  v_err := NULL;
  BEGIN
    v_r := public.merchant_complete_order(o2);
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  PERFORM set_config('role','none',true);
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = 'public.merchant_complete_order(uuid)'::regprocedure;
  IF position('COMMISSION_RATE_MISSING' IN v_src) > 0 THEN
    ASSERT v_err LIKE 'COMMISSION_RATE_MISSING merchant%',
      '607: missing rate did not fail loud after the ownership swap: ' || COALESCE(v_err, '<no error>');
    SELECT status INTO v_src FROM public.orders WHERE id = o2;
    ASSERT v_src = 'ready', '607: order moved without a rate: ' || COALESCE(v_src, '<null>');
  ELSE
    -- Baseline body: completes at the silent 3% (600 not yet landed).
    ASSERT v_err IS NULL AND (v_r->>'ok')::boolean IS TRUE,
      '607: owner completion failed on the baseline body: ' || COALESCE(v_err, v_r::text);
    SELECT status INTO v_src FROM public.orders WHERE id = o2;
    ASSERT v_src = 'delivered', '607: order not delivered on the baseline body: ' || COALESCE(v_src, '<null>');
    SELECT * INTO v_row FROM public.platform_commissions WHERE reference_id = o2 AND reference_type = 'order';
    ASSERT FOUND, '607: baseline body recorded no platform row';
    ASSERT v_row.gross_amount = 100 AND v_row.commission_rate = 3 AND v_row.commission_amount = 3.00 AND v_row.net_amount = 97.00 AND v_row.currency = 'EGP' AND v_row.status = 'computed',
      '607: baseline body money row wrong: ' || v_row::text;
  END IF;

  -- ── Currency: every money table defaults to EGP, no SAR default remains ──
  SELECT count(*) INTO v_n FROM information_schema.columns
   WHERE table_schema = 'public'
     AND table_name IN ('commission_rules','platform_commissions','platform_settlements',
                        'regional_collections','topup_requests','wallets')
     AND column_name = 'currency'
     AND column_default LIKE '%EGP%';
  ASSERT v_n = 6, '607: expected 6 EGP currency defaults, got ' || v_n;
  SELECT count(*) INTO v_n FROM information_schema.columns
   WHERE table_schema = 'public'
     AND table_name IN ('commission_rules','platform_commissions','platform_settlements',
                        'regional_collections','topup_requests','wallets')
     AND column_name = 'currency'
     AND column_default LIKE '%SAR%';
  ASSERT v_n = 0, '607: a SAR currency default remains';
END $$;
ROLLBACK;
