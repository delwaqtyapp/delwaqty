-- 1275: the merchant's 20 can be collected, contested and cancelled, and a
-- refusal stops being booked as a trip.
--
-- THIS FILE HAS NOT RUN. There is no Postgres in the lane's sandbox, so nothing
-- here has executed; the pgTAP job is the first execution. It is written to fail
-- loudly rather than to pass: every assertion names the defect it would catch.
--
-- Proves, in order: the penalty the merchant's own cancel creates is the row this
-- file then collects, rather than a row inserted to make the test work; the
-- platform-side queue lists what is owed with the shop, the order and the reason,
-- and refuses a captain and a merchant; the collection door refuses a captain, a
-- merchant and an anonymous caller with FORBIDDEN and moves nothing; it refuses a
-- shop whose insurance balance cannot cover the 20 and leaves the row outstanding
-- with no ledger row behind it; once the balance is funded it collects, records
-- collected_from, collected_at and collected_by, takes the 20 out of the balance,
-- writes one ledger row of its own kind, and tells the merchant; a second attempt
-- on the same penalty is NOT_OUTSTANDING and takes nothing twice; the merchant can
-- contest his own penalty and cannot contest another shop's, and cannot contest one
-- twice; an admin can cancel it, which moves it to waived with the reason recorded,
-- leaves the balance alone and writes no ledger row, and a captain or a merchant
-- cannot cancel anything; the debt is still collectable with the merchant insurance
-- switch OFF, which is the whole point of not gating collection on the switch; the
-- ledger still refuses a kind nobody defined; a door refusal whose fee was
-- collected writes refusal_fee and not trip, and the row lands in the 'earnings'
-- bucket; the captain's dashboard counts that fee in today's earnings; the earnings
-- summary reports it as refusal_fees while trip_net and trip_count stay at zero.
--
-- Fixtures roll back.
BEGIN;

DO $$
DECLARE
  mo  uuid := gen_random_uuid();  -- owner of shop 1
  mo2 uuid := gen_random_uuid();  -- owner of shop 2
  du  uuid := gen_random_uuid();  -- captain's user, on the penalty orders
  du2 uuid := gen_random_uuid();  -- second captain, on the refusal orders
  cu  uuid := gen_random_uuid();  -- customer
  au  uuid := gen_random_uuid();  -- the owner, who is the admin in these doors
  dr  uuid := gen_random_uuid();  -- captain
  dr2 uuid := gen_random_uuid();  -- second captain
  m1  uuid := gen_random_uuid();
  m2  uuid := gen_random_uuid();
  o1  uuid := gen_random_uuid();  -- shop 1, collected
  o2  uuid := gen_random_uuid();  -- shop 1, contested then cancelled
  o3  uuid := gen_random_uuid();  -- shop 2, collected with the switch off
  o4  uuid := gen_random_uuid();  -- a door refusal whose fee was collected
  o5  uuid := gen_random_uuid();  -- the refusal the platform pays for
  o6  uuid := gen_random_uuid();  -- carries no earning, for the type-check probe
  r1  uuid := gen_random_uuid();
  r2  uuid := gen_random_uuid();
  r3  uuid := gen_random_uuid();
  r4  uuid := gen_random_uuid();
  r5  uuid := gen_random_uuid();
  p1  uuid;
  p2  uuid;
  p3  uuid;
  v jsonb; v2 jsonb; v_err text; n integer; n2 numeric; amt numeric; ty text; bk text; v_ts timestamptz;
  rate numeric; cur text; st text;
  bal numeric; rows_n integer; t_id uuid;
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[mo,mo2,du,du2,cu,au]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid',
           CASE WHEN x = au THEN 'owner' ELSE 'customer' END,
           '1275 fixture', '+2010928'||lpad((row_number() over ())::text,5,'0')
      FROM unnest(ARRAY[mo,mo2,du,du2,cu,au]) x ON CONFLICT (id) DO NOTHING;

  INSERT INTO public.merchants(id, owner_user_id, name, status, is_open, delivery_fee, min_order,
                               latitude, longitude)
    VALUES (m1, mo,  '1275 shop',   'active', true, 20, 20, 30.00000000, 31.00000000),
           (m2, mo2, '1275 shop 2', 'active', true, 20, 20, 30.00000000, 31.00000000);

  INSERT INTO public.drivers(id, user_id, full_name, status, is_verified, is_active,
                             accepts_deliveries, service_types, max_delivery_distance_km,
                             max_weight_kg, current_latitude, current_longitude, location_updated_at)
    VALUES (dr,  du,  '1275 captain',  'approved', true, true, true, ARRAY['parcel']::text[],
            15, 20, 30.01000000, 31.01000000, now()),
           (dr2, du2, '1275 captain 2','approved', true, true, true, ARRAY['parcel']::text[],
            15, 20, 30.01000000, 31.01000000, now());

  -- own commission rules, whatever the database already holds (rolled back with the rest)
  UPDATE public.commission_rules SET is_active = false
   WHERE entity_type = 'account_type' AND entity_key IN ('merchant','driver');
  INSERT INTO public.commission_rules(entity_type, entity_key, rate, currency, effective_from, is_active)
    VALUES ('account_type','merchant',3,'EGP',CURRENT_DATE - 30,true),
           ('account_type','driver',7,'EGP',CURRENT_DATE - 30,true);

  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status,
                            payment_status, payment_method, subtotal, delivery_fee, total_amount)
    VALUES (o1, cu, m1, '1275 shop',   dr,  'ready',      'pending', 'cash', 100, 20, 120),
           (o2, cu, m1, '1275 shop',   dr,  'ready',      'pending', 'cash', 100, 20, 120),
           (o3, cu, m2, '1275 shop 2', dr,  'ready',      'pending', 'cash', 100, 20, 120),
           (o4, cu, m1, '1275 shop',   dr2, 'delivering', 'pending', 'cash', 100, 22.50, 122.50),
           (o5, cu, m1, '1275 shop',   dr2, 'delivering', 'pending', 'cash', 100, 18, 118),
           (o6, cu, m1, '1275 shop',   dr2, 'preparing',  'pending', 'cash', 100, 18, 118);

  -- The three penalty orders carry a captain who has arrived, with a verified fix
  -- at the shop and an acceptance distance of 1 km or more: both halves of the
  -- owner's rule. The two refusal orders are in flight, which is what that report
  -- requires.
  INSERT INTO public.rides(id, rider_id, merchant_id, order_id, service_type, ride_type, status,
                           pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude,
                           driver_id, arrived_at, arrival_location_verified, arrival_distance_m,
                           accepted_distance_km)
    VALUES (r1, cu, m1, o1, 'food_delivery', 'motorcycle', 'arrived',
            30.00000000, 31.00000000, 30.05000000, 31.05000000, dr, now(), true, 42.0, 1.400),
           (r2, cu, m1, o2, 'food_delivery', 'motorcycle', 'arrived',
            30.00000000, 31.00000000, 30.05000000, 31.05000000, dr, now(), true, 42.0, 1.400),
           (r3, cu, m2, o3, 'food_delivery', 'motorcycle', 'arrived',
            30.00000000, 31.00000000, 30.05000000, 31.05000000, dr, now(), true, 42.0, 1.400),
           (r4, cu, m1, o4, 'food_delivery', 'motorcycle', 'inTrip',
            30.00000000, 31.00000000, 30.05000000, 31.05000000, dr2, now(), true, 40.0, 1.200),
           (r5, cu, m1, o5, 'food_delivery', 'motorcycle', 'inTrip',
            30.00000000, 31.00000000, 30.05000000, 31.05000000, dr2, now(), true, 40.0, 1.200);

  -- ── 1. the penalty this file collects is the one a cancel creates ─────────
  -- Not an INSERT: the row has to come out of the merchant's own cancel, or the
  -- test proves the collection works on a row no code produces.
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_cancel_order_after_arrival(o1, 'closed early');
  ASSERT COALESCE((v->>'ok')::boolean, false), '1275: the first cancel must be accepted, got '||v::text;
  v := public.merchant_cancel_order_after_arrival(o2, 'changed my mind');
  ASSERT COALESCE((v->>'ok')::boolean, false), '1275: the second cancel must be accepted, got '||v::text;
  PERFORM set_config('request.jwt.claim.sub', mo2::text, true);
  v := public.merchant_cancel_order_after_arrival(o3, 'out of stock');
  ASSERT COALESCE((v->>'ok')::boolean, false), '1275: the second shop''s cancel must be accepted, got '||v::text;
  PERFORM set_config('role', 'none', true);

  SELECT id INTO p1 FROM public.merchant_penalties WHERE order_id = o1;
  SELECT id INTO p2 FROM public.merchant_penalties WHERE order_id = o2;
  SELECT id INTO p3 FROM public.merchant_penalties WHERE order_id = o3;
  ASSERT p1 IS NOT NULL AND p2 IS NOT NULL AND p3 IS NOT NULL,
    '1275: the cancel did not create the three penalty rows this test collects';
  ASSERT (SELECT state FROM public.merchant_penalties WHERE id = p1) = 'outstanding',
    '1275: a fresh penalty must start outstanding';
  ASSERT (SELECT amount FROM public.merchant_penalties WHERE id = p1) = 20,
    '1275: the penalty must be the 20 the owner named, got '
    ||COALESCE((SELECT amount::text FROM public.merchant_penalties WHERE id = p1), 'null');

  -- ── 2. the platform-side queue ────────────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_err := NULL;
  BEGIN
    SELECT count(*) INTO n FROM public.admin_merchant_penalties_outstanding();
  EXCEPTION WHEN raise_exception THEN v_err := SQLERRM;
  END;
  ASSERT v_err = 'FORBIDDEN', '1275: a captain must not read the penalty queue, got '||COALESCE(v_err,'no error');

  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  v_err := NULL;
  BEGIN
    SELECT count(*) INTO n FROM public.admin_merchant_penalties_outstanding();
  EXCEPTION WHEN raise_exception THEN v_err := SQLERRM;
  END;
  ASSERT v_err = 'FORBIDDEN', '1275: a merchant must not read the national penalty queue, got '||COALESCE(v_err,'no error');
  PERFORM set_config('role', 'none', true);

  PERFORM set_config('request.jwt.claim.sub', au::text, true);
  PERFORM set_config('role', 'authenticated', true);
  SELECT count(*) INTO n FROM public.admin_merchant_penalties_outstanding();
  ASSERT n = 3, '1275: the queue must list the three outstanding penalties, got '||n::text;
  ASSERT EXISTS (SELECT 1 FROM public.admin_merchant_penalties_outstanding() q
                  WHERE q.penalty_id = p1 AND q.merchant_name = '1275 shop'
                    AND q.order_id = o1 AND q.reason IS NOT NULL),
    '1275: a queue row must carry the shop, the order and the reason';
  SELECT count(*) INTO n FROM public.admin_merchant_penalties_outstanding(m1, 100);
  ASSERT n = 2, '1275: the queue filtered to one shop must list its two rows, got '||n::text;
  PERFORM set_config('role', 'none', true);

  -- ── 3. nobody but the intended caller reaches the collection door ─────────
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_err := NULL;
  BEGIN
    PERFORM public.admin_settle_merchant_penalty(p1, 'captain tries it');
  EXCEPTION WHEN raise_exception THEN v_err := SQLERRM;
  END;
  PERFORM set_config('role', 'none', true);
  ASSERT v_err = 'FORBIDDEN', '1275: a captain must not reach the collection door, got '||COALESCE(v_err,'no error');

  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_err := NULL;
  BEGIN
    PERFORM public.admin_settle_merchant_penalty(p1, 'merchant settles himself');
  EXCEPTION WHEN raise_exception THEN v_err := SQLERRM;
  END;
  PERFORM set_config('role', 'none', true);
  ASSERT v_err = 'FORBIDDEN', '1275: a merchant must not settle his own penalty, got '||COALESCE(v_err,'no error');

  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM set_config('role', 'authenticated', true);
  v_err := NULL;
  BEGIN
    PERFORM public.admin_settle_merchant_penalty(p1, 'anonymous');
  EXCEPTION WHEN raise_exception THEN v_err := SQLERRM;
  END;
  PERFORM set_config('role', 'none', true);
  ASSERT v_err = 'FORBIDDEN', '1275: an anonymous caller must not reach the collection door, got '||COALESCE(v_err,'no error');

  ASSERT (SELECT state FROM public.merchant_penalties WHERE id = p1) = 'outstanding',
    '1275: a refused caller settled the penalty';
  ASSERT (SELECT count(*) FROM public.merchant_insurance_ledger) = 0,
    '1275: a refused caller moved money';

  -- ── 4. a balance that cannot cover it refuses, and the row stays owed ─────
  PERFORM set_config('request.jwt.claim.sub', au::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_settle_merchant_penalty(p1, 'no balance yet');
  ASSERT (v->>'code') = 'INSUFFICIENT_INSURANCE',
    '1275: a shop with no insurance balance must refuse with INSUFFICIENT_INSURANCE, got '||v::text;
  ASSERT COALESCE((v->>'balance')::numeric, -1) = 0,
    '1275: the refusal must say the balance is 0, got '||COALESCE(v->>'balance','null');
  PERFORM set_config('role', 'none', true);
  ASSERT (SELECT state FROM public.merchant_penalties WHERE id = p1) = 'outstanding',
    '1275: a refused debit marked the penalty collected - the row would read as paid with no money moved';
  ASSERT (SELECT collected_by FROM public.merchant_penalties WHERE id = p1) IS NULL,
    '1275: a refused debit recorded a settler';
  ASSERT (SELECT count(*) FROM public.merchant_insurance_ledger) = 0,
    '1275: a refused debit wrote a ledger row';
  ASSERT (SELECT count(*) FROM public.platform_commissions WHERE reference_type = 'merchant_penalty') = 0,
    '1275: the platform recognised a share of a penalty nobody had paid - the 5 must land at collection, not at the cancel';

  -- ── 5. fund both shops through the real path, switch on ───────────────────
  PERFORM set_config('request.jwt.claim.sub', au::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.set_platform_feature('insurance_merchant', true, '1275 test: fund the balances', false);
  ASSERT COALESCE((v->>'ok')::boolean, false), '1275: the merchant insurance switch must flip, got '||v::text;
  PERFORM set_config('role', 'none', true);

  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_insurance_topup_request(200, '1275 topup', mo::text||'/proof.jpg');
  ASSERT COALESCE((v->>'ok')::boolean, false), '1275: the first shop''s top-up request must be accepted, got '||v::text;
  t_id := (v->>'id')::uuid;
  PERFORM set_config('role', 'none', true);

  PERFORM set_config('request.jwt.claim.sub', mo2::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v2 := public.merchant_insurance_topup_request(200, '1275 topup 2', mo2::text||'/proof.jpg');
  ASSERT COALESCE((v2->>'ok')::boolean, false), '1275: the second shop''s top-up request must be accepted, got '||v2::text;
  PERFORM set_config('role', 'none', true);

  PERFORM set_config('request.jwt.claim.sub', au::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.owner_review_merchant_insurance_topup(t_id, true, 'ok');
  ASSERT COALESCE((v->>'ok')::boolean, false), '1275: the first top-up must be approved, got '||v::text;
  v := public.owner_review_merchant_insurance_topup((v2->>'id')::uuid, true, 'ok');
  ASSERT COALESCE((v->>'ok')::boolean, false), '1275: the second top-up must be approved, got '||v::text;
  PERFORM set_config('role', 'none', true);

  SELECT balance INTO bal FROM public.merchant_insurance_accounts WHERE merchant_id = m1;
  ASSERT bal = 200, '1275: the first shop must hold 200 after the top-up, got '||COALESCE(bal::text,'null');
  SELECT balance INTO bal FROM public.merchant_insurance_accounts WHERE merchant_id = m2;
  ASSERT bal = 200, '1275: the second shop must hold 200 after the top-up, got '||COALESCE(bal::text,'null');

  -- ── 6. the collection ─────────────────────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', au::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_settle_merchant_penalty(p1, 'collected');
  PERFORM set_config('role', 'none', true);
  ASSERT COALESCE((v->>'ok')::boolean, false), '1275: the collection must succeed, got '||v::text;
  ASSERT (v->>'code') = 'SETTLED', '1275: the collection must answer SETTLED, got '||COALESCE(v->>'code','null');
  ASSERT COALESCE((v->>'balance_after')::numeric, -1) = 180,
    '1275: the collection must report the balance after, got '||COALESCE(v->>'balance_after','null');

  SELECT state, collected_from, collected_by, collected_at INTO ty, bk, t_id, v_ts
    FROM public.merchant_penalties WHERE id = p1;
  ASSERT ty = 'collected', '1275: the penalty must be collected, got '||COALESCE(ty,'null');
  ASSERT bk = 'insurance_balance',
    '1275: collected_from must name the balance it came from, got '||COALESCE(bk,'null');
  ASSERT t_id = au, '1275: collected_by must be the admin who collected it';
  ASSERT v_ts IS NOT NULL, '1275: a collected penalty must record when';

  SELECT balance INTO bal FROM public.merchant_insurance_accounts WHERE merchant_id = m1;
  ASSERT bal = 180, '1275: the 20 must leave the balance, got '||COALESCE(bal::text,'null');

  SELECT count(*) INTO n FROM public.merchant_insurance_ledger
   WHERE order_id = o1 AND kind = 'penalty';
  ASSERT n = 1, '1275: the collection must write exactly one penalty ledger row, got '||n::text;
  SELECT amount, balance_after INTO amt, bal FROM public.merchant_insurance_ledger
   WHERE order_id = o1 AND kind = 'penalty';
  ASSERT amt = -20, '1275: the ledger row must be a debit of 20, got '||COALESCE(amt::text,'null');
  ASSERT bal = 180, '1275: the ledger row must carry the balance after, got '||COALESCE(bal::text,'null');

  -- ── 6b. the platform's 5 is recognised here, in the same transaction ──────
  SELECT count(*) INTO n FROM public.platform_commissions
   WHERE reference_type = 'merchant_penalty' AND reference_id = p1;
  ASSERT n = 1, '1275: the collection must write one merchant_penalty commission row, got '||n::text;
  SELECT gross_amount, commission_amount, net_amount, commission_rate, currency, status
    INTO amt, bal, n2, rate, cur, st
    FROM public.platform_commissions WHERE reference_type = 'merchant_penalty' AND reference_id = p1;
  ASSERT amt = 20, '1275: the commission row must carry the gross 20, got '||COALESCE(amt::text,'null');
  ASSERT bal = 5, '1275: the platform''s share must be 5, got '||COALESCE(bal::text,'null');
  ASSERT n2 = 15, '1275: the net must be the 15 that went to the captain, got '||COALESCE(n2::text,'null');
  ASSERT rate = 25.00, '1275: the rate must be 5 of 20, got '||COALESCE(rate::text,'null');
  ASSERT cur = 'EGP', '1275: the commission row must be in EGP, got '||COALESCE(cur,'null');
  ASSERT st = 'computed', '1275: the commission row must be computed, got '||COALESCE(st,'null');

  -- ── 7. the same penalty cannot be collected twice ─────────────────────────
  PERFORM set_config('request.jwt.claim.sub', au::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_settle_merchant_penalty(p1, 'again');
  PERFORM set_config('role', 'none', true);
  ASSERT (v->>'code') = 'NOT_OUTSTANDING',
    '1275: a collected penalty must be NOT_OUTSTANDING on a second call, got '||v::text;
  SELECT balance INTO bal FROM public.merchant_insurance_accounts WHERE merchant_id = m1;
  ASSERT bal = 180, '1275: a second collection took the money again, balance '||COALESCE(bal::text,'null');
  SELECT count(*) INTO n FROM public.merchant_insurance_ledger WHERE order_id = o1;
  ASSERT n = 1, '1275: a second collection wrote a second ledger row, got '||n::text;
  SELECT count(*) INTO n FROM public.platform_commissions
   WHERE reference_type = 'merchant_penalty' AND reference_id = p1;
  ASSERT n = 1, '1275: a second collection wrote a second commission row, got '||n::text;

  -- ── 8. the merchant's appeal ──────────────────────────────────────────────
  -- Another shop's owner must not be able to contest it, and must not learn that
  -- it exists: NOT_FOUND, not FORBIDDEN.
  PERFORM set_config('request.jwt.claim.sub', mo2::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_appeal_penalty(p2, 'not my penalty');
  PERFORM set_config('role', 'none', true);
  ASSERT (v->>'code') = 'NOT_FOUND',
    '1275: another shop''s owner must get NOT_FOUND, got '||v::text;
  ASSERT (SELECT appealed_at FROM public.merchant_penalties WHERE id = p2) IS NULL,
    '1275: another shop''s owner recorded an appeal';

  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_appeal_penalty(p2, '   ');
  ASSERT (v->>'code') = 'REASON_REQUIRED',
    '1275: an appeal with no reason must be refused, got '||v::text;
  v := public.merchant_appeal_penalty(p2, 'الكابتن وصل بعد ما قفلت الطلب');
  ASSERT COALESCE((v->>'ok')::boolean, false), '1275: the appeal must be accepted, got '||v::text;
  v := public.merchant_appeal_penalty(p2, 'trying again');
  ASSERT (v->>'code') = 'ALREADY_APPEALED',
    '1275: a second appeal must be refused, got '||v::text;
  PERFORM set_config('role', 'none', true);
  ASSERT (SELECT appealed_at FROM public.merchant_penalties WHERE id = p2) IS NOT NULL,
    '1275: the appeal must be recorded';
  ASSERT (SELECT appeal_reason FROM public.merchant_penalties WHERE id = p2) LIKE '%الكابتن%',
    '1275: the appeal must keep the merchant''s words';

  -- ── 9. the admin's cancel ─────────────────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_err := NULL;
  BEGIN
    PERFORM public.admin_waive_merchant_penalty(p2, 'captain forgives it');
  EXCEPTION WHEN raise_exception THEN v_err := SQLERRM;
  END;
  ASSERT v_err = 'FORBIDDEN', '1275: a captain must not cancel a penalty, got '||COALESCE(v_err,'no error');

  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  v_err := NULL;
  BEGIN
    PERFORM public.admin_waive_merchant_penalty(p2, 'merchant forgives himself');
  EXCEPTION WHEN raise_exception THEN v_err := SQLERRM;
  END;
  PERFORM set_config('role', 'none', true);
  ASSERT v_err = 'FORBIDDEN', '1275: a merchant must not cancel his own penalty, got '||COALESCE(v_err,'no error');

  PERFORM set_config('request.jwt.claim.sub', au::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_waive_merchant_penalty(p2, '  ');
  ASSERT (v->>'code') = 'REASON_REQUIRED',
    '1275: a cancellation with no reason must be refused, got '||v::text;
  v := public.admin_waive_merchant_penalty(p2, 'الكابتن عدّى المسافة بعد ما اتقفل الطلب');
  ASSERT COALESCE((v->>'ok')::boolean, false), '1275: the cancellation must be accepted, got '||v::text;
  ASSERT (v->>'code') = 'WAIVED', '1275: the cancellation must answer WAIVED, got '||COALESCE(v->>'code','null');
  PERFORM set_config('role', 'none', true);

  SELECT state, waived_by, waive_reason INTO ty, t_id, bk FROM public.merchant_penalties WHERE id = p2;
  ASSERT ty = 'waived', '1275: the penalty must be waived, got '||COALESCE(ty,'null');
  ASSERT t_id = au, '1275: waived_by must be the admin who cancelled it';
  ASSERT bk LIKE '%المسافة%', '1275: the cancellation must keep the reason, got '||COALESCE(bk,'null');
  ASSERT (SELECT waived_at FROM public.merchant_penalties WHERE id = p2) IS NOT NULL,
    '1275: a cancelled penalty must record when';
  ASSERT (SELECT collected_at FROM public.merchant_penalties WHERE id = p2) IS NULL,
    '1275: a cancelled penalty must not read as collected';
  SELECT balance INTO bal FROM public.merchant_insurance_accounts WHERE merchant_id = m1;
  ASSERT bal = 180, '1275: cancelling a penalty must move no money, balance '||COALESCE(bal::text,'null');
  ASSERT NOT EXISTS (SELECT 1 FROM public.merchant_insurance_ledger WHERE order_id = o2),
    '1275: cancelling a penalty must write no ledger row';
  ASSERT NOT EXISTS (SELECT 1 FROM public.platform_commissions
                      WHERE reference_type = 'merchant_penalty' AND reference_id = p2),
    '1275: cancelling a penalty recognised a platform share of money that was never taken';

  -- ── 10. the queue now holds only what is still owed ───────────────────────
  PERFORM set_config('request.jwt.claim.sub', au::text, true);
  PERFORM set_config('role', 'authenticated', true);
  SELECT count(*) INTO n FROM public.admin_merchant_penalties_outstanding();
  ASSERT n = 1, '1275: the queue must hold only the one penalty still owed, got '||n::text;
  ASSERT EXISTS (SELECT 1 FROM public.admin_merchant_penalties_outstanding() q WHERE q.penalty_id = p3),
    '1275: the queue dropped the penalty that is still owed';
  PERFORM set_config('role', 'none', true);

  -- ── 11. the debt is collectable with the merchant switch OFF ──────────────
  -- This is the assertion the whole design rests on: the switch governs cover, not
  -- whether a merchant owes money for cancelling after a captain arrived. If this
  -- ever fails, collection has been put behind the switch and the debt is only
  -- payable on the day the switch is flipped.
  PERFORM set_config('request.jwt.claim.sub', au::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.set_platform_feature('insurance_merchant', false, '1275 test: switch off, debt still owed', true);
  ASSERT COALESCE((v->>'ok')::boolean, false), '1275: the switch must turn off, got '||v::text;
  PERFORM set_config('role', 'none', true);
  ASSERT NOT public._merchant_insurance_enabled(), '1275: the merchant insurance switch must be off here';

  PERFORM set_config('request.jwt.claim.sub', au::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_settle_merchant_penalty(p3, 'collected with the switch off');
  PERFORM set_config('role', 'none', true);
  ASSERT COALESCE((v->>'ok')::boolean, false),
    '1275: a penalty must be collectable with the merchant switch off, got '||v::text;
  ASSERT (SELECT state FROM public.merchant_penalties WHERE id = p3) = 'collected',
    '1275: the second shop''s penalty must be collected';
  SELECT balance INTO bal FROM public.merchant_insurance_accounts WHERE merchant_id = m2;
  ASSERT bal = 180, '1275: the second shop''s balance must drop to 180, got '||COALESCE(bal::text,'null');
  SELECT balance INTO bal FROM public.merchant_insurance_accounts WHERE merchant_id = m1;
  ASSERT bal = 180, '1275: the second collection must not touch the first shop''s balance, got '||COALESCE(bal::text,'null');
  SELECT count(*) INTO n FROM public.platform_commissions WHERE reference_type = 'merchant_penalty';
  ASSERT n = 2, '1275: each collected penalty must carry its own commission row, got '||n::text;
  ASSERT EXISTS (SELECT 1 FROM public.platform_commissions
                  WHERE reference_type = 'merchant_penalty' AND reference_id = p3
                    AND gross_amount = 20 AND commission_amount = 5 AND net_amount = 15),
    '1275: the second shop''s collection must recognise the same split';

  -- ── 12. the ledger still refuses a kind nobody defined ────────────────────
  BEGIN
    INSERT INTO public.merchant_insurance_ledger (merchant_id, kind, amount, balance_after)
      VALUES (m1, 'made_up', 1, 1);
    RAISE EXCEPTION '1275: the merchant insurance ledger accepted a kind nobody defined';
  EXCEPTION WHEN check_violation THEN
    NULL;
  END;

  -- ── 13. a collected refusal is a refusal, not a trip ──────────────────────
  PERFORM set_config('request.jwt.claim.sub', du2::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.captain_report_customer_refused(o4, 'customer refused', true);
  PERFORM set_config('role', 'none', true);
  ASSERT COALESCE((v->>'ok')::boolean, false), '1275: the refusal must be accepted, got '||v::text;
  SELECT type, bucket, amount INTO ty, bk, amt FROM public.driver_earnings WHERE order_id = o4;
  ASSERT ty = 'refusal_fee',
    '1275: the collected refusal is booked as '||COALESCE(ty,'null')||', not refusal_fee';
  ASSERT bk = 'earnings',
    '1275: refusal_fee landed in bucket '||COALESCE(bk,'null')||', not earnings';
  -- 22.50 fee at 7% = 1.58 commission, so the captain's earning is 20.92
  ASSERT amt = 20.92, '1275: the captain earning must still be the fee less commission, got '||COALESCE(amt::text,'null');

  -- ── 14. the captain's dashboard counts the fee he was paid ────────────────
  PERFORM set_config('request.jwt.claim.sub', du2::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.driver_dashboard_stats(dr2);
  PERFORM set_config('role', 'none', true);
  ASSERT COALESCE((v->>'today_earnings')::numeric, 0) = 20.92,
    '1275: today''s earnings must include the refusal fee, got '||COALESCE(v->>'today_earnings','null');

  -- ── 15. the summary separates it from trips ───────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', du2::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.get_driver_earnings_summary(dr2);
  PERFORM set_config('role', 'none', true);
  ASSERT COALESCE((v->>'trip_net')::numeric, 0) = 0,
    '1275: a refusal is still counted in trip_net, got '||COALESCE(v->>'trip_net','null');
  ASSERT COALESCE((v->>'trip_count')::integer, 0) = 0,
    '1275: a refusal is still counted as a trip, got '||COALESCE(v->>'trip_count','null');
  ASSERT COALESCE((v->>'refusal_fees')::numeric, 0) = 20.92,
    '1275: refusal_fees must report the fee he was paid, got '||COALESCE(v->>'refusal_fees','null');
  ASSERT COALESCE((v->>'total')::numeric, 0) = 20.92,
    '1275: the total must still include the refusal fee, got '||COALESCE(v->>'total','null');
  ASSERT COALESCE((v->>'count')::integer, 0) = 1,
    '1275: count must count the row that makes up the total, got '||COALESCE(v->>'count','null');

  -- ── 16. the refusal the platform pays for also counts in today ────────────
  -- The two branches must not land on different sides of the same screen: the
  -- platform-borne fee is money the captain was paid, and before 1275 it never
  -- appeared in his today total at all.
  PERFORM set_config('request.jwt.claim.sub', du2::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.captain_report_customer_refused(o5, 'customer walked away', false);
  v2 := public.driver_dashboard_stats(dr2);
  PERFORM set_config('role', 'none', true);
  ASSERT COALESCE((v->>'ok')::boolean, false), '1275: the platform-borne refusal must be accepted, got '||v::text;
  SELECT type INTO ty FROM public.driver_earnings WHERE order_id = o5;
  ASSERT ty = 'cancellation_compensation',
    '1275: the platform-borne refusal must still book cancellation_compensation, got '||COALESCE(ty,'null');
  ASSERT COALESCE((v2->>'today_earnings')::numeric, 0) = 38.92,
    '1275: today''s earnings must include both refusal branches (20.92 + 18), got '
    ||COALESCE(v2->>'today_earnings','null');

  -- ── 17. the type check still refuses a type nobody defined ────────────────
  BEGIN
    INSERT INTO public.driver_earnings(driver_id, order_id, type, amount)
      VALUES (dr2, o6, 'made_up', 1);
    RAISE EXCEPTION '1275: driver_earnings accepted a type nobody defined';
  EXCEPTION WHEN check_violation THEN
    NULL;
  END;

  RAISE NOTICE '1275 test: all assertions passed';
END $$;

ROLLBACK;
