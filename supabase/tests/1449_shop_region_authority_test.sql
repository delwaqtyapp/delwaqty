-- 1449: a shop's authority region is the shop's, not its owner's home.
--
-- THE DEFECT THIS PROVES. _merchant_region (749:291) answered the OWNER's stored users.region_id while
-- _merchant_region_id (356:23) answered the SHOP's own coordinates. Every money and authority door named below
-- gates through the owner-based one, so for a merchant who lives in one governorate and opens a shop in another -
-- ordinary in Egypt - the wrong admin could act on the shop's money.
--
-- THE FIXTURE IS THE DEFECT: one shop whose coordinates sit in region B and whose owner is stored in region A.
-- Both regions are the test's own, each with a boundary drawn in empty ocean (source zz1449) so the answer does
-- not depend on which geo migrations the chain carries and no real polygon can win the tie - the same technique
-- the fixtures this change touches use. Under the old helper this file is red at its first assertion: the shop
-- resolves A. Under 1449 it resolves B, and the doors follow.
--
-- Per door: an admin assigned and granted in B acts, and an admin assigned and granted in A is refused. Where the
-- door's success path needs ledger or wallet rows this file does not build, the in-region assertion is "the gate
-- let it through" (the code is not FORBIDDEN) rather than "the money moved" - the claim under test is which region
-- the gate resolved, and a weaker claim that is true beats a stronger one that needs fixtures this file would
-- have to invent.
BEGIN;
DO $t$
DECLARE
  rg_root uuid := gen_random_uuid();
  rgA uuid := gen_random_uuid();
  rgB uuid := gen_random_uuid();
  mo  uuid := gen_random_uuid();   -- the shop's owner, stored in A
  mo2 uuid := gen_random_uuid();   -- a second shop's owner, no coordinates case
  mo3 uuid := gen_random_uuid();   -- the shop in A, for the settlement-request case
  ow  uuid := gen_random_uuid();
  adA uuid := gen_random_uuid();   -- assigned and granted in A
  adB uuid := gen_random_uuid();   -- assigned and granted in B
  adC uuid := gen_random_uuid();   -- country admin, financial grant scoped to B only
  cu  uuid := gen_random_uuid();
  du  uuid := gen_random_uuid();
  dr  uuid := gen_random_uuid();
  m   uuid := gen_random_uuid();   -- the shop: coordinates in B, owner stored in A
  m2  uuid := gen_random_uuid();   -- the shop with no coordinates
  mA  uuid := gen_random_uuid();   -- the shop whose coordinates are in A
  o   uuid := gen_random_uuid();
  o2  uuid := gen_random_uuid();
  oA  uuid := gen_random_uuid();
  o3  uuid := gen_random_uuid();
  m3  uuid := gen_random_uuid();   -- no coordinates AND an owner with no stored region
  mo4 uuid := gen_random_uuid();   -- that owner
  p_null uuid := gen_random_uuid();
  adD uuid := gen_random_uuid();   -- country admin, grant not scoped to any region
  n integer;
  p_waive uuid := gen_random_uuid();
  p_settle uuid := gen_random_uuid();
  p_outside uuid := gen_random_uuid();
  ob  uuid := gen_random_uuid();
  reqB uuid := gen_random_uuid();
  reqA uuid := gen_random_uuid();
  v jsonb;
  v_region uuid;
  v_queue uuid;
BEGIN
  -- 1449: rg_root carries an EXPLICIT created_at a century back, and that is load-bearing rather than cosmetic. It
  -- is computed from now() and the number is large rather than exact: the property the fixture needs is "older than
  -- any root this chain can carry", not a particular date, so 100 years is chosen to beat anything real and the
  -- value itself is never asserted on.
  -- The country rule this file asserts is _ops_scope_region(NULL) (361), which answers ORDER BY created_at LIMIT 1 over
  -- the parentless regions - so "the root" is whichever root the chain created first, and on a real chain that is
  -- the production country row (EG), not a fixture row that defaults to now(). Measured on the keeper's chain: a
  -- parentless region inserted inside a transaction still lost that ORDER BY to EG. Back-dating this one makes the
  -- fixture the root the resolver answers, which is what keeps the file independent of which regions the chain
  -- happens to carry - the same reason the boundaries are drawn in empty ocean. The alternative - reading
  -- _ops_scope_region(NULL) into a variable and assigning the admins to whatever it returns - would make the file
  -- depend on the chain's own data, which is the dependency this file exists to avoid.
  INSERT INTO public.regions(id, code, type, name_ar, parent_region_id, created_at)
    VALUES (rg_root, 'TEST-1449-ROOT', 'country', 'جذر', NULL, now() - interval '100 years'),
           (rgA, 'TEST-1449-RGA', 'governorate', 'منطقة أ', rg_root, now() - interval '100 years' + interval '1 second'),
           (rgB, 'TEST-1449-RGB', 'governorate', 'منطقة ب', rg_root, now() - interval '100 years' + interval '2 seconds');
  -- 1449: one box each, in empty ocean. Level 2 so it competes at the deepest level geo_region_for_point reads
  -- for a shop (it calls depth 3 and maps an APPROX village up to its parent, so a level-2 polygon is the
  -- strongest answer a fixture can give without inventing a village).
  INSERT INTO public.geo_admin_boundaries(region_id, level, geometry, source, source_ref) VALUES
    (rgB, 2, ST_Multi(ST_MakeEnvelope(49.999, -40.001, 50.001, -39.999, 4326)), 'zz1449', 'zz1449-test-b'),
    (rgA, 2, ST_Multi(ST_MakeEnvelope(50.999, -41.001, 51.001, -40.999, 4326)), 'zz1449', 'zz1449-test-a');

  INSERT INTO auth.users(id, email)
    SELECT x, x::text || '@example.invalid'
      FROM unnest(ARRAY[mo, mo2, mo3, mo4, ow, adA, adB, adC, adD, cu, du]) x;
  INSERT INTO public.users(id, email, role, full_name, phone, region_id)
    VALUES (mo,  mo::text  || '@example.invalid', 'merchant', '1449 shop owner',    '+201094900001', rgA),
           (mo2, mo2::text || '@example.invalid', 'merchant', '1449 pinless owner', '+201094900002', rgA),
           (mo3, mo3::text || '@example.invalid', 'merchant', '1449 A shop owner',  '+201094900003', rgA),
           (ow,  ow::text  || '@example.invalid', 'owner',    '1449 owner',         '+201094900004', NULL),
           (adA, adA::text || '@example.invalid', 'admin',    '1449 admin A',       '+201094900005', rgA),
           (adB, adB::text || '@example.invalid', 'admin',    '1449 admin B',       '+201094900006', rgB),
           (adC, adC::text || '@example.invalid', 'admin',    '1449 country admin', '+201094900007', NULL),
           (mo4, mo4::text || '@example.invalid', 'merchant', '1449 pinless, regionless owner', '+201094900010', NULL),
           (adD, adD::text || '@example.invalid', 'admin',    '1449 country admin unscoped', '+201094900011', NULL),
           (cu,  cu::text  || '@example.invalid', 'customer', '1449 customer',      '+201094900008', NULL),
           (du,  du::text  || '@example.invalid', 'driver',   '1449 captain',       '+201094900009', rgB)
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, full_name = EXCLUDED.full_name,
                                 region_id = EXCLUDED.region_id;
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active)
    VALUES (adA, ow, true), (adB, ow, true), (adC, ow, true), (adD, ow, true);
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope)
    VALUES (adA, rgA, 'self'), (adB, rgB, 'self'), (adC, rg_root, 'descendants'),
           (adD, rg_root, 'descendants');
  -- adA holds the code in A, adB in B, adC in B only while being a country admin. adC's row is what makes the
  -- settlement-request case discriminate: he passes the door's country-admin check either way, and only the
  -- shop's region decides whether his grant covers it.
  INSERT INTO public.admin_permission_grants(admin_id, permission, granted_by, region_id)
    VALUES (adA, 'FINANCIAL_SETTLEMENT_APPROVE', ow, rgA),
           (adA, 'ESCALATION_RESOLVE', ow, rgA),
           (adB, 'FINANCIAL_SETTLEMENT_APPROVE', ow, rgB),
           (adB, 'ESCALATION_RESOLVE', ow, rgB),
           (adC, 'FINANCIAL_SETTLEMENT_APPROVE', ow, rgB),
           (adD, 'FINANCIAL_SETTLEMENT_APPROVE', ow, NULL);

  -- THE FIXTURE: m sits at (-40, 50), inside rgB's box, and its owner is stored in rgA.
  INSERT INTO public.merchants(id, owner_user_id, name, status, is_open, delivery_fee, min_order,
                               latitude, longitude)
    VALUES (m,  mo,  '1449 shop in B, owner in A', 'active', true, 20, 20, -40.00000000, 50.00000000),
           (m2, mo2, '1449 shop with no pin',      'active', true, 20, 20, NULL, NULL),
           (mA, mo3, '1449 shop in A',             'active', true, 20, 20, -41.00000000, 51.00000000);
  INSERT INTO public.drivers(id, user_id, full_name, status, is_verified, is_active,
                             accepts_deliveries, service_types, max_delivery_distance_km,
                             max_weight_kg, current_latitude, current_longitude, location_updated_at)
    VALUES (dr, du, '1449 captain', 'approved', true, true, true, ARRAY['parcel']::text[],
            15, 20, -40.00000000, 50.00000000, now());
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status,
                            payment_status, payment_method, subtotal, delivery_fee, total_amount)
    VALUES (o,  cu, m, '1449 shop in B, owner in A', dr, 'delivered', 'pending', 'cash', 100, 20, 120),
           (o2, cu, m, '1449 shop in B, owner in A', dr, 'delivered', 'pending', 'cash', 100, 20, 120);

  -- ── 1. the resolvers, before any door ────────────────────────────────────────────────────────────────────
  ASSERT public._merchant_region(m) = rgB,
    format('1449: the shop is in region B and _merchant_region answered %s - the owner''s home again',
           coalesce(public._merchant_region(m)::text, 'null'));
  ASSERT public._merchant_region(m) <> rgA,
    '1449: _merchant_region still answers the owner''s stored region for a shop in another one';
  ASSERT public._merchant_region_id(m) = rgB,
    '1449: the geospatial helper and the authority helper disagree about the same shop';
  ASSERT public._merchant_owner_region(m) = rgA,
    '1449: _merchant_owner_region must still answer where the owner lives, which is A';
  -- one of the resolvers the money gates are built on, on a real order
  ASSERT public._749_order_merchant_region(o) = rgB,
    format('1449: _749_order_merchant_region answered %s for an order on a shop in B',
           coalesce(public._749_order_merchant_region(o)::text, 'null'));

  -- ── 2. admin_waive_merchant_penalty: B acts, A is refused ────────────────────────────────────────────────
  INSERT INTO public.merchant_penalties(id, merchant_id, order_id, driver_id, kind, amount,
                                        captain_share, platform_share, reason, state, executed_at)
    VALUES (p_waive, m, o, dr, 'cancel_after_captain_arrival', 20, 15, 5, '1449 waiver fixture', 'outstanding', now()),
           (p_outside, m, o2, dr, 'cancel_after_captain_arrival', 20, 15, 5, '1449 refusal fixture', 'outstanding', now());

  PERFORM set_config('request.jwt.claim.sub', adA::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_waive_merchant_penalty(p_outside, 'outside the shop''s region');
  PERFORM set_config('role', 'none', true);
  ASSERT (v->>'ok') = 'false' AND (v->>'code') = 'FORBIDDEN',
    format('1449: an admin granted in A must be refused on a shop in B, got %s', v::text);
  ASSERT (SELECT state FROM public.merchant_penalties WHERE id = p_outside) = 'outstanding',
    '1449: the refused waiver must leave the penalty outstanding';

  PERFORM set_config('request.jwt.claim.sub', adB::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_waive_merchant_penalty(p_waive, 'inside the shop''s region');
  PERFORM set_config('role', 'none', true);
  ASSERT (v->>'ok') = 'true',
    format('1449: an admin granted in B must waive a shop in B, got %s', v::text);
  ASSERT (SELECT state FROM public.merchant_penalties WHERE id = p_waive) = 'waived',
    '1449: the waiver inside the shop''s region must land';

  -- ── 3. admin_settle_merchant_penalty: B gets through the gate, A does not ─────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', adA::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_settle_merchant_penalty(p_outside, 'outside');
  PERFORM set_config('role', 'none', true);
  ASSERT (v->>'code') = 'FORBIDDEN',
    format('1449: settle_merchant_penalty must refuse an admin granted in A, got %s', coalesce(v->>'code', 'null'));

  PERFORM set_config('request.jwt.claim.sub', adB::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_settle_merchant_penalty(p_outside, 'inside');
  PERFORM set_config('role', 'none', true);
  ASSERT coalesce(v->>'code', '') <> 'FORBIDDEN',
    format('1449: settle_merchant_penalty must let an admin granted in B through the gate, got %s', v::text);

  -- ── 4. admin_settle_for_shop: the queue case for the shop in B ────────────────────────────────────────────
  INSERT INTO public.direct_handoffs(order_id, merchant_id, driver_id, amount, state, driver_confirmed_at)
    VALUES (o2, m, dr, 100, 'driver_confirmed', now() - interval '78 hours');
  INSERT INTO public.driver_obligations(id, driver_id, merchant_id, order_id, kind, amount, currency, owed_to,
                                        status, due_at, carried_at)
    VALUES (ob, dr, m, o2, 'goods', 100, 'EGP', 'merchant', 'open', now() - interval '80 hours', NULL);
  PERFORM public._cash_settlement_queue_sweep();
  SELECT id INTO v_queue FROM public.cash_settlement_queue WHERE obligation_id = ob;
  ASSERT v_queue IS NOT NULL,
    '1449 fixture: the sweep opened no queue case, so the settle_for_shop half would prove nothing';

  PERFORM set_config('request.jwt.claim.sub', adA::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_settle_for_shop(v_queue, 'outside the shop''s region');
  PERFORM set_config('role', 'none', true);
  ASSERT (v->>'code') = 'FORBIDDEN',
    format('1449: settle_for_shop must refuse an admin granted in A, got %s', coalesce(v->>'code', 'null'));

  PERFORM set_config('request.jwt.claim.sub', adB::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_settle_for_shop(v_queue, 'inside the shop''s region');
  PERFORM set_config('role', 'none', true);
  ASSERT coalesce(v->>'code', '') <> 'FORBIDDEN',
    format('1449: settle_for_shop must let an admin granted in B through the gate, got %s', v::text);

  -- ── 5. owner_decide_settlement_request: the shop's region decides for a country admin ────────────────────
  -- adC passes the door's country-admin check on both calls; only the grant's region differs from the shop's.
  INSERT INTO public.settlement_requests(id, requester_id, requester_type, amount, requested_at,
                                         requested_time, payout_account_number, status)
    VALUES (reqB, m,  'merchant', 100, now(), 'today', '01065872071', 'pending'),
           (reqA, mA, 'merchant', 100, now(), 'today', '01065872071', 'pending');
  ASSERT public._749_settlement_request_region(reqB) = rgB,
    '1449: the settlement-request resolver must answer the shop''s region';

  PERFORM set_config('request.jwt.claim.sub', adC::text, true);
  PERFORM set_config('role', 'authenticated', true);
  -- The door RAISES on this path rather than returning a code, so the refusal is caught here: anything that is
  -- not the FORBIDDEN it owes - including this block's own message when the door answers - is re-raised and the
  -- file goes red.
  BEGIN
    v := public.owner_decide_settlement_request(reqA, 'postponed', 'shop in A, grant in B');
    RAISE EXCEPTION '1449: owner_decide_settlement_request must refuse a request whose shop is in A, it answered %', v::text;
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'FORBIDDEN' THEN RAISE; END IF;
  END;
  PERFORM set_config('role', 'none', true);

  PERFORM set_config('request.jwt.claim.sub', adC::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.owner_decide_settlement_request(reqB, 'postponed', 'shop in B, grant in B');
  PERFORM set_config('role', 'none', true);
  ASSERT (v->>'ok') = 'true',
    format('1449: owner_decide_settlement_request must let a grant in the shop''s region decide, got %s', v::text);

  -- ── 6. a shop with no coordinates is country-level, and says so ──────────────────────────────────────────
  ASSERT public._merchant_region(m2) = public._ops_scope_region(NULL),
    format('1449: a shop with no coordinates must resolve the country root, got %s',
           coalesce(public._merchant_region(m2)::text, 'null'));
  ASSERT public._merchant_region_id(m2) IS NULL,
    '1449: the raw geospatial lookup still answers NULL for a shop with no coordinates - that is why it is not an authority answer';

  -- ── 7. nothing in the database reaches for the owner's region ────────────────────────────────────────────
  ASSERT NOT EXISTS (SELECT 1
                       FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
                      WHERE n.nspname = 'public'
                        AND p.prosrc ~ '(^|[^A-Za-z0-9_])_merchant_owner_region\('),
    '1449: something calls _merchant_owner_region - the owner''s region is not an authority answer';
  -- ── 8. admin_settle_customer_refund_from_merchant_insurance: the door that gates through a resolver ────────
  -- adC is the country admin whose grant is scoped to B. It passes the door's country-admin check on both calls,
  -- so only the shop's region decides - and the door RAISES FORBIDDEN rather than returning it, so the refusal
  -- is caught and anything that is not FORBIDDEN is re-raised.
  -- This section is what replaced a text assertion in the migration's postcheck: the door's body already named
  -- _749_order_merchant_region before 1449, so a token check there was green on a tree without the fix. What
  -- changed is the ANSWER the resolver gives, and that can only be asserted by calling the door.
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status,
                            payment_status, payment_method, subtotal, delivery_fee, total_amount)
    VALUES (oA, cu, mA, '1449 shop in A', dr, 'delivered', 'pending', 'cash', 100, 20, 120);

  PERFORM set_config('request.jwt.claim.sub', adC::text, true);
  PERFORM set_config('role', 'authenticated', true);
  BEGIN
    v := public.admin_settle_customer_refund_from_merchant_insurance(oA, 10, 'shop in A, grant in B');
    RAISE EXCEPTION '1449: the refund door must refuse an order whose shop is in A, it answered %', v::text;
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'FORBIDDEN' THEN RAISE; END IF;
  END;
  PERFORM set_config('role', 'none', true);

  PERFORM set_config('request.jwt.claim.sub', adC::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_settle_customer_refund_from_merchant_insurance(o, 10, 'shop in B, grant in B');
  PERFORM set_config('role', 'none', true);
  ASSERT coalesce(v->>'code', '') <> 'FORBIDDEN',
    format('1449: the refund door must let a grant in the shop''s region past the gate, it answered %s',
           coalesce(v->>'code', 'null'));
  -- ── 9. a shop with no coordinates, AT A DOOR: the NULL shortcut is gone ────────────────────────────────────
  -- m3 has no coordinates AND an owner with no stored region - the second half is the one that matters, and it is
  -- the shape of one live shop today (the 09:00 read on 2026-01-02: 6 of 7 merchants carry coordinates, and the one
  -- that does not is the platform owner's). Under the old helper its region was NULL, has_permission(perm, NULL) at
  -- 651:77 skipped the
  -- geographic gate and matched any grant row, so adC - a country admin whose grant is scoped to rgB alone - could
  -- act on a shop nobody can place. Under 1449 the shop resolves the root, adC's rgB grant does not cover it, and
  -- he is refused.
  --
  -- A PURE governorate admin is not the discriminating actor here: _admin_write_scope(NULL) at 356:81-83 already
  -- refused him under the old helper and the root keeps refusing him. The actor whose answer changes is the
  -- country-level one holding a grant for one governorate, and that is the NULL shortcut this section pins.
  INSERT INTO public.merchants(id, owner_user_id, name, status, is_open, delivery_fee, min_order,
                               latitude, longitude)
    VALUES (m3, mo4, '1449 shop with no pin and no owner region', 'active', true, 20, 20, NULL, NULL);
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status,
                            payment_status, payment_method, subtotal, delivery_fee, total_amount)
    VALUES (o3, cu, m3, '1449 shop with no pin and no owner region', dr, 'delivered', 'pending', 'cash', 100, 20, 120);
  INSERT INTO public.merchant_penalties(id, merchant_id, order_id, driver_id, kind, amount,
                                        captain_share, platform_share, reason, state, executed_at)
    VALUES (p_null, m3, o3, dr, 'cancel_after_captain_arrival', 20, 15, 5, '1449 null fixture', 'outstanding', now());

  PERFORM set_config('request.jwt.claim.sub', adC::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_waive_merchant_penalty(p_null, 'coordinate-less shop, grant scoped elsewhere');
  PERFORM set_config('role', 'none', true);
  ASSERT (v->>'code') = 'FORBIDDEN',
    format('1449: a grant scoped to one governorate must not act on a shop with no coordinates, it answered %s', v::text);
  ASSERT (SELECT state FROM public.merchant_penalties WHERE id = p_null) = 'outstanding',
    '1449: the refused waiver on a coordinate-less shop must leave the penalty outstanding';

  -- the country rule must not refuse everybody: a grant that is not scoped to any region still governs the root
  PERFORM set_config('request.jwt.claim.sub', adD::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_waive_merchant_penalty(p_null, 'coordinate-less shop, country grant');
  PERFORM set_config('role', 'none', true);
  ASSERT (v->>'ok') = 'true',
    format('1449: a country-level grant must still act on a shop with no coordinates, it answered %s', v::text);

  -- and the read predicate that used to deny every such shop: the same admin must now see the row in the list
  PERFORM set_config('request.jwt.claim.sub', adD::text, true);
  PERFORM set_config('role', 'authenticated', true);
  SELECT count(*) INTO n FROM public.admin_list_merchant_penalties('waived', 50) WHERE id = p_null;
  PERFORM set_config('role', 'none', true);
  ASSERT n = 1,
    format('1449: the penalty list must show a coordinate-less shop''s row to a country-level admin, found %s', n);
END $t$;
ROLLBACK;
