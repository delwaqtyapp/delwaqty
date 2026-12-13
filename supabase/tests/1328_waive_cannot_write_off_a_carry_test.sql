-- 1328: an obligation cannot be waived off a carried shortfall.
--
-- THE FIXTURE IS THE POINT. Two obligations, identical in every column the door reads except
-- carried_at: one carries, one does not. A guard keyed on the amount, the status or the merchant
-- would move the control too, and the assertions say so.
--
-- THE FIXTURE PROVES AUTHORITY BEFORE IT PROVES THE REFUSAL. The function answers FORBIDDEN when the
-- caller is not a country admin, and a test that only asserts ok = false cannot tell a guard refusal
-- from a FORBIDDEN. The fixture makes the function's own check first and raises when it fails.
--
-- A REFUSAL MUST MOVE NOTHING ABOUT THE MONEY. The carry is asserted still open, and it is asserted
-- that no OBLIGATION_WAIVED audit line was written for it.
--
-- A REFUSAL MUST LEAVE A TRACE. Exactly one audit row, naming the obligation and the caller. A
-- refusal that logs nothing is invisible; one that logs twice looks like it happened twice.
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
  rg constant uuid := '00000000-0000-0000-0000-000000000001';
  m uuid := gen_random_uuid();
  d uuid := gen_random_uuid();
  o_carry uuid := gen_random_uuid();
  o_plain uuid := gen_random_uuid();
  ob_carry uuid := gen_random_uuid();
  ob_plain uuid := gen_random_uuid();
  v jsonb;
  r public.driver_obligations%ROWTYPE;
BEGIN
  INSERT INTO auth.users(id,email) SELECT z, z::text || '@example.invalid' FROM unnest(ARRAY[cu, mo, du, ow, ad]) z;
  INSERT INTO public.users(id,email,role,full_name,phone,region_id)
    VALUES (cu, cu::text || '@example.invalid', 'customer', 'C28', '+2010605' || lpad((random()*99999)::int::text,5,'0'), NULL),
           (mo, mo::text || '@example.invalid', 'merchant', 'M28', '+2010605' || lpad((random()*99999)::int::text,5,'0'), NULL),
           (du, du::text || '@example.invalid', 'driver',   'D28', '+2010605' || lpad((random()*99999)::int::text,5,'0'), NULL),
           (ow, ow::text || '@example.invalid', 'owner',    'O28', '+2010605' || lpad((random()*99999)::int::text,5,'0'), NULL),
           (ad, ad::text || '@example.invalid', 'admin',    'A28', '+2010605' || lpad((random()*99999)::int::text,5,'0'), NULL)
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, full_name = EXCLUDED.full_name, region_id = EXCLUDED.region_id;
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active) VALUES (ad, ow, true);
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope) VALUES (ad, rg, 'descendants');

  INSERT INTO public.merchants(id, owner_user_id, name, status, delivery_fee, latitude, longitude)
    VALUES (m, mo, 'Fixture Shop 1328', 'active', 20, 30.0, 31.0);
  INSERT INTO public.drivers(id, user_id, full_name, status, is_verified, is_active, accepts_deliveries)
    VALUES (d, du, 'Fixture Captain 1328', 'online', true, true, true);
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, subtotal, delivery_fee, discount,
                            total_amount, payment_method, delivery_latitude, delivery_longitude)
    VALUES (o_carry, cu, m, d, 'delivered', 100, 20, 0, 120, 'cash', 30.1, 31.1),
           (o_plain, cu, m, d, 'delivered', 100, 20, 0, 120, 'cash', 30.1, 31.1);
  -- The carry is the shape 1286 and 1289 write; the control differs only in carried_at.
  INSERT INTO public.driver_obligations(id, driver_id, merchant_id, order_id, kind, amount, currency, owed_to,
                                        status, due_at, carried_at)
    VALUES (ob_carry, d, m, o_carry, 'goods', 40, 'EGP', 'merchant', 'open', now() + interval '20 hours', now()),
           (ob_plain, d, m, o_plain, 'goods', 100, 'EGP', 'merchant', 'open', now() + interval '20 hours', NULL);

  PERFORM set_config('request.jwt.claim.sub', ad::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', ad, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);

  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN
    RAISE EXCEPTION '1328 fixture: the session is not a country admin, so every refusal below would be a FORBIDDEN';
  END IF;

  -- the carry: waiving is refused
  v := public.admin_waive_obligation(ob_carry, 'write it off');
  ASSERT coalesce((v->>'ok')::boolean, true) = false,
    format('waiving a carried shortfall must be refused, it answered %s', v::text);
  ASSERT v->>'code' = 'CARRIED_SHORTFALL_NOT_WAIVED',
    format('the refusal must name itself, it answered %s', coalesce(v->>'code', '(no code)'));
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
  ASSERT (SELECT count(*) FROM public.audit_log
           WHERE action = 'OBLIGATION_WAIVED' AND resource_id = ob_carry::text) = 0,
    'the refusal wrote an OBLIGATION_WAIVED audit line: it recorded a waive that did not happen';

  -- The trace: exactly one row, the right action, the right obligation, the admin who tried it.
  ASSERT (SELECT count(*) FROM public.audit_log
           WHERE action = 'OBLIGATION_CARRY_NOT_WAIVED'
             AND resource = 'driver_obligation'
             AND resource_id = ob_carry::text
             AND actor = ad) = 1,
    format('the refusal left %s audit row(s) for the carry and the admin, expected exactly 1',
           (SELECT count(*) FROM public.audit_log
             WHERE action = 'OBLIGATION_CARRY_NOT_WAIVED' AND resource_id = ob_carry::text));

  -- the control: an ordinary obligation still waives, with its own audit line
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_waive_obligation(ob_plain, 'not collectable');
  ASSERT coalesce((v->>'ok')::boolean, false),
    format('an ordinary obligation must still waive, it answered %s', v::text);
  PERFORM set_config('role', 'postgres', true);
  SELECT * INTO r FROM public.driver_obligations WHERE id = ob_plain;
  ASSERT r.status = 'waived',
    format('the ordinary obligation is %s after the waive, expected waived', r.status);
  ASSERT (SELECT count(*) FROM public.audit_log
           WHERE action = 'OBLIGATION_WAIVED' AND resource_id = ob_plain::text AND actor = ad) = 1,
    'the ordinary waive did not record its audit line';

  -- ── THE ORDERING IS PROVED ELSEWHERE, BEHAVIOURALLY ──────────────────────────────────────────
  -- A carry that arrives between the guard's read and the write is the case that made this file
  -- necessary, and it cannot be staged inside this transaction: the rows here are uncommitted, so a
  -- second connection cannot see them, and an assertion that read the installed body for the
  -- condition would be a source check standing in for a behavioural one. That proof lives in
  -- `1328_carry_arrives_during_the_waive_test.sql`, which commits its fixture, holds a row lock from
  -- this session, has a second session call the door and block on the write, sets the carry, and
  -- asserts the refusal that comes back names the conditional write as the thing that caught it.
  -- This file proves the refusal for a carry that is already present when the call starts; that one
  -- proves the refusal for a carry that appears while the call is running. Neither stands in for
  -- the other.
END
$$;

ROLLBACK;
