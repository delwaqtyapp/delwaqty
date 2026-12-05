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
  INSERT INTO public.merchants(id, owner_user_id, name, type, delivery_fee, min_order, status, is_open)
    VALUES (m1, mo, '896 Fixture', 'restaurant', 15, 20, 'active', true);
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES (dr, du, '896 Driver', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20);
  INSERT INTO public.orders(id,user_id,merchant_id,merchant_name,driver_id,status,payment_status,payment_method,
                            subtotal,delivery_fee,total_amount,cash_collected_at,delivery_code)
    VALUES (o1,c,m1,'896 Fixture',dr,'delivered','pending','cash',100,20,120, now(), '123456'),
           (o2,c,m1,'896 Fixture',dr,'delivered','pending','cash',100,20,120, now(), '654321'),
           (o3,c,m1,'896 Fixture',dr,'delivered','pending','cash',100,20,120, now(), '111222');
  -- amount is NOT NULL on the real table; the fixture states the goods total the
  -- handoff is for, which is what the obligation carries.
  INSERT INTO public.direct_handoffs(order_id, merchant_id, driver_id, amount, state)
    VALUES (o1, m1, dr, 100, 'pending'), (o2, m1, dr, 100, 'pending'), (o3, m1, dr, 100, 'pending');
  INSERT INTO public.driver_obligations(driver_id, ride_id, order_id, merchant_id, kind, amount, currency, owed_to, due_at)
    VALUES (dr, NULL, o1, m1, 'goods', 100, 'EGP', 'merchant', now() + interval '2 hours'),
           (dr, NULL, o2, m1, 'goods', 100, 'EGP', 'merchant', now() + interval '2 hours'),
           (dr, NULL, o3, m1, 'goods', 100, 'EGP', 'merchant', now() + interval '2 hours');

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
  -- The delivery-time captain row exists from the moment the order was
  -- delivered, so "nothing was posted" means the settlement leg did not run:
  -- no merchant row, and the obligation still open above.
  ASSERT NOT EXISTS (SELECT 1 FROM public.platform_commissions
                      WHERE reference_id = o3 AND reference_type = 'order'),
    '896: a wrong attempt settled the merchant leg';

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
