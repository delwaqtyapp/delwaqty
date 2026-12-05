-- 894: the handoff confirmation settles the order. Both sides confirmed means
-- the goods obligation settles and the commission posts once; one side alone
-- settles nothing and posts nothing; a repeat confirm posts nothing. Fixtures
-- roll back.
BEGIN;
DO $$
DECLARE
  c uuid := gen_random_uuid(); mo uuid := gen_random_uuid(); du uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); dr uuid := gen_random_uuid();
  o1 uuid := gen_random_uuid(); o2 uuid := gen_random_uuid();
  r1 jsonb; r2 jsonb; r3 jsonb; st text; n integer; rr numeric; lvl text;
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[c,mo,du]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid', 'customer', 'Fixture '||left(x::text,4),
           '+2010009'||lpad((row_number() over ())::text,5,'0')
      FROM unnest(ARRAY[c,mo,du]) x ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, type, delivery_fee, min_order, status, is_open)
    VALUES (m1, mo, '894 Fixture', 'restaurant', 15, 20, 'active', true);
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES (dr, du, '894 Driver', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20);
  INSERT INTO public.orders(id,user_id,merchant_id,merchant_name,driver_id,status,payment_status,payment_method,subtotal,delivery_fee,total_amount,cash_collected_at)
    VALUES (o1,c,m1,'894 Fixture',dr,'delivered','pending','cash',100,20,120, now()),
           (o2,c,m1,'894 Fixture',dr,'delivered','pending','cash',100,20,120, now());
  -- no fixture inserts the handoff row any more: the goods obligation is its
  -- producer (894). amount is NOT NULL on the real table and carries the goods
  -- total the obligation is for, so the two cannot disagree.
  INSERT INTO public.driver_obligations(driver_id, ride_id, order_id, merchant_id, kind, amount, currency, owed_to, due_at)
    VALUES (dr, NULL, o1, m1, 'goods', 100, 'EGP', 'merchant', now() + interval '2 hours'),
           (dr, NULL, o2, m1, 'goods', 100, 'EGP', 'merchant', now() + interval '2 hours');
  ASSERT (SELECT count(*) FROM public.direct_handoffs WHERE order_id IN (o1, o2)) = 2,
    '894: the goods obligation did not create the handoff row the captain and the shop confirm';
  ASSERT (SELECT amount FROM public.direct_handoffs WHERE order_id = o1) = 100,
    '894: the handoff carries a different amount than the obligation it came from';
  -- the captain's insurance hold, so that the release has something to release
  INSERT INTO public.driver_insurance_accounts(driver_id, balance) VALUES (dr, 100);
  ASSERT public._driver_insurance_reserve(dr, o1, 10) IS TRUE,
    '894: could not place the insurance hold the release is proved against';

  -- ── half confirmed: the captain says he handed it over, the shop has not ──
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  r1 := public.confirm_handoff(o1);
  ASSERT (r1->>'ok')::boolean IS TRUE, '894: captain confirm failed: ' || r1::text;
  ASSERT (r1->>'settled') IS NULL, '894: a half-confirmed handoff settled: ' || r1::text;
  SELECT status INTO st FROM public.driver_obligations WHERE order_id = o1 AND kind = 'goods';
  ASSERT st = 'open', '894: a half-confirmed handoff closed the obligation: ' || st;
  ASSERT NOT EXISTS (SELECT 1 FROM public.platform_commissions WHERE reference_id = o1 AND reference_type = 'order'),
    '894: a half-confirmed handoff posted the merchant commission';

  -- ── both confirmed: settles once, posts once ──
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  r2 := public.confirm_handoff(o1);
  ASSERT (r2->>'ok')::boolean IS TRUE, '894: merchant confirm failed: ' || r2::text;
  ASSERT (r2->>'settled')::boolean IS TRUE, '894: both confirmed did not settle: ' || r2::text;
  ASSERT (r2->>'settled_amount')::numeric = 100, '894: settled the wrong amount: ' || r2::text;
  SELECT status INTO st FROM public.driver_obligations WHERE order_id = o1 AND kind = 'goods';
  ASSERT st = 'settled', '894: obligation not settled after both confirmations: ' || st;
  -- the settlement writes the merchant row. The captain's order_driver row is not
  -- the settlement's: it belongs to delivery (_record_delivery_earnings), and it
  -- is here already because these fixtures are inserted already delivered.
  SELECT count(*) INTO n FROM public.platform_commissions WHERE reference_id = o1 AND reference_type = 'order';
  ASSERT n = 1, '894: the settlement wrote ' || n || ' merchant rows, not one';
  SELECT commission_rate INTO rr FROM public.platform_commissions WHERE reference_id = o1 AND reference_type = 'order';
  ASSERT rr = 3, '894: merchant commission rate wrong: ' || COALESCE(rr::text,'null');
  SELECT commission_rate INTO rr FROM public.platform_commissions WHERE reference_id = o1 AND reference_type = 'order_driver';
  ASSERT rr = 7, '894: the delivery-time captain row changed: ' || COALESCE(rr::text,'null');
  -- the captain's charge is the 7% debit in the commission ledger, on the delivery fee
  SELECT amount INTO rr FROM public.driver_commission_ledger WHERE order_id = o1 AND kind = 'commission';
  ASSERT rr = -1.40, '894: the captain''s commission debit is ' || COALESCE(rr::text,'null') || ', not 7% of the 20 delivery fee';
  -- and the hold is released, or the captain keeps money on a finished order
  ASSERT (SELECT status FROM public.driver_insurance_reservations WHERE order_id = o1) = 'released',
    '894: the handoff settlement left the captain''s insurance hold standing';
  ASSERT EXISTS (SELECT 1 FROM public.driver_insurance_ledger WHERE order_id = o1 AND kind = 'release'),
    '894: no release row in the insurance ledger';
  IF to_regprocedure('public._commission_rate_resolution(text,uuid,uuid,uuid,text)') IS NOT NULL THEN
    SELECT public._commission_rate_resolution('merchant', NULL, NULL, mo, NULL)->>'level' INTO lvl;
    ASSERT lvl IS NOT NULL AND lvl <> 'none', '894: the merchant rate has no level: ' || COALESCE(lvl,'null');
  END IF;

  -- ── a repeat confirm posts nothing, from either side ──
  r3 := public.confirm_handoff(o1);
  ASSERT (r3->>'ok')::boolean IS TRUE, '894: repeat confirm failed: ' || r3->text;
  ASSERT (r3->>'already')::boolean IS TRUE, '894: repeat confirm did not answer already: ' || r3->text;
  SELECT count(*) INTO n FROM public.platform_commissions WHERE reference_id = o1 AND reference_type = 'order';
  ASSERT n = 1, '894: repeat confirm posted again: ' || n;
  SELECT count(*) INTO n FROM public.driver_commission_ledger WHERE order_id = o1 AND kind = 'commission';
  ASSERT n = 1, '894: repeat confirm charged the captain again: ' || n;
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  r3 := public.confirm_handoff(o1);
  ASSERT (r3->>'already')::boolean IS TRUE, '894: captain repeat did not answer already: ' || r3->text;
  SELECT count(*) INTO n FROM public.platform_commissions WHERE reference_id = o1 AND reference_type = 'order';
  ASSERT n = 1, '894: captain repeat posted again: ' || n;

  -- ── o2 stays half confirmed to the end: nothing settled, nothing posted ──
  SELECT status INTO st FROM public.driver_obligations WHERE order_id = o2 AND kind = 'goods';
  ASSERT st = 'open', '894: the untouched order was settled: ' || st;
  ASSERT NOT EXISTS (SELECT 1 FROM public.platform_commissions WHERE reference_id = o2 AND reference_type = 'order'),
    '894: the untouched order posted a merchant commission';
END $$;
ROLLBACK;
