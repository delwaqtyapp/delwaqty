-- 1338 (code-review HOLD H5 on #1899): the paid party cannot acknowledge his
-- own claim.
--
-- The founder flow (2026-12-12 11:26) exists because the arrival evidence is
-- the captain's own submitted position, so the merchant's acknowledgement is
-- the independent check that executes the penalty. merchant_ack authorised
-- on shop ownership only, so when the shop owner and the captain are the
-- same auth user, the paid party acknowledged his own claim and was
-- credited - the conflict the decision exists to break, returning through
-- the ack door. The ack now refuses the penalty's own driver, and that
-- case's route is the one the decision names: objection to admin review.
--
-- Proves: owner == driver cannot acknowledge (refused, still pending, no
-- credit); his objection still opens admin review; an admin accept after
-- the objection executes exactly once; and a later self-acknowledgement
-- attempt still moves nothing.
--
-- Fixtures roll back.
BEGIN;

DO $$
DECLARE
  sd uuid := gen_random_uuid();  -- shop owner AND captain (same auth user)
  cu uuid := gen_random_uuid();  -- customer
  au uuid := gen_random_uuid();  -- admin, by the owner role
  dr uuid := gen_random_uuid();  -- captain row whose user is sd
  m1 uuid := gen_random_uuid();  -- sd's shop
  o1 uuid := gen_random_uuid();
  r1 uuid := gen_random_uuid();
  pen uuid;
  v jsonb; n integer; amt numeric;
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[sd,cu,au]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid', 'customer', '1338 self-ack fixture',
           '+2010930'||lpad((row_number() over ())::text,5,'0')
      FROM unnest(ARRAY[sd,cu,au]) x ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'owner', user_type = 'owner', verification_status = 'approved'
   WHERE id = au;
  INSERT INTO public.merchants(id, owner_user_id, name, status, is_open, delivery_fee, min_order,
                               latitude, longitude)
    VALUES (m1, sd, '1338 self-ack shop', 'active', true, 20, 20, 30.00000000, 31.00000000);
  INSERT INTO public.drivers(id, user_id, full_name, status, is_verified, is_active,
                             accepts_deliveries, service_types, max_delivery_distance_km,
                             max_weight_kg, current_latitude, current_longitude, location_updated_at)
    VALUES (dr, sd, '1338 self-ack captain', 'approved', true, true, true, ARRAY['parcel']::text[],
            15, 20, 30.01000000, 31.01000000, now());
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status,
                            payment_status, payment_method, subtotal, delivery_fee, total_amount)
    VALUES (o1, cu, m1, '1338 self-ack shop', dr, 'ready', 'pending', 'cash', 100, 20, 120);
  INSERT INTO public.rides(id, rider_id, merchant_id, order_id, service_type, ride_type, status,
                           pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude,
                           driver_id, arrived_at, arrival_location_verified, arrival_distance_m,
                           accepted_distance_km)
    VALUES (r1, cu, m1, o1, 'food_delivery', 'motorcycle', 'arrived',
            30.00000000, 31.00000000, 30.05000000, 31.05000000, dr, now(), true, 42.0, 1.400);

  -- the penalty is born pending, as for any merchant
  PERFORM set_config('request.jwt.claim.sub', sd::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_cancel_order_after_arrival(o1, 'owner-captain cancels');
  PERFORM set_config('role', 'none', true);
  ASSERT COALESCE((v->>'penalised')::boolean, false),
    '1338 H5: the fixture cancel must carry the penalty, got '||v::text;
  pen := (v->>'penalty_id')::uuid;
  ASSERT pen IS NOT NULL, '1338 H5: the cancel must name the penalty';
  ASSERT (SELECT state FROM public.merchant_penalties WHERE id = pen) = 'pending_ack',
    '1338 H5: the penalty must start pending_ack';

  -- ── the self-acknowledgement is refused, and nothing moves ────────────────
  PERFORM set_config('request.jwt.claim.sub', sd::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_ack_merchant_penalty(pen);
  PERFORM set_config('role', 'none', true);
  ASSERT (v->>'code') = 'SELF_ACK_FORBIDDEN',
    '1338 H5: the penalty''s own driver must not acknowledge his claim, got '||v::text;
  ASSERT (SELECT state FROM public.merchant_penalties WHERE id = pen) = 'pending_ack',
    '1338 H5: a refused self-acknowledgement moved the penalty state';
  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_earnings WHERE order_id = o1),
    '1338 H5: a refused self-acknowledgement credited the captain';

  -- ── the route left open is the decision's: objection to admin review ─────
  PERFORM set_config('request.jwt.claim.sub', sd::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_object_merchant_penalty(pen, 'I am both sides; admin must decide');
  ASSERT COALESCE((v->>'ok')::boolean, false) AND (v->>'code') = 'DISPUTED',
    '1338 H5: the owner-driver objection must still open admin review, got '||v::text;
  v := public.merchant_ack_merchant_penalty(pen);
  PERFORM set_config('role', 'none', true);
  ASSERT (v->>'code') = 'SELF_ACK_FORBIDDEN',
    '1338 H5: the self-acknowledgement must stay refused during review, got '||v::text;
  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_earnings WHERE order_id = o1),
    '1338 H5: an acknowledgement attempt during review credited the captain';

  -- ── the admin accept executes exactly once ────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', au::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_decide_merchant_penalty(pen, 'accept', 'evidence checked by admin');
  ASSERT COALESCE((v->>'ok')::boolean, false) AND (v->>'code') = 'EXECUTED',
    '1338 H5: an admin accept after the objection must execute, got '||v::text;
  v := public.admin_decide_merchant_penalty(pen, 'accept', 'again');
  ASSERT COALESCE((v->>'ok')::boolean, false) AND (v->>'code') = 'ALREADY_EXECUTED',
    '1338 H5: a repeat accept must answer ALREADY_EXECUTED, got '||v::text;
  PERFORM set_config('request.jwt.claim.sub', sd::text, true);
  v := public.merchant_ack_merchant_penalty(pen);
  PERFORM set_config('role', 'none', true);
  ASSERT (v->>'code') = 'SELF_ACK_FORBIDDEN',
    '1338 H5: a late self-acknowledgement must stay refused, got '||v::text;
  SELECT amount INTO amt FROM public.driver_earnings
   WHERE order_id = o1 AND type = 'cancellation_compensation';
  ASSERT amt = 15, '1338 H5: the admin accept must credit the captain 15, got '||coalesce(amt::text,'null');
  SELECT count(*) INTO n FROM public.driver_earnings WHERE order_id = o1;
  ASSERT n = 1, '1338 H5: the captain must hold exactly one credit, found '||n;
  ASSERT (SELECT state FROM public.merchant_penalties WHERE id = pen) = 'outstanding',
    '1338 H5: the executed penalty must be outstanding';
  ASSERT (SELECT decided_by FROM public.merchant_penalties WHERE id = pen) = au,
    '1338 H5: the execution must record the deciding admin, not the claimant';

  PERFORM set_config('role', 'none', true);
  RAISE NOTICE '1338 H5 self-ack test: all assertions passed';
END $$;

ROLLBACK;
