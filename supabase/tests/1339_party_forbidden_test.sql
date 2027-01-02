-- 1339 (security HOLD F1-a on #1899): an admin who is a party to the
-- penalty cannot decide or settle it.
--
-- H5 closed self-execution at the acknowledgement door; the decision door
-- reopened it. admin_decide checked is_admin(), the NULL guard, region
-- permission and state - never the decider against the penalty's parties -
-- so an admin who is the penalty's driver could accept his own disputed
-- claim and be credited by _execute, and an admin who owns the shop could
-- decide his own penalty either way. admin_settle had the same missing
-- check; it moves no money today only because the debit stub refuses
-- INSURANCE_NOT_LIVE, and the check must exist before that stub is
-- replaced. Both doors now refuse the penalty's driver and the shop's
-- owner with PARTY_FORBIDDEN, under the row lock and before any state
-- answer, so a party learns nothing about the penalty's progress either.
--
-- Proves, with both party admins holding the region grants (so the refusal
-- is the party check, not missing authority): admin == driver gets
-- PARTY_FORBIDDEN on accept, on reject and on settle, state still disputed
-- and zero earnings; an unrelated in-region admin then accepts exactly
-- once (15 credited once, repeat answers ALREADY_EXECUTED), the party
-- admin still cannot settle the executed row, and the unrelated admin's
-- settle reaches the debit (INSURANCE_NOT_LIVE, row stays outstanding);
-- admin == shop owner gets PARTY_FORBIDDEN on accept, on reject and on
-- settle, and the unrelated admin's reject records with no money moved.
-- The admin list exposes owner_user_id beside driver_user_id.
--
-- Fixtures roll back.
BEGIN;

DO $$
DECLARE
  rgA uuid := gen_random_uuid();  -- the shops' region
  ow  uuid := gen_random_uuid();  -- owner (supervisor of the admins)
  moA uuid := gen_random_uuid();  -- shop A owner (not an admin)
  adD uuid := gen_random_uuid();  -- admin who is also shop A's captain
  adO uuid := gen_random_uuid();  -- admin who owns shop B
  adU uuid := gen_random_uuid();  -- unrelated region A admin, both grants
  du2 uuid := gen_random_uuid();  -- shop B captain's user
  cu  uuid := gen_random_uuid();  -- customer
  drD uuid := gen_random_uuid();  -- captain row whose user is adD
  dr2 uuid := gen_random_uuid();  -- shop B captain
  mA  uuid := gen_random_uuid();  -- shop A
  mB  uuid := gen_random_uuid();  -- shop B
  o1  uuid := gen_random_uuid();
  o2  uuid := gen_random_uuid();
  r1  uuid := gen_random_uuid();
  r2  uuid := gen_random_uuid();
  pen1 uuid;
  pen2 uuid;
  v jsonb; n integer; amt numeric;
BEGIN
  INSERT INTO public.regions(id, code, type, name_ar)
    VALUES (rgA, 'TEST-1339-PARTY', 'governorate', 'منطقة الطرف');
  -- 1449: a shop's region is resolved from the shop's own coordinates now, not its owner's stored region, so the
  -- fixture region needs a boundary and the shop needs to stand inside it. The box is in empty ocean
  -- rather than over Egypt so no boundary from the real geo data can win the tie (1383's idiom).
  INSERT INTO public.geo_admin_boundaries(region_id, level, geometry, source, source_ref)
    VALUES (rgA, 2, ST_Multi(ST_MakeEnvelope(42.999, -33.001, 43.001, -32.999, 4326)),
            'zz1449', 'zz1449-1339p');
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid'
    FROM unnest(ARRAY[ow,moA,adD,adO,adU,du2,cu]) x;
  INSERT INTO public.users(id,email,role,full_name,phone,region_id)
    VALUES (ow,  ow::text||'@example.invalid',  'owner',    '1339 party owner',         '+201093300001', NULL),
           (moA, moA::text||'@example.invalid', 'merchant', '1339 party shop A owner',  '+201093300002', rgA),
           (adD, adD::text||'@example.invalid', 'admin',    '1339 party admin captain', '+201093300003', rgA),
           (adO, adO::text||'@example.invalid', 'admin',    '1339 party admin owner',   '+201093300004', rgA),
           (adU, adU::text||'@example.invalid', 'admin',    '1339 party admin plain',   '+201093300005', rgA),
           (du2, du2::text||'@example.invalid', 'driver',   '1339 party captain B',     '+201093300006', rgA),
           (cu,  cu::text||'@example.invalid',  'customer', '1339 party customer',      '+201093300007', NULL)
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, full_name = EXCLUDED.full_name,
                                 region_id = EXCLUDED.region_id;
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active)
    VALUES (adD, ow, true), (adO, ow, true), (adU, ow, true);
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope)
    VALUES (adD, rgA, 'self'), (adO, rgA, 'self'), (adU, rgA, 'self');
  INSERT INTO public.admin_permission_grants(admin_id, permission, granted_by, region_id)
    VALUES (adD, 'FINANCIAL_SETTLEMENT_APPROVE', ow, rgA),
           (adD, 'ESCALATION_RESOLVE', ow, rgA),
           (adO, 'FINANCIAL_SETTLEMENT_APPROVE', ow, rgA),
           (adO, 'ESCALATION_RESOLVE', ow, rgA),
           (adU, 'FINANCIAL_SETTLEMENT_APPROVE', ow, rgA),
           (adU, 'ESCALATION_RESOLVE', ow, rgA);

  INSERT INTO public.merchants(id, owner_user_id, name, status, is_open, delivery_fee, min_order,
                               latitude, longitude)
    VALUES (mA, moA, '1339 party shop A', 'active', true, 20, 20, -33.00000000, 43.00000000),
           (mB, adO, '1339 party shop B', 'active', true, 20, 20, -33.00000000, 43.00000000);
  INSERT INTO public.drivers(id, user_id, full_name, status, is_verified, is_active,
                             accepts_deliveries, service_types, max_delivery_distance_km,
                             max_weight_kg, current_latitude, current_longitude, location_updated_at)
    VALUES (drD, adD, '1339 party admin captain', 'approved', true, true, true, ARRAY['parcel']::text[],
            15, 20, 30.01000000, 31.01000000, now()),
           (dr2, du2, '1339 party captain B', 'approved', true, true, true, ARRAY['parcel']::text[],
            15, 20, 30.01000000, 31.01000000, now());
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status,
                            payment_status, payment_method, subtotal, delivery_fee, total_amount)
    VALUES (o1, cu, mA, '1339 party shop A', drD, 'ready', 'pending', 'cash', 100, 20, 120),
           (o2, cu, mB, '1339 party shop B', dr2, 'ready', 'pending', 'cash', 100, 20, 120);
  INSERT INTO public.rides(id, rider_id, merchant_id, order_id, service_type, ride_type, status,
                           pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude,
                           driver_id, arrived_at, arrival_location_verified, arrival_distance_m,
                           accepted_distance_km)
    VALUES (r1, cu, mA, o1, 'food_delivery', 'motorcycle', 'arrived',
            30.00000000, 31.00000000, 30.05000000, 31.05000000, drD, now(), true, 42.0, 1.400),
           (r2, cu, mB, o2, 'food_delivery', 'motorcycle', 'arrived',
            30.00000000, 31.00000000, 30.05000000, 31.05000000, dr2, now(), true, 42.0, 1.400);

  -- ── scenario 1: the deciding admin is the penalty's driver ───────────────
  PERFORM set_config('request.jwt.claim.sub', moA::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_cancel_order_after_arrival(o1, 'shop A cancels');
  ASSERT COALESCE((v->>'penalised')::boolean, false),
    '1339 F1-a: the fixture cancel must carry the penalty, got '||v::text;
  pen1 := (v->>'penalty_id')::uuid;
  v := public.merchant_object_merchant_penalty(pen1, 'captain never arrived');
  ASSERT COALESCE((v->>'ok')::boolean, false) AND (v->>'code') = 'DISPUTED',
    '1339 F1-a: the objection must open admin review, got '||v::text;

  PERFORM set_config('request.jwt.claim.sub', adD::text, true);
  v := public.admin_decide_merchant_penalty(pen1, 'accept', 'I accept my own claim');
  ASSERT (v->>'code') = 'PARTY_FORBIDDEN',
    '1339 F1-a: an admin who is the penalty driver accepted his own claim, got '||v::text;
  v := public.admin_decide_merchant_penalty(pen1, 'reject', 'I reject my own claim');
  ASSERT (v->>'code') = 'PARTY_FORBIDDEN',
    '1339 F1-a: an admin who is the penalty driver rejected his own claim, got '||v::text;
  v := public.admin_settle_merchant_penalty(pen1, 'I settle my own claim');
  ASSERT (v->>'code') = 'PARTY_FORBIDDEN',
    '1339 F1-a: an admin who is the penalty driver reached the settle door, got '||v::text;
  PERFORM set_config('role', 'none', true);
  ASSERT (SELECT state FROM public.merchant_penalties WHERE id = pen1) = 'disputed',
    '1339 F1-a: a party admin decision moved the penalty state';
  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_earnings WHERE order_id = o1),
    '1339 F1-a: a party admin decision credited the captain';

  -- the unrelated in-region admin still decides, exactly once
  PERFORM set_config('request.jwt.claim.sub', adU::text, true);
  PERFORM set_config('role', 'authenticated', true);
  SELECT count(*) INTO n FROM public.admin_list_merchant_penalties('disputed') a
   WHERE a.id = pen1 AND a.owner_user_id = moA AND a.driver_user_id = adD;
  ASSERT n = 1,
    '1339 F1-b: the admin list must expose owner and driver user ids, found '||n;
  v := public.admin_decide_merchant_penalty(pen1, 'accept', 'evidence checked');
  ASSERT COALESCE((v->>'ok')::boolean, false) AND (v->>'code') = 'EXECUTED',
    '1339 F1-a: an unrelated in-region admin must still decide, got '||v::text;
  v := public.admin_decide_merchant_penalty(pen1, 'accept', 'again');
  ASSERT COALESCE((v->>'ok')::boolean, false) AND (v->>'code') = 'ALREADY_EXECUTED',
    '1339 F1-a: a repeat accept must answer ALREADY_EXECUTED, got '||v::text;
  PERFORM set_config('role', 'none', true);
  SELECT amount INTO amt FROM public.driver_earnings
   WHERE order_id = o1 AND type = 'cancellation_compensation';
  ASSERT amt = 15, '1339 F1-a: the unrelated accept must credit the captain 15, got '||coalesce(amt::text,'null');
  SELECT count(*) INTO n FROM public.driver_earnings WHERE order_id = o1;
  ASSERT n = 1, '1339 F1-a: the captain must hold exactly one credit, found '||n;
  ASSERT (SELECT state FROM public.merchant_penalties WHERE id = pen1) = 'outstanding',
    '1339 F1-a: the executed penalty must be outstanding';

  -- and the party admin cannot settle what the unrelated admin executed
  PERFORM set_config('request.jwt.claim.sub', adD::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_settle_merchant_penalty(pen1, 'I settle my own claim');
  ASSERT (v->>'code') = 'PARTY_FORBIDDEN',
    '1339 F1-a: an admin who is the penalty driver settled his own claim, got '||v::text;
  PERFORM set_config('request.jwt.claim.sub', adU::text, true);
  v := public.admin_settle_merchant_penalty(pen1, 'collect it');
  ASSERT (v->>'code') = 'INSURANCE_NOT_LIVE',
    '1339 F1-a: an unrelated admin settle must reach the debit, got '||v::text;
  PERFORM set_config('role', 'none', true);
  ASSERT (SELECT state FROM public.merchant_penalties WHERE id = pen1) = 'outstanding',
    '1339 F1-a: a refused settle moved the penalty state';

  -- ── scenario 2: the deciding admin owns the shop ─────────────────────────
  PERFORM set_config('request.jwt.claim.sub', adO::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_cancel_order_after_arrival(o2, 'shop B cancels');
  ASSERT COALESCE((v->>'penalised')::boolean, false),
    '1339 F1-a: the fixture cancel must carry the penalty, got '||v::text;
  pen2 := (v->>'penalty_id')::uuid;
  v := public.merchant_object_merchant_penalty(pen2, 'wrong shop');
  ASSERT COALESCE((v->>'ok')::boolean, false) AND (v->>'code') = 'DISPUTED',
    '1339 F1-a: the objection must open admin review, got '||v::text;
  v := public.admin_decide_merchant_penalty(pen2, 'accept', 'I accept my own penalty');
  ASSERT (v->>'code') = 'PARTY_FORBIDDEN',
    '1339 F1-a: an admin who owns the shop accepted his own penalty, got '||v::text;
  v := public.admin_decide_merchant_penalty(pen2, 'reject', 'I reject my own penalty');
  ASSERT (v->>'code') = 'PARTY_FORBIDDEN',
    '1339 F1-a: an admin who owns the shop rejected his own penalty, got '||v::text;
  v := public.admin_settle_merchant_penalty(pen2, 'I settle my own penalty');
  ASSERT (v->>'code') = 'PARTY_FORBIDDEN',
    '1339 F1-a: an admin who owns the shop reached the settle door, got '||v::text;
  PERFORM set_config('role', 'none', true);
  ASSERT (SELECT state FROM public.merchant_penalties WHERE id = pen2) = 'disputed',
    '1339 F1-a: a party admin decision moved the penalty state';
  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_earnings WHERE order_id = o2),
    '1339 F1-a: a party admin decision credited the captain';

  PERFORM set_config('request.jwt.claim.sub', adU::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_decide_merchant_penalty(pen2, 'reject', 'the fix was spoofed');
  ASSERT COALESCE((v->>'ok')::boolean, false) AND (v->>'code') = 'REJECTED',
    '1339 F1-a: an unrelated in-region admin must still decide, got '||v::text;
  PERFORM set_config('role', 'none', true);
  ASSERT (SELECT state FROM public.merchant_penalties WHERE id = pen2) = 'rejected',
    '1339 F1-a: the rejected penalty must be rejected';
  ASSERT (SELECT decided_by FROM public.merchant_penalties WHERE id = pen2) = adU,
    '1339 F1-a: the rejection must record the unrelated admin';
  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_earnings WHERE order_id = o2),
    '1339 F1-a: a rejection credited the captain';

  RAISE NOTICE '1339 F1-a party-forbidden test: all assertions passed';
END $$;

ROLLBACK;
