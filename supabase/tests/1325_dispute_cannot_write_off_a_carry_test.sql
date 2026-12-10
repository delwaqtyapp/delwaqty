-- 1325: a carried shortfall cannot be written off from the dispute screen.
--
-- THE FIXTURE. Two disputed cases, identical in every column the ruling reads, and the only
-- difference is carried_at on the obligation. If the refusal were keyed on the queue state, the
-- amount, the merchant or the settled_by, the control would move too and the assertions say so.
--
-- A REFUSAL MUST MOVE NOTHING ABOUT THE MONEY. The carry is asserted still open, still carrying its
-- marker, with its queue row still disputed and no resolved_at, because the refusal sits before the
-- first write. A refusal that resolves the case it refused is a refusal that quietly closed a case.
--
-- A REFUSAL MUST LEAVE A TRACE. It writes one audit row naming the admin and the obligation, because
-- the money being safe is not the whole requirement: a run of admins trying to write off carries has
-- to be visible. The assertion is on the row, its action, its resource and its actor, not on whether
-- something was written somewhere.
--
-- THE SAFE DIRECTION IS UNTOUCHED. Ruling for the shop on the same carry still works, because
-- reopening only ever restores a debt. That is the half of this door that must keep working, and
-- the guard is placed so that it cannot reach it.
--
-- THE FIXTURE ALSO PROVES AUTHORITY. The function answers FORBIDDEN when the admin lacks the
-- permission or the write scope in the shop's region, and a test that only asserts ok = false cannot
-- tell a guard refusal from a FORBIDDEN. The fixture makes the function's own two checks first and
-- raises when they fail, so a broken fixture fails at the fixture instead of passing every refusal
-- below for the wrong reason.
--
-- UNEXECUTED. Nothing in this file has been run.

BEGIN;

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
  o_carry uuid := gen_random_uuid();
  o_plain uuid := gen_random_uuid();
  ob_carry uuid := gen_random_uuid();
  ob_plain uuid := gen_random_uuid();
  q_carry uuid;
  q_plain uuid;
  v jsonb;
  r public.driver_obligations%ROWTYPE;
  q public.cash_settlement_queue%ROWTYPE;
BEGIN
  INSERT INTO public.regions(id, code, type, name_ar) VALUES (rg, 'TEST-1325-RG', 'governorate', 'TEST REGION');
  INSERT INTO auth.users(id,email) SELECT z, z::text || '@example.invalid' FROM unnest(ARRAY[cu, mo, du, ow, ad, ad2]) z;
  INSERT INTO public.users(id,email,role,full_name,phone,region_id)
    VALUES (cu, cu::text || '@example.invalid', 'customer', 'C25', '+2010604' || lpad((random()*99999)::int::text,5,'0'), NULL),
           (mo, mo::text || '@example.invalid', 'merchant', 'M25', '+2010604' || lpad((random()*99999)::int::text,5,'0'), rg),
           (du, du::text || '@example.invalid', 'driver',   'D25', '+2010604' || lpad((random()*99999)::int::text,5,'0'), rg),
           (ow, ow::text || '@example.invalid', 'owner',    'O25', '+2010604' || lpad((random()*99999)::int::text,5,'0'), NULL),
           (ad, ad::text || '@example.invalid', 'admin',    'A25', '+2010604' || lpad((random()*99999)::int::text,5,'0'), rg),
           (ad2,ad2::text|| '@example.invalid', 'admin',    'A25b','+2010604' || lpad((random()*99999)::int::text,5,'0'), rg)
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, full_name = EXCLUDED.full_name,
                                 region_id = EXCLUDED.region_id;
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active) VALUES (ad, ow, true), (ad2, ow, true);
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope) VALUES (ad, rg, 'self'), (ad2, rg, 'self');
  INSERT INTO public.admin_permission_grants(admin_id, permission, granted_by, region_id)
    VALUES (ad, 'FINANCIAL_SETTLEMENT_APPROVE', ow, rg),
           (ad, 'ESCALATION_RESOLVE', ow, rg);

  INSERT INTO public.merchants(id, owner_user_id, name, status, delivery_fee, latitude, longitude)
    VALUES (m, mo, 'Fixture Shop 1325', 'active', 20, 30.0, 31.0);
  INSERT INTO public.drivers(id, user_id, full_name, status, is_verified, is_active, accepts_deliveries)
    VALUES (d, du, 'Fixture Captain 1325', 'online', true, true, true);
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, subtotal, delivery_fee, discount,
                            total_amount, payment_method, delivery_latitude, delivery_longitude)
    VALUES (o_carry, cu, m, d, 'delivered', 100, 20, 0, 120, 'cash', 30.1, 31.1),
           (o_plain, cu, m, d, 'delivered', 100, 20, 0, 120, 'cash', 30.1, 31.1);
  INSERT INTO public.direct_handoffs(order_id, merchant_id, driver_id, amount, state, driver_confirmed_at)
    VALUES (o_carry, m, d, 100, 'driver_confirmed', now() - interval '78 hours'),
           (o_plain, m, d, 100, 'driver_confirmed', now() - interval '78 hours');
  -- The carry is the shape 1286 and 1289 write; the control differs only in carried_at.
  INSERT INTO public.driver_obligations(id, driver_id, merchant_id, order_id, kind, amount, currency, owed_to,
                                        status, due_at, carried_at)
    VALUES (ob_carry, d, m, o_carry, 'goods', 40, 'EGP', 'merchant', 'open', now() - interval '80 hours', now()),
           (ob_plain, d, m, o_plain, 'goods', 100, 'EGP', 'merchant', 'open', now() - interval '80 hours', NULL);

  PERFORM public._cash_settlement_queue_sweep();
  SELECT id INTO q_carry FROM public.cash_settlement_queue WHERE obligation_id = ob_carry;
  SELECT id INTO q_plain FROM public.cash_settlement_queue WHERE obligation_id = ob_plain;
  IF q_carry IS NULL OR q_plain IS NULL THEN
    RAISE EXCEPTION '1325 fixture: the sweep opened % and % cases, expected both', q_carry, q_plain;
  END IF;
  UPDATE public.cash_settlement_queue
     SET state = 'disputed', settled_by = ad2, settled_at = now() - interval '1 hour'
   WHERE id IN (q_carry, q_plain);

  PERFORM set_config('request.jwt.claim.sub', ad::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', ad, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);

  -- THE FIXTURE PROVES THE ADMIN CAN RULE BEFORE IT PROVES THE REFUSAL. A missing grant, a wrong
  -- region or no write scope turns every refusal below into a FORBIDDEN, and an assertion that only
  -- asks whether ok is false cannot tell a guard refusal from a FORBIDDEN. These are the two checks
  -- the function itself makes, called as the admin, so the fixture fails loudly instead of the
  -- refusals passing quietly for the wrong reason.
  IF NOT public.has_permission('ESCALATION_RESOLVE', rg) THEN
    RAISE EXCEPTION '1325 fixture: the admin does not hold ESCALATION_RESOLVE in the region, so every refusal below would be a FORBIDDEN';
  END IF;
  IF NOT public._admin_write_scope(rg) THEN
    RAISE EXCEPTION '1325 fixture: the admin has no write scope in the region, so every refusal below would be a FORBIDDEN';
  END IF;

  -- the carry: upholding is refused
  v := public.admin_resolve_cash_dispute(q_carry, true, 'uphold it');
  ASSERT coalesce((v->>'ok')::boolean, true) = false,
    format('upholding a settlement on a carried shortfall must be refused, it answered %s', v::text);
  ASSERT v->>'code' = 'CARRIED_SHORTFALL_NOT_UPHELD_BY_DISPUTE',
    format('the refusal must name itself, it answered %s', coalesce(v->>'code', '(no code)'));
  ASSERT (v->>'settled')::boolean IS FALSE,
    format('the refusal must not claim a settlement, it answered %s', v::text);
  ASSERT position('merchant' in coalesce(v->>'next_step', '')) > 0
     AND position('QR' in coalesce(v->>'next_step', '')) > 0,
    format('the refusal must name the routes that can close a carry, it said %s', coalesce(v->>'next_step', '(nothing)'));

  -- THE STATE READS RUN AS THE OWNER. `driver_obligations` revokes SELECT from authenticated and
  -- grants a column list that omits carried_at (879:42), and audit_log is not readable by that role
  -- either, so a test that inspects the rows as the admin stops on a permission error before it
  -- reaches its own assertions. The calls under test are made as the admin; the inspection between
  -- them is made as the owner. No grant is widened here.
  PERFORM set_config('role', 'postgres', true);

  SELECT * INTO r FROM public.driver_obligations WHERE id = ob_carry;
  ASSERT r.status = 'open' AND r.carried_at IS NOT NULL,
    format('the refused carry moved: status %s, carried_at %s', r.status, coalesce(r.carried_at::text, 'null'));
  SELECT * INTO q FROM public.cash_settlement_queue WHERE id = q_carry;
  ASSERT q.state = 'disputed' AND q.resolved_at IS NULL,
    format('the refused case is %s with resolved_at %s: a refusal must leave the case for a human',
           q.state, coalesce(q.resolved_at::text, 'null'));

  -- The trace: one row, the right action, the right obligation, and the admin who tried it.
  ASSERT (SELECT count(*) FROM public.audit_log
           WHERE action = 'OBLIGATION_CARRY_NOT_WRITTEN_OFF_BY_DISPUTE'
             AND resource = 'driver_obligation'
             AND resource_id = ob_carry::text
             AND actor = ad) = 1,
    format('the refusal left %s audit row(s) for the carry and the admin, expected exactly 1',
           (SELECT count(*) FROM public.audit_log
             WHERE action = 'OBLIGATION_CARRY_NOT_WRITTEN_OFF_BY_DISPUTE'
               AND resource_id = ob_carry::text));

  -- the control: an ordinary case upholds as it always did
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_resolve_cash_dispute(q_plain, true, 'uphold it');
  ASSERT coalesce((v->>'ok')::boolean, false),
    format('an ordinary case must still uphold, it answered %s', v::text);
  PERFORM set_config('role', 'postgres', true);
  SELECT * INTO r FROM public.driver_obligations WHERE id = ob_plain;
  ASSERT r.status = 'settled' AND r.settled_via = 'admin_cash_dispute_upheld',
    format('the ordinary row is %s via %s', r.status, coalesce(r.settled_via, 'null'));
  ASSERT r.settled_amount = 100 AND r.shortfall = 0,
    format('the ordinary closure stamped settled_amount %s and shortfall %s',
           coalesce(r.settled_amount::text, 'null'), coalesce(r.shortfall::text, 'null'));

  -- the safe direction still works on the carry
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_resolve_cash_dispute(q_carry, false, 'the cash never arrived');
  ASSERT coalesce((v->>'ok')::boolean, false),
    format('ruling for the shop on a carry must still work: reopening only restores a debt, it answered %s', v::text);
  PERFORM set_config('role', 'postgres', true);
  SELECT * INTO r FROM public.driver_obligations WHERE id = ob_carry;
  ASSERT r.status = 'open' AND r.carried_at IS NOT NULL,
    format('the carry after the ruling is %s with carried_at %s', r.status, coalesce(r.carried_at::text, 'null'));
END
$$;

ROLLBACK;
