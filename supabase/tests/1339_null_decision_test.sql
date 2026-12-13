-- 1339 (code-review HOLD H1 on #1899): a NULL admin decision must not
-- terminally reject the claim.
--
-- `IF p_decision NOT IN ('accept','reject')` is NULL for a NULL decision,
-- so the INVALID_DECISION guard was bypassed; `p_decision = 'accept'` was
-- also NULL, so execution fell through to the reject UPDATE, sent rejection
-- notifications and returned REJECTED. A later valid accept then answered
-- ALREADY_DECIDED - the captain's claim destroyed by a malformed call, with
-- no undo. The guard now names NULL explicitly.
--
-- Proves: a NULL decision answers INVALID_DECISION, the row stays disputed
-- with no decider recorded and no money moved, and a later valid accept
-- still executes exactly once.
--
-- Fixtures roll back.
BEGIN;

DO $$
DECLARE
  mo uuid := gen_random_uuid();  -- merchant owner
  du uuid := gen_random_uuid();  -- captain's user
  cu uuid := gen_random_uuid();  -- customer
  au uuid := gen_random_uuid();  -- admin, by the owner role
  dr uuid := gen_random_uuid();  -- captain
  m1 uuid := gen_random_uuid();
  o1 uuid := gen_random_uuid();
  r1 uuid := gen_random_uuid();
  p1 uuid := gen_random_uuid();  -- disputed penalty
  v jsonb; amt numeric; n integer;
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[mo,du,cu,au]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid', 'customer', '1339 null-decision fixture',
           '+2010931'||lpad((row_number() over ())::text,5,'0')
      FROM unnest(ARRAY[mo,du,cu,au]) x ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'owner', user_type = 'owner', verification_status = 'approved'
   WHERE id = au;
  INSERT INTO public.merchants(id, owner_user_id, name, status, is_open, delivery_fee, min_order,
                               latitude, longitude)
    VALUES (m1, mo, '1339 null-decision shop', 'active', true, 20, 20, 30.00000000, 31.00000000);
  INSERT INTO public.drivers(id, user_id, full_name, status, is_verified, is_active,
                             accepts_deliveries, service_types, max_delivery_distance_km,
                             max_weight_kg, current_latitude, current_longitude, location_updated_at)
    VALUES (dr, du, '1339 null-decision captain', 'approved', true, true, true, ARRAY['parcel']::text[],
            15, 20, 30.01000000, 31.01000000, now());
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status,
                            payment_status, payment_method, subtotal, delivery_fee, total_amount)
    VALUES (o1, cu, m1, '1339 null-decision shop', dr, 'cancelled', 'pending', 'cash', 100, 20, 120);
  INSERT INTO public.rides(id, rider_id, merchant_id, order_id, service_type, ride_type, status,
                           pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude,
                           driver_id, arrived_at, arrival_location_verified, arrival_distance_m,
                           accepted_distance_km)
    VALUES (r1, cu, m1, o1, 'food_delivery', 'motorcycle', 'arrived',
            30.00000000, 31.00000000, 30.05000000, 31.05000000, dr, now(), true, 42.0, 1.400);
  INSERT INTO public.merchant_penalties(id, merchant_id, order_id, ride_id, driver_id, kind, amount,
                                        captain_share, platform_share, reason, state,
                                        objected_at, objection_note)
    VALUES (p1, m1, o1, r1, dr, 'cancel_after_captain_arrival', 20, 15, 5,
            '1339 null-decision fixture', 'disputed', now(), 'captain never arrived');

  -- ── the NULL decision is refused by name, and the claim survives ──────────
  PERFORM set_config('request.jwt.claim.sub', au::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_decide_merchant_penalty(p1, NULL::text, 'malformed call');
  PERFORM set_config('role', 'none', true);
  ASSERT (v->>'code') = 'INVALID_DECISION',
    '1339 H1: a NULL decision must answer INVALID_DECISION, got '||v::text;
  ASSERT (SELECT state FROM public.merchant_penalties WHERE id = p1) = 'disputed',
    '1339 H1: a NULL decision moved the penalty out of disputed';
  ASSERT (SELECT decided_by FROM public.merchant_penalties WHERE id = p1) IS NULL,
    '1339 H1: a NULL decision recorded a decider';
  ASSERT (SELECT decided_at FROM public.merchant_penalties WHERE id = p1) IS NULL,
    '1339 H1: a NULL decision recorded a decision time';
  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_earnings WHERE order_id = o1),
    '1339 H1: a NULL decision credited the captain';
  ASSERT EXISTS (SELECT 1 FROM public.merchant_penalties_pending_review WHERE id = p1),
    '1339 H1: the claim must still sit in the admin review queue';

  -- ── a later valid accept still executes, exactly once ────────────────────
  PERFORM set_config('request.jwt.claim.sub', au::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_decide_merchant_penalty(p1, 'accept', 'arrival evidence checks out');
  ASSERT COALESCE((v->>'ok')::boolean, false) AND (v->>'code') = 'EXECUTED',
    '1339 H1: a valid accept after the NULL call must execute, got '||v::text;
  v := public.admin_decide_merchant_penalty(p1, 'accept', 'again');
  PERFORM set_config('role', 'none', true);
  ASSERT COALESCE((v->>'ok')::boolean, false) AND (v->>'code') = 'ALREADY_EXECUTED',
    '1339 H1: a repeat accept must answer ALREADY_EXECUTED, got '||v::text;
  SELECT amount INTO amt FROM public.driver_earnings
   WHERE order_id = o1 AND type = 'cancellation_compensation';
  ASSERT amt = 15, '1339 H1: the accept must credit the captain 15, got '||coalesce(amt::text,'null');
  SELECT count(*) INTO n FROM public.driver_earnings WHERE order_id = o1;
  ASSERT n = 1, '1339 H1: the captain must hold exactly one credit, found '||n;
  ASSERT (SELECT state FROM public.merchant_penalties WHERE id = p1) = 'outstanding',
    '1339 H1: the accepted penalty must be outstanding';

  PERFORM set_config('role', 'none', true);
  RAISE NOTICE '1339 H1 null-decision test: all assertions passed';
END $$;

ROLLBACK;
