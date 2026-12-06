-- 896: the delivery code settles the order once, in either order, and a wrong
-- code costs an attempt.
--
-- The owner asked for the proof in one sentence: delivery code first then
-- handoff, and handoff first then delivery code, each posting exactly one
-- commission. Both orders are here, on two separate orders, plus the attempt
-- counter and the lock. Fixtures roll back.
BEGIN;
DO $$
DECLARE
  c uuid := gen_random_uuid(); mo uuid := gen_random_uuid(); du uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); dr uuid := gen_random_uuid();
  o1 uuid := gen_random_uuid(); o2 uuid := gen_random_uuid(); o3 uuid := gen_random_uuid();
  r jsonb; st text; n integer; rr numeric; amt numeric; i integer; ob uuid;
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[c,mo,du]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid', 'customer', 'Fixture '||left(x::text,4),
           '+2010008'||lpad((row_number() over ())::text,5,'0')
      FROM unnest(ARRAY[c,mo,du]) x ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, type, delivery_fee, min_order, status, is_open,latitude,longitude)
    VALUES (m1, mo, '896 Fixture', 'restaurant', 15, 20, 'active', true,30.0444,31.2357);
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES (dr, du, '896 Driver', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20);
  INSERT INTO public.orders(id,user_id,merchant_id,merchant_name,driver_id,status,payment_status,payment_method,
                            subtotal,delivery_fee,total_amount,delivery_code)
    VALUES (o1,c,m1,'896 Fixture',dr,'delivering','pending','cash',100,20,120,'123456'),
           (o2,c,m1,'896 Fixture',dr,'delivering','pending','cash',100,20,120,'654321'),
           (o3,c,m1,'896 Fixture',dr,'delivering','pending','cash',100,20,120,'111222');
  -- The real delivery path writes the delivery-time rows and the goods
  -- obligation, and the producer 894 adds turns that obligation into the handoff
  -- row both sides confirm. A fixture that hand-writes either row tests its own
  -- insert, not the code. 708 withholds a cash order's settlement until the
  -- collection stamp, so the stamp follows the transition, as in the app.
  UPDATE public.orders SET status = 'delivered' WHERE id IN (o1, o2, o3);
  UPDATE public.orders SET cash_collected_at = now() WHERE id IN (o1, o2, o3);

  PERFORM set_config('request.jwt.claim.sub', du::text, true);

  -- ══ o1: delivery code first, then the handoff ═══════════════════════════
  r := public.captain_confirm_delivery_code(o1, '123456');
  ASSERT (r->>'ok')::boolean IS TRUE, '896: the right code was refused: ' || r::text;
  ASSERT (r->>'settled')::boolean IS TRUE, '896: the code did not settle the order: ' || r::text;
  ASSERT (r->>'settled_amount')::numeric = 100, '896: the code settled the wrong amount: ' || r::text;
  SELECT status INTO st FROM public.driver_obligations WHERE order_id = o1 AND kind = 'goods';
  ASSERT st = 'settled', '896: the obligation is still ' || st || ' after the code';
  SELECT count(*) INTO n FROM public.platform_commissions WHERE reference_id = o1;
  ASSERT n = 2, '896: the code posted ' || n || ' commission rows, expected the merchant and captain rows';

  -- The handoff that follows settles nothing new, from either side.
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  r := public.confirm_handoff(o1);
  ASSERT (r->>'ok')::boolean IS TRUE, '896: captain handoff after the code failed: ' || r::text;
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  r := public.confirm_handoff(o1);
  ASSERT (r->>'ok')::boolean IS TRUE, '896: merchant handoff after the code failed: ' || r::text;
  ASSERT (r->>'settled') IS NULL, '896: the handoff settled a second time: ' || r::text;
  SELECT count(*) INTO n FROM public.platform_commissions WHERE reference_id = o1;
  ASSERT n = 2, '896: code-then-handoff posted ' || n || ' rows, expected exactly one commission per party';

  -- ══ o2: the handoff first, then the delivery code ═══════════════════════
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  r := public.confirm_handoff(o2);
  ASSERT (r->>'ok')::boolean IS TRUE, '896: captain handoff failed: ' || r::text;
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  r := public.confirm_handoff(o2);
  ASSERT (r->>'settled')::boolean IS TRUE, '896: both-confirmed handoff did not settle: ' || r::text;
  SELECT count(*) INTO n FROM public.platform_commissions WHERE reference_id = o2;
  ASSERT n = 2, '896: the handoff posted ' || n || ' rows';

  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  r := public.captain_confirm_delivery_code(o2, '654321');
  ASSERT (r->>'ok')::boolean IS TRUE, '896: the code was refused after a handoff settlement: ' || r::text;
  ASSERT (r->>'settled')::boolean IS FALSE, '896: the code settled an already settled order: ' || r::text;
  ASSERT (r->>'already')::boolean IS TRUE, '896: the code did not report the order already settled: ' || r::text;
  SELECT count(*) INTO n FROM public.platform_commissions WHERE reference_id = o2;
  ASSERT n = 2, '896: handoff-then-code posted ' || n || ' rows, expected exactly one commission per party';

  -- The code is consumed either way: it never works twice.
  r := public.captain_confirm_delivery_code(o2, '654321');
  ASSERT (r->>'code') = 'CODE_ALREADY_USED', '896: a used code was accepted again: ' || r::text;

  -- ══ o3: five wrong attempts lock the order ══════════════════════════════
  FOR i IN 1..4 LOOP
    r := public.captain_confirm_delivery_code(o3, '000000');
    ASSERT (r->>'code') = 'INVALID_CODE', '896: wrong attempt ' || i || ' did not count: ' || r::text;
    ASSERT (r->>'attempts')::int = i, '896: attempt counter is ' || (r->>'attempts') || ' at attempt ' || i;
    ASSERT (r->>'attempts_left')::int = 5 - i, '896: attempts_left is ' || (r->>'attempts_left');
  END LOOP;
  SELECT status INTO st FROM public.driver_obligations WHERE order_id = o3 AND kind = 'goods';
  ASSERT st = 'open', '896: four wrong attempts settled the order';
  -- The delivery transition wrote the merchant row as 'computed', so "nothing
  -- was settled" means the settlement leg did not run: the merchant row is
  -- still computed, and the obligation is still open above.
  SELECT status INTO st FROM public.platform_commissions
   WHERE reference_id = o3 AND reference_type = 'order';
  ASSERT st = 'computed', '896: a wrong attempt settled the merchant leg: ' || COALESCE(st,'<no row>');

  r := public.captain_confirm_delivery_code(o3, '000000');
  ASSERT (r->>'code') = 'LOCKED', '896: the fifth wrong attempt did not lock: ' || r::text;
  ASSERT (r->>'retry_after_seconds')::int > 0, '896: the lock reports no wait: ' || r::text;
  -- The locked screen has to say how long, in Arabic, and point at the QR: a
  -- captain who sees only "locked" reads it as a broken app.
  ASSERT (r->>'minutes_left')::int = 15, '896: the lock reports ' || (r->>'minutes_left') || ' minutes, expected 15';
  ASSERT (r->>'message_ar') LIKE '%دقايق%', '896: the lock message is not in Arabic: ' || COALESCE(r->>'message_ar','<null>');
  ASSERT (r->>'message_ar') LIKE '%QR%', '896: the lock message does not offer the QR path: ' || COALESCE(r->>'message_ar','<null>');

  -- The right code is refused while the lock holds, and the answer still counts
  -- down rather than repeating the full lock time.
  r := public.captain_confirm_delivery_code(o3, '111222');
  ASSERT (r->>'code') = 'LOCKED', '896: the right code was accepted during the lock: ' || r::text;
  ASSERT (r->>'minutes_left')::int BETWEEN 1 AND 15, '896: the countdown says ' || (r->>'minutes_left');
  ASSERT (r->>'message_ar') LIKE '%QR%', '896: the locked answer lost its message: ' || r::text;
  SELECT status INTO st FROM public.driver_obligations WHERE order_id = o3 AND kind = 'goods';
  ASSERT st = 'open', '896: a locked order settled';

  -- After the lock expires the right code works, and settles once.
  UPDATE public.orders SET delivery_code_locked_until = now() - interval '1 minute' WHERE id = o3;
  r := public.captain_confirm_delivery_code(o3, '111222');
  ASSERT (r->>'ok')::boolean IS TRUE, '896: the right code was refused after the lock expired: ' || r::text;
  ASSERT (r->>'settled')::boolean IS TRUE, '896: the code did not settle after the lock expired: ' || r::text;
  SELECT count(*) INTO n FROM public.platform_commissions WHERE reference_id = o3;
  ASSERT n = 2, '896: the recovered order posted ' || n || ' rows';
  SELECT delivery_code_attempts INTO i FROM public.orders WHERE id = o3;
  ASSERT i = 0, '896: the accepted code left ' || i || ' attempts on the order';

  -- ══ the money, on one order, stated once ════════════════════════════════
  SELECT commission_rate, commission_amount INTO rr, amt
    FROM public.platform_commissions WHERE reference_id = o1 AND reference_type = 'order';
  ASSERT rr = 3, '896: merchant rate is ' || COALESCE(rr::text, 'null');
  ASSERT amt = 3.00, '896: merchant commission is ' || COALESCE(amt::text, 'null') || ' on 100 at 3%';
  SELECT commission_rate INTO rr
    FROM public.platform_commissions WHERE reference_id = o1 AND reference_type = 'order_driver';
  ASSERT rr = 7, '896: captain rate is ' || COALESCE(rr::text, 'null');
END $$;
ROLLBACK;

-- ══ the code path leaves no hold standing on a finished order ══════════════
-- The QR path has always released the captain's insurance reservation when it
-- settles an obligation (749:2193). The code path settled and left the hold
-- standing, so the captain kept money reserved on an order that was finished,
-- and the reservation only came back when something else happened to release
-- it. The handoff releases; this path now releases too.
--
-- It also takes the two account locks in the QR path's order, insurance first,
-- because the commission account is taken inside _749_settle_obligation and a
-- handoff settling the same captain takes them in that order too.
BEGIN;
DO $$
DECLARE
  c uuid := gen_random_uuid(); mo uuid := gen_random_uuid(); du uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); dr uuid := gen_random_uuid();
  o1 uuid := gen_random_uuid();
  r jsonb; st text; rr numeric; v_c text;
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[c,mo,du]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid', 'customer', 'Fixture '||left(x::text,4),
           '+2010010'||lpad((row_number() over ())::text,5,'0')
      FROM unnest(ARRAY[c,mo,du]) x ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, type, delivery_fee, min_order, status, is_open,latitude,longitude)
    VALUES (m1, mo, '896 Hold Fixture', 'restaurant', 15, 20, 'active', true,30.0444,31.2357);
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES (dr, du, '896 Hold Driver', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20);
  INSERT INTO public.orders(id,user_id,merchant_id,merchant_name,driver_id,status,payment_status,payment_method,
                            subtotal,delivery_fee,total_amount,delivery_code)
    VALUES (o1,c,m1,'896 Hold Fixture',dr,'delivering','pending','cash',100,20,120,'777888');
  UPDATE public.orders SET status = 'delivered' WHERE id = o1;
  UPDATE public.orders SET cash_collected_at = now() WHERE id = o1;

  -- the hold the release is proved against
  INSERT INTO public.driver_insurance_accounts(driver_id, balance) VALUES (dr, 100);
  ASSERT public._driver_insurance_reserve(dr, o1, 10) IS TRUE,
    '896: could not place the insurance hold the release is proved against';
  ASSERT (SELECT status FROM public.driver_insurance_reservations WHERE order_id = o1) = 'held',
    '896: the fixture hold is not held, so the release below proves nothing';

  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  r := public.captain_confirm_delivery_code(o1, '777888');
  ASSERT (r->>'ok')::boolean IS TRUE, '896: the right code was refused: ' || r::text;
  ASSERT (r->>'settled')::boolean IS TRUE, '896: the code did not settle: ' || r::text;

  ASSERT (SELECT status FROM public.driver_insurance_reservations WHERE order_id = o1) = 'released',
    '896: the code settlement left the captain''s insurance hold standing on a finished order';
  ASSERT EXISTS (SELECT 1 FROM public.driver_insurance_ledger WHERE order_id = o1 AND kind = 'release'),
    '896: no release row in the insurance ledger';
  SELECT reserved INTO rr FROM public.driver_insurance_accounts WHERE driver_id = dr;
  ASSERT rr = 0, '896: the captain''s insurance account still holds ' || COALESCE(rr::text,'null') || ' reserved';

  -- and the order it came from is confirmed to the shop, the way the QR path
  -- confirms it, so the merchant is not left holding an open handoff
  SELECT state INTO st FROM public.direct_handoffs WHERE order_id = o1;
  ASSERT st = 'both_confirmed', '896: the code settlement left the handoff in ' || COALESCE(st,'<no row>');

  -- the lock order the release and the settlement depend on
  v_c := pg_get_functiondef('public.captain_confirm_delivery_code(uuid,text)'::regprocedure);
  ASSERT position('driver_insurance_accounts WHERE driver_id = o.driver_id FOR UPDATE' in v_c) > 0,
    '896: the code path does not lock the captain''s insurance account before it settles';
  ASSERT position('driver_insurance_accounts WHERE driver_id = o.driver_id FOR UPDATE' in v_c)
         < position('public._749_settle_obligation' in v_c),
    '896: the code path takes the commission account before the insurance account';
  ASSERT position('public._driver_insurance_release' in v_c) > position('public._749_settle_obligation' in v_c),
    '896: the code path does not release the hold after it settles';
END $$;
ROLLBACK;
