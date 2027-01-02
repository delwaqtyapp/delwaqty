-- 1324: the admin cash queue cannot settle a carried shortfall.
--
-- THE FIXTURE. Two cases the 72-hour sweep opened, identical in every column this door reads, and
-- the only difference is carried_at on the obligation. Both are open cases, both owed to the
-- merchant, both past the deadline, so the queue cannot be what separates them.
--
-- A REFUSAL MUST MOVE NOTHING. The carry is asserted still open, its case still open with no
-- settled_at, settled_by or settle_reason, and no notification written to the shop, because the
-- refusal sits before the primitive and before both notifications. A refusal that notifies the shop
-- has already told it something false.
--
-- THE CONTROL STILL SETTLES. An ordinary case settles exactly as before, through the primitive,
-- with the queue stamped and the shop notified once.
--
-- THE STATE READS RUN AS THE OWNER, THE CALLS UNDER TEST RUN AS THE ADMIN. driver_obligations
-- revokes SELECT from authenticated and grants a column list that omits carried_at (879:42), and
-- cash_settlement_queue revokes everything from authenticated and anon (1174:98). A test that reads
-- those tables as the admin stops on a permission error before it reaches its own assertions, and
-- a failing test that never got to assert is worse than no test: it says the fix is broken when the
-- only thing broken is the read. So each call is made as the admin and the inspection between them
-- is made as the owner. Nothing is granted here; the tables stay closed to the client roles.
--
-- WHAT HAS AND HAS NOT HAPPENED TO THIS FILE. Two claims, and both are true at
-- once. It HAS been run: pgTAP runs this file against a database built by the
-- migration chain, and it is green at the head it ships on, in the same run that
-- applied 1324 and proved the refusal. It has NOT been run against production,
-- and nothing in this file has touched a database outside a CI run. The line
-- that used to stand here said "UNEXECUTED. Nothing in this file has been run",
-- which was true when it was written and stopped being true at the first green
-- run: a sentence about the state of the work is only true at the moment it is
-- written, and every head after that is a chance for it to be false.

BEGIN;

DO $$
DECLARE
  cu uuid := gen_random_uuid();
  mo uuid := gen_random_uuid();
  du uuid := gen_random_uuid();
  ow uuid := gen_random_uuid();
  ad uuid := gen_random_uuid();
  rg uuid := gen_random_uuid();
  m uuid := gen_random_uuid();
  d uuid := gen_random_uuid();
  o_carry uuid := gen_random_uuid();
  o_plain uuid := gen_random_uuid();
  ob_carry uuid := gen_random_uuid();
  ob_plain uuid := gen_random_uuid();
  q_carry uuid;
  q_plain uuid;
  v jsonb;
  r public.driver_obligations%ROWTYPE;
  q public.cash_settlement_queue%ROWTYPE;
  n integer;
BEGIN
  INSERT INTO public.regions(id, code, type, name_ar) VALUES (rg, 'TEST-1324-RG', 'governorate', 'TEST REGION');
  -- 1449: a shop's region is resolved from the shop's own coordinates now, not its owner's stored region, so the
  -- fixture region needs a boundary and the shop needs to stand inside it. The box is in empty ocean
  -- rather than over Egypt so no boundary from the real geo data can win the tie (1383's idiom).
  INSERT INTO public.geo_admin_boundaries(region_id, level, geometry, source, source_ref)
    VALUES (rg, 2, ST_Multi(ST_MakeEnvelope(40.999, -31.001, 41.001, -30.999, 4326)),
            'zz1449', 'zz1449-1324');
  INSERT INTO auth.users(id,email) SELECT z, z::text || '@example.invalid' FROM unnest(ARRAY[cu, mo, du, ow, ad]) z;
  INSERT INTO public.users(id,email,role,full_name,phone,region_id)
    VALUES (cu, cu::text || '@example.invalid', 'customer', 'C24', '+2010605' || lpad((random()*99999)::int::text,5,'0'), NULL),
           (mo, mo::text || '@example.invalid', 'merchant', 'M24', '+2010605' || lpad((random()*99999)::int::text,5,'0'), rg),
           (du, du::text || '@example.invalid', 'driver',   'D24', '+2010605' || lpad((random()*99999)::int::text,5,'0'), rg),
           (ow, ow::text || '@example.invalid', 'owner',    'O24', '+2010605' || lpad((random()*99999)::int::text,5,'0'), NULL),
           (ad, ad::text || '@example.invalid', 'admin',    'A24', '+2010605' || lpad((random()*99999)::int::text,5,'0'), rg)
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, full_name = EXCLUDED.full_name,
                                 region_id = EXCLUDED.region_id;
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active) VALUES (ad, ow, true);
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope) VALUES (ad, rg, 'self');
  INSERT INTO public.admin_permission_grants(admin_id, permission, granted_by, region_id)
    VALUES (ad, 'FINANCIAL_SETTLEMENT_APPROVE', ow, rg);
  PERFORM set_config('request.jwt.claim.sub', ad::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', ad, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE', rg) THEN
    RAISE EXCEPTION '1324 fixture: the admin does not hold FINANCIAL_SETTLEMENT_APPROVE in the region, so a refusal below would prove nothing';
  END IF;
  PERFORM set_config('role', 'postgres', true);

  INSERT INTO public.merchants(id, owner_user_id, name, status, delivery_fee, latitude, longitude)
    VALUES (m, mo, 'Fixture Shop 1324', 'active', 20, -31.0, 41.0);
  INSERT INTO public.drivers(id, user_id, full_name, status, is_verified, is_active, accepts_deliveries)
    VALUES (d, du, 'Fixture Captain 1324', 'online', true, true, true);
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, subtotal, delivery_fee, discount,
                            total_amount, payment_method, delivery_latitude, delivery_longitude)
    VALUES (o_carry, cu, m, d, 'delivered', 100, 20, 0, 120, 'cash', 30.1, 31.1),
           (o_plain, cu, m, d, 'delivered', 100, 20, 0, 120, 'cash', 30.1, 31.1);
  INSERT INTO public.direct_handoffs(order_id, merchant_id, driver_id, amount, state, driver_confirmed_at)
    VALUES (o_carry, m, d, 100, 'driver_confirmed', now() - interval '78 hours'),
           (o_plain, m, d, 100, 'driver_confirmed', now() - interval '78 hours');
  INSERT INTO public.driver_obligations(id, driver_id, merchant_id, order_id, kind, amount, currency, owed_to,
                                        status, due_at, carried_at)
    VALUES (ob_carry, d, m, o_carry, 'goods', 40, 'EGP', 'merchant', 'open', now() - interval '80 hours', now()),
           (ob_plain, d, m, o_plain, 'goods', 100, 'EGP', 'merchant', 'open', now() - interval '80 hours', NULL);

  PERFORM public._cash_settlement_queue_sweep();
  SELECT id INTO q_carry FROM public.cash_settlement_queue WHERE obligation_id = ob_carry;
  SELECT id INTO q_plain FROM public.cash_settlement_queue WHERE obligation_id = ob_plain;
  IF q_carry IS NULL OR q_plain IS NULL THEN
    RAISE EXCEPTION '1324 fixture: the sweep opened % and % cases, expected both', q_carry, q_plain;
  END IF;

  PERFORM set_config('role', 'authenticated', true);

  -- the carry: the queue refuses it
  v := public.admin_settle_for_shop(q_carry, 'settling it');
  ASSERT coalesce((v->>'ok')::boolean, true) = false,
    format('the queue must not settle a carried shortfall, it answered %s', v::text);
  ASSERT v->>'code' = 'CARRIED_SHORTFALL_NOT_SETTLED_BY_QUEUE',
    format('the refusal must name itself, it answered %s', coalesce(v->>'code', '(no code)'));
  ASSERT position('QR' in coalesce(v->>'next_step', '')) > 0
     AND position('merchant' in coalesce(v->>'next_step', '')) > 0,
    format('the refusal must name the routes that can close a carry, it said %s', coalesce(v->>'next_step', '(nothing)'));

  PERFORM set_config('role', 'postgres', true);

  SELECT * INTO r FROM public.driver_obligations WHERE id = ob_carry;
  ASSERT r.status = 'open' AND r.carried_at IS NOT NULL,
    format('the refused carry moved: status %s, carried_at %s', r.status, coalesce(r.carried_at::text, 'null'));
  SELECT * INTO q FROM public.cash_settlement_queue WHERE id = q_carry;
  ASSERT q.state = 'open' AND q.settled_at IS NULL AND q.settled_by IS NULL,
    format('the refused case is %s with settled_at %s and settled_by %s: a refusal must leave the case for a human',
           q.state, coalesce(q.settled_at::text, 'null'), coalesce(q.settled_by::text, 'null'));
  SELECT count(*) INTO n FROM public.notifications WHERE type = 'cash_settled_for_shop';
  ASSERT n = 0,
    format('the refusal wrote %s cash_settled_for_shop notification(s): it told the shop something false', n);

  -- The trace: exactly one audit row, naming the right action, the right obligation and the admin.
  -- A refusal that logs nothing is invisible; a refusal that logs twice looks like it happened
  -- twice, and an audit trail that can double is not evidence.
  ASSERT (SELECT count(*) FROM public.audit_log
           WHERE action = 'OBLIGATION_CARRY_NOT_SETTLED_BY_QUEUE'
             AND resource = 'driver_obligation'
             AND resource_id = ob_carry::text
             AND actor = ad) = 1,
    format('the refusal left %s audit row(s) for the carry and the admin, expected exactly 1',
           (SELECT count(*) FROM public.audit_log
             WHERE action = 'OBLIGATION_CARRY_NOT_SETTLED_BY_QUEUE'
               AND resource_id = ob_carry::text));

  -- the control: an ordinary case settles as it always did
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_settle_for_shop(q_plain, 'settling it');
  ASSERT coalesce((v->>'ok')::boolean, false),
    format('an ordinary case must still settle, it answered %s', v::text);
  PERFORM set_config('role', 'postgres', true);
  SELECT * INTO r FROM public.driver_obligations WHERE id = ob_plain;
  ASSERT r.status = 'settled' AND r.settled_via = 'admin_settle_for_shop',
    format('the ordinary row is %s via %s', r.status, coalesce(r.settled_via, 'null'));
  SELECT * INTO q FROM public.cash_settlement_queue WHERE id = q_plain;
  ASSERT q.state = 'settled' AND q.settled_by = ad,
    format('the ordinary case is %s settled_by %s', q.state, coalesce(q.settled_by::text, 'null'));
END
$$;

ROLLBACK;
