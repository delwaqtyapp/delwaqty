-- 1332: a reopen records only a closure that happened.
--
-- THE DEFECT THIS FILE PINS. On master, ruling for the shop on a disputed case whose obligation was
-- never settled raises `23514 new row for relation "driver_obligations" violates check constraint
-- "driver_obligations_reopen_record_check"` (1289:315-318), because the reopen branch stamps
-- reopened_at and has no prior closure to record. The case cannot be closed by anyone. The first
-- assertion below is that the ruling completes at all, and it is first because that is the money:
-- a case nobody can close is a debt and a shop stuck in a queue together.
--
-- THE TWO FIXTURES DIFFER IN ONE THING: whether the obligation had been closed before the dispute.
-- ob_never is the shape the sweep opens on its own (status 'open', 72 hours overdue, carried_at
-- NULL, so 1325's carry guard is not in play); ob_closed was settled and then disputed. If the fix
-- were keyed on the queue state, the amount, the merchant or settled_by, the control would move too
-- and the assertions say so.
--
-- THE INVISIBILITY IS THE POINT OF THE SECOND HALF. On ob_never, after the fix, reopened_at stays
-- NULL and prior_settled_* stay NULL, so the row cannot say it went through a ruling. The audit row
-- is therefore the whole record, and the assertion is not that a row exists but that its payload
-- names the absence: prior_closure = false.
--
-- A FIX THAT PASSES BECAUSE THE BRANCH STOPPED RUNNING PROVES NOTHING. ob_closed is the control: it
-- must still record reopened_at, must still keep the closure it overturned in prior_settled_at, and
-- must write no without-closure line. Delete the branch and this half goes red.
--
-- THE FIXTURE ALSO PROVES AUTHORITY. The function answers FORBIDDEN when the admin lacks the
-- permission or the write scope in the shop's region, and a test that only asserts ok = false
-- cannot tell a refusal from a FORBIDDEN. The fixture makes the function's own two checks first and
-- raises when they fail.
--
-- THE READS RUN AS THE OWNER. driver_obligations revokes SELECT from authenticated and grants a
-- column list that omits carried_at (879:42), and audit_log is not readable by that role either, so
-- a test that inspects the rows as the admin stops on a permission error before it reaches its own
-- assertions. The calls under test are made as the admin; the inspection between them is made as
-- the owner. No grant is widened here.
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
  o_never uuid := gen_random_uuid();
  o_closed uuid := gen_random_uuid();
  ob_never uuid := gen_random_uuid();
  ob_closed uuid := gen_random_uuid();
  q_never uuid;
  q_closed uuid := gen_random_uuid();
  v_closed_settled_at timestamptz := now() - interval '2 hours';
  v_never_due_before timestamptz;
  v jsonb;
  r public.driver_obligations%ROWTYPE;
  q public.cash_settlement_queue%ROWTYPE;
  n integer;
BEGIN
  INSERT INTO public.regions(id, code, type, name_ar) VALUES (rg, 'TEST-1332-RG', 'governorate', 'TEST REGION');
  INSERT INTO auth.users(id,email) SELECT z, z::text || '@example.invalid' FROM unnest(ARRAY[cu, mo, du, ow, ad, ad2]) z;
  INSERT INTO public.users(id,email,role,full_name,phone,region_id)
    VALUES (cu, cu::text || '@example.invalid', 'customer', 'CN', '+2010605' || lpad((random()*99999)::int::text,5,'0'), NULL),
           (mo, mo::text || '@example.invalid', 'merchant', 'MN', '+2010605' || lpad((random()*99999)::int::text,5,'0'), rg),
           (du, du::text || '@example.invalid', 'driver',   'DN', '+2010605' || lpad((random()*99999)::int::text,5,'0'), rg),
           (ow, ow::text || '@example.invalid', 'owner',    'ON', '+2010605' || lpad((random()*99999)::int::text,5,'0'), NULL),
           (ad, ad::text || '@example.invalid', 'admin',    'AN', '+2010605' || lpad((random()*99999)::int::text,5,'0'), rg),
           (ad2,ad2::text|| '@example.invalid', 'admin',    'AN2','+2010605' || lpad((random()*99999)::int::text,5,'0'), rg)
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, full_name = EXCLUDED.full_name,
                                 region_id = EXCLUDED.region_id;
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active) VALUES (ad, ow, true), (ad2, ow, true);
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope) VALUES (ad, rg, 'self'), (ad2, rg, 'self');
  INSERT INTO public.admin_permission_grants(admin_id, permission, granted_by, region_id)
    VALUES (ad, 'FINANCIAL_SETTLEMENT_APPROVE', ow, rg),
           (ad, 'ESCALATION_RESOLVE', ow, rg);

  INSERT INTO public.merchants(id, owner_user_id, name, status, delivery_fee, latitude, longitude)
    VALUES (m, mo, 'Fixture Shop 1332', 'active', 20, 30.0, 31.0);
  INSERT INTO public.drivers(id, user_id, full_name, status, is_verified, is_active, accepts_deliveries)
    VALUES (d, du, 'Fixture Captain 1332', 'online', true, true, true);
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, subtotal, delivery_fee, discount,
                            total_amount, payment_method, delivery_latitude, delivery_longitude)
    VALUES (o_never, cu, m, d, 'delivered', 100, 20, 0, 120, 'cash', 30.1, 31.1),
           (o_closed, cu, m, d, 'delivered', 100, 20, 0, 120, 'cash', 30.1, 31.1);
  INSERT INTO public.direct_handoffs(order_id, merchant_id, driver_id, amount, state, driver_confirmed_at)
    VALUES (o_never, m, d, 100, 'driver_confirmed', now() - interval '78 hours'),
           (o_closed, m, d, 100, 'driver_confirmed', now() - interval '78 hours');

  -- ob_never: the shape the sweep opens on its own. Never closed, nothing carried.
  INSERT INTO public.driver_obligations(id, driver_id, merchant_id, order_id, kind, amount, currency, owed_to,
                                        status, due_at, carried_at)
    VALUES (ob_never, d, m, o_never, 'goods', 100, 'EGP', 'merchant', 'open',
            now() - interval '80 hours', NULL);
  -- ob_closed: closed by the merchant's own confirmation, then disputed. This is the control.
  INSERT INTO public.driver_obligations(id, driver_id, merchant_id, order_id, kind, amount, currency, owed_to,
                                        status, due_at, carried_at,
                                        settled_at, settled_via, settled_amount, actual_amount, shortfall)
    VALUES (ob_closed, d, m, o_closed, 'goods', 100, 'EGP', 'merchant', 'settled',
            now() - interval '80 hours', NULL,
            v_closed_settled_at, 'merchant_confirm_obligation_paid', 100, 100, 0);

  -- The sweep is the real path for ob_never, and using it is the point: a queue row opened by the
  -- sweep on an open obligation is the population this defect lives in.
  PERFORM public._cash_settlement_queue_sweep();
  SELECT id INTO q_never FROM public.cash_settlement_queue WHERE obligation_id = ob_never;
  IF q_never IS NULL THEN
    RAISE EXCEPTION '1332 fixture: the sweep opened no case for the open, overdue obligation, so the defect this file pins was never reachable';
  END IF;
  UPDATE public.cash_settlement_queue
     SET state = 'disputed', settled_by = ad2, settled_at = now() - interval '1 hour',
         disputed_at = now() - interval '1 hour', dispute_reason = 'fixture: the shop says the cash never arrived'
   WHERE id = q_never;

  -- The settled one is disputed by hand: the sweep only opens cases for obligations that are open.
  INSERT INTO public.cash_settlement_queue(id, obligation_id, merchant_id, driver_id, order_id, amount,
                                           state, settled_by, settled_at, disputed_at, dispute_reason)
    VALUES (q_closed, ob_closed, m, d, o_closed, 100, 'disputed', ad2, now() - interval '1 hour',
            now() - interval '1 hour', 'fixture: the shop disputes the settlement it confirmed');

  SELECT due_at INTO v_never_due_before FROM public.driver_obligations WHERE id = ob_never;

  PERFORM set_config('request.jwt.claim.sub', ad::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', ad, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);

  IF NOT public.has_permission('ESCALATION_RESOLVE', rg) THEN
    RAISE EXCEPTION '1332 fixture: the admin does not hold ESCALATION_RESOLVE in the region, so every call below would be a FORBIDDEN';
  END IF;
  IF NOT public._admin_write_scope(rg) THEN
    RAISE EXCEPTION '1332 fixture: the admin has no write scope in the region, so every call below would be a FORBIDDEN';
  END IF;

  -- ── the never-settled case: the ruling completes, and the row gains no closure ────────────────
  v := public.admin_resolve_cash_dispute(q_never, false, 'the cash never arrived');
  ASSERT coalesce((v->>'ok')::boolean, false) AND v->>'resolution' = 'shop_refunded',
    format('ruling for the shop on a never-settled case must complete, it answered %s. Before 1332 this raised 23514 on driver_obligations_reopen_record_check and the case could not be closed at all', v::text);

  PERFORM set_config('role', 'postgres', true);
  SELECT * INTO r FROM public.driver_obligations WHERE id = ob_never;
  ASSERT r.status = 'open',
    format('the never-settled obligation is %s after the ruling: it was open before and it is still owed', r.status);
  ASSERT r.due_at > v_never_due_before,
    format('the ruling did not move the window: due_at was %s and is %s, and the captain gets one more window', v_never_due_before, r.due_at);
  ASSERT r.reopened_at IS NULL,
    format('the never-settled row recorded a reopen at %s: nothing was ever closed, so there was nothing to reopen', r.reopened_at);
  ASSERT r.prior_settled_at IS NULL AND r.prior_settled_via IS NULL AND r.prior_settled_amount IS NULL,
    format('the never-settled row invented a closure: prior_settled_at %s, prior_settled_via %s, prior_settled_amount %s',
           coalesce(r.prior_settled_at::text, 'null'), coalesce(r.prior_settled_via, 'null'),
           coalesce(r.prior_settled_amount::text, 'null'));
  ASSERT r.settled_at IS NULL AND r.settled_via IS NULL AND r.settled_amount IS NULL,
    'the never-settled row is closed after a ruling that only restores a debt';

  -- The audit row is the whole record of that event, so it has to name the absence, not imply it.
  SELECT count(*) INTO n FROM public.audit_log
   WHERE action = 'OBLIGATION_REOPENED_WITHOUT_CLOSURE'
     AND resource = 'driver_obligation'
     AND resource_id = ob_never::text
     AND actor = ad;
  ASSERT n = 1,
    format('the ruling left %s without-closure audit row(s) for the obligation and the admin, expected exactly 1', n);
  ASSERT (SELECT after->>'prior_closure' FROM public.audit_log
           WHERE action = 'OBLIGATION_REOPENED_WITHOUT_CLOSURE' AND resource_id = ob_never::text
           ORDER BY created_at DESC LIMIT 1) = 'false',
    format('the audit row does not name the absence: prior_closure reads %s',
           coalesce((SELECT after->>'prior_closure' FROM public.audit_log
                      WHERE action = 'OBLIGATION_REOPENED_WITHOUT_CLOSURE' AND resource_id = ob_never::text
                      ORDER BY created_at DESC LIMIT 1), '(no payload)'));

  SELECT * INTO q FROM public.cash_settlement_queue WHERE id = q_never;
  ASSERT q.state = 'resolved' AND q.resolution = 'shop_refunded' AND q.resolved_at IS NOT NULL,
    format('the case the admin ruled on is %s / %s with resolved_at %s: the ruling must close the case it was made on',
           q.state, coalesce(q.resolution, 'null'), coalesce(q.resolved_at::text, 'null'));

  -- ── the control: a case whose obligation WAS closed still records the reopen ──────────────────
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_resolve_cash_dispute(q_closed, false, 'the settlement was wrong');
  ASSERT coalesce((v->>'ok')::boolean, false) AND v->>'resolution' = 'shop_refunded',
    format('ruling for the shop on a settled case must still work, it answered %s', v::text);

  PERFORM set_config('role', 'postgres', true);
  SELECT * INTO r FROM public.driver_obligations WHERE id = ob_closed;
  ASSERT r.status = 'open',
    format('the settled obligation is %s after the ruling, expected open', r.status);
  ASSERT r.reopened_at IS NOT NULL,
    'the control recorded no reopen: the branch stopped running, and a fix that passes because the branch stopped running proves nothing';
  ASSERT r.prior_settled_at = v_closed_settled_at AND r.prior_settled_via = 'merchant_confirm_obligation_paid',
    format('the control lost the closure it overturned: prior_settled_at %s, prior_settled_via %s',
           coalesce(r.prior_settled_at::text, 'null'), coalesce(r.prior_settled_via, 'null'));
  SELECT count(*) INTO n FROM public.audit_log
   WHERE action = 'OBLIGATION_REOPENED_WITHOUT_CLOSURE' AND resource_id = ob_closed::text;
  ASSERT n = 0,
    format('the control wrote %s without-closure audit row(s) on a row that HAD a closure, so the line no longer means what it says', n);
  -- The two paths must disagree about the reopen record and agree about the case: a ruling closes the
  -- case it was made on whichever shape the obligation had, and a queue row left disputed after a
  -- ruling is a case a human has to find twice.
  SELECT * INTO q FROM public.cash_settlement_queue WHERE id = q_closed;
  ASSERT q.state = 'resolved' AND q.resolution = 'shop_refunded' AND q.resolved_at IS NOT NULL,
    format('the control case is %s / %s with resolved_at %s: the two paths must agree about what happens to the case',
           q.state, coalesce(q.resolution, 'null'), coalesce(q.resolved_at::text, 'null'));
END
$$;

ROLLBACK;
