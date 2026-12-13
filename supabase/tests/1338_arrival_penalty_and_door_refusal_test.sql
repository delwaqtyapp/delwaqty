-- 1338: the arrival evidence, the merchant's cancel-after-arrival penalty, and
-- the door-refusal money rules.
--
-- Proves, in order: the arrival stamp records the distance and verifies only a
-- fresh, near fix; the merchant's cancel records a 20 penalty (15 captain, 5
-- platform) only when the arrival is verified AND the acceptance distance is
-- 1 km or more, and records nothing when either half is missing; the penalty
-- is born PENDING (owner decision 2026-12-12 11:26 EET) - no earning is
-- credited and no debt is collectible at creation, because the only evidence
-- is the captain's own submitted position; the shop owner's acknowledgement
-- executes it exactly once (a repeat acknowledgement moves nothing), and his
-- objection moves it to admin review with no money moved; callers who are not
-- the shop's owner - the captain, the customer, another shop's owner - can
-- neither acknowledge nor object; a multi-shop owner sees the penalties of
-- all his shops and another owner sees none of them; the captain's own claim
-- surface shows the pending and disputed states; a caller who is not the
-- shop's owner is refused the cancel itself; a ride that is not 'arrived' is
-- refused; the customer's own cancel is refused once the captain arrived; a
-- door refusal with the fee
-- collected gives the captain the fee less commission and posts the commission as
-- a wallet debt, with no merchant share; a refusal where the fee was not
-- collected credits the whole fee to the captain as platform-borne compensation
-- and posts no commission; an order with no delivery fee is refused rather than
-- charged a substitute number; the unique index that makes a second credit for
-- one order impossible is present; and the 2-arg report every build in the tree
-- calls still works: it closes the order, records fee collection as unrecorded, and
-- moves no money, because it cannot know whether the captain already holds the fee;
-- the collected fee's commission comes from 1352's single source
-- (_resolve_commission_rate over commission_rules: a per-captain account
-- override beats the account_type default; the retired commission_rates
-- table is read by nobody), and with no resolvable rate at all the
-- collected path fails loud (COMMISSION_RATE_MISSING) and moves nothing.
--
-- Fixtures roll back.
BEGIN;

DO $$
DECLARE
  mo uuid := gen_random_uuid();  -- merchant owner
  mo2 uuid := gen_random_uuid(); -- another shop's owner
  du uuid := gen_random_uuid();  -- captain's user
  cu uuid := gen_random_uuid();  -- customer
  dr uuid := gen_random_uuid();  -- captain
  m1 uuid := gen_random_uuid();
  m2 uuid := gen_random_uuid();  -- mo's second shop
  m3 uuid := gen_random_uuid();  -- mo2's shop
  o1 uuid := gen_random_uuid();  -- penalty case
  o2 uuid := gen_random_uuid();  -- too close, no penalty
  o3 uuid := gen_random_uuid();  -- arrival unverified, no penalty
  o4 uuid := gen_random_uuid();  -- fee collected at the door
  o5 uuid := gen_random_uuid();  -- fee not collected
  o6 uuid := gen_random_uuid();  -- no fee on the order
  o7 uuid := gen_random_uuid();  -- customer tries to cancel after arrival
  o8 uuid := gen_random_uuid();  -- the shipped app's 2-arg refusal
  o9 uuid := gen_random_uuid();  -- collected fee under a per-captain rate override
  o10 uuid := gen_random_uuid(); -- collected fee with no platform rate at all
  o11 uuid := gen_random_uuid(); -- penalty the merchant objects to
  o12 uuid := gen_random_uuid(); -- penalty on mo's second shop
  r1 uuid := gen_random_uuid();
  r2 uuid := gen_random_uuid();
  r3 uuid := gen_random_uuid();
  r4 uuid := gen_random_uuid();
  r5 uuid := gen_random_uuid();
  r6 uuid := gen_random_uuid();
  r7 uuid := gen_random_uuid();
  r8 uuid := gen_random_uuid();
  r9 uuid := gen_random_uuid();    -- the arrival stamp case
  r10 uuid := gen_random_uuid();   -- the stale fix case
  r11 uuid := gen_random_uuid();
  r12 uuid := gen_random_uuid();
  r13 uuid := gen_random_uuid();
  r14 uuid := gen_random_uuid();
  pen1 uuid; pen11 uuid; pen12 uuid;
  v jsonb; n integer; amt numeric; st text; cby text; v_def text; ins text; vmd5 text; vlen integer; v_err text;
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[mo,mo2,du,cu]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid', 'customer', '1338 fixture',
           '+2010927'||lpad((row_number() over ())::text,5,'0')
      FROM unnest(ARRAY[mo,mo2,du,cu]) x ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, status, is_open, delivery_fee, min_order,
                               latitude, longitude)
    VALUES (m1, mo, '1338 shop', 'active', true, 20, 20, 30.00000000, 31.00000000),
           (m2, mo, '1338 second shop', 'active', true, 20, 20, 30.00000000, 31.00000000),
           (m3, mo2, '1338 other shop', 'active', true, 20, 20, 30.00000000, 31.00000000);
  INSERT INTO public.drivers(id, user_id, full_name, status, is_verified, is_active,
                             accepts_deliveries, service_types, max_delivery_distance_km,
                             max_weight_kg, current_latitude, current_longitude, location_updated_at)
    VALUES (dr, du, '1338 captain', 'approved', true, true, true, ARRAY['parcel']::text[],
            15, 20, 30.01000000, 31.01000000, now());

  -- own commission rules, whatever the database already holds (rolled back with the rest)
  UPDATE public.commission_rules SET is_active = false
   WHERE entity_type = 'account_type' AND entity_key IN ('merchant','driver');
  INSERT INTO public.commission_rules(entity_type, entity_key, rate, currency, effective_from, is_active)
    VALUES ('account_type','merchant',3,'EGP',CURRENT_DATE - 30,true),
           ('account_type','driver',7,'EGP',CURRENT_DATE - 30,true);

  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status,
                            payment_status, payment_method, subtotal, delivery_fee, total_amount)
    VALUES (o1, cu, m1, '1338 shop', dr, 'ready',      'pending', 'cash', 100, 20, 120),
           (o2, cu, m1, '1338 shop', dr, 'ready',      'pending', 'cash', 100, 20, 120),
           (o3, cu, m1, '1338 shop', dr, 'ready',      'pending', 'cash', 100, 20, 120),
           (o4, cu, m1, '1338 shop', dr, 'delivering', 'pending', 'cash', 100, 22.50, 122.50),
           (o5, cu, m1, '1338 shop', dr, 'delivering', 'pending', 'cash', 100, 18, 118),
           (o6, cu, m1, '1338 shop', dr, 'delivering', 'pending', 'cash', 100, 0, 100),
           (o7, cu, m1, '1338 shop', dr, 'preparing',  'pending', 'cash', 100, 20, 120),
           (o8, cu, m1, '1338 shop', dr, 'delivering', 'pending', 'cash', 100, 15, 115),
           (o9, cu, m1, '1338 shop', dr, 'delivering', 'pending', 'cash', 100, 20, 120),
           (o10, cu, m1, '1338 shop', dr, 'delivering', 'pending', 'cash', 100, 20, 120),
           (o11, cu, m1, '1338 shop', dr, 'ready',      'pending', 'cash', 100, 20, 120),
           (o12, cu, m2, '1338 second shop', dr, 'ready', 'pending', 'cash', 100, 20, 120);

  INSERT INTO public.rides(id, rider_id, merchant_id, order_id, service_type, ride_type, status,
                           pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude,
                           driver_id, arrived_at, arrival_location_verified, arrival_distance_m,
                           accepted_distance_km)
    VALUES (r1, cu, m1, o1, 'food_delivery', 'motorcycle', 'arrived',
            30.00000000, 31.00000000, 30.05000000, 31.05000000, dr, now(), true, 42.0, 1.400),
           (r2, cu, m1, o2, 'food_delivery', 'motorcycle', 'arrived',
            30.00000000, 31.00000000, 30.05000000, 31.05000000, dr, now(), true, 40.0, 0.600),
           (r3, cu, m1, o3, 'food_delivery', 'motorcycle', 'arrived',
            30.00000000, 31.00000000, 30.05000000, 31.05000000, dr, now(), false, 900.0, 2.500),
           (r4, cu, m1, o4, 'food_delivery', 'motorcycle', 'inTrip',
            30.00000000, 31.00000000, 30.05000000, 31.05000000, dr, now(), true, 40.0, 1.200),
           (r5, cu, m1, o5, 'food_delivery', 'motorcycle', 'inTrip',
            30.00000000, 31.00000000, 30.05000000, 31.05000000, dr, now(), true, 40.0, 1.200),
           (r6, cu, m1, o6, 'food_delivery', 'motorcycle', 'inTrip',
            30.00000000, 31.00000000, 30.05000000, 31.05000000, dr, now(), true, 40.0, 1.200),
           (r7, cu, m1, o7, 'food_delivery', 'motorcycle', 'arrived',
            30.00000000, 31.00000000, 30.05000000, 31.05000000, dr, now(), true, 40.0, 1.200),
           (r8, cu, m1, o8, 'food_delivery', 'motorcycle', 'inTrip',
            30.00000000, 31.00000000, 30.05000000, 31.05000000, dr, now(), true, 40.0, 1.200),
           (r11, cu, m1, o9, 'food_delivery', 'motorcycle', 'inTrip',
            30.00000000, 31.00000000, 30.05000000, 31.05000000, dr, now(), true, 40.0, 1.200),
           (r12, cu, m1, o10, 'food_delivery', 'motorcycle', 'inTrip',
            30.00000000, 31.00000000, 30.05000000, 31.05000000, dr, now(), true, 40.0, 1.200),
           (r13, cu, m1, o11, 'food_delivery', 'motorcycle', 'arrived',
            30.00000000, 31.00000000, 30.05000000, 31.05000000, dr, now(), true, 42.0, 1.400),
           (r14, cu, m2, o12, 'food_delivery', 'motorcycle', 'arrived',
            30.00000000, 31.00000000, 30.05000000, 31.05000000, dr, now(), true, 42.0, 1.400);

  -- ── 1. a caller who is not the shop's owner is refused, and nothing moves ──
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_cancel_order_after_arrival(o1, 'captain tries it');
  PERFORM set_config('role', 'none', true);
  ASSERT (v->>'code') = 'FORBIDDEN', '1338: the captain must not reach the merchant cancel, got '||v::text;
  ASSERT (SELECT status FROM public.orders WHERE id = o1) = 'ready', '1338: a refused cancel moved the order';
  ASSERT NOT EXISTS (SELECT 1 FROM public.merchant_penalties WHERE order_id = o1), '1338: a refused cancel wrote a penalty';

  -- ── 2. verified arrival + 1.4 km accepted: a PENDING 20, no money moved ──
  -- Owner decision 2026-12-12 11:26 EET: the penalty is pending until the
  -- merchant acknowledges it, and his objection goes to admin review. The
  -- evidence (arrival fix, accepted distance) is the captain's own submitted
  -- position, so creation must credit nobody and charge nobody: the captain's
  -- 15 and the merchant's collectible 20 both wait for the acknowledgement.
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_cancel_order_after_arrival(o1, 'shop closed early');
  PERFORM set_config('role', 'none', true);
  ASSERT COALESCE((v->>'ok')::boolean, false), '1338: the owner must be able to cancel, got '||v::text;
  ASSERT COALESCE((v->>'penalised')::boolean, false), '1338: 1.4 km and a verified arrival must carry the penalty';
  ASSERT (v->>'penalty_state') = 'pending_ack',
    '1338: the penalty must be born pending_ack, got '||coalesce(v->>'penalty_state','null');
  pen1 := (v->>'penalty_id')::uuid;
  ASSERT pen1 IS NOT NULL, '1338: the cancel must name the penalty it recorded';
  ASSERT (SELECT status FROM public.orders WHERE id = o1) = 'cancelled', '1338: the order did not close';
  SELECT cancelled_by INTO cby FROM public.rides WHERE id = r1;
  ASSERT cby = 'merchant', '1338: the ride must record the merchant as the canceller, got '||coalesce(cby,'null');
  SELECT amount INTO amt FROM public.merchant_penalties WHERE order_id = o1;
  ASSERT amt = 20, '1338: the penalty must be 20, got '||coalesce(amt::text,'null');
  SELECT captain_share INTO amt FROM public.merchant_penalties WHERE order_id = o1;
  ASSERT amt = 15, '1338: the captain share must be 15, got '||coalesce(amt::text,'null');
  SELECT platform_share INTO amt FROM public.merchant_penalties WHERE order_id = o1;
  ASSERT amt = 5, '1338: the platform share must be 5, got '||coalesce(amt::text,'null');
  ASSERT (SELECT state FROM public.merchant_penalties WHERE order_id = o1) = 'pending_ack',
    '1338: the penalty must start pending_ack, not outstanding or collected';
  ASSERT (SELECT executed_at FROM public.merchant_penalties WHERE order_id = o1) IS NULL,
    '1338: a pending penalty carries an execution stamp';
  -- the half that is the decision: NO money at creation
  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_earnings WHERE order_id = o1),
    '1338: the captain was credited before the merchant acknowledged - the evidence is his own fix';
  -- The one-row-per-order rule is the index's, not a guard in the function: if
  -- this index ever goes, a second credit for one order stops being impossible
  -- and nothing else in the file would notice.
  ASSERT (SELECT count(*) FROM pg_class c WHERE c.relname = 'driver_earnings_order_uidx') = 1,
    '1338: driver_earnings_order_uidx is gone, so nothing stops a second credit for one order';
  -- what each side is told: the merchant hears 20 pending his acknowledgement,
  -- the captain hears his 15 is pending, and neither notification carries the
  -- other's number
  SELECT count(*) INTO n FROM public.notifications
   WHERE user_id = mo AND data->>'order_id' = o1::text AND (data->>'penalty_amount')::numeric = 20
     AND (data->>'state') = 'pending_ack';
  ASSERT n = 1, '1338: the merchant must be told the 20 is pending his acknowledgement, found '||n;
  SELECT count(*) INTO n FROM public.notifications
   WHERE user_id = du AND data->>'order_id' = o1::text AND (data->>'amount')::numeric = 15
     AND (data->>'state') = 'pending_ack';
  ASSERT n = 1, '1338: the captain must be told his 15 is pending, found '||n;
  SELECT count(*) INTO n FROM public.notifications
   WHERE user_id = mo AND data->>'order_id' = o1::text
     AND (data ? 'captain_share' OR data ? 'platform_share' OR (data->>'amount')::numeric = 15);
  ASSERT n = 0, '1338: the merchant must not see the captain share, found '||n;
  -- and the merchant's own read surface does not select the split at all, and
  -- shows the pending state he has to act on
  SELECT count(*) INTO n FROM public.merchant_my_penalties() p
   WHERE p.order_id = o1 AND p.state = 'pending_ack';
  ASSERT n = 1, '1338: the merchant must see his own pending penalty, found '||n;
  -- the captain's own surface shows the pending claim and his share only
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role', 'authenticated', true);
  SELECT count(*) INTO n FROM public.captain_my_penalty_claims() c
   WHERE c.order_id = o1 AND c.state = 'pending_ack' AND c.amount = 15;
  PERFORM set_config('role', 'none', true);
  ASSERT n = 1, '1338: the captain must see his pending 15 claim, found '||n;

  -- ── 2b. only the shop's owner acknowledges, and it executes exactly once ──
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_ack_merchant_penalty(pen1);
  ASSERT (v->>'code') = 'FORBIDDEN', '1338: the captain must not acknowledge his own claim, got '||v::text;
  v := public.merchant_object_merchant_penalty(pen1, 'captain objects');
  PERFORM set_config('role', 'none', true);
  ASSERT (v->>'code') = 'FORBIDDEN', '1338: the captain must not object either, got '||v::text;
  PERFORM set_config('request.jwt.claim.sub', cu::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_ack_merchant_penalty(pen1);
  PERFORM set_config('role', 'none', true);
  ASSERT (v->>'code') = 'FORBIDDEN', '1338: the customer must not acknowledge the merchant penalty, got '||v::text;
  PERFORM set_config('request.jwt.claim.sub', mo2::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_ack_merchant_penalty(pen1);
  ASSERT (v->>'code') = 'FORBIDDEN', '1338: another shop''s owner must not acknowledge this penalty, got '||v::text;
  v := public.merchant_object_merchant_penalty(pen1, 'not my shop');
  PERFORM set_config('role', 'none', true);
  ASSERT (v->>'code') = 'FORBIDDEN', '1338: another shop''s owner must not object to this penalty, got '||v::text;
  ASSERT (SELECT state FROM public.merchant_penalties WHERE id = pen1) = 'pending_ack',
    '1338: a refused caller moved the penalty state';
  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_earnings WHERE order_id = o1),
    '1338: a refused caller credited the captain';

  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_ack_merchant_penalty(pen1);
  PERFORM set_config('role', 'none', true);
  ASSERT COALESCE((v->>'ok')::boolean, false) AND (v->>'code') = 'EXECUTED',
    '1338: the owner acknowledgement must execute the penalty, got '||v::text;
  ASSERT (SELECT state FROM public.merchant_penalties WHERE id = pen1) = 'outstanding',
    '1338: an executed penalty must be outstanding (collectible), not still pending';
  ASSERT (SELECT acknowledged_by FROM public.merchant_penalties WHERE id = pen1) = mo,
    '1338: the acknowledgement must record who acknowledged';
  ASSERT (SELECT executed_at FROM public.merchant_penalties WHERE id = pen1) IS NOT NULL,
    '1338: an executed penalty must carry its execution stamp';
  SELECT amount INTO amt FROM public.driver_earnings
   WHERE order_id = o1 AND type = 'cancellation_compensation';
  ASSERT amt = 15, '1338: acknowledgement must credit the captain 15, got '||coalesce(amt::text,'null');
  SELECT count(*) INTO n FROM public.notifications
   WHERE user_id = du AND data->>'order_id' = o1::text AND (data->>'amount')::numeric = 15
     AND (data->>'state') = 'outstanding';
  ASSERT n = 1, '1338: the captain must be told his 15 landed, found '||n;

  -- a repeat acknowledgement is a no-op, not a second credit
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_ack_merchant_penalty(pen1);
  ASSERT COALESCE((v->>'ok')::boolean, false) AND (v->>'code') = 'ALREADY_EXECUTED',
    '1338: a repeat acknowledgement must answer ALREADY_EXECUTED, got '||v::text;
  v := public.merchant_object_merchant_penalty(pen1, 'too late');
  PERFORM set_config('role', 'none', true);
  ASSERT (v->>'code') = 'ALREADY_EXECUTED',
    '1338: an objection after execution must not reopen the penalty, got '||v::text;
  SELECT count(*) INTO n FROM public.driver_earnings WHERE order_id = o1;
  ASSERT n = 1, '1338: the captain must hold exactly one credit for the order, found '||n;
  ASSERT (SELECT state FROM public.merchant_penalties WHERE id = pen1) = 'outstanding',
    '1338: a repeat acknowledgement or late objection moved the executed state';

  -- ── 2c. objection: admin review, no money, no merchant shortcut back ──────
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_cancel_order_after_arrival(o11, 'captain never showed');
  PERFORM set_config('role', 'none', true);
  ASSERT COALESCE((v->>'penalised')::boolean, false), '1338: the objection case must carry the penalty';
  pen11 := (v->>'penalty_id')::uuid;
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_object_merchant_penalty(pen11, 'the captain was never at my shop');
  PERFORM set_config('role', 'none', true);
  ASSERT COALESCE((v->>'ok')::boolean, false) AND (v->>'code') = 'DISPUTED',
    '1338: the owner objection must open admin review, got '||v::text;
  ASSERT (SELECT state FROM public.merchant_penalties WHERE id = pen11) = 'disputed',
    '1338: an objected penalty must sit in disputed (admin review)';
  ASSERT (SELECT objected_at FROM public.merchant_penalties WHERE id = pen11) IS NOT NULL,
    '1338: the objection must be stamped';
  ASSERT (SELECT objection_note FROM public.merchant_penalties WHERE id = pen11) = 'the captain was never at my shop',
    '1338: the objection note must be recorded for the admin';
  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_earnings WHERE order_id = o11),
    '1338: an objected penalty credited the captain before any admin decision';
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_object_merchant_penalty(pen11, 'again');
  ASSERT COALESCE((v->>'ok')::boolean, false) AND (v->>'code') = 'ALREADY_DISPUTED',
    '1338: a repeat objection must be an idempotent ALREADY_DISPUTED, got '||v::text;
  v := public.merchant_ack_merchant_penalty(pen11);
  PERFORM set_config('role', 'none', true);
  ASSERT (v->>'code') = 'IN_ADMIN_REVIEW',
    '1338: once objected, the merchant cannot execute it himself - the admin decides, got '||v::text;
  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_earnings WHERE order_id = o11),
    '1338: an acknowledgement attempt during admin review credited the captain';
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role', 'authenticated', true);
  SELECT count(*) INTO n FROM public.captain_my_penalty_claims() c
   WHERE c.order_id = o11 AND c.state = 'disputed';
  PERFORM set_config('role', 'none', true);
  ASSERT n = 1, '1338: the captain must see his claim is under admin review, found '||n;

  -- ── 2d. a multi-shop owner sees every shop's penalties; another owner none ─
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_cancel_order_after_arrival(o12, 'second shop closed');
  PERFORM set_config('role', 'none', true);
  ASSERT COALESCE((v->>'penalised')::boolean, false), '1338: the second-shop cancel must carry the penalty';
  pen12 := (v->>'penalty_id')::uuid;
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role', 'authenticated', true);
  SELECT count(*) INTO n FROM public.merchant_my_penalties() p WHERE p.id IN (pen1, pen11, pen12);
  PERFORM set_config('role', 'none', true);
  ASSERT n = 3, '1338: a two-shop owner must see all three penalties, found '||n;
  PERFORM set_config('request.jwt.claim.sub', mo2::text, true);
  PERFORM set_config('role', 'authenticated', true);
  SELECT count(*) INTO n FROM public.merchant_my_penalties() p WHERE p.id IN (pen1, pen11, pen12);
  PERFORM set_config('role', 'none', true);
  ASSERT n = 0, '1338: another owner must see none of these penalties, found '||n;
  -- an unknown penalty id is named, not executed
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_ack_merchant_penalty(gen_random_uuid());
  PERFORM set_config('role', 'none', true);
  ASSERT (v->>'code') = 'NOT_FOUND', '1338: an unknown penalty id must be NOT_FOUND, got '||v::text;

  -- ── 3. the same cancel at 0.6 km: no penalty, and it still goes through ────
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_cancel_order_after_arrival(o2, 'changed my mind');
  PERFORM set_config('role', 'none', true);
  ASSERT COALESCE((v->>'ok')::boolean, false), '1338: a short-distance cancel must still be allowed, got '||v::text;
  ASSERT NOT COALESCE((v->>'penalised')::boolean, false), '1338: 0.6 km must not carry the penalty';
  ASSERT NOT EXISTS (SELECT 1 FROM public.merchant_penalties WHERE order_id = o2), '1338: a short-distance cancel wrote a penalty';
  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_earnings WHERE order_id = o2), '1338: a short-distance cancel paid the captain';

  -- ── 4. an unverified arrival carries no penalty even at 2.5 km ─────────────
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_cancel_order_after_arrival(o3, 'no arrival proof');
  PERFORM set_config('role', 'none', true);
  ASSERT COALESCE((v->>'ok')::boolean, false), '1338: the cancel must still work without arrival proof, got '||v::text;
  ASSERT NOT COALESCE((v->>'penalised')::boolean, false), '1338: an unverified arrival must not carry the penalty';

  -- ── 5. the customer's own cancel is closed once the captain arrived ────────
  PERFORM set_config('request.jwt.claim.sub', cu::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.cancel_order(o7, 'customer changes his mind');
  PERFORM set_config('role', 'none', true);
  ASSERT (v->>'code') = 'CAPTAIN_ARRIVED', '1338: the customer cancel must be refused after arrival, got '||v::text;
  ASSERT (SELECT status FROM public.orders WHERE id = o7) <> 'cancelled', '1338: the refused cancel closed the order';

  -- ── 6. door refusal, fee collected: the captain keeps it, the 7% is a debt ─
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.captain_report_customer_refused(o4, 'customer refused', true);
  PERFORM set_config('role', 'none', true);
  ASSERT COALESCE((v->>'ok')::boolean, false), '1338: the refusal must be accepted, got '||v::text;
  ASSERT (SELECT status FROM public.orders WHERE id = o4) = 'cancelled', '1338: the refused order did not close';
  -- 22.50 fee at 7% = 1.58 commission, so the captain's earning is 20.92
  SELECT amount INTO amt FROM public.driver_earnings
   WHERE order_id = o4 AND type = 'refusal_fee';
  ASSERT amt = 20.92, '1338: the captain earning must be the fee less commission, got '||coalesce(amt::text,'null');
  SELECT amount INTO amt FROM public.driver_commission_ledger
   WHERE order_id = o4 AND kind = 'commission';
  ASSERT amt = -1.58, '1338: the commission must be a wallet debt, got '||coalesce(amt::text,'null');
  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_earnings WHERE order_id = o4 AND type = 'cancellation_compensation'),
    '1338: a fee the captain collected must not also be paid by the platform';
  ASSERT NOT EXISTS (SELECT 1 FROM public.merchant_ledger WHERE order_id = o4),
    '1338: the merchant must take no share of a refusal fee';
  SELECT refusal_fee_collection INTO st FROM public.delivery_incidents WHERE order_id = o4;
  ASSERT st = 'collected', '1338: the incident must record that the fee was collected, got '||coalesce(st,'null');
  SELECT commission_amount INTO amt FROM public.platform_commissions
   WHERE reference_id = o4 AND reference_type = 'order_driver';
  ASSERT amt = 1.58, '1338: the platform commission row must record the 1.58, got '||coalesce(amt::text,'null');

  -- ── 6b. the commission source is 1352's single source, override included ──
  -- The fixture's commission_rules driver default is 7. A per-captain account
  -- override of 10 in commission_rules (keyed 'driver:<user id>', the key
  -- 1352's get_commission_rate reads first) must win, because settlement
  -- resolves through _resolve_commission_rate over that one table. Writing
  -- the override into the retired commission_rates table instead would
  -- change nothing and book 7 (earning 18.60 on a 20 fee, not 18.00) -
  -- which is exactly the failure this section caught when it still wrote
  -- there.
  INSERT INTO public.commission_rules(entity_type, entity_key, rate, currency, effective_from, is_active)
    VALUES ('account', 'driver:' || du::text, 10, 'EGP', CURRENT_DATE - 30, true);
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.captain_report_customer_refused(o9, 'customer refused', true);
  PERFORM set_config('role', 'none', true);
  ASSERT COALESCE((v->>'ok')::boolean, false), '1338: the override refusal must be accepted, got '||v::text;
  SELECT amount INTO amt FROM public.driver_earnings WHERE order_id = o9;
  ASSERT amt = 18, '1338: a 20 fee at the 10% per-captain override must earn 18, got '
    ||coalesce(amt::text,'null')||' (18.60 would mean the account override was not read)';
  SELECT commission_rate INTO amt FROM public.platform_commissions WHERE reference_id = o9;
  ASSERT amt = 10, '1338: the platform commission row must record the resolved 10% rate, got '
    ||coalesce(amt::text,'null');
  DELETE FROM public.commission_rules
   WHERE entity_type = 'account' AND entity_key = 'driver:' || du::text;

  -- ── 6c. no resolvable rate: fail loud, move nothing ───────────────────────
  -- _resolve_commission_rate raises COMMISSION_RATE_MISSING when no rule
  -- resolves (1352); the collected path must surface that, never book a
  -- zero or guessed commission. The fixture captain has no region (so no
  -- governorate rule can resolve) and the resolver passes no service
  -- category for a driver, so deactivating the account_type driver default
  -- - the override above already deleted - leaves nothing to resolve.
  UPDATE public.commission_rules SET is_active = false
   WHERE entity_type = 'account_type' AND entity_key = 'driver' AND is_active;
  v_err := NULL;
  BEGIN
    PERFORM set_config('request.jwt.claim.sub', du::text, true);
    PERFORM set_config('role', 'authenticated', true);
    v := public.captain_report_customer_refused(o10, 'customer refused', true);
    PERFORM set_config('role', 'none', true);
  EXCEPTION WHEN OTHERS THEN
    v_err := SQLERRM;
    PERFORM set_config('role', 'none', true);
  END;
  ASSERT v_err LIKE '%COMMISSION_RATE_MISSING%',
    '1338: a missing rate must fail loud by name, got '||coalesce(v_err,'no error at all');
  ASSERT (SELECT status FROM public.orders WHERE id = o10) = 'delivering',
    '1338: the rate-less refusal closed the order anyway';
  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_earnings WHERE order_id = o10),
    '1338: the rate-less refusal paid the captain';
  ASSERT NOT EXISTS (SELECT 1 FROM public.delivery_incidents WHERE order_id = o10),
    '1338: the rate-less refusal left an incident behind';
  -- restore the fixture's own driver default (setup deactivated every
  -- pre-existing account_type row, so the active one 6c switched off is
  -- the fixture row: rate 7 from CURRENT_DATE - 30)
  UPDATE public.commission_rules SET is_active = true
   WHERE entity_type = 'account_type' AND entity_key = 'driver'
     AND rate = 7 AND effective_from = CURRENT_DATE - 30;

  -- ── 7. door refusal, fee not collected: the platform guarantees the fee ────
  PERFORM set_config('role', 'authenticated', true);
  v := public.captain_report_customer_refused(o5, 'customer walked away', false);
  PERFORM set_config('role', 'none', true);
  ASSERT COALESCE((v->>'ok')::boolean, false), '1338: the unpaid refusal must be accepted, got '||v::text;
  SELECT amount INTO amt FROM public.driver_earnings
   WHERE order_id = o5 AND type = 'cancellation_compensation';
  ASSERT amt = 18, '1338: the guaranteed fee must be the order''s 18, got '||coalesce(amt::text,'null');
  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_commission_ledger WHERE order_id = o5),
    '1338: no commission may be charged on a fee the platform pays';
  ASSERT NOT EXISTS (SELECT 1 FROM public.platform_commissions WHERE reference_id = o5),
    '1338: no commission row may be written for a guaranteed fee';
  SELECT refusal_fee_collection INTO st FROM public.delivery_incidents WHERE order_id = o5;
  ASSERT st = 'not_collected', '1338: the incident must record that the fee was not collected, got '||coalesce(st,'null');

  -- ── 8. no fee on the order: refused, never a substituted number ────────────
  PERFORM set_config('role', 'authenticated', true);
  v := public.captain_report_customer_refused(o6, 'customer refused', true);
  PERFORM set_config('role', 'none', true);
  ASSERT (v->>'code') = 'DELIVERY_FEE_MISSING', '1338: a fee-less order must be refused, got '||v::text;
  ASSERT (SELECT status FROM public.orders WHERE id = o6) = 'delivering', '1338: the fee-less refusal closed the order anyway';
  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_earnings WHERE order_id = o6), '1338: the fee-less refusal paid something';

  -- ── 9. the 2-arg call closes the order and moves no money ─────────────────
  -- Every build in the tree calls this signature, so it has to keep working: the
  -- order closes and the incident is written. It cannot say whether the captain holds
  -- the fee in cash, so it records 'unrecorded' and pays nothing - not the fee, not a
  -- conditional amount, nothing. The fee is settled with him by hand off that row.
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.captain_report_customer_refused(o8, 'old build, customer refused');
  PERFORM set_config('role', 'none', true);
  ASSERT COALESCE((v->>'ok')::boolean, false), '1338: the 2-arg report must still work, got '||v::text;
  ASSERT (v->>'fee_collection') = 'unrecorded', '1338: the 2-arg report must say the fee collection is unrecorded, got '||coalesce(v->>'fee_collection','null');
  ASSERT (SELECT status FROM public.orders WHERE id = o8) = 'cancelled', '1338: the 2-arg refusal did not close the order';
  SELECT refusal_fee_collection INTO st FROM public.delivery_incidents WHERE order_id = o8;
  ASSERT st = 'unrecorded', '1338: the incident must carry the third state, got '||coalesce(st,'null');
  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_earnings WHERE order_id = o8),
    '1338: the 2-arg path must pay nothing at all';
  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_commission_ledger WHERE order_id = o8),
    '1338: the 2-arg path must not post a commission on money it did not pay';

  -- ── 9b. the fee-collection value cannot leave the refusal rows ─────────────
  -- The column has no default: a default would stamp every incident that is not a
  -- refusal with a value that means nothing for it, and a value that means nothing for
  -- most rows is read later as an assertion about them. The counter-case is the half
  -- that matters - a row that is not a refusal must be able to exist with no value, and
  -- a row that carries a value must not be able to stop being a refusal.
  INSERT INTO public.delivery_incidents (ride_id, reporter_user_id, reporter_role, kind, status)
    SELECT i.ride_id, i.reporter_user_id, i.reporter_role, 'not_a_refusal', 'open'
      FROM public.delivery_incidents i WHERE i.order_id = o4;
  -- The row has to exist before its NULL means anything: an insert that matched no
  -- source row would leave the assertion below reading nothing and passing.
  ASSERT EXISTS (SELECT 1 FROM public.delivery_incidents WHERE kind = 'not_a_refusal'),
    '1338: the non-refusal incident fixture did not land, so the NULL below would prove nothing';
  ASSERT (SELECT refusal_fee_collection FROM public.delivery_incidents WHERE kind = 'not_a_refusal') IS NULL,
    '1338: an incident that is not a refusal must carry no fee-collection value';
  BEGIN
    UPDATE public.delivery_incidents SET kind = 'not_a_refusal' WHERE order_id = o4;
    ASSERT false, '1338: a row carrying a fee-collection value was allowed to stop being a refusal';
  EXCEPTION WHEN check_violation THEN
    NULL;
  END;
  ASSERT (SELECT kind FROM public.delivery_incidents WHERE order_id = o4) = 'customer_refused',
    '1338: the refused row lost its kind';

  -- ── 10. the arrival stamp itself ──────────────────────────────────────────
  -- Every ride in this fixture shares one created_at: the whole test is a single
  -- transaction, so now() is one value for all of them. A pick like "the newest
  -- arrived ride for this captain" is therefore an arbitrary row among identical
  -- timestamps, and an assertion built on it passes or fails on the order the
  -- planner returns. Each case below keeps the id its insert returned and reads
  -- that row, and calls the function with that id.
  -- a fresh fix 1.4 km away is recorded and not verified
  INSERT INTO public.rides(id, rider_id, merchant_id, order_id, service_type, ride_type, status,
                           pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude,
                           driver_id, accepted_at)
    VALUES (r9, cu, m1, NULL, 'courier', 'motorcycle', 'matched',
            30.00000000, 31.00000000, 30.05000000, 31.05000000, dr, now());
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.driver_arrive(r9, dr);
  PERFORM set_config('role', 'none', true);
  ASSERT COALESCE((v->>'success')::boolean, false), '1338: arrival must not be refused for a distance, got '||v::text;
  ASSERT NOT COALESCE((v->>'arrival_verified')::boolean, false), '1338: 1.4 km from the shop must not verify';
  SELECT arrival_distance_m INTO amt FROM public.rides WHERE id = r9;
  ASSERT amt IS NOT NULL AND amt > 1000, '1338: the arrival distance must be recorded, got '||coalesce(amt::text,'null');

  -- a stale fix records nothing and verifies nothing
  UPDATE public.drivers SET current_latitude = 30.00000000, current_longitude = 31.00000000,
                            location_updated_at = now() - interval '1 hour'
   WHERE id = dr;
  INSERT INTO public.rides(id, rider_id, merchant_id, order_id, service_type, ride_type, status,
                           pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude,
                           driver_id, accepted_at)
    VALUES (r10, cu, m1, NULL, 'courier', 'motorcycle', 'matched',
            30.00000000, 31.00000000, 30.05000000, 31.05000000, dr, now());
  PERFORM set_config('role', 'authenticated', true);
  v := public.driver_arrive(r10, dr);
  PERFORM set_config('role', 'none', true);
  ASSERT COALESCE((v->>'success')::boolean, false), '1338: a stale fix must not block arrival, got '||v::text;
  ASSERT NOT COALESCE((v->>'arrival_verified')::boolean, false), '1338: a stale fix must not verify';
  SELECT arrival_distance_m INTO amt FROM public.rides WHERE id = r10;
  ASSERT amt IS NULL, '1338: a stale fix must record no distance, got '||coalesce(amt::text,'null');

  -- ── 11. the rollback's target is the body the chain leaves, not the first writer ──
  -- The rollback removes 1338's insert and must land on 217 + 706 + 1175 for
  -- accept_ride_request and 503 + 652 + 655 for cancel_order. Restoring 217's or
  -- 503's own body instead would delete 706's same-merchant multi-order gate,
  -- 1175's _driver_accept_state gate, 652's region threading and 655's
  -- admin_has_row_permission - a security downgrade delivered by the undo path,
  -- which is exactly what the rollback did before it was corrected. Each block
  -- below performs the reversal the rollback performs and asserts where it lands.
  v_def := pg_get_functiondef('public.accept_ride_request(uuid,uuid)'::regprocedure);
  -- The marker is searched WITH its two leading spaces. Without them the extracted
  -- block is two characters short of what 1338 spliced, the removal leaves those two
  -- spaces behind, and the body lands on 4582 instead of the 4580 the forward file pins
  -- as the pre-image. That is exactly what this assertion caught on its first CI run:
  -- "removing the insert left accept_ride_request as .../4582, not the chain-left body
  -- a6b3b59f/4580". The rollback was never wrong - it reverses with the constant it
  -- wrote, spaces included - this proof was.
  ins := substring(v_def from position('  /* 1338 A:' in v_def)
                       for position('  UPDATE ride_requests SET status = ''accepted'', responded_at = NOW()' in v_def)
                         - position('  /* 1338 A:' in v_def));
  ASSERT length(ins) > 0, '1338: the accept_ride_request insert was not found, so this proof cannot run';
  EXECUTE replace(v_def, ins || '  UPDATE ride_requests SET status = ''accepted'', responded_at = NOW()',
                        '  UPDATE ride_requests SET status = ''accepted'', responded_at = NOW()');
  SELECT md5(prosrc), length(prosrc) INTO vmd5, vlen
    FROM pg_proc WHERE oid = 'public.accept_ride_request(uuid,uuid)'::regprocedure;
  ASSERT vmd5 = 'a6b3b59feda18c684d1e26b8b80d1e23' AND vlen = 4580,
    '1338: removing the insert left accept_ride_request as '||vmd5||'/'||vlen||
    ', not the chain-left body a6b3b59f/4580 - a rollback on this body would delete 706 and 1175';

  v_def := pg_get_functiondef('public.cancel_order(uuid,text)'::regprocedure);
  ins := $t$
    /* 1338 C */
    -- The rides are locked before arrival is read: driver_arrive takes the
    -- ride row FOR UPDATE, so locking here serialises this cancel against an
    -- arrival in flight. A plain EXISTS read 'matched', the arrival then
    -- committed, and the finalizer cancelled a ride that had arrived - with a
    -- refund - because nothing made the two wait for each other.
    perform 1 from public.rides r
     where r.order_id = v_order.id
     for update;
    if exists (select 1 from public.rides r
                where r.order_id = v_order.id
                  and r.arrived_at is not null
                  and r.status in ('arrived', 'inTrip')) then
      return jsonb_build_object('ok', false, 'code', 'CAPTAIN_ARRIVED', 'status', v_order.status);
    end if;
$t$;
  ASSERT position(ins in v_def) > 0, '1338: the cancel_order insert was not found, so this proof cannot run';
  EXECUTE replace(v_def, ins, '');
  SELECT md5(prosrc), length(prosrc) INTO vmd5, vlen
    FROM pg_proc WHERE oid = 'public.cancel_order(uuid,text)'::regprocedure;
  ASSERT vmd5 = 'b4e561ad9eb7b66bd6f9fabbaa81b6e0' AND vlen = 4490,
    '1338: removing the insert left cancel_order as '||vmd5||'/'||vlen||
    ', not the chain-left body b4e561ad/4490 - a rollback on this body would revert 652 and 655';

  PERFORM set_config('role', 'none', true);
  RAISE NOTICE '1338 test: all assertions passed';
END $$;

ROLLBACK;
