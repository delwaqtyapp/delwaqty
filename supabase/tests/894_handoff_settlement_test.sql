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
  r1 jsonb; r2 jsonb; r3 jsonb; st text; n integer; rr numeric; amt numeric;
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

  -- The level question is not asserted here, because nothing on this tree can
  -- answer it. This block used to call
  -- public._commission_rate_resolution('merchant', m1, NULL, mo, 'restaurant')
  -- inside an `IF to_regprocedure(...) IS NOT NULL` guard and assert that the
  -- level it returned was neither null nor 'none'. No migration on master
  -- defines that function. The only file that ever did is
  -- 901_one_commission_resolver.sql, carried by the unmerged branches
  -- w888-one-commission-resolver and w895-resolution-level, so it never landed
  -- and no file numbered 888 or 895 exists anywhere in the tree. What master
  -- has is _resolve_commission_rate(text, uuid, uuid) at 749:545, returning a
  -- bare numeric rate, so there is no level label on this tree to assert. The
  -- guard was never true, so the block never ran, and it could not have run
  -- against this schema.
  --
  -- The scope selection is covered, and not here: 749_settlement_fix_test section
  -- 4f (line 3598) asserts the three levels on master's resolver - platform
  -- fallback 7 for a driver and 3 for a merchant, a Cairo governorate rate of 2
  -- beating the platform rate, Alexandria keeping 3, an individual rate of 5
  -- beating the governorate, and one merchant's override not touching another.
  -- What that section cannot assert is the resolver's own answer to "which level
  -- won": _resolve_commission_rate returns a bare numeric, and the label lived
  -- only in the unmerged 888 resolver. So the gap is the label, not the scopes.
  -- The rate for this order is covered above as well: commission_rate 3 on the
  -- merchant row and 7 on the captain row.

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

-- ══ the order the two account locks are taken ══════════════════════════════
-- A settlement touches two accounts: the captain's commission account, through
-- _dwallet_post inside _749_settle_obligation, and his insurance account,
-- through _driver_insurance_release. The QR path takes insurance first and
-- commission second, so the handoff has to take them in that same order or the
-- two paths deadlock on two rows that have nothing to do with each other.
--
-- This one is structural, and that is deliberate: lock order is not visible from
-- a single session, and a pgTAP file runs in one. What proves it is a two
-- session experiment, run against this branch and against the same branch
-- without the fix: with the insurance account held by a second session, a third
-- session can take the commission account at once after the fix, and times out
-- on it before. That experiment is recorded in the PR. This assertion is the
-- tripwire that keeps the order from drifting back in a later edit.
--
-- So a green run here is not the statement that the deadlock is impossible. The
-- assertion reads the installed body: it catches a body that no longer contains
-- the sequence, not a body that contains it and still deadlocks, and it says
-- nothing about a change made elsewhere that takes these two rows in another
-- order. The behavioural proof is the two-session run, and it is not in CI
-- because a pgTAP file is one session.
BEGIN;
DO $$
DECLARE
  v_h text := pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure);
  v_ins integer := position('driver_insurance_accounts WHERE driver_id = v_drv FOR UPDATE' in v_h);
  v_settle integer := position('public._749_settle_obligation' in v_h);
  v_rel integer := position('public._driver_insurance_release' in v_h);
BEGIN
  ASSERT v_settle > 0, '894: confirm_handoff no longer settles through _749_settle_obligation';
  ASSERT v_ins > 0, '894: confirm_handoff does not lock the captain''s insurance account before it settles';
  ASSERT v_ins < v_settle,
    '894: confirm_handoff takes the commission account first (insurance at ' || v_ins ||
    ', settle at ' || v_settle || '), the opposite of the QR path';
  ASSERT v_rel > 0, '894: confirm_handoff no longer releases the captain''s insurance hold';
END $$;
ROLLBACK;
