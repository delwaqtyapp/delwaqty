-- 1174 part 3 test: the shop-silent case from the 72-hour rung to the ruling.
-- Requires 749 and 861. Fixtures rolled back.
--
-- What it proves, in the order the money moves:
--   1  the state is computed from the stamps, not stored
--   2  the 72-hour rung opens exactly one case, and a second sweep opens none
--   3  the admin's one tap settles through 749's primitive and the shop's wallet carries exactly
--      one commission row for that order (the row, never the function's return value)
--   4  a dispute inside seven days moves NO money: the obligation reopens to `disputed`, and the
--      captain is not re-blocked for it
--   5  a second dispute is refused
--   6  the ruling for the shop reverses the commission once, reopens the debt with one more
--      2-hour window, and clears the handover stamp the ruling found false
--   7  a reversal that was already posted is reported as already reversed, never as a second
--      return (the owner's instruction: a no-op that reports success is the same class of bug)
BEGIN;
DO $$
DECLARE
  cu uuid := gen_random_uuid();
  mo uuid := gen_random_uuid();
  du uuid := gen_random_uuid();
  ow uuid := gen_random_uuid();
  m  uuid := gen_random_uuid();
  d  uuid := gen_random_uuid();
  o  uuid := gen_random_uuid();
  ob uuid := gen_random_uuid();
  qid uuid;
  v_state text;
  v jsonb;
  v_n integer;
  v_amt numeric;
  v_due timestamptz;
BEGIN
  INSERT INTO auth.users(id,email) SELECT z, z::text || '@example.invalid' FROM unnest(ARRAY[cu, mo, du, ow]) z;
  INSERT INTO public.users(id,email,role,full_name,phone)
    VALUES (cu, cu::text || '@example.invalid', 'customer', 'Fixture Customer', '+2010601' || lpad((random()*99999)::int::text,5,'0')),
           (mo, mo::text || '@example.invalid', 'merchant', 'Fixture Shop Owner', '+2010601' || lpad((random()*99999)::int::text,5,'0')),
           (du, du::text || '@example.invalid', 'driver',   'Fixture Captain', '+2010601' || lpad((random()*99999)::int::text,5,'0')),
           (ow, ow::text || '@example.invalid', 'owner',    'Fixture Owner', '+2010601' || lpad((random()*99999)::int::text,5,'0'))
  -- handle_new_user() fires on the auth.users insert above and creates each public.users row as a
  -- customer with no region, so a plain ON CONFLICT DO NOTHING would keep that default and the
  -- fixture would run as customers. The fixture sets what it needs here, as the other suites do:
  -- _is_owner_uid() is only "role = 'owner'", and the scoped-admin case needs the region.
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, full_name = EXCLUDED.full_name;

  INSERT INTO public.merchants(id, owner_user_id, name, status, delivery_fee, latitude, longitude)
    VALUES (m, mo, 'Fixture Shop 1174', 'active', 20, 30.0, 31.0);
  INSERT INTO public.drivers(id, user_id, full_name, status, is_verified, is_active, accepts_deliveries)
    VALUES (d, du, 'Fixture Captain', 'online', true, true, true);
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, subtotal, delivery_fee, discount,
                            total_amount, payment_method, delivery_latitude, delivery_longitude)
    VALUES (o, cu, m, d, 'delivered', 100, 20, 0, 120, 'cash', 30.1, 31.1);
  -- He says he handed the cash over; the shop has said nothing for 80 hours.
  INSERT INTO public.direct_handoffs(order_id, merchant_id, driver_id, amount, state, driver_confirmed_at)
    VALUES (o, m, d, 100, 'driver_confirmed', now() - interval '78 hours');
  INSERT INTO public.driver_obligations(id, driver_id, merchant_id, order_id, kind, amount, currency, owed_to, status, due_at)
    VALUES (ob, d, m, o, 'goods', 100, 'EGP', 'merchant', 'open', now() - interval '80 hours');

  -- 1. the state is computed, not stored
  v_state := public._obligation_state(ob);
  IF v_state <> 'overdue_merchant' THEN
    RAISE EXCEPTION '1: state is %, expected overdue_merchant', v_state;
  END IF;

  -- 2. the rung opens one case, and only one
  v_n := public._cash_settlement_queue_sweep();
  IF v_n <> 1 THEN
    RAISE EXCEPTION '2: first sweep opened % cases, expected 1', v_n;
  END IF;
  v_n := public._cash_settlement_queue_sweep();
  IF v_n <> 0 THEN
    RAISE EXCEPTION '2: second sweep opened % more cases, expected 0', v_n;
  END IF;
  SELECT count(*) INTO v_n FROM public.cash_settlement_queue WHERE obligation_id = ob;
  IF v_n <> 1 THEN
    RAISE EXCEPTION '2: % cases for one obligation, expected 1', v_n;
  END IF;
  SELECT id INTO qid FROM public.cash_settlement_queue WHERE obligation_id = ob;

  -- 3. the admin's one tap
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', ow, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_settle_for_shop(qid, '72h, shop silent');
  PERFORM set_config('role', 'none', true);
  IF (v->>'ok')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION '3: admin settle refused (%)', v::text;
  END IF;
  IF (SELECT status FROM public.driver_obligations WHERE id = ob) <> 'settled'
     OR (SELECT settled_via FROM public.driver_obligations WHERE id = ob) IS DISTINCT FROM 'admin_settle_for_shop' THEN
    RAISE EXCEPTION '3: the obligation was not stamped settled by the admin path';
  END IF;
  -- the ledger ROW, not the return value: 3% of 100 goods = 3.00, once
  SELECT count(*), COALESCE(sum(amount), 0) INTO v_n, v_amt
    FROM public.merchant_commission_ledger WHERE order_id = o AND kind = 'commission';
  IF v_n <> 1 OR v_amt <> -3.00 THEN
    RAISE EXCEPTION '3: merchant commission rows %, total %, expected one row of -3.00', v_n, v_amt;
  END IF;
  IF (SELECT state FROM public.cash_settlement_queue WHERE id = qid) <> 'settled' THEN
    RAISE EXCEPTION '3: the case was not marked settled';
  END IF;
  -- the shop's notice names the two amounts separately
  SELECT data INTO v FROM public.notifications
   WHERE user_id = mo AND type = 'cash_settled_for_shop' ORDER BY created_at DESC LIMIT 1;
  IF v IS NULL OR (v->>'goods_cash')::numeric <> 100 OR (v->>'commission')::numeric <> 3.00 THEN
    RAISE EXCEPTION '3: the shop notice does not name both amounts separately (%)', COALESCE(v::text,'null');
  END IF;

  -- 4. the dispute moves no money and does not re-block the captain
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', mo, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_dispute_admin_settlement(ob, 'الكاش مجاش');
  PERFORM set_config('role', 'none', true);
  IF (v->>'ok')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION '4: the shop could not dispute inside the window (%)', v::text;
  END IF;
  IF (SELECT status FROM public.driver_obligations WHERE id = ob) <> 'disputed' THEN
    RAISE EXCEPTION '4: the obligation did not reopen to disputed';
  END IF;
  SELECT count(*) INTO v_n FROM public.merchant_commission_ledger
   WHERE order_id = o AND kind = 'commission_reversal';
  IF v_n <> 0 THEN
    RAISE EXCEPTION '4: the dispute moved money (% reversals) - money follows the ruling', v_n;
  END IF;
  IF to_regprocedure('public.driver_block_reason(uuid,numeric)') IS NOT NULL THEN
    IF public.driver_block_reason(d) IS NOT NULL THEN
      RAISE EXCEPTION '4: the dispute re-blocked the captain we just released (%)',
        public.driver_block_reason(d)::text;
    END IF;
  END IF;

  -- 5. a second dispute is refused
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_dispute_admin_settlement(ob, 'تاني');
  PERFORM set_config('role', 'none', true);
  IF (v->>'ok')::boolean IS TRUE OR v->>'code' <> 'ALREADY_DISPUTED' THEN
    RAISE EXCEPTION '5: a second dispute was not refused (%)', v::text;
  END IF;

  -- 6. the ruling for the shop
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', ow, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_resolve_cash_dispute(qid, false, 'shop never got the cash');
  PERFORM set_config('role', 'none', true);
  IF (v->>'ok')::boolean IS NOT TRUE OR v->>'reversal' <> 'reversed' THEN
    RAISE EXCEPTION '6: the ruling did not reverse (%)', v::text;
  END IF;
  SELECT count(*), COALESCE(sum(amount), 0) INTO v_n, v_amt
    FROM public.merchant_commission_ledger WHERE order_id = o AND kind = 'commission_reversal';
  IF v_n <> 1 OR v_amt <> 3.00 THEN
    RAISE EXCEPTION '6: reversal rows %, total %, expected one row of +3.00', v_n, v_amt;
  END IF;
  SELECT due_at INTO v_due FROM public.driver_obligations WHERE id = ob;
  IF (SELECT status FROM public.driver_obligations WHERE id = ob) <> 'open'
     OR (SELECT settled_via FROM public.driver_obligations WHERE id = ob) IS NOT NULL
     OR v_due < now() + interval '110 minutes' OR v_due > now() + interval '130 minutes' THEN
    RAISE EXCEPTION '6: the debt did not come back with one 2-hour window (status %, due %)',
      (SELECT status FROM public.driver_obligations WHERE id = ob), v_due;
  END IF;
  IF (SELECT driver_confirmed_at FROM public.direct_handoffs WHERE order_id = o) IS NOT NULL THEN
    RAISE EXCEPTION '6: the stamp the ruling found false was not cleared';
  END IF;
  IF (SELECT resolution FROM public.cash_settlement_queue WHERE id = qid) <> 'shop_refunded' THEN
    RAISE EXCEPTION '6: the case does not record the ruling';
  END IF;

  -- 7. a ruling cannot be re-run
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_resolve_cash_dispute(qid, false, 'again');
  PERFORM set_config('role', 'none', true);
  IF (v->>'ok')::boolean IS TRUE OR v->>'code' <> 'INVALID_STATE' THEN
    RAISE EXCEPTION '7: a second ruling was not refused (%)', v::text;
  END IF;
END $$;

-- 8. the already-reversed edge: a reversal that already exists is reported, never posted twice
DO $$
DECLARE
  cu uuid := gen_random_uuid();
  mo uuid := gen_random_uuid();
  du uuid := gen_random_uuid();
  ow uuid := gen_random_uuid();
  m uuid := gen_random_uuid();
  d uuid := gen_random_uuid();
  o uuid := gen_random_uuid();
  ob uuid := gen_random_uuid();
  qid uuid;
  v jsonb;
  v_n integer;
BEGIN
  INSERT INTO auth.users(id,email) SELECT z, z::text || '@example.invalid' FROM unnest(ARRAY[cu, mo, du, ow]) z;
  INSERT INTO public.users(id,email,role,full_name,phone)
    VALUES (cu, cu::text || '@example.invalid', 'customer', 'C2', '+2010602' || lpad((random()*99999)::int::text,5,'0')),
           (mo, mo::text || '@example.invalid', 'merchant', 'M2', '+2010602' || lpad((random()*99999)::int::text,5,'0')),
           (du, du::text || '@example.invalid', 'driver',   'D2', '+2010602' || lpad((random()*99999)::int::text,5,'0')),
           (ow, ow::text || '@example.invalid', 'owner',    'O2', '+2010602' || lpad((random()*99999)::int::text,5,'0'))
  -- handle_new_user() fires on the auth.users insert above and creates each public.users row as a
  -- customer with no region, so a plain ON CONFLICT DO NOTHING would keep that default and the
  -- fixture would run as customers. The fixture sets what it needs here, as the other suites do:
  -- _is_owner_uid() is only "role = 'owner'", and the scoped-admin case needs the region.
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, full_name = EXCLUDED.full_name;
  INSERT INTO public.merchants(id, owner_user_id, name, status, delivery_fee, latitude, longitude)
    VALUES (m, mo, 'Fixture Shop 1174b', 'active', 20, 30.0, 31.0);
  INSERT INTO public.drivers(id, user_id, full_name, status, is_verified, is_active, accepts_deliveries)
    VALUES (d, du, 'Fixture Captain 2', 'online', true, true, true);
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, subtotal, delivery_fee, discount,
                            total_amount, payment_method, delivery_latitude, delivery_longitude)
    VALUES (o, cu, m, d, 'delivered', 200, 20, 0, 220, 'cash', 30.1, 31.1);
  INSERT INTO public.direct_handoffs(order_id, merchant_id, driver_id, amount, state, driver_confirmed_at)
    VALUES (o, m, d, 200, 'driver_confirmed', now() - interval '78 hours');
  INSERT INTO public.driver_obligations(id, driver_id, merchant_id, order_id, kind, amount, currency, owed_to, status, due_at)
    VALUES (ob, d, m, o, 'goods', 200, 'EGP', 'merchant', 'open', now() - interval '80 hours');

  PERFORM public._cash_settlement_queue_sweep();
  SELECT id INTO qid FROM public.cash_settlement_queue WHERE obligation_id = ob;

  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', ow, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
  PERFORM public.admin_settle_for_shop(qid, 'fixture');
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', mo, 'role', 'authenticated')::text, true);
  PERFORM public.merchant_dispute_admin_settlement(ob, 'الكاش مجاش');

  -- a reversal for this order already exists (say, from a cancelled order)
  PERFORM set_config('role', 'none', true);
  PERFORM public._mwallet_post(m, 'commission_reversal', 6.00, o, 'pre-existing reversal', NULL);

  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', ow, 'role', 'authenticated')::text, true);
  v := public.admin_resolve_cash_dispute(qid, false, 'shop never got the cash');
  PERFORM set_config('role', 'none', true);
  IF v->>'reversal' IS DISTINCT FROM 'already_reversed' THEN
    RAISE EXCEPTION '8: an existing reversal was reported as % (it must be already_reversed)', v->>'reversal';
  END IF;
  SELECT count(*) INTO v_n FROM public.merchant_commission_ledger
   WHERE order_id = o AND kind = 'commission_reversal';
  IF v_n <> 1 THEN
    RAISE EXCEPTION '8: % reversal rows, expected the one that already existed', v_n;
  END IF;
END $$;
-- 9. authority and separation of duty. is_admin() alone is not authority to move a captain's debt,
-- and the admin who settled a case may not rule on the objection to it.
DO $$
DECLARE
  cu uuid := gen_random_uuid();
  mo uuid := gen_random_uuid();
  du uuid := gen_random_uuid();
  ow uuid := gen_random_uuid();
  ad uuid := gen_random_uuid();
  ad2 uuid := gen_random_uuid();
  rg uuid := gen_random_uuid();
  m uuid := gen_random_uuid();
  d uuid := gen_random_uuid();
  o uuid := gen_random_uuid();
  ob uuid := gen_random_uuid();
  o2 uuid := gen_random_uuid();
  ob2 uuid := gen_random_uuid();
  qid uuid;
  qid2 uuid;
  v jsonb;
BEGIN
  INSERT INTO public.regions(id, code, type, name_ar) VALUES (rg, 'TEST-1174-RG', 'governorate', 'منطقة تجريبية');
  -- 1449: a shop's region is resolved from the shop's own coordinates now, not its owner's stored region, so the
  -- fixture region needs a boundary and the shop needs to stand inside it. The box is in empty ocean
  -- rather than over Egypt so no boundary from the real geo data can win the tie (1383's idiom).
  INSERT INTO public.geo_admin_boundaries(region_id, level, geometry, source, source_ref)
    VALUES (rg, 2, ST_Multi(ST_MakeEnvelope(39.999, -30.001, 40.001, -29.999, 4326)),
            'zz1449', 'zz1449-1174');
  INSERT INTO auth.users(id,email) SELECT z, z::text || '@example.invalid' FROM unnest(ARRAY[cu, mo, du, ow, ad, ad2]) z;
  INSERT INTO public.users(id,email,role,full_name,phone,region_id)
    VALUES (cu,  cu::text  || '@example.invalid', 'customer', 'C3',  '+2010603' || lpad((random()*99999)::int::text,5,'0'), NULL),
           (mo,  mo::text  || '@example.invalid', 'merchant', 'M3',  '+2010603' || lpad((random()*99999)::int::text,5,'0'), rg),
           (du,  du::text  || '@example.invalid', 'driver',   'D3',  '+2010603' || lpad((random()*99999)::int::text,5,'0'), rg),
           (ow,  ow::text  || '@example.invalid', 'owner',    'O3',  '+2010603' || lpad((random()*99999)::int::text,5,'0'), NULL),
           (ad,  ad::text  || '@example.invalid', 'admin',    'A3',  '+2010603' || lpad((random()*99999)::int::text,5,'0'), rg),
           (ad2, ad2::text || '@example.invalid', 'admin',    'A3b', '+2010603' || lpad((random()*99999)::int::text,5,'0'), rg)
  -- handle_new_user() fires on the auth.users insert above and creates each public.users row as a
  -- customer with no region, so a plain ON CONFLICT DO NOTHING would keep that default and the
  -- fixture would run as customers. The fixture sets what it needs here, as the other suites do:
  -- _is_owner_uid() is only "role = 'owner'", and the scoped-admin case needs the region.
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, full_name = EXCLUDED.full_name,
                                 region_id = EXCLUDED.region_id;
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active) VALUES (ad, ow, true), (ad2, ow, true);
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope) VALUES (ad, rg, 'self'), (ad2, rg, 'self');
  -- ad holds both codes in his region; ad2 holds none.
  INSERT INTO public.admin_permission_grants(admin_id, permission, granted_by, region_id)
    VALUES (ad, 'FINANCIAL_SETTLEMENT_APPROVE', ow, rg),
           (ad, 'ESCALATION_RESOLVE', ow, rg);

  INSERT INTO public.merchants(id, owner_user_id, name, status, delivery_fee, latitude, longitude)
    VALUES (m, mo, 'Fixture Shop 1174c', 'active', 20, -30.0, 40.0);
  INSERT INTO public.drivers(id, user_id, full_name, status, is_verified, is_active, accepts_deliveries)
    VALUES (d, du, 'Fixture Captain 3', 'online', true, true, true);
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, subtotal, delivery_fee, discount,
                            total_amount, payment_method, delivery_latitude, delivery_longitude)
    VALUES (o,  cu, m, d, 'delivered', 100, 20, 0, 120, 'cash', 30.1, 31.1),
           (o2, cu, m, d, 'delivered', 100, 20, 0, 120, 'cash', 30.1, 31.1);
  INSERT INTO public.direct_handoffs(order_id, merchant_id, driver_id, amount, state, driver_confirmed_at)
    VALUES (o,  m, d, 100, 'driver_confirmed', now() - interval '78 hours'),
           (o2, m, d, 100, 'driver_confirmed', now() - interval '78 hours');
  INSERT INTO public.driver_obligations(id, driver_id, merchant_id, order_id, kind, amount, currency, owed_to, status, due_at)
    VALUES (ob,  d, m, o,  'goods', 100, 'EGP', 'merchant', 'open', now() - interval '80 hours'),
           (ob2, d, m, o2, 'goods', 100, 'EGP', 'merchant', 'open', now() - interval '80 hours');

  PERFORM public._cash_settlement_queue_sweep();
  SELECT id INTO qid  FROM public.cash_settlement_queue WHERE obligation_id = ob;
  SELECT id INTO qid2 FROM public.cash_settlement_queue WHERE obligation_id = ob2;
  IF qid IS NULL OR qid2 IS NULL THEN
    RAISE EXCEPTION '9: the sweep did not open both cases';
  END IF;

  -- an admin with the region but no grant cannot settle
  PERFORM set_config('request.jwt.claim.sub', ad2::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', ad2, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_settle_for_shop(qid2, 'no grant');
  IF (v->>'ok')::boolean IS TRUE OR v->>'code' <> 'FORBIDDEN' THEN
    RAISE EXCEPTION '9: an admin without the permission settled a case (%)', v::text;
  END IF;

  -- the granted admin settles inside his region
  PERFORM set_config('request.jwt.claim.sub', ad::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', ad, 'role', 'authenticated')::text, true);
  v := public.admin_settle_for_shop(qid, 'granted');
  PERFORM set_config('role', 'none', true);
  IF (v->>'ok')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION '9: a granted admin in the region could not settle (%)', v::text;
  END IF;

  -- the shop disputes, and the same admin may not rule on it
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', mo, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_dispute_admin_settlement(ob, 'الكاش مجاش');
  IF (v->>'ok')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION '9: the shop could not dispute (%)', v::text;
  END IF;
  PERFORM set_config('request.jwt.claim.sub', ad::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', ad, 'role', 'authenticated')::text, true);
  v := public.admin_resolve_cash_dispute(qid, false, 'same admin');
  PERFORM set_config('role', 'none', true);
  IF (v->>'ok')::boolean IS TRUE OR v->>'code' <> 'SEPARATION_OF_DUTY' THEN
    RAISE EXCEPTION '9: the settling admin ruled on his own settlement (%)', v::text;
  END IF;

  -- the owner may rule on it
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', ow, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_resolve_cash_dispute(qid, false, 'owner ruling');
  PERFORM set_config('role', 'none', true);
  IF (v->>'ok')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION '9: the owner could not rule (%)', v::text;
  END IF;
END $$;

ROLLBACK;
