-- 1386: the captain's door-refusal fee says whether it was paid or is held.
--
-- Proves the four conditions the #1942 verdicts set for the server answer
-- (security GO 7709982029): (1) held arrives as captain_fee_held: true, the
-- exact key with a JSON boolean value; (2) whenever the fee is not posted
-- to the captain's ledger held is true, and the neither-flag answer is
-- sent only where no fee disposition exists or the fee was actually
-- posted; (3) the held answer keeps the recorded semantics (ok true, code
-- OK, order closed, incident written); (4) paid and held are mutually
-- exclusive in every answer this file can produce.
--
-- Cases, in order: the 2-arg report every build calls answers held and
-- posts nothing; the 3-arg collected report answers paid beside its
-- refusal_fee earning; the 3-arg not-collected report answers paid beside
-- its cancellation_compensation earning; a repeat tap after a 2-arg
-- report still answers held (the first report's incident is unrecorded);
-- a repeat tap after a 3-arg report answers paid; a 3-arg repeat of a
-- 2-arg first report answers held and posts nothing on the repeat; the
-- refusal answers that record nothing (DELIVERY_PROVEN,
-- DELIVERY_FEE_MISSING, FORBIDDEN) carry neither key.
--
-- Negative controls, so the assertions are proved able to fail: the
-- pre-1386 answer shape (1338's 2-arg OK keys, built here as a literal)
-- carries neither key and fails the held predicate the live answer
-- passes, and a synthetic both-true answer fails the mutual-exclusivity
-- predicate every live answer passes. Against the pre-1386 bodies the
-- held/paid assertions below read absent keys and fail; that is the red
-- this file exists to turn green.
--
-- Fixtures roll back.
BEGIN;

DO $$
DECLARE
  mo uuid := gen_random_uuid();  -- merchant owner
  du uuid := gen_random_uuid();  -- captain's user
  cu uuid := gen_random_uuid();  -- customer
  dr uuid := gen_random_uuid();  -- captain
  m1 uuid := gen_random_uuid();
  o_held uuid := gen_random_uuid();   -- 2-arg report: held
  o_paid_c uuid := gen_random_uuid(); -- 3-arg, fee collected: paid
  o_paid_n uuid := gen_random_uuid(); -- 3-arg, fee not collected: paid
  o_cross uuid := gen_random_uuid();  -- 2-arg first, 3-arg repeat: held
  o_proven uuid := gen_random_uuid(); -- delivery proven: neither key
  o_nofee uuid := gen_random_uuid();  -- no fee on the order: neither key
  r_held uuid := gen_random_uuid();
  r_paid_c uuid := gen_random_uuid();
  r_paid_n uuid := gen_random_uuid();
  r_cross uuid := gen_random_uuid();
  r_proven uuid := gen_random_uuid();
  r_nofee uuid := gen_random_uuid();
  v jsonb; v_old jsonb; v_both jsonb; amt numeric; st text;
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[mo,du,cu]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid', 'customer', '1386 fixture',
           '+2010928'||lpad((row_number() over ())::text,5,'0')
      FROM unnest(ARRAY[mo,du,cu]) x ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, status, is_open, delivery_fee, min_order,
                               latitude, longitude)
    VALUES (m1, mo, '1386 shop', 'active', true, 20, 20, 30.00000000, 31.00000000);
  INSERT INTO public.drivers(id, user_id, full_name, status, is_verified, is_active,
                             accepts_deliveries, service_types, max_delivery_distance_km,
                             max_weight_kg, current_latitude, current_longitude, location_updated_at)
    VALUES (dr, du, '1386 captain', 'approved', true, true, true, ARRAY['parcel']::text[],
            15, 20, 30.01000000, 31.01000000, now());

  -- own commission rules, whatever the database already holds (rolled back with the rest)
  UPDATE public.commission_rules SET is_active = false
   WHERE entity_type = 'account_type' AND entity_key IN ('merchant','driver');
  INSERT INTO public.commission_rules(entity_type, entity_key, rate, currency, effective_from, is_active)
    VALUES ('account_type','merchant',3,'EGP',CURRENT_DATE - 30,true),
           ('account_type','driver',7,'EGP',CURRENT_DATE - 30,true);

  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status,
                            payment_status, payment_method, subtotal, delivery_fee, total_amount)
    VALUES (o_held,   cu, m1, '1386 shop', dr, 'delivering', 'pending', 'cash', 100, 15, 115),
           (o_paid_c, cu, m1, '1386 shop', dr, 'delivering', 'pending', 'cash', 100, 20, 120),
           (o_paid_n, cu, m1, '1386 shop', dr, 'delivering', 'pending', 'cash', 100, 18, 118),
           (o_cross,  cu, m1, '1386 shop', dr, 'delivering', 'pending', 'cash', 100, 15, 115),
           (o_proven, cu, m1, '1386 shop', dr, 'delivering', 'pending', 'cash', 100, 15, 115),
           (o_nofee,  cu, m1, '1386 shop', dr, 'delivering', 'pending', 'cash', 100, 0, 100);

  INSERT INTO public.rides(id, rider_id, merchant_id, order_id, service_type, ride_type, status,
                           pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude,
                           driver_id, arrived_at, arrival_location_verified, arrival_distance_m,
                           accepted_distance_km)
    VALUES (r_held,   cu, m1, o_held,   'food_delivery', 'motorcycle', 'inTrip',
            30.00000000, 31.00000000, 30.05000000, 31.05000000, dr, now(), true, 40.0, 1.200),
           (r_paid_c, cu, m1, o_paid_c, 'food_delivery', 'motorcycle', 'inTrip',
            30.00000000, 31.00000000, 30.05000000, 31.05000000, dr, now(), true, 40.0, 1.200),
           (r_paid_n, cu, m1, o_paid_n, 'food_delivery', 'motorcycle', 'inTrip',
            30.00000000, 31.00000000, 30.05000000, 31.05000000, dr, now(), true, 40.0, 1.200),
           (r_cross,  cu, m1, o_cross,  'food_delivery', 'motorcycle', 'inTrip',
            30.00000000, 31.00000000, 30.05000000, 31.05000000, dr, now(), true, 40.0, 1.200),
           (r_proven, cu, m1, o_proven, 'food_delivery', 'motorcycle', 'inTrip',
            30.00000000, 31.00000000, 30.05000000, 31.05000000, dr, now(), true, 40.0, 1.200),
           (r_nofee,  cu, m1, o_nofee,  'food_delivery', 'motorcycle', 'inTrip',
            30.00000000, 31.00000000, 30.05000000, 31.05000000, dr, now(), true, 40.0, 1.200);

  INSERT INTO public.delivery_handoff_challenges(ride_id, stage, code, verified_at)
    VALUES (r_proven, 'dropoff', '4242', now())
    ON CONFLICT (ride_id, stage) DO UPDATE
      SET code = EXCLUDED.code, verified_at = EXCLUDED.verified_at;

  -- ── 0. negative controls: the predicates below can fail ─────────────────
  -- The pre-1386 2-arg OK answer, key for key as 1338 wrote it. It carries
  -- neither flag key, so the held predicate used in section 1 is false on
  -- it: an answer shaped like this is the red the live assertions catch.
  v_old := jsonb_build_object(
    'ok', true, 'code', 'OK', 'status', 'cancelled',
    'incident_id', gen_random_uuid(), 'fee_collected', false,
    'refunded', 0, 'delivery_fee_kept', 0, 'captain_compensation', 0,
    'fee_collection', 'unrecorded', 'driver_id', dr);
  ASSERT NOT (v_old ? 'captain_fee_held') AND NOT (v_old ? 'captain_fee_paid'),
    '1386: the pre-1386 answer shape must carry neither flag key';
  ASSERT NOT coalesce(jsonb_typeof(v_old->'captain_fee_held') = 'boolean'
              AND (v_old->'captain_fee_held') = 'true'::jsonb, false),
    '1386: the held predicate must be false on the pre-1386 answer shape';
  -- A both-true answer fails the exclusivity predicate every live answer passes.
  v_both := jsonb_build_object('captain_fee_paid', true, 'captain_fee_held', true);
  ASSERT (coalesce((v_both->>'captain_fee_paid')::boolean, false)
          AND coalesce((v_both->>'captain_fee_held')::boolean, false)),
    '1386: the exclusivity predicate must see a both-true answer as both-true';

  -- ── 1. the 2-arg report: recorded, unpaid, held ─────────────────────────
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.captain_report_customer_refused(o_held, 'customer refused');
  PERFORM set_config('role', 'none', true);
  ASSERT COALESCE((v->>'ok')::boolean, false) AND (v->>'code') = 'OK',
    '1386: the held answer must keep the recorded semantics, got '||v::text;
  ASSERT jsonb_typeof(v->'captain_fee_held') = 'boolean'
     AND (v->'captain_fee_held') = 'true'::jsonb,
    '1386: the 2-arg answer must send captain_fee_held as JSON boolean true, got '||v::text;
  ASSERT jsonb_typeof(v->'captain_fee_paid') = 'boolean'
     AND (v->'captain_fee_paid') = 'false'::jsonb,
    '1386: the 2-arg answer must send captain_fee_paid as JSON boolean false, got '||v::text;
  ASSERT NOT (coalesce((v->>'captain_fee_paid')::boolean, false)
              AND coalesce((v->>'captain_fee_held')::boolean, false)),
    '1386: paid and held must be mutually exclusive, got '||v::text;
  ASSERT (v->>'fee_collection') = 'unrecorded'
     AND (SELECT status FROM public.orders WHERE id = o_held) = 'cancelled',
    '1386: the held report must still close the order as unrecorded, got '||v::text;
  SELECT refusal_fee_collection INTO st FROM public.delivery_incidents WHERE order_id = o_held;
  ASSERT st = 'unrecorded', '1386: the held incident must be unrecorded, got '||coalesce(st,'null');
  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_earnings WHERE order_id = o_held),
    '1386: held must mean nothing was posted to the captain';

  -- ── 1b. a repeat tap after the 2-arg report still answers held ──────────
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.captain_report_customer_refused(o_held, 'customer refused');
  PERFORM set_config('role', 'none', true);
  ASSERT (v->>'code') = 'ALREADY_REPORTED',
    '1386: the repeat tap must answer ALREADY_REPORTED, got '||v::text;
  ASSERT (v->'captain_fee_held') = 'true'::jsonb AND (v->'captain_fee_paid') = 'false'::jsonb,
    '1386: a repeat of an unrecorded report must still answer held, got '||v::text;
  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_earnings WHERE order_id = o_held),
    '1386: the repeat tap must post nothing';

  -- ── 2. the 3-arg collected report: paid, beside its earning ─────────────
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.captain_report_customer_refused(o_paid_c, 'customer refused', true);
  PERFORM set_config('role', 'none', true);
  ASSERT COALESCE((v->>'ok')::boolean, false) AND (v->>'code') = 'OK',
    '1386: the collected report must be accepted, got '||v::text;
  ASSERT jsonb_typeof(v->'captain_fee_paid') = 'boolean'
     AND (v->'captain_fee_paid') = 'true'::jsonb
     AND (v->'captain_fee_held') = 'false'::jsonb,
    '1386: the collected answer must send paid true and held false as JSON booleans, got '||v::text;
  ASSERT NOT (coalesce((v->>'captain_fee_paid')::boolean, false)
              AND coalesce((v->>'captain_fee_held')::boolean, false)),
    '1386: paid and held must be mutually exclusive, got '||v::text;
  SELECT amount INTO amt FROM public.driver_earnings
   WHERE order_id = o_paid_c AND type = 'refusal_fee';
  ASSERT amt = 18.60,
    '1386: paid must stand beside the posted earning (20 less 7%), got '||coalesce(amt::text,'null');

  -- ── 2b. a repeat tap after the 3-arg report answers paid ────────────────
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.captain_report_customer_refused(o_paid_c, 'customer refused', true);
  PERFORM set_config('role', 'none', true);
  ASSERT (v->>'code') = 'ALREADY_REPORTED'
     AND (v->'captain_fee_paid') = 'true'::jsonb AND (v->'captain_fee_held') = 'false'::jsonb,
    '1386: a repeat of a collected report must answer paid, got '||v::text;
  ASSERT (SELECT count(*) FROM public.driver_earnings WHERE order_id = o_paid_c) = 1,
    '1386: the repeat tap must not post a second earning';

  -- ── 3. the 3-arg not-collected report: paid, platform-borne ─────────────
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.captain_report_customer_refused(o_paid_n, 'customer walked away', false);
  PERFORM set_config('role', 'none', true);
  ASSERT COALESCE((v->>'ok')::boolean, false)
     AND (v->'captain_fee_paid') = 'true'::jsonb AND (v->'captain_fee_held') = 'false'::jsonb,
    '1386: the guaranteed-fee answer must send paid true and held false, got '||v::text;
  SELECT amount INTO amt FROM public.driver_earnings
   WHERE order_id = o_paid_n AND type = 'cancellation_compensation';
  ASSERT amt = 18,
    '1386: paid must stand beside the platform-borne earning, got '||coalesce(amt::text,'null');

  -- ── 4. cross-signature repeat: 2-arg first, 3-arg repeat stays held ─────
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.captain_report_customer_refused(o_cross, 'customer refused');
  PERFORM set_config('role', 'none', true);
  ASSERT (v->'captain_fee_held') = 'true'::jsonb,
    '1386: the cross-signature first report must answer held, got '||v::text;
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.captain_report_customer_refused(o_cross, 'customer refused', false);
  PERFORM set_config('role', 'none', true);
  ASSERT (v->>'code') = 'ALREADY_REPORTED'
     AND (v->'captain_fee_held') = 'true'::jsonb AND (v->'captain_fee_paid') = 'false'::jsonb,
    '1386: a 3-arg repeat of an unrecorded report must still answer held, got '||v::text;
  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_earnings WHERE order_id = o_cross),
    '1386: the cross-signature repeat must post nothing';

  -- ── 5. answers that record nothing carry neither key ────────────────────
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.captain_report_customer_refused(o_proven, 'customer refused');
  PERFORM set_config('role', 'none', true);
  ASSERT (v->>'code') = 'DELIVERY_PROVEN'
     AND NOT (v ? 'captain_fee_paid') AND NOT (v ? 'captain_fee_held'),
    '1386: DELIVERY_PROVEN must carry neither flag key, got '||v::text;
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.captain_report_customer_refused(o_nofee, 'customer refused', true);
  PERFORM set_config('role', 'none', true);
  ASSERT (v->>'code') = 'DELIVERY_FEE_MISSING'
     AND NOT (v ? 'captain_fee_paid') AND NOT (v ? 'captain_fee_held'),
    '1386: DELIVERY_FEE_MISSING must carry neither flag key, got '||v::text;
  PERFORM set_config('request.jwt.claim.sub', cu::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.captain_report_customer_refused(o_nofee, 'customer tries it');
  PERFORM set_config('role', 'none', true);
  ASSERT (v->>'code') = 'FORBIDDEN'
     AND NOT (v ? 'captain_fee_paid') AND NOT (v ? 'captain_fee_held'),
    '1386: FORBIDDEN must carry neither flag key, got '||v::text;

  PERFORM set_config('role', 'none', true);
  RAISE NOTICE '1386 test: all assertions passed';
END $$;

ROLLBACK;
