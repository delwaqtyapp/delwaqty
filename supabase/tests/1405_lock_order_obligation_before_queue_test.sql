-- 1405: the obligation row is locked before the queue row, in both admin doors.
--
-- WHAT THIS FILE PROVES, in three parts.
--
-- Part one is the cheap guard: each of the three doors still carries both lock clauses at all, so
-- a body that lost one of them - or a reorder that dropped the queue lock instead of moving it -
-- is caught where the other pgTAP files run. Presence is asserted here and order is not: a
-- clause's offset in the source string is not the order locks are taken, and an assertion that
-- reads offsets as order would pass a body whose locks run the other way behind a branch.
--
-- Part two is behaviour: the reorder changed which row is locked first and nothing else, so every
-- answer the doors give is the answer they gave before, in the same precedence. A closed case
-- over a closed obligation still answers INVALID_STATE (the state check still runs first), an
-- open case over a closed obligation still answers NOT_OPEN, a carry is still refused by the
-- queue, a dispute still opens, an uphold still closes it, a refund still reopens the debt with
-- its closure attribution kept and waives the carry the overturned settlement created, and the
-- settler still cannot judge his own settlement.
--
-- Part three is the race, staged in two sessions because that is the only shape that can produce
-- the deadlock this file exists to kill (the 1338 race file's shape). Session A (this one) takes
-- the obligation row FOR UPDATE, standing in for merchant_dispute_admin_settlement mid-flight.
-- Session B (dblink) calls admin_settle_for_shop as the admin. Three observations, and the pass
-- is all three together: B is in flight and the server reports it waiting on a lock (the
-- interleaving really happened); A then locks the queue row FOR UPDATE NOWAIT from its own open
-- transaction and succeeds, which is only possible if B took the obligation first and is waiting
-- there - under the old order B holds the queue row and the probe raises lock_not_available; and
-- after A commits, B's settlement completes and returns ok, so the new order serialises instead
-- of deadlocking. "B was blocked" alone would pass while measuring nothing (B could be blocked
-- on anything); the NOWAIT probe is the observation that locates the wait.
--
-- THE RACE FIXTURE IS COMMITTED, so the second connection can see it, which is why part three
-- does not wrap itself in BEGIN ... ROLLBACK. Every row it creates has a fixed 1405 id, the setup
-- refuses to start on a database still carrying an earlier run (DIRTY1405RACE), and the cleanup
-- deletes every table the settlement writes, not just the fixtures: _749_settle_obligation posts
-- both commission legs and writes cash and platform rows keyed by bare ids no foreign key ties
-- to the fixtures, and the wallet posters insert ON CONFLICT DO NOTHING, so a leftover would let
-- a rerun re-post one leg onto a carried balance while the other silently no-ops - and still
-- print a pass, because the lock order it measures is unaffected. The cleanup runs with
-- session_replication_role = replica for its length because the commission ledgers are
-- append-only by trigger; those triggers are right and these rows are fixtures on a throwaway
-- database, which is the one place that trade is allowed.
--
-- IF THE SECOND CONNECTION CANNOT BE OPENED the file fails rather than passing quietly. The
-- second session has its own throwaway login for the reason 1338's file states: pg_hba demands a
-- password on every route, and the only password in reach is the harness's own, which a SQL file
-- cannot read. The role is granted `authenticated` so the door is executable by it, and carries a
-- lock_timeout so a staging mistake fails named instead of hanging the job. CI drops leftover
-- zz_*_probe logins after the suite whether this file passed or failed.
--
-- WHAT HAS AND HAS NOT HAPPENED TO THIS FILE. It HAS been run: pgTAP runs this file against a
-- database built by the migration chain, in the same run that applied 1405. It has NOT been run
-- against production, and nothing in this file has touched a database outside a CI run. The race
-- part's red world is the pre-1405 body: on it, session B takes the queue row first and session
-- A's NOWAIT probe raises lock_not_available, which is the assertion that fails there.

-- ─── part one: both locks survive in all three doors ───────────────────────────────────────────
DO $presence$
DECLARE
  c_ob constant text := 'driver_obligations WHERE id = q.obligation_id FOR UPDATE';
  c_q constant text := 'cash_settlement_queue WHERE id = p_queue_id FOR UPDATE';
  c_ob_d constant text := 'driver_obligations WHERE id = p_obligation_id FOR UPDATE';
  c_q_d constant text := 'cash_settlement_queue WHERE obligation_id = v_ob.id FOR UPDATE';
  v text;
BEGIN
  SELECT prosrc INTO v FROM pg_proc WHERE oid = 'public.admin_settle_for_shop(uuid,text)'::regprocedure;
  IF v IS NULL THEN
    RAISE EXCEPTION '1405 test: admin_settle_for_shop is missing';
  END IF;
  IF position(c_ob in v) = 0 OR position(c_q in v) = 0 THEN
    RAISE EXCEPTION '1405 test: admin_settle_for_shop does not carry both locks, so the race below would measure a body with one of them missing';
  END IF;

  SELECT prosrc INTO v FROM pg_proc WHERE oid = 'public.admin_resolve_cash_dispute(uuid,boolean,text)'::regprocedure;
  IF v IS NULL THEN
    RAISE EXCEPTION '1405 test: admin_resolve_cash_dispute is missing';
  END IF;
  IF position(c_ob in v) = 0 OR position(c_q in v) = 0 THEN
    RAISE EXCEPTION '1405 test: admin_resolve_cash_dispute does not carry both locks';
  END IF;

  SELECT prosrc INTO v FROM pg_proc WHERE oid = 'public.merchant_dispute_admin_settlement(uuid,text)'::regprocedure;
  IF v IS NULL THEN
    RAISE EXCEPTION '1405 test: merchant_dispute_admin_settlement is missing';
  END IF;
  IF position(c_ob_d in v) = 0 OR position(c_q_d in v) = 0 THEN
    RAISE EXCEPTION '1405 test: merchant_dispute_admin_settlement does not carry both locks, so the order the other two doors were reordered into cannot be checked against it at all';
  END IF;
END
$presence$;

-- ─── part two: the doors answer what they always answered ──────────────────────────────────────
BEGIN;

DO $behaviour$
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
  o1 uuid := gen_random_uuid();
  o2 uuid := gen_random_uuid();
  o3 uuid := gen_random_uuid();
  o4 uuid := gen_random_uuid();
  o5 uuid := gen_random_uuid();
  ob1 uuid := gen_random_uuid();
  ob2 uuid := gen_random_uuid();
  ob3 uuid := gen_random_uuid();
  ob4 uuid := gen_random_uuid();
  ob5 uuid := gen_random_uuid();
  ob5c uuid := gen_random_uuid();
  q1 uuid; q2 uuid; q3 uuid; q4 uuid; q5 uuid;
  v jsonb;
  v_comm numeric;
  r public.driver_obligations%ROWTYPE;
  q public.cash_settlement_queue%ROWTYPE;
BEGIN
  INSERT INTO public.regions(id, code, type, name_ar) VALUES (rg, 'TEST-1405-RG', 'governorate', 'TEST REGION');
  -- 1449: the shop's authority region is its own point now, not its owner's stored region, so the fixture
  -- region needs a boundary and the shop must stand inside it. Empty ocean, so no real boundary can win the
  -- tie and the fixture cannot pass by accident of geography.
  INSERT INTO public.geo_admin_boundaries(region_id, level, geometry, source, source_ref)
    VALUES (rg, 2, ST_Multi(ST_MakeEnvelope(51.999, -42.001, 52.001, -41.999, 4326)), 'zz1449', 'zz1449-1405');
  INSERT INTO auth.users(id,email) SELECT z, z::text || '@example.invalid' FROM unnest(ARRAY[cu, mo, du, ow, ad, ad2]) z;
  INSERT INTO public.users(id,email,role,full_name,phone,region_id)
    VALUES (cu, cu::text || '@example.invalid', 'customer', 'C05', '+2010605' || lpad((random()*99999)::int::text,5,'0'), NULL),
           (mo, mo::text || '@example.invalid', 'merchant', 'M05', '+2010605' || lpad((random()*99999)::int::text,5,'0'), rg),
           (du, du::text || '@example.invalid', 'driver',   'D05', '+2010605' || lpad((random()*99999)::int::text,5,'0'), rg),
           (ow, ow::text || '@example.invalid', 'owner',    'O05', '+2010605' || lpad((random()*99999)::int::text,5,'0'), NULL),
           (ad, ad::text || '@example.invalid', 'admin',    'A05', '+2010605' || lpad((random()*99999)::int::text,5,'0'), rg),
           (ad2, ad2::text || '@example.invalid', 'admin',  'A05B', '+2010605' || lpad((random()*99999)::int::text,5,'0'), rg)
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, full_name = EXCLUDED.full_name,
                                 region_id = EXCLUDED.region_id;
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active) VALUES (ad, ow, true), (ad2, ow, true);
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope) VALUES (ad, rg, 'self'), (ad2, rg, 'self');
  INSERT INTO public.admin_permission_grants(admin_id, permission, granted_by, region_id)
    VALUES (ad, 'FINANCIAL_SETTLEMENT_APPROVE', ow, rg),
           (ad, 'ESCALATION_RESOLVE', ow, rg),
           (ad2, 'ESCALATION_RESOLVE', ow, rg);
  PERFORM set_config('request.jwt.claim.sub', ad::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', ad, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE', rg) THEN
    RAISE EXCEPTION '1405 fixture: the admin does not hold FINANCIAL_SETTLEMENT_APPROVE in the region, so a refusal below would prove nothing';
  END IF;
  PERFORM set_config('role', 'postgres', true);

  INSERT INTO public.merchants(id, owner_user_id, name, status, delivery_fee, latitude, longitude)
    VALUES (m, mo, 'Fixture Shop 1405', 'active', 20, -42.0, 52.0);
  INSERT INTO public.drivers(id, user_id, full_name, status, is_verified, is_active, accepts_deliveries)
    VALUES (d, du, 'Fixture Captain 1405', 'online', true, true, true);
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, subtotal, delivery_fee, discount,
                            total_amount, payment_method, delivery_latitude, delivery_longitude)
    VALUES (o1, cu, m, d, 'delivered', 100, 20, 0, 120, 'cash', 30.1, 31.1),
           (o2, cu, m, d, 'delivered', 100, 20, 0, 120, 'cash', 30.1, 31.1),
           (o3, cu, m, d, 'delivered', 100, 20, 0, 120, 'cash', 30.1, 31.1),
           (o4, cu, m, d, 'delivered', 100, 20, 0, 120, 'cash', 30.1, 31.1),
           (o5, cu, m, d, 'delivered', 100, 20, 0, 120, 'cash', 30.1, 31.1);
  INSERT INTO public.direct_handoffs(order_id, merchant_id, driver_id, amount, state, driver_confirmed_at)
    VALUES (o1, m, d, 100, 'driver_confirmed', now() - interval '78 hours'),
           (o2, m, d, 100, 'driver_confirmed', now() - interval '78 hours'),
           (o3, m, d, 100, 'driver_confirmed', now() - interval '78 hours'),
           (o4, m, d, 100, 'driver_confirmed', now() - interval '78 hours'),
           (o5, m, d, 100, 'driver_confirmed', now() - interval '78 hours');
  INSERT INTO public.driver_obligations(id, driver_id, merchant_id, order_id, kind, amount, currency, owed_to,
                                        status, due_at, carried_at)
    VALUES (ob1, d, m, o1, 'goods', 100, 'EGP', 'merchant', 'open', now() - interval '80 hours', NULL),
           (ob2, d, m, o2, 'goods', 40, 'EGP', 'merchant', 'open', now() - interval '80 hours', now()),
           (ob3, d, m, o3, 'goods', 100, 'EGP', 'merchant', 'open', now() - interval '80 hours', NULL),
           (ob4, d, m, o4, 'goods', 100, 'EGP', 'merchant', 'open', now() - interval '80 hours', NULL),
           (ob5, d, m, o5, 'goods', 100, 'EGP', 'merchant', 'open', now() - interval '80 hours', NULL);

  PERFORM public._cash_settlement_queue_sweep();
  SELECT id INTO q1 FROM public.cash_settlement_queue WHERE obligation_id = ob1;
  SELECT id INTO q2 FROM public.cash_settlement_queue WHERE obligation_id = ob2;
  SELECT id INTO q3 FROM public.cash_settlement_queue WHERE obligation_id = ob3;
  SELECT id INTO q4 FROM public.cash_settlement_queue WHERE obligation_id = ob4;
  SELECT id INTO q5 FROM public.cash_settlement_queue WHERE obligation_id = ob5;
  IF q1 IS NULL OR q2 IS NULL OR q3 IS NULL OR q4 IS NULL OR q5 IS NULL THEN
    RAISE EXCEPTION '1405 fixture: the sweep opened %, %, %, %, %, expected all five', q1, q2, q3, q4, q5;
  END IF;

  -- NOT_FOUND and FORBIDDEN, before any lock matters.
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_settle_for_shop(gen_random_uuid(), 'no such case');
  ASSERT v->>'code' = 'NOT_FOUND',
    format('a case that does not exist must answer NOT_FOUND, it answered %s', v::text);
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', mo, 'role', 'authenticated')::text, true);
  v := public.admin_settle_for_shop(q1, 'merchant trying to settle');
  ASSERT v->>'code' = 'FORBIDDEN',
    format('a caller without the financial permission must answer FORBIDDEN, it answered %s', v::text);
  PERFORM set_config('request.jwt.claim.sub', ad::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', ad, 'role', 'authenticated')::text, true);

  -- The carry is still refused by the queue, and the refusal still writes nothing but its trace.
  v := public.admin_settle_for_shop(q2, 'settling it');
  ASSERT v->>'code' = 'CARRIED_SHORTFALL_NOT_SETTLED_BY_QUEUE',
    format('the queue must still refuse a carried shortfall, it answered %s', v::text);
  PERFORM set_config('role', 'postgres', true);
  SELECT * INTO r FROM public.driver_obligations WHERE id = ob2;
  ASSERT r.status = 'open',
    format('the refused carry moved: status %s', r.status);
  SELECT * INTO q FROM public.cash_settlement_queue WHERE id = q2;
  ASSERT q.state = 'open' AND q.settled_at IS NULL,
    format('the refused case is %s with settled_at %s: a refusal must leave the case for a human', q.state, coalesce(q.settled_at::text, 'null'));

  -- NOT_OPEN: an open case over an obligation that is no longer open. The obligation is closed
  -- by fixture surgery because every door that closes one also stamps its case, and the state
  -- this check exists for is the one where they disagree.
  UPDATE public.driver_obligations
     SET status = 'settled', settled_at = now(), settled_via = 'fixture',
         settled_amount = amount, actual_amount = amount, shortfall = 0
   WHERE id = ob3;
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_settle_for_shop(q3, 'settling it');
  ASSERT v->>'code' = 'NOT_OPEN',
    format('an open case over a closed obligation must answer NOT_OPEN, it answered %s', v::text);

  -- The ordinary case still settles, and settling it again answers INVALID_STATE: the case is
  -- closed and the obligation is closed, and the state check still runs first.
  v := public.admin_settle_for_shop(q1, 'settling it');
  ASSERT coalesce((v->>'ok')::boolean, false),
    format('an ordinary case must still settle, it answered %s', v::text);
  v := public.admin_settle_for_shop(q1, 'settling it twice');
  ASSERT v->>'code' = 'INVALID_STATE',
    format('a closed case over a closed obligation must answer INVALID_STATE, not NOT_OPEN: the reorder must not flip the precedence. It answered %s', v::text);
  PERFORM set_config('role', 'postgres', true);
  SELECT * INTO r FROM public.driver_obligations WHERE id = ob1;
  ASSERT r.status = 'settled' AND r.settled_via = 'admin_settle_for_shop',
    format('the ordinary row is %s via %s', r.status, coalesce(r.settled_via, 'null'));
  SELECT * INTO q FROM public.cash_settlement_queue WHERE id = q1;
  ASSERT q.state = 'settled' AND q.settled_by = ad,
    format('the ordinary case is %s settled_by %s', q.state, coalesce(q.settled_by::text, 'null'));

  -- Dispute, separation of duty, uphold.
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', mo, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_dispute_admin_settlement(ob4, 'the cash never arrived');
  ASSERT v->>'code' = 'NOT_AN_ADMIN_SETTLEMENT',
    format('an obligation the admin never settled cannot be disputed as one, it answered %s', v::text);
  PERFORM set_config('request.jwt.claim.sub', ad::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', ad, 'role', 'authenticated')::text, true);
  v := public.admin_settle_for_shop(q4, 'settling it');
  ASSERT coalesce((v->>'ok')::boolean, false),
    format('the dispute fixture case must settle first, it answered %s', v::text);
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', mo, 'role', 'authenticated')::text, true);
  v := public.merchant_dispute_admin_settlement(ob4, 'the cash never arrived');
  ASSERT coalesce((v->>'ok')::boolean, false) AND v->>'state' = 'disputed',
    format('the merchant dispute must open, it answered %s', v::text);
  PERFORM set_config('request.jwt.claim.sub', ad::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', ad, 'role', 'authenticated')::text, true);
  v := public.admin_resolve_cash_dispute(q4, true, 'upholding my own settlement');
  ASSERT v->>'code' = 'SEPARATION_OF_DUTY',
    format('the settler must not judge the objection to his own settlement, it answered %s', v::text);
  PERFORM set_config('request.jwt.claim.sub', ad2::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', ad2, 'role', 'authenticated')::text, true);
  v := public.admin_resolve_cash_dispute(q4, true, 'the handover stands');
  ASSERT coalesce((v->>'ok')::boolean, false) AND v->>'resolution' = 'settlement_upheld',
    format('the uphold must close the dispute, it answered %s', v::text);
  PERFORM set_config('role', 'postgres', true);
  SELECT * INTO r FROM public.driver_obligations WHERE id = ob4;
  ASSERT r.status = 'settled',
    format('the upheld row is %s, expected settled', r.status);
  SELECT * INTO q FROM public.cash_settlement_queue WHERE id = q4;
  ASSERT q.state = 'resolved' AND q.resolution = 'settlement_upheld' AND q.resolved_by = ad2,
    format('the upheld case is %s / %s resolved_by %s', q.state, coalesce(q.resolution, 'null'), coalesce(q.resolved_by::text, 'null'));

  -- Dispute, refund: the debt reopens with its closure kept, the commission goes back once, and
  -- the carry the overturned settlement created is waived rather than charged twice. The carry
  -- row is attached by fixture surgery because _749 creates one only on a shortfall settlement,
  -- and the state under test is the reopen path's handling of it.
  PERFORM set_config('request.jwt.claim.sub', ad::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', ad, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_settle_for_shop(q5, 'settling it');
  ASSERT coalesce((v->>'ok')::boolean, false),
    format('the refund fixture case must settle first, it answered %s', v::text);
  v_comm := coalesce((v->>'commission')::numeric, 0);
  PERFORM set_config('role', 'postgres', true);
  INSERT INTO public.driver_obligations(id, driver_id, merchant_id, order_id, kind, amount, currency, owed_to,
                                        status, due_at, carried_at, carried_from_obligation_id)
    VALUES (ob5c, d, m, o5, 'goods', 30, 'EGP', 'merchant', 'open', now() + interval '1 day', now(), ob5);
  UPDATE public.driver_obligations SET shortfall_carry_id = ob5c WHERE id = ob5;
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', mo, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_dispute_admin_settlement(ob5, 'only part of the cash arrived');
  ASSERT coalesce((v->>'ok')::boolean, false),
    format('the refund dispute must open, it answered %s', v::text);
  PERFORM set_config('request.jwt.claim.sub', ad2::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', ad2, 'role', 'authenticated')::text, true);
  v := public.admin_resolve_cash_dispute(q5, false, 'the shop is right');
  ASSERT coalesce((v->>'ok')::boolean, false) AND v->>'resolution' = 'shop_refunded',
    format('the refund must close the dispute for the shop, it answered %s', v::text);
  IF v_comm > 0 THEN
    ASSERT v->>'reversal' = 'reversed',
      format('the settle posted commission %s, so the refund must reverse it and say so; it answered reversal %s', v_comm, coalesce(v->>'reversal', 'null'));
  END IF;
  PERFORM set_config('role', 'postgres', true);
  SELECT * INTO r FROM public.driver_obligations WHERE id = ob5;
  ASSERT r.status = 'open' AND r.prior_settled_via = 'admin_settle_for_shop' AND r.reopened_at IS NOT NULL
     AND r.settled_at IS NULL,
    format('the reopened row is %s prior_via %s reopened_at %s settled_at %s: reopening is legitimate, erasing the closure is not',
           r.status, coalesce(r.prior_settled_via, 'null'), coalesce(r.reopened_at::text, 'null'), coalesce(r.settled_at::text, 'null'));
  SELECT * INTO r FROM public.driver_obligations WHERE id = ob5c;
  ASSERT r.status = 'waived',
    format('the carry the overturned settlement created is %s, expected waived: leaving it open charges the captain twice', r.status);
  SELECT * INTO q FROM public.cash_settlement_queue WHERE id = q5;
  ASSERT q.state = 'resolved' AND q.resolution = 'shop_refunded',
    format('the refunded case is %s / %s', q.state, coalesce(q.resolution, 'null'));
  ASSERT (SELECT driver_confirmed_at FROM public.direct_handoffs WHERE order_id = o5) IS NULL,
    'the handover stamp the ruling found false must be cleared so the gate can see the truth again';
END
$behaviour$;

ROLLBACK;

-- ─── part three: the race ──────────────────────────────────────────────────────────────────────
CREATE EXTENSION IF NOT EXISTS dblink;

DO $role$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'zz_1405_probe') THEN
    CREATE ROLE zz_1405_probe LOGIN PASSWORD 'zz_1405_probe';
  ELSE
    ALTER ROLE zz_1405_probe LOGIN PASSWORD 'zz_1405_probe';
  END IF;
  GRANT authenticated TO zz_1405_probe;
END
$role$;

DO $dirty$
DECLARE
  v_dirty text := '';
  v_n integer;
BEGIN
  SELECT count(*) INTO v_n FROM public.regions WHERE id = '14050000-0000-4000-8000-000000000001';
  IF v_n > 0 THEN v_dirty := v_dirty || 'regions '; END IF;
  SELECT count(*) INTO v_n FROM auth.users
   WHERE id IN ('14050000-0000-4000-8000-000000000002','14050000-0000-4000-8000-000000000003',
                '14050000-0000-4000-8000-000000000004','14050000-0000-4000-8000-000000000005',
                '14050000-0000-4000-8000-00000000000b');
  IF v_n > 0 THEN v_dirty := v_dirty || 'auth.users '; END IF;
  SELECT count(*) INTO v_n FROM public.merchants WHERE id = '14050000-0000-4000-8000-000000000006';
  IF v_n > 0 THEN v_dirty := v_dirty || 'merchants '; END IF;
  SELECT count(*) INTO v_n FROM public.drivers WHERE id = '14050000-0000-4000-8000-000000000007';
  IF v_n > 0 THEN v_dirty := v_dirty || 'drivers '; END IF;
  SELECT count(*) INTO v_n FROM public.orders WHERE id = '14050000-0000-4000-8000-000000000008';
  IF v_n > 0 THEN v_dirty := v_dirty || 'orders '; END IF;
  SELECT count(*) INTO v_n FROM public.driver_obligations WHERE id = '14050000-0000-4000-8000-000000000009';
  IF v_n > 0 THEN v_dirty := v_dirty || 'driver_obligations '; END IF;
  SELECT count(*) INTO v_n FROM public.cash_settlement_queue WHERE id = '14050000-0000-4000-8000-00000000000a';
  IF v_n > 0 THEN v_dirty := v_dirty || 'cash_settlement_queue '; END IF;
  SELECT count(*) INTO v_n FROM public.driver_commission_ledger
   WHERE order_id = '14050000-0000-4000-8000-000000000008' OR driver_id = '14050000-0000-4000-8000-000000000007';
  IF v_n > 0 THEN v_dirty := v_dirty || 'driver_commission_ledger '; END IF;
  SELECT count(*) INTO v_n FROM public.merchant_commission_ledger
   WHERE order_id = '14050000-0000-4000-8000-000000000008' OR merchant_id = '14050000-0000-4000-8000-000000000006';
  IF v_n > 0 THEN v_dirty := v_dirty || 'merchant_commission_ledger '; END IF;
  SELECT count(*) INTO v_n FROM public.merchant_cash_balances WHERE merchant_id = '14050000-0000-4000-8000-000000000006';
  IF v_n > 0 THEN v_dirty := v_dirty || 'merchant_cash_balances '; END IF;
  SELECT count(*) INTO v_n FROM public.merchant_cash_ledger
   WHERE order_id = '14050000-0000-4000-8000-000000000008' OR merchant_id = '14050000-0000-4000-8000-000000000006';
  IF v_n > 0 THEN v_dirty := v_dirty || 'merchant_cash_ledger '; END IF;
  SELECT count(*) INTO v_n FROM public.platform_commissions WHERE reference_id = '14050000-0000-4000-8000-000000000008';
  IF v_n > 0 THEN v_dirty := v_dirty || 'platform_commissions '; END IF;
  SELECT count(*) INTO v_n FROM public.driver_commission_accounts WHERE driver_id = '14050000-0000-4000-8000-000000000007';
  IF v_n > 0 THEN v_dirty := v_dirty || 'driver_commission_accounts '; END IF;
  SELECT count(*) INTO v_n FROM public.merchant_commission_accounts WHERE merchant_id = '14050000-0000-4000-8000-000000000006';
  IF v_n > 0 THEN v_dirty := v_dirty || 'merchant_commission_accounts '; END IF;
  SELECT count(*) INTO v_n FROM public.driver_wallet_notices WHERE driver_id = '14050000-0000-4000-8000-000000000007';
  IF v_n > 0 THEN v_dirty := v_dirty || 'driver_wallet_notices '; END IF;
  SELECT count(*) INTO v_n FROM public.notifications
   WHERE user_id IN ('14050000-0000-4000-8000-000000000002','14050000-0000-4000-8000-000000000003',
                     '14050000-0000-4000-8000-000000000004','14050000-0000-4000-8000-000000000005',
                     '14050000-0000-4000-8000-00000000000b');
  IF v_n > 0 THEN v_dirty := v_dirty || 'notifications '; END IF;

  IF v_dirty <> '' THEN
    RAISE EXCEPTION 'DIRTY1405RACE: fixtures from an earlier run are still present in: %. A run on this database would measure the previous run''s balances, so nothing was inserted. The cleanup at the end of this file is the remedy; run it and run again.', btrim(v_dirty);
  END IF;
END
$dirty$;

DO $fx$
BEGIN
  INSERT INTO public.regions(id, code, type, name_ar)
    VALUES ('14050000-0000-4000-8000-000000000001', 'TEST-1405-RACE', 'governorate', 'TEST RACE REGION');
  -- 1449: the shop's authority region is its own point now, not its owner's stored region, so the fixture
  -- region needs a boundary and the shop must stand inside it. Empty ocean, so no real boundary can win the
  -- tie and the fixture cannot pass by accident of geography.
  INSERT INTO public.geo_admin_boundaries(region_id, level, geometry, source, source_ref)
    VALUES ('14050000-0000-4000-8000-000000000001', 2,
            ST_Multi(ST_MakeEnvelope(52.999, -43.001, 53.001, -42.999, 4326)), 'zz1449', 'zz1449-1405-race');
  INSERT INTO auth.users(id, email)
    SELECT z, z::text || '@example.invalid' FROM unnest(ARRAY[
      '14050000-0000-4000-8000-000000000002'::uuid,
      '14050000-0000-4000-8000-000000000003'::uuid,
      '14050000-0000-4000-8000-000000000004'::uuid,
      '14050000-0000-4000-8000-000000000005'::uuid,
      '14050000-0000-4000-8000-00000000000b'::uuid]) z;
  INSERT INTO public.users(id, email, role, full_name, phone, region_id)
    VALUES
      ('14050000-0000-4000-8000-000000000002', '14050000-0000-4000-8000-000000000002@example.invalid', 'owner',    'R1405 Owner',   '+201060514500', NULL),
      ('14050000-0000-4000-8000-000000000003', '14050000-0000-4000-8000-000000000003@example.invalid', 'admin',    'R1405 Admin',   '+201060514501', '14050000-0000-4000-8000-000000000001'),
      ('14050000-0000-4000-8000-000000000004', '14050000-0000-4000-8000-000000000004@example.invalid', 'merchant', 'R1405 Merchant','+201060514502', '14050000-0000-4000-8000-000000000001'),
      ('14050000-0000-4000-8000-000000000005', '14050000-0000-4000-8000-000000000005@example.invalid', 'driver',   'R1405 Captain', '+201060514503', '14050000-0000-4000-8000-000000000001'),
      ('14050000-0000-4000-8000-00000000000b', '14050000-0000-4000-8000-00000000000b@example.invalid', 'customer', 'R1405 Customer','+201060514504', NULL)
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, full_name = EXCLUDED.full_name,
                                  region_id = EXCLUDED.region_id;
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active)
    VALUES ('14050000-0000-4000-8000-000000000003', '14050000-0000-4000-8000-000000000002', true);
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope)
    VALUES ('14050000-0000-4000-8000-000000000003', '14050000-0000-4000-8000-000000000001', 'self');
  INSERT INTO public.admin_permission_grants(admin_id, permission, granted_by, region_id)
    VALUES ('14050000-0000-4000-8000-000000000003', 'FINANCIAL_SETTLEMENT_APPROVE',
            '14050000-0000-4000-8000-000000000002', '14050000-0000-4000-8000-000000000001');
  INSERT INTO public.merchants(id, owner_user_id, name, status, delivery_fee, latitude, longitude)
    VALUES ('14050000-0000-4000-8000-000000000006', '14050000-0000-4000-8000-000000000004',
            'R1405 Shop', 'active', 20, -43.0, 53.0);
  INSERT INTO public.drivers(id, user_id, full_name, status, is_verified, is_active, accepts_deliveries)
    VALUES ('14050000-0000-4000-8000-000000000007', '14050000-0000-4000-8000-000000000005',
            'R1405 Captain', 'online', true, true, true);
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, subtotal, delivery_fee, discount,
                            total_amount, payment_method, delivery_latitude, delivery_longitude)
    VALUES ('14050000-0000-4000-8000-000000000008', '14050000-0000-4000-8000-00000000000b',
            '14050000-0000-4000-8000-000000000006', '14050000-0000-4000-8000-000000000007',
            'delivered', 100, 20, 0, 120, 'cash', 30.1, 31.1);
  INSERT INTO public.direct_handoffs(order_id, merchant_id, driver_id, amount, state, driver_confirmed_at)
    VALUES ('14050000-0000-4000-8000-000000000008', '14050000-0000-4000-8000-000000000006',
            '14050000-0000-4000-8000-000000000007', 100, 'driver_confirmed', now() - interval '78 hours');
  INSERT INTO public.driver_obligations(id, driver_id, merchant_id, order_id, kind, amount, currency, owed_to,
                                        status, due_at, carried_at)
    VALUES ('14050000-0000-4000-8000-000000000009', '14050000-0000-4000-8000-000000000007',
            '14050000-0000-4000-8000-000000000006', '14050000-0000-4000-8000-000000000008',
            'goods', 100, 'EGP', 'merchant', 'open', now() - interval '80 hours', NULL);
  -- The case row is inserted directly rather than swept: a sweep would introduce the very timing
  -- this race is measuring.
  INSERT INTO public.cash_settlement_queue(id, obligation_id, merchant_id, driver_id, order_id, amount, state)
    VALUES ('14050000-0000-4000-8000-00000000000a', '14050000-0000-4000-8000-000000000009',
            '14050000-0000-4000-8000-000000000006', '14050000-0000-4000-8000-000000000007',
            '14050000-0000-4000-8000-000000000008', 100, 'open');
END
$fx$;

CREATE TEMP TABLE zz_1405_race (k text PRIMARY KEY, v text);
INSERT INTO zz_1405_race(k, v) VALUES
  ('q',    '14050000-0000-4000-8000-00000000000a'),
  ('ob',   '14050000-0000-4000-8000-000000000009'),
  ('ad',   '14050000-0000-4000-8000-000000000003'),
  ('conn', 'host=' || coalesce(host(inet_server_addr()), 'localhost')
           || ' port=' || current_setting('port')
           || ' dbname=' || current_database()
           || ' user=zz_1405_probe password=zz_1405_probe');

SELECT dblink_connect('zz1405', (SELECT v FROM zz_1405_race WHERE k = 'conn'));

-- Session B is prepared before the lock is taken, so that nothing but the obligation lock itself
-- can be what blocks: the claim that makes the door treat this caller as the admin, and a bound
-- on how long it may wait for the row.
SELECT dblink_exec('zz1405', format('SET request.jwt.claim.sub = %L', (SELECT v FROM zz_1405_race WHERE k = 'ad')));
SELECT dblink_exec('zz1405', format('SET request.jwt.claims = %L',
  json_build_object('sub', (SELECT v FROM zz_1405_race WHERE k = 'ad'), 'role', 'authenticated')::text));
SELECT dblink_exec('zz1405', 'SET ROLE authenticated');
SELECT dblink_exec('zz1405', 'SET lock_timeout = ''20s''');
SELECT dblink_exec('zz1405', 'SET statement_timeout = ''25s''');
INSERT INTO zz_1405_race(k, v)
SELECT 'bpid', pid::text FROM dblink('zz1405', 'select pg_backend_pid()') AS t(pid int);

-- Session A takes the obligation row and holds it, as merchant_dispute_admin_settlement does
-- before it reaches for the queue row.
BEGIN;
SELECT 1 FROM public.driver_obligations
 WHERE id = (SELECT v::uuid FROM zz_1405_race WHERE k = 'ob') FOR UPDATE;

-- Session B runs the settlement. It reads the case unlocked, passes authority, and then waits -
-- on the obligation lock (1405's order) or holding the queue row and waiting on the obligation
-- (the old order). The probe below tells the two apart.
SELECT dblink_send_query('zz1405', format(
  'SELECT public.admin_settle_for_shop(%L::uuid, %L)::text',
  (SELECT v FROM zz_1405_race WHERE k = 'q'),
  'race: settle while the obligation row is held'));

SELECT pg_sleep(1);

-- THE ASSERTIONS THAT MAKE THIS A RACE: B is in flight, the server reports that backend as
-- waiting on a lock, and the queue row is still free from A's own transaction.
DO $busy$
DECLARE
  v_bpid integer;
  v_wait_type text;
  v_wait_event text;
BEGIN
  SELECT v::integer INTO v_bpid FROM zz_1405_race WHERE k = 'bpid';
  ASSERT dblink_is_busy('zz1405') = 1,
    'the second session is not even in flight, so this file did not stage the interleaving it claims to stage; every assertion below would be about a sequence, not a race';
  SELECT wait_event_type, wait_event INTO v_wait_type, v_wait_event
    FROM pg_stat_activity WHERE pid = v_bpid;
  ASSERT v_wait_type = 'Lock',
    format('the second session is in flight but is not waiting on a lock (wait_event_type %s, wait_event %s), so this file did not stage the interleaving it claims to stage',
           coalesce(v_wait_type, '<no row for that backend>'), coalesce(v_wait_event, '<none>'));
END
$busy$;

DO $probe$
BEGIN
  PERFORM 1 FROM public.cash_settlement_queue
   WHERE id = (SELECT v::uuid FROM zz_1405_race WHERE k = 'q') FOR UPDATE NOWAIT;
EXCEPTION WHEN lock_not_available THEN
  RAISE EXCEPTION '1405 race: the blocked settler already holds the queue row, so admin_settle_for_shop took the queue before the obligation - the deadlock order 1405 removes is still the order this body runs';
END
$probe$;

-- A lets go. B takes the obligation, then the queue, and settles.
COMMIT;

DO $wait$
DECLARE i integer := 0;
BEGIN
  WHILE dblink_is_busy('zz1405') = 1 AND i < 60 LOOP
    PERFORM pg_sleep(0.5);
    i := i + 1;
  END LOOP;
  ASSERT dblink_is_busy('zz1405') = 0,
    'the second session never came back within 30 seconds, so the ruling cannot be read and this test proves nothing';
END
$wait$;

CREATE TEMP TABLE zz_1405_answer AS
  SELECT result FROM dblink_get_result('zz1405') AS t(result text);

SELECT dblink_disconnect('zz1405');

DO $check$
DECLARE
  v text;
BEGIN
  SELECT result INTO v FROM zz_1405_answer;
  ASSERT v IS NOT NULL,
    'the second session returned no row at all, so the call it was asked to make did not complete';
  ASSERT position('"ok": true' in v) > 0,
    format('the settlement that waited on the obligation did not complete once the row was released: it answered %s. The new order serialises; it does not deadlock and it does not refuse', v);
  ASSERT (SELECT state FROM public.cash_settlement_queue WHERE id = '14050000-0000-4000-8000-00000000000a') = 'settled',
    format('the case is %s after the race, expected settled',
           (SELECT state FROM public.cash_settlement_queue WHERE id = '14050000-0000-4000-8000-00000000000a'));
  ASSERT (SELECT status FROM public.driver_obligations WHERE id = '14050000-0000-4000-8000-000000000009') = 'settled',
    format('the obligation is %s after the race, expected settled',
           (SELECT status FROM public.driver_obligations WHERE id = '14050000-0000-4000-8000-000000000009'));
  ASSERT (SELECT settled_by FROM public.cash_settlement_queue WHERE id = '14050000-0000-4000-8000-00000000000a')
         = '14050000-0000-4000-8000-000000000003'::uuid,
    'the case does not name the admin who settled it';
END
$check$;

-- ─── cleanup: every table the settlement writes, then the fixtures ─────────────────────────────
SET session_replication_role = replica;
DO $clean$
BEGIN
  DELETE FROM public.notifications
   WHERE user_id IN ('14050000-0000-4000-8000-000000000002', '14050000-0000-4000-8000-000000000003',
                     '14050000-0000-4000-8000-000000000004', '14050000-0000-4000-8000-000000000005',
                     '14050000-0000-4000-8000-00000000000b');
  DELETE FROM public.platform_commissions
   WHERE reference_id = '14050000-0000-4000-8000-000000000008';
  DELETE FROM public.merchant_cash_ledger
   WHERE order_id = '14050000-0000-4000-8000-000000000008'
      OR merchant_id = '14050000-0000-4000-8000-000000000006';
  DELETE FROM public.merchant_cash_balances
   WHERE merchant_id = '14050000-0000-4000-8000-000000000006';
  DELETE FROM public.driver_commission_ledger
   WHERE order_id = '14050000-0000-4000-8000-000000000008'
      OR driver_id = '14050000-0000-4000-8000-000000000007';
  DELETE FROM public.merchant_commission_ledger
   WHERE order_id = '14050000-0000-4000-8000-000000000008'
      OR merchant_id = '14050000-0000-4000-8000-000000000006';
  DELETE FROM public.driver_commission_accounts
   WHERE driver_id = '14050000-0000-4000-8000-000000000007';
  DELETE FROM public.merchant_commission_accounts
   WHERE merchant_id = '14050000-0000-4000-8000-000000000006';
  DELETE FROM public.driver_wallet_notices
   WHERE driver_id = '14050000-0000-4000-8000-000000000007';
  DELETE FROM public.cash_settlement_queue
   WHERE id = '14050000-0000-4000-8000-00000000000a';
  DELETE FROM public.driver_obligations
   WHERE id = '14050000-0000-4000-8000-000000000009';
  DELETE FROM public.direct_handoffs
   WHERE order_id = '14050000-0000-4000-8000-000000000008';
  DELETE FROM public.orders
   WHERE id = '14050000-0000-4000-8000-000000000008';
  DELETE FROM public.drivers
   WHERE id = '14050000-0000-4000-8000-000000000007';
  DELETE FROM public.merchants
   WHERE id = '14050000-0000-4000-8000-000000000006';
  DELETE FROM public.admin_permission_grants
   WHERE admin_id = '14050000-0000-4000-8000-000000000003';
  DELETE FROM public.admin_region_assignments
   WHERE admin_id = '14050000-0000-4000-8000-000000000003';
  DELETE FROM public.admin_management
   WHERE admin_id = '14050000-0000-4000-8000-000000000003';
  DELETE FROM public.users
   WHERE id IN ('14050000-0000-4000-8000-000000000002', '14050000-0000-4000-8000-000000000003',
                '14050000-0000-4000-8000-000000000004', '14050000-0000-4000-8000-000000000005',
                '14050000-0000-4000-8000-00000000000b');
  DELETE FROM auth.users
   WHERE id IN ('14050000-0000-4000-8000-000000000002', '14050000-0000-4000-8000-000000000003',
                '14050000-0000-4000-8000-000000000004', '14050000-0000-4000-8000-000000000005',
                '14050000-0000-4000-8000-00000000000b');
  DELETE FROM public.regions
   WHERE id = '14050000-0000-4000-8000-000000000001';
END
$clean$;
RESET session_replication_role;

DROP TABLE zz_1405_answer;
DROP TABLE zz_1405_race;

DO $droprole$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'zz_1405_probe') THEN
    DROP ROLE zz_1405_probe;
  END IF;
END
$droprole$;
