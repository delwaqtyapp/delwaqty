-- 1347: confirm_handoff takes the global lock order, and a carried shortfall is
-- not payable by it.
--
-- The money assertion comes first, because ASSERT stops at the first failure and
-- the first failure is the only one this file gets.
--
--   1. a carried shortfall survives the handoff. 1256 carries a short-paid
--      remittance as a second, open goods obligation on the same order, and
--      before this file the handoff door settled whichever goods row was open -
--      closing, at its full amount, a debt created by cash that never arrived,
--      through a door that holds no receipt for money.
--   2. an ordinary handoff still settles, once, for the obligation's amount.
--   3. the installed body takes the five rows in the order 894's header states.
--
-- STATUS OF THIS FILE, STATED BEFORE ANYTHING IT CLAIMS.
--   Assertions 1 and 2 are behavioural and have NOT been executed: there is no
--   database in the lane's sandbox, so they are written and unproven, and this
--   header may not claim otherwise until a run exists.
--   Assertion 3 reads the installed body and is also unexecuted, but it is the
--   one that would have caught the defect this file is about: it reads positions
--   in the deployed text rather than trusting the migration's own postcheck.
--
-- The fixture drives the real delivery transition rather than inserting the
-- finished state, for the reason 894's test gives: the delivery-time rows are
-- written by _trg_order_settlement when an order moves to delivered, and an
-- order inserted already delivered has none of them.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
DO $$
DECLARE
  c uuid := gen_random_uuid(); mo uuid := gen_random_uuid(); du uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); dr uuid := gen_random_uuid();
  m2 uuid := gen_random_uuid(); mo2 uuid := gen_random_uuid(); v_obid uuid;
  o1 uuid := gen_random_uuid(); o2 uuid := gen_random_uuid();
  r1 jsonb; r2 jsonb; st text; n integer; amt numeric; rr numeric;
  v_h text; v_ord int; v_ob int; v_acc int; v_res int; v_hd int;
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[c,mo,du,mo2]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid', 'customer', 'Fixture '||left(x::text,4),
           '+2010009'||lpad((row_number() over ())::text,5,'0')
      FROM unnest(ARRAY[c,mo,du,mo2]) x ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, type, delivery_fee, min_order, status, is_open)
    VALUES (m1, mo, '1347 Fixture', 'restaurant', 15, 20, 'active', true),
           (m2, mo2, '1347 Other Shop', 'restaurant', 15, 20, 'active', true);
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES (dr, du, '1347 Driver', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20);
  UPDATE public.commission_rules SET is_active = false
   WHERE entity_type = 'account_type' AND entity_key IN ('merchant','driver');
  INSERT INTO public.commission_rules (entity_type, entity_key, rate, description)
  VALUES ('account_type', 'driver', 7, '1347 fixture rule'),
         ('account_type', 'merchant', 3, '1347 fixture rule');

  INSERT INTO public.orders(id,user_id,merchant_id,merchant_name,driver_id,status,payment_status,payment_method,subtotal,delivery_fee,total_amount)
    VALUES (o1,c,m1,'1347 Fixture',dr,'delivering','pending','cash',100,20,120),
           (o2,c,m1,'1347 Fixture',dr,'delivering','pending','cash',100,20,120);
  UPDATE public.orders SET status = 'delivered' WHERE id IN (o1, o2);
  UPDATE public.orders SET cash_collected_at = now() WHERE id IN (o1, o2);

  -- the fixture proves the rows it is about to refuse over exist, before it
  -- proves the refusal: a refusal that fires because the row was missing would
  -- pass for the wrong reason
  SELECT count(*) INTO n FROM public.driver_obligations
   WHERE order_id IN (o1, o2) AND kind = 'goods' AND status = 'open';
  ASSERT n = 2, '1347: the delivery transition left ' || n || ' open goods obligations, not two';
  SELECT count(*) INTO n FROM public.direct_handoffs WHERE order_id IN (o1, o2);
  ASSERT n = 2, '1347: the goods obligation did not create the handoff row: ' || n;

  INSERT INTO public.driver_insurance_accounts(driver_id, balance) VALUES (dr, 100);
  ASSERT public._driver_insurance_reserve(dr, o1, 10) IS TRUE,
    '1347: could not place the hold for o1';
  ASSERT public._driver_insurance_reserve(dr, o2, 10) IS TRUE,
    '1347: could not place the hold for o2';

  -- ── 1. the carried shortfall is not payable here ─────────────────────────
  -- 1256 leaves the carried difference as the open goods row with carried_at
  -- set; this writes that state directly rather than replaying the whole
  -- short-paid scan, and says so.
  UPDATE public.driver_obligations SET carried_at = now()
   WHERE order_id = o1 AND kind = 'goods' AND status = 'open';
  SELECT amount INTO amt FROM public.driver_obligations
   WHERE order_id = o1 AND kind = 'goods' AND status = 'open';
  ASSERT amt IS NOT NULL, '1347: the carried obligation row is not there';

  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  r1 := public.confirm_handoff(o1);
  ASSERT (r1->>'ok')::boolean IS TRUE, '1347: the captain''s confirmation refused: ' || r1::text;
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  r2 := public.confirm_handoff(o1);
  ASSERT (r2->>'ok')::boolean IS TRUE, '1347: the merchant''s confirmation refused: ' || r2::text;
  ASSERT (r2->>'settled')::boolean IS FALSE,
    '1347: the handoff settled a carried shortfall, which is a debt this door holds no receipt for: ' || r2::text;
  ASSERT (r2->>'carried_shortfall_open')::numeric = amt,
    '1347: the answer does not name the carried shortfall it left open: ' || r2::text;
  SELECT status INTO st FROM public.driver_obligations
   WHERE order_id = o1 AND kind = 'goods' AND carried_at IS NOT NULL;
  ASSERT st = 'open', '1347: the carried obligation is ' || st || ', not still open and owed';
  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_commission_ledger WHERE order_id = o1 AND kind = 'commission'),
    '1347: a carried shortfall charged the captain a commission';
  -- the handover itself still completes: the refusal is about the money, not
  -- about the confirmation
  SELECT state INTO st FROM public.direct_handoffs WHERE order_id = o1;
  ASSERT st = 'both_confirmed', '1347: the handoff did not reach both_confirmed: ' || st;

  -- An authenticated merchant must be able to reach the owner path, while a
  -- different authenticated merchant gets NOT_FOUND and cannot settle the row.
  SELECT id, amount INTO v_obid, rr FROM public.driver_obligations
   WHERE order_id = o2 AND kind = 'goods' AND status = 'open';
  ASSERT v_obid IS NOT NULL AND rr > 0, '1347 merchant fixture: target is not open';
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  r1 := public.merchant_stop_remittance(v_obid, rr, 'fixture cash', 'cash', dr);
  ASSERT r1->>'code' = 'NO_SHORTFALL', '1347 merchant fixture: owner control did not reach the row: ' || r1::text;
  PERFORM set_config('request.jwt.claim.sub', mo2::text, true);
  r2 := public.merchant_stop_remittance(v_obid, rr, 'fixture cash', 'cash', dr);
  ASSERT r2->>'code' = 'NOT_FOUND', '1347 merchant fixture: foreign obligation was not refused: ' || r2::text;
  ASSERT EXISTS (SELECT 1 FROM public.driver_obligations WHERE id = v_obid AND status = 'open'),
    '1347 merchant fixture: refused caller moved money';

  -- ── 2. an ordinary handoff still settles, once ───────────────────────────
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  r1 := public.confirm_handoff(o2);
  ASSERT (r1->>'ok')::boolean IS TRUE, '1347: captain confirm on the ordinary order failed: ' || r1::text;
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  r2 := public.confirm_handoff(o2);
  ASSERT (r2->>'settled')::boolean IS TRUE,
    '1347: an ordinary handoff no longer settles - the carried guard refuses too much: ' || r2::text;
  SELECT amount INTO rr FROM public.driver_obligations WHERE order_id = o2 AND kind = 'goods';
  ASSERT (r2->>'settled_amount')::numeric = rr,
    '1347: settled ' || (r2->>'settled_amount') || ' against an obligation of ' || COALESCE(rr::text,'null');
  SELECT status INTO st FROM public.driver_obligations WHERE order_id = o2 AND kind = 'goods';
  ASSERT st = 'settled', '1347: the ordinary obligation is ' || st || ' after both confirmations';

  -- ── 3. the installed body takes the five rows in the stated order ────────
  v_h := pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure);
  v_ord := position('PERFORM 1 FROM public.orders o WHERE o.id = p_order_id FOR UPDATE' in v_h);
  v_ob  := position('PERFORM 1 FROM public.driver_obligations' || chr(10) || '   WHERE order_id = p_order_id AND kind = ''goods'' ORDER BY due_at, created_at, id FOR UPDATE' in v_h);
  v_acc := position('PERFORM 1 FROM public.driver_insurance_accounts a' in v_h);
  v_res := position('PERFORM 1 FROM public.driver_insurance_reservations r' || chr(10) || '   WHERE r.order_id = p_order_id FOR UPDATE' in v_h);
  v_hd  := position('SELECT * INTO h FROM public.direct_handoffs WHERE order_id = p_order_id FOR UPDATE' in v_h);
  ASSERT v_ord > 0 AND v_ob > 0 AND v_acc > 0 AND v_res > 0 AND v_hd > 0,
    '1347: a lock is missing from the body (orders=' || v_ord || ' obligation=' || v_ob ||
    ' account=' || v_acc || ' reservation=' || v_res || ' handoff=' || v_hd || ')';
  ASSERT v_ord < v_ob, '1347: the obligation is taken before the orders row';
  ASSERT v_ob < v_acc, '1347: the account is taken before the obligation';
  ASSERT v_acc < v_res, '1347: the reservation is taken before the account';
  ASSERT v_res < v_hd, '1347: the handoff row is taken before the insurance pair';
  ASSERT position('carried_shortfall_open' in v_h) > 0,
    '1347: the body no longer names the carried shortfall it leaves open';
END $$;
ROLLBACK;
