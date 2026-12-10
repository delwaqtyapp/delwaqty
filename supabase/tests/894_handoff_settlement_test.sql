-- 894: the handoff confirmation settles the order. Both sides confirmed means
-- the goods obligation settles and the commission posts once; one side alone
-- settles nothing and posts nothing; a repeat confirm posts nothing.
--
-- The fixture drives the real delivery transition instead of inserting the
-- finished state. The delivery-time rows (the captain's order_driver row, the
-- earnings row, the merchant's order row and the 749 goods obligation) are
-- written by _trg_order_settlement when an order moves to delivered, and the
-- handoff row is written from the obligation. An order inserted already
-- delivered has none of them, which is how a harness stub came to invent them.
BEGIN;
DO $$
DECLARE
  c uuid := gen_random_uuid(); mo uuid := gen_random_uuid(); du uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); dr uuid := gen_random_uuid();
  o1 uuid := gen_random_uuid(); o2 uuid := gen_random_uuid();
  r1 jsonb; r2 jsonb; r3 jsonb; st text; n integer; rr numeric; lvl text; amt numeric;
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
  -- the fixture's own answer, whatever the database holds: the defaults are
  -- switched off and two active rules of the fixture's own are written. Without
  -- an active rule the order path has nothing to resolve and raises
  -- COMMISSION_RATE_MISSING, so a fixture that only deactivates never reaches the
  -- handoff it claims to test. The asserted rates below are read back from these
  -- rules, not from a number the test remembers.
  UPDATE public.commission_rules SET is_active = false
   WHERE entity_type = 'account_type' AND entity_key IN ('merchant','driver');
  INSERT INTO public.commission_rules (entity_type, entity_key, rate, description)
  VALUES ('account_type', 'driver', 7, '894 fixture rule'),
         ('account_type', 'merchant', 3, '894 fixture rule');

  INSERT INTO public.orders(id,user_id,merchant_id,merchant_name,driver_id,status,payment_status,payment_method,subtotal,delivery_fee,total_amount)
    VALUES (o1,c,m1,'894 Fixture',dr,'delivering','pending','cash',100,20,120),
           (o2,c,m1,'894 Fixture',dr,'delivering','pending','cash',100,20,120);

  -- the real delivery path
  UPDATE public.orders SET status = 'delivered' WHERE id IN (o1, o2);
  -- 708: a cash order's settlement waits for the collection stamp, which the
  -- app writes when the captain takes the cash. Without the stamp the delivery
  -- transition posts nothing, and that is the production rule, not a gap.
  UPDATE public.orders SET cash_collected_at = now() WHERE id IN (o1, o2);

  -- what the delivery path wrote
  SELECT count(*) INTO n FROM public.driver_earnings WHERE order_id = o1;
  ASSERT n = 1, '894: the delivery transition wrote ' || n || ' earnings rows, not one';
  SELECT commission_rate INTO rr FROM public.platform_commissions
   WHERE reference_id = o1 AND reference_type = 'order_driver';
  ASSERT rr = (SELECT rate FROM public.commission_rules
                WHERE entity_type = 'account_type' AND entity_key = 'driver' AND is_active),
         '894: the delivery-time captain rate is ' || COALESCE(rr::text,'null') || ', not the active rule''s';
  SELECT commission_rate INTO rr FROM public.platform_commissions
   WHERE reference_id = o1 AND reference_type = 'order';
  ASSERT rr = (SELECT rate FROM public.commission_rules
                WHERE entity_type = 'account_type' AND entity_key = 'merchant' AND is_active),
         '894: the delivery-time merchant rate is ' || COALESCE(rr::text,'null') || ', not the active rule''s';

  -- the producer: the goods obligation is what creates the handoff row
  SELECT count(*) INTO n FROM public.driver_obligations WHERE order_id = o1 AND kind = 'goods';
  ASSERT n = 1, '894: the delivery transition wrote ' || n || ' goods obligations, not one';
  SELECT count(*) INTO n FROM public.direct_handoffs WHERE order_id IN (o1, o2);
  ASSERT n = 2, '894: the goods obligation did not create the handoff row the captain and the shop confirm';
  SELECT amount INTO amt FROM public.direct_handoffs WHERE order_id = o1;
  SELECT amount INTO rr FROM public.driver_obligations WHERE order_id = o1 AND kind = 'goods';
  ASSERT amt = rr, '894: the handoff carries ' || COALESCE(amt::text,'null') ||
    ' while the obligation it came from carries ' || COALESCE(rr::text,'null');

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
  SELECT status INTO st FROM public.platform_commissions
   WHERE reference_id = o1 AND reference_type = 'order';
  ASSERT st = 'computed', '894: a half-confirmed handoff settled the merchant commission: ' || st;
  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_commission_ledger WHERE order_id = o1 AND kind = 'commission'),
    '894: a half-confirmed handoff charged the captain';

  -- ── both confirmed: settles once, posts once ──
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  r2 := public.confirm_handoff(o1);
  ASSERT (r2->>'ok')::boolean IS TRUE, '894: merchant confirm failed: ' || r2::text;
  ASSERT (r2->>'settled')::boolean IS TRUE, '894: both confirmed did not settle: ' || r2::text;
  ASSERT (r2->>'settled_amount')::numeric = 100, '894: settled the wrong amount: ' || r2::text;
  SELECT status INTO st FROM public.driver_obligations WHERE order_id = o1 AND kind = 'goods';
  ASSERT st = 'settled', '894: obligation not settled after both confirmations: ' || st;

  -- the settlement writes the merchant row's state; it does not write a captain
  -- row (that belongs to delivery) and it does not charge the captain twice
  SELECT count(*) INTO n FROM public.platform_commissions
   WHERE reference_id = o1 AND reference_type = 'order';
  ASSERT n = 1, '894: the settlement wrote ' || n || ' merchant rows, not one';
  SELECT status INTO st FROM public.platform_commissions
   WHERE reference_id = o1 AND reference_type = 'order';
  ASSERT st = 'settled', '894: the merchant commission was not settled: ' || st;
  SELECT commission_rate INTO rr FROM public.platform_commissions
   WHERE reference_id = o1 AND reference_type = 'order';
  ASSERT rr = 3, '894: merchant commission rate wrong: ' || COALESCE(rr::text,'null');
  SELECT commission_rate INTO rr FROM public.platform_commissions
   WHERE reference_id = o1 AND reference_type = 'order_driver';
  ASSERT rr = 7, '894: the delivery-time captain row changed: ' || COALESCE(rr::text,'null');
  SELECT amount INTO rr FROM public.driver_commission_ledger WHERE order_id = o1 AND kind = 'commission';
  ASSERT rr = -1.40, '894: the captain''s commission debit is ' || COALESCE(rr::text,'null') || ', not 7% of the 20 delivery fee';

  -- the hold is released, or the captain keeps money on a finished order
  ASSERT (SELECT status FROM public.driver_insurance_reservations WHERE order_id = o1) = 'released',
    '894: the handoff settlement left the captain''s insurance hold standing';
  ASSERT EXISTS (SELECT 1 FROM public.driver_insurance_ledger WHERE order_id = o1 AND kind = 'release'),
    '894: no release row in the insurance ledger';

  IF to_regprocedure('public._commission_rate_resolution(text,uuid,uuid,uuid,text)') IS NOT NULL THEN
    SELECT public._commission_rate_resolution('merchant', m1, NULL, mo, 'restaurant')->>'level' INTO lvl;
    ASSERT lvl IS NOT NULL AND lvl <> 'none', '894: the merchant rate has no level: ' || COALESCE(lvl,'null');
  END IF;

  -- ── a repeat confirm posts nothing, from either side ──
  r3 := public.confirm_handoff(o1);
  ASSERT (r3->>'ok')::boolean IS TRUE, '894: repeat confirm failed: ' || r3->text;
  ASSERT (r3->>'already')::boolean IS TRUE, '894: repeat confirm did not answer already: ' || r3->text;
  SELECT count(*) INTO n FROM public.platform_commissions
   WHERE reference_id = o1 AND reference_type = 'order';
  ASSERT n = 1, '894: repeat confirm posted again: ' || n;
  SELECT count(*) INTO n FROM public.driver_commission_ledger WHERE order_id = o1 AND kind = 'commission';
  ASSERT n = 1, '894: repeat confirm charged the captain again: ' || n;
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  r3 := public.confirm_handoff(o1);
  ASSERT (r3->>'already')::boolean IS TRUE, '894: captain repeat did not answer already: ' || r3::text;
  SELECT count(*) INTO n FROM public.platform_commissions
   WHERE reference_id = o1 AND reference_type = 'order';
  ASSERT n = 1, '894: captain repeat posted again: ' || n;

  -- ── o2 stays half confirmed to the end: nothing settled, nothing posted ──
  SELECT status INTO st FROM public.driver_obligations WHERE order_id = o2 AND kind = 'goods';
  ASSERT st = 'open', '894: the untouched order was settled: ' || st;
  SELECT status INTO st FROM public.platform_commissions
   WHERE reference_id = o2 AND reference_type = 'order';
  ASSERT st = 'computed', '894: the untouched order settled its merchant commission: ' || st;
  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_commission_ledger WHERE order_id = o2 AND kind = 'commission'),
    '894: the untouched order charged the captain';
END $$;
ROLLBACK;

-- Single-session tripwire for 1347's installed lock order. The separate
-- two-session harness verifies how this order behaves under contention.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
DO $$
DECLARE
  v_h text := pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure);
  v_order integer := strpos(v_h, 'PERFORM 1 FROM public.orders o WHERE o.id = p_order_id FOR UPDATE');
  v_ob integer := strpos(v_h, 'ORDER BY due_at, created_at, id FOR UPDATE');
  v_ins integer := strpos(v_h, 'WHERE a.driver_id = v_account_id FOR UPDATE');
  v_res integer := strpos(v_h, 'WHERE r.order_id = p_order_id FOR UPDATE');
  v_handoff integer := strpos(v_h, 'SELECT * INTO h FROM public.direct_handoffs WHERE order_id = p_order_id FOR UPDATE');
  v_settle integer := strpos(v_h, 'PERFORM public._749_settle_obligation');
  v_rel integer := strpos(v_h, 'PERFORM public._driver_insurance_release');
BEGIN
  ASSERT 0 < v_order AND v_order < v_ob AND v_ob < v_ins AND v_ins < v_res
    AND v_res < v_handoff AND v_handoff < v_settle AND v_handoff < v_rel,
    '894: expected order, goods obligations, all insurance accounts, reservation, handoff, then settle/release';
  ASSERT strpos(substr(v_h, v_handoff), 'driver_insurance_accounts') = 0,
    '894: an insurance account is locked after the handoff';
END $$;
ROLLBACK;
