-- 1339 (code-review HOLD H2 on #1899): the admin money doors follow the
-- repo's authority model, not bare is_admin().
--
-- Owner ruling 2026-12-05, recorded in 1174: is_admin() alone is not
-- authority to settle a shop's cash or rule on a captain's debt. A money
-- action requires has_permission(code, region) AND _admin_write_scope
-- (region), with the region from _merchant_region(merchant_id) -
-- FINANCIAL_SETTLEMENT_APPROVE for settling, ESCALATION_RESOLVE for ruling;
-- the read filters by _region_in_scope. The three new doors checked only
-- is_admin(), so a region-scoped admin could list every region's disputed
-- penalties (split and objection notes included), accept one, or settle
-- one. They now follow 1174's shape exactly.
--
-- Proves, on a shop in region A: an admin granted both codes in region B
-- gets FORBIDDEN on decide and on settle with state and earnings unchanged,
-- and region A's rows are absent from his list; an admin assigned to
-- region A but holding no grant is likewise FORBIDDEN on decide; the
-- region A admin holding both grants sees the rows, passes the settle
-- authority gate (the debit still refuses INSURANCE_NOT_LIVE, leaving the
-- row outstanding), accepts one disputed penalty exactly once, and rejects
-- another with no money moved.
--
-- Fixtures roll back.
BEGIN;

DO $$
DECLARE
  rgA uuid := gen_random_uuid();  -- the shop's region
  rgB uuid := gen_random_uuid();  -- another region
  moA uuid := gen_random_uuid();  -- shop owner, region A
  du  uuid := gen_random_uuid();  -- captain's user
  cu  uuid := gen_random_uuid();  -- customer
  ow  uuid := gen_random_uuid();  -- owner (supervisor of the admins)
  adA uuid := gen_random_uuid();  -- region A admin, both grants
  adB uuid := gen_random_uuid();  -- region B admin, both grants in B
  adC uuid := gen_random_uuid();  -- region A admin, no grants
  dr  uuid := gen_random_uuid();  -- captain
  mA  uuid := gen_random_uuid();  -- shop in region A
  o1 uuid := gen_random_uuid();   -- disputed, decided by adA
  o2 uuid := gen_random_uuid();   -- outstanding, settled at by adA/adB
  o3 uuid := gen_random_uuid();   -- disputed, rejected by adA
  r1 uuid := gen_random_uuid();
  r2 uuid := gen_random_uuid();
  r3 uuid := gen_random_uuid();
  pD  uuid := gen_random_uuid();  -- disputed on o1
  pO  uuid := gen_random_uuid();  -- outstanding on o2
  pD2 uuid := gen_random_uuid();  -- disputed on o3
  v jsonb; amt numeric; n integer;
BEGIN
  INSERT INTO public.regions(id, code, type, name_ar)
    VALUES (rgA, 'TEST-1339-RGA', 'governorate', 'منطقة أ'),
           (rgB, 'TEST-1339-RGB', 'governorate', 'منطقة ب');
  -- 1449: a shop's region is resolved from the shop's own coordinates now, not its owner's stored region, so the
  -- fixture region needs a boundary and the shop needs to stand inside it. The box is in empty ocean
  -- rather than over Egypt so no boundary from the real geo data can win the tie (1383's idiom).
  INSERT INTO public.geo_admin_boundaries(region_id, level, geometry, source, source_ref)
    VALUES (rgA, 2, ST_Multi(ST_MakeEnvelope(41.999, -32.001, 42.001, -31.999, 4326)),
            'zz1449', 'zz1449-1339a');
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid'
    FROM unnest(ARRAY[moA,du,cu,ow,adA,adB,adC]) x;
  -- handle_new_user creates each public.users row as a customer with no
  -- region, so the fixture sets role and region explicitly, the way 1174's
  -- authority fixture does. _merchant_region reads the shop owner's
  -- region_id, so moA's region is what puts the shop in region A.
  INSERT INTO public.users(id,email,role,full_name,phone,region_id)
    VALUES (moA, moA::text||'@example.invalid', 'merchant', '1339 region shop owner', '+201093200001', rgA),
           (du,  du::text||'@example.invalid',  'driver',   '1339 region captain',    '+201093200002', rgA),
           (cu,  cu::text||'@example.invalid',  'customer', '1339 region customer',   '+201093200003', NULL),
           (ow,  ow::text||'@example.invalid',  'owner',    '1339 region owner',      '+201093200004', NULL),
           (adA, adA::text||'@example.invalid', 'admin',    '1339 region admin A',    '+201093200005', rgA),
           (adB, adB::text||'@example.invalid', 'admin',    '1339 region admin B',    '+201093200006', rgB),
           (adC, adC::text||'@example.invalid', 'admin',    '1339 region admin C',    '+201093200007', rgA)
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, full_name = EXCLUDED.full_name,
                                 region_id = EXCLUDED.region_id;
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active)
    VALUES (adA, ow, true), (adB, ow, true), (adC, ow, true);
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope)
    VALUES (adA, rgA, 'self'), (adB, rgB, 'self'), (adC, rgA, 'self');
  INSERT INTO public.admin_permission_grants(admin_id, permission, granted_by, region_id)
    VALUES (adA, 'FINANCIAL_SETTLEMENT_APPROVE', ow, rgA),
           (adA, 'ESCALATION_RESOLVE', ow, rgA),
           (adB, 'FINANCIAL_SETTLEMENT_APPROVE', ow, rgB),
           (adB, 'ESCALATION_RESOLVE', ow, rgB);

  INSERT INTO public.merchants(id, owner_user_id, name, status, is_open, delivery_fee, min_order,
                               latitude, longitude)
    VALUES (mA, moA, '1339 region shop', 'active', true, 20, 20, -32.00000000, 42.00000000);
  INSERT INTO public.drivers(id, user_id, full_name, status, is_verified, is_active,
                             accepts_deliveries, service_types, max_delivery_distance_km,
                             max_weight_kg, current_latitude, current_longitude, location_updated_at)
    VALUES (dr, du, '1339 region captain', 'approved', true, true, true, ARRAY['parcel']::text[],
            15, 20, 30.01000000, 31.01000000, now());
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status,
                            payment_status, payment_method, subtotal, delivery_fee, total_amount)
    VALUES (o1, cu, mA, '1339 region shop', dr, 'cancelled', 'pending', 'cash', 100, 20, 120),
           (o2, cu, mA, '1339 region shop', dr, 'cancelled', 'pending', 'cash', 100, 20, 120),
           (o3, cu, mA, '1339 region shop', dr, 'cancelled', 'pending', 'cash', 100, 20, 120);
  INSERT INTO public.rides(id, rider_id, merchant_id, order_id, service_type, ride_type, status,
                           pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude,
                           driver_id, arrived_at, arrival_location_verified, arrival_distance_m,
                           accepted_distance_km)
    VALUES (r1, cu, mA, o1, 'food_delivery', 'motorcycle', 'arrived',
            30.00000000, 31.00000000, 30.05000000, 31.05000000, dr, now(), true, 42.0, 1.400),
           (r2, cu, mA, o2, 'food_delivery', 'motorcycle', 'arrived',
            30.00000000, 31.00000000, 30.05000000, 31.05000000, dr, now(), true, 42.0, 1.400),
           (r3, cu, mA, o3, 'food_delivery', 'motorcycle', 'arrived',
            30.00000000, 31.00000000, 30.05000000, 31.05000000, dr, now(), true, 42.0, 1.400);
  INSERT INTO public.merchant_penalties(id, merchant_id, order_id, ride_id, driver_id, kind, amount,
                                        captain_share, platform_share, reason, state,
                                        executed_at, objected_at, objection_note)
    VALUES (pD,  mA, o1, r1, dr, 'cancel_after_captain_arrival', 20, 15, 5, '1339 region fixture', 'disputed', NULL, now(), 'captain never arrived'),
           (pO,  mA, o2, r2, dr, 'cancel_after_captain_arrival', 20, 15, 5, '1339 region fixture', 'outstanding', now(), NULL, NULL),
           (pD2, mA, o3, r3, dr, 'cancel_after_captain_arrival', 20, 15, 5, '1339 region fixture', 'disputed', NULL, now(), 'wrong shop');

  -- ── out of region: decide and settle are FORBIDDEN, nothing moves ─────────
  PERFORM set_config('request.jwt.claim.sub', adB::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_decide_merchant_penalty(pD, 'accept', 'region B decides region A');
  ASSERT (v->>'code') = 'FORBIDDEN',
    '1339 H2: an out-of-region admin decided a penalty, got '||v::text;
  v := public.admin_settle_merchant_penalty(pO, 'region B settles region A');
  ASSERT (v->>'code') = 'FORBIDDEN',
    '1339 H2: an out-of-region admin settled a penalty, got '||v::text;
  SELECT count(*) INTO n FROM public.admin_list_merchant_penalties('disputed') a WHERE a.id IN (pD, pD2);
  PERFORM set_config('role', 'none', true);
  ASSERT n = 0, '1339 H2: out-of-region rows leaked into the admin list, found '||n;
  ASSERT (SELECT state FROM public.merchant_penalties WHERE id = pD) = 'disputed',
    '1339 H2: a refused out-of-region decide moved the penalty';
  ASSERT (SELECT state FROM public.merchant_penalties WHERE id = pO) = 'outstanding',
    '1339 H2: a refused out-of-region settle moved the penalty';
  ASSERT (SELECT collected_by FROM public.merchant_penalties WHERE id = pO) IS NULL,
    '1339 H2: a refused out-of-region settle recorded a settler';
  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_earnings WHERE order_id IN (o1, o2, o3)),
    '1339 H2: a refused out-of-region caller credited the captain';

  -- ── in region but no grant: still FORBIDDEN ───────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', adC::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_decide_merchant_penalty(pD, 'accept', 'region A, no grant');
  ASSERT (v->>'code') = 'FORBIDDEN',
    '1339 H2: an in-region admin without the grant decided a penalty, got '||v::text;
  v := public.admin_settle_merchant_penalty(pO, 'region A, no grant');
  PERFORM set_config('role', 'none', true);
  ASSERT (v->>'code') = 'FORBIDDEN',
    '1339 H2: an in-region admin without the grant settled a penalty, got '||v::text;
  ASSERT (SELECT state FROM public.merchant_penalties WHERE id = pD) = 'disputed',
    '1339 H2: a grantless decide moved the penalty';
  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_earnings WHERE order_id = o1),
    '1339 H2: a grantless decide credited the captain';

  -- ── in region with both grants: the doors work ────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', adA::text, true);
  PERFORM set_config('role', 'authenticated', true);
  SELECT count(*) INTO n FROM public.admin_list_merchant_penalties('disputed') a WHERE a.id IN (pD, pD2);
  ASSERT n = 2, '1339 H2: the in-region admin must see both disputed penalties, found '||n;
  -- settle authority passes; the debit stub still refuses, row stays owed
  v := public.admin_settle_merchant_penalty(pO, 'region A settles');
  PERFORM set_config('role', 'none', true);
  ASSERT (v->>'code') = 'INSURANCE_NOT_LIVE',
    '1339 H2: the in-region settle must pass authority and meet the debit refusal, got '||v::text;
  ASSERT (SELECT state FROM public.merchant_penalties WHERE id = pO) = 'outstanding',
    '1339 H2: the refused debit marked the penalty collected';
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_decide_merchant_penalty(pD, 'accept', 'evidence checks out');
  ASSERT COALESCE((v->>'ok')::boolean, false) AND (v->>'code') = 'EXECUTED',
    '1339 H2: the in-region accept must execute, got '||v::text;
  v := public.admin_decide_merchant_penalty(pD, 'accept', 'again');
  ASSERT COALESCE((v->>'ok')::boolean, false) AND (v->>'code') = 'ALREADY_EXECUTED',
    '1339 H2: a repeat accept must answer ALREADY_EXECUTED, got '||v::text;
  v := public.admin_decide_merchant_penalty(pD2, 'reject', 'the fix was spoofed');
  PERFORM set_config('role', 'none', true);
  ASSERT COALESCE((v->>'ok')::boolean, false) AND (v->>'code') = 'REJECTED',
    '1339 H2: the in-region reject must close the penalty, got '||v::text;
  SELECT amount INTO amt FROM public.driver_earnings
   WHERE order_id = o1 AND type = 'cancellation_compensation';
  ASSERT amt = 15, '1339 H2: the in-region accept must credit the captain 15, got '||coalesce(amt::text,'null');
  SELECT count(*) INTO n FROM public.driver_earnings WHERE order_id = o1;
  ASSERT n = 1, '1339 H2: the captain must hold exactly one credit, found '||n;
  ASSERT (SELECT decided_by FROM public.merchant_penalties WHERE id = pD) = adA,
    '1339 H2: the accept must record the in-region admin';
  ASSERT (SELECT state FROM public.merchant_penalties WHERE id = pD2) = 'rejected',
    '1339 H2: the rejected penalty must sit in rejected';
  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_earnings WHERE order_id = o3),
    '1339 H2: a rejected penalty credited the captain';

  PERFORM set_config('role', 'none', true);
  RAISE NOTICE '1339 H2 admin-region-authority test: all assertions passed';
END $$;

ROLLBACK;
