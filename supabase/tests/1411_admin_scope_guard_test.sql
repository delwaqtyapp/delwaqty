-- 1411: the five policies decide the same for every actor before and after.
--
-- WHAT THIS PROVES, and what it does not. 1411 rewrites five policy expressions,
-- and a policy rewrite that changes no behaviour still has to show that it changes
-- no behaviour. So this test measures every actor's answer to all five policies
-- TWICE in one transaction: once against the expressions 449 left (restored here,
-- which also proves the rollback text), and once against the expressions 1411
-- installs. The assertion is that the two maps are identical, and every number in
-- them is printed so "sees nothing" and "errored" are different readings.
--
-- It does NOT claim to observe that the resolver stopped being called. That
-- follows from CASE evaluating only the selected branch and from the policies
-- passing a plain column, and it is stated as an argument in the migration's
-- header. A test claiming a call count here would be claiming an observation
-- nobody made.
--
-- WHAT THE BEFORE-PASS IS NOT. It does not read the rollback file. It retypes
-- 449's five expressions, so there are three copies of that text in the tree -
-- 449 itself, supabase/rollback/1411_..._rollback.sql, and this file - and nothing
-- in any of them keeps the other two in step. They were compared mechanically
-- when this file was reviewed and were identical then; that is a measurement, not
-- a guarantee. If one of the three is edited this test still passes and the
-- divergence is invisible here, so a change that touches any of them should
-- compare all three.
--
-- Fixtures roll back.
BEGIN;

-- A probe that answers as one actor: row count for a SELECT, 1/0 for an INSERT,
-- -1 when the statement raised. -1 is the "errored" reading and is never merged
-- with 0.
CREATE FUNCTION pg_temp.probe_1411(p_actor uuid, p_sql text)
RETURNS integer LANGUAGE plpgsql AS $probe$
DECLARE
  v_n integer;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', p_actor::text, true);
  PERFORM set_config('role', 'authenticated', true);
  BEGIN
    EXECUTE p_sql INTO v_n;
  EXCEPTION WHEN OTHERS THEN
    v_n := -1;
  END;
  PERFORM set_config('role', 'none', true);
  RETURN v_n;
END
$probe$;

DO $$
DECLARE
  rgRoot uuid := '00000000-0000-0000-0000-000000000001';  -- migration 301's root, code EG
  rgA uuid := gen_random_uuid();   -- a governorate under that root
  rgB uuid := gen_random_uuid();   -- a city under rgA, the second level for the negative case
  moA uuid := gen_random_uuid();   -- merchant owner
  du  uuid := gen_random_uuid();   -- driver's user
  cu  uuid := gen_random_uuid();   -- customer, the order's user
  ow  uuid := gen_random_uuid();   -- owner
  adA uuid := gen_random_uuid();   -- admin assigned to the root
  adB uuid := gen_random_uuid();   -- admin assigned to the child only
  mA  uuid := gen_random_uuid();   -- merchant
  dr  uuid := gen_random_uuid();   -- driver row
  o1  uuid := gen_random_uuid();   -- order
  led uuid := gen_random_uuid();   -- ledger row
  pr  uuid := gen_random_uuid();   -- payout request
  ob  uuid := gen_random_uuid();   -- driver obligation
  ot  uuid := gen_random_uuid();   -- order_tracking row
  v_before jsonb := '{}'::jsonb;
  v_after  jsonb := '{}'::jsonb;
  v        boolean;
  actors jsonb;
  a record;
BEGIN
  -- ------------------------------------------------------------------ fixture
  -- THE MERCHANT HAS NO COORDINATES ON PURPOSE, and that has a consequence worth
  -- knowing: _merchant_region_id returns NULL for it, so every actor below walks
  -- the NULL-region path through _ops_scope_region. Giving this merchant a
  -- latitude would silently stop covering that path - the test would stay green
  -- and would be measuring a different thing. If a second merchant with real
  -- coordinates is ever added here, it belongs beside this one, not instead.
  --
  -- AND THE ROOT IS NOT ONE OF OURS. _ops_scope_region resolves a NULL region to
  -- the OLDEST ROOT by created_at, and that is migration 301's seeded root, code
  -- EG. A root inserted here would not become "the root": it would be a second
  -- root, the resolver would still answer with 301's, and the admin below would
  -- cover nothing - the test would fail while looking correct. So the fixture
  -- builds on the root that already exists: rgA is a governorate under it, rgB a
  -- city under rgA, and adA is assigned to the seeded root itself - 'self' means
  -- an exact region match in _admin_covers_region, and the root is exactly what the
  -- resolver hands back for a coordinate-less merchant. adB stays on rgB, which the
  -- resolver never returns for this merchant, so adB is the negative case.
  INSERT INTO public.regions(id, code, type, name_ar, parent_region_id)
    VALUES (rgA, 'TEST-1411-RGA', 'governorate', 'منطقة أ', rgRoot),
           (rgB, 'TEST-1411-RGB', 'city', 'مدينة ب', rgA);

  INSERT INTO auth.users(id, email)
    SELECT x, x::text || '@example.invalid'
      FROM unnest(ARRAY[moA, du, cu, ow, adA, adB]) x;
  INSERT INTO public.users(id, email, role, full_name, phone, region_id)
    VALUES (moA, moA::text||'@example.invalid', 'merchant', '1411 merchant', '+201094100001', rgA),
           (du,  du::text||'@example.invalid',  'driver',   '1411 driver',   '+201094100002', rgA),
           (cu,  cu::text||'@example.invalid',  'customer', '1411 customer', '+201094100003', NULL),
           (ow,  ow::text||'@example.invalid',  'owner',    '1411 owner',    '+201094100004', NULL),
           (adA, adA::text||'@example.invalid', 'admin',    '1411 admin A',  '+201094100005', rgA),
           (adB, adB::text||'@example.invalid', 'admin',    '1411 admin B',  '+201094100006', rgB)
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, region_id = EXCLUDED.region_id;
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active)
    VALUES (adA, ow, true), (adB, ow, true);
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope)
    VALUES (adA, rgRoot, 'self'), (adB, rgB, 'self');

  INSERT INTO public.merchants(id, owner_user_id, name, type, status)
    VALUES (mA, moA, '1411 merchant', 'food', 'active');
  -- 1449: mA has no coordinates, so its authority region is the country root - which is what makes adA's
  -- rgRoot assignment the country case and adB's rgB assignment the out-of-region case. Asserted, not
  -- inherited from the fixture's geography, so the two admins keep meaning what the test says they mean.
  IF public._merchant_region(mA) IS DISTINCT FROM public._ops_scope_region(NULL) THEN
    RAISE EXCEPTION '1411/1449: a shop with no coordinates must resolve the country root, got %', public._merchant_region(mA);
  END IF;
  INSERT INTO public.drivers(id, user_id, full_name, phone)
    VALUES (dr, du, '1411 driver', '+201094100002');
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, subtotal, total_amount)
    VALUES (o1, cu, mA, dr, 'pending', 0, 0);

  INSERT INTO public.merchant_ledger(id, merchant_id, entry_type, amount, description)
    VALUES (led, mA, 'credit', 10, '1411 fixture row');
  INSERT INTO public.merchant_payout_requests(id, merchant_id, amount, requested_by)
    VALUES (pr, mA, 10, moA);
  INSERT INTO public.driver_obligations(id, driver_id, merchant_id, amount, owed_to, due_at)
    VALUES (ob, dr, mA, 10, 'merchant', now() + interval '1 day');
  INSERT INTO public.order_tracking(id, order_id, status)
    VALUES (ot, o1, 'test');

  actors := jsonb_build_object(
    'merchant_owner', moA, 'driver', du, 'customer', cu,
    'region_admin', adA, 'other_admin', adB, 'owner', ow);

  -- ---------------------------------------------------------------- the two maps
  -- One pass per state. The five ALTERs below are the rollback's text, applied in
  -- this transaction only, so the "before" state is the real pre-1411 state - and
  -- a rollback that does not restore what 449 wrote would show up as a changed
  -- answer here rather than at the moment somebody needs it.
  ALTER POLICY merchant_ledger_read_own ON public.merchant_ledger
    USING ((public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(merchant_id))))
           OR public._owns_merchant_row(merchant_id));
  ALTER POLICY merchant_payout_requests_read_own ON public.merchant_payout_requests
    USING ((public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(merchant_id))))
           OR public._owns_merchant_row(merchant_id));
  ALTER POLICY driver_obligations_read_own ON public.driver_obligations
    USING ((public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(merchant_id))))
           OR (EXISTS (SELECT 1 FROM drivers d
                        WHERE d.id = driver_obligations.driver_id
                          AND d.user_id = auth.uid()))
           OR public._owns_merchant_row(merchant_id));
  ALTER POLICY ot_insert_participants ON public.order_tracking
    WITH CHECK ((EXISTS (SELECT 1 FROM orders oa
                  WHERE oa.id = order_tracking.order_id
                    AND public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(oa.merchant_id)))))
                OR (EXISTS (SELECT 1 FROM orders o
                     WHERE o.id = order_tracking.order_id
                       AND (public._owns_merchant_row(o.merchant_id)
                            OR o.driver_id IN (SELECT d.id FROM drivers d
                                                WHERE d.user_id = auth.uid())))));
  ALTER POLICY ot_view_participants ON public.order_tracking
    USING ((EXISTS (SELECT 1 FROM orders oa
             WHERE oa.id = order_tracking.order_id
               AND public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(oa.merchant_id)))))
           OR (EXISTS (SELECT 1 FROM orders o
                WHERE o.id = order_tracking.order_id
                  AND (o.user_id = auth.uid()
                       OR public._owns_merchant_row(o.merchant_id)
                       OR o.driver_id IN (SELECT d.id FROM drivers d
                                           WHERE d.user_id = auth.uid())))));

  FOR a IN SELECT key AS actor, value::uuid AS id FROM jsonb_each_text(actors) LOOP
    v_before := v_before || jsonb_build_object(
      'merchant_ledger:'   || a.actor,
      (SELECT pg_temp.probe_1411(a.id,
         'SELECT count(*) FROM public.merchant_ledger WHERE id = ' || quote_literal(led))),
      'payout:'            || a.actor,
      (SELECT pg_temp.probe_1411(a.id,
         'SELECT count(*) FROM public.merchant_payout_requests WHERE id = ' || quote_literal(pr))),
      'driver_obligation:' || a.actor,
      (SELECT pg_temp.probe_1411(a.id,
         'SELECT count(*) FROM public.driver_obligations WHERE id = ' || quote_literal(ob))),
      'order_tracking_view:' || a.actor,
      (SELECT pg_temp.probe_1411(a.id,
         'SELECT count(*) FROM public.order_tracking WHERE id = ' || quote_literal(ot))),
      'order_tracking_insert:' || a.actor,
      (SELECT pg_temp.probe_1411(a.id,
         'WITH i AS (INSERT INTO public.order_tracking(order_id, status) VALUES (' ||
         quote_literal(o1) || ', ''probe'') RETURNING 1) SELECT count(*) FROM i')));
  END LOOP;
  DELETE FROM public.order_tracking WHERE status = 'probe';

  -- 1411's own expressions, applied here so the "after" pass measures the file.
  ALTER POLICY merchant_ledger_read_own ON public.merchant_ledger
    USING ((public._admin_scope_guard(merchant_id))
           OR public._owns_merchant_row(merchant_id));
  ALTER POLICY merchant_payout_requests_read_own ON public.merchant_payout_requests
    USING ((public._admin_scope_guard(merchant_id))
           OR public._owns_merchant_row(merchant_id));
  ALTER POLICY driver_obligations_read_own ON public.driver_obligations
    USING ((public._admin_scope_guard(merchant_id))
           OR (EXISTS (SELECT 1 FROM drivers d
                        WHERE d.id = driver_obligations.driver_id
                          AND d.user_id = auth.uid()))
           OR public._owns_merchant_row(merchant_id));
  ALTER POLICY ot_insert_participants ON public.order_tracking
    WITH CHECK ((EXISTS (SELECT 1 FROM orders oa
                  WHERE oa.id = order_tracking.order_id
                    AND public._admin_scope_guard(oa.merchant_id)))
                OR (EXISTS (SELECT 1 FROM orders o
                     WHERE o.id = order_tracking.order_id
                       AND (public._owns_merchant_row(o.merchant_id)
                            OR o.driver_id IN (SELECT d.id FROM drivers d
                                                WHERE d.user_id = auth.uid())))));
  ALTER POLICY ot_view_participants ON public.order_tracking
    USING ((EXISTS (SELECT 1 FROM orders oa
             WHERE oa.id = order_tracking.order_id
               AND public._admin_scope_guard(oa.merchant_id)))
           OR (EXISTS (SELECT 1 FROM orders o
                WHERE o.id = order_tracking.order_id
                  AND (o.user_id = auth.uid()
                       OR public._owns_merchant_row(o.merchant_id)
                       OR o.driver_id IN (SELECT d.id FROM drivers d
                                           WHERE d.user_id = auth.uid())))));

  FOR a IN SELECT key AS actor, value::uuid AS id FROM jsonb_each_text(actors) LOOP
    v_after := v_after || jsonb_build_object(
      'merchant_ledger:'   || a.actor,
      (SELECT pg_temp.probe_1411(a.id,
         'SELECT count(*) FROM public.merchant_ledger WHERE id = ' || quote_literal(led))),
      'payout:'            || a.actor,
      (SELECT pg_temp.probe_1411(a.id,
         'SELECT count(*) FROM public.merchant_payout_requests WHERE id = ' || quote_literal(pr))),
      'driver_obligation:' || a.actor,
      (SELECT pg_temp.probe_1411(a.id,
         'SELECT count(*) FROM public.driver_obligations WHERE id = ' || quote_literal(ob))),
      'order_tracking_view:' || a.actor,
      (SELECT pg_temp.probe_1411(a.id,
         'SELECT count(*) FROM public.order_tracking WHERE id = ' || quote_literal(ot))),
      'order_tracking_insert:' || a.actor,
      (SELECT pg_temp.probe_1411(a.id,
         'WITH i AS (INSERT INTO public.order_tracking(order_id, status) VALUES (' ||
         quote_literal(o1) || ', ''probe'') RETURNING 1) SELECT count(*) FROM i')));
  END LOOP;

  RAISE NOTICE '1411 BEFORE (449 expressions): %', v_before::text;
  RAISE NOTICE '1411 AFTER  (1411 expressions): %', v_after::text;

  -- ------------------------------------------------------------ the assertions
  -- Every actor, every policy, the same answer. -1 is an error, and an error that
  -- matches an error is still a change nobody asked for, so it is compared too.
  ASSERT v_before = v_after,
    '1411: an access decision changed. Before ' || v_before::text ||
    ' after ' || v_after::text;

  -- And the readings have to be the ones the fixture intends, or "identical" could
  -- mean "identically broken": the merchant owner sees his own rows, the customer
  -- sees nothing, the region admin sees them, the other admin does not, the owner
  -- sees them.
  ASSERT (v_after->>'merchant_ledger:merchant_owner')::int = 1, '1411: the merchant owner must see his own ledger';
  ASSERT (v_after->>'merchant_ledger:customer')::int = 0, '1411: a customer must see no ledger row';
  ASSERT (v_after->>'merchant_ledger:region_admin')::int = 1, '1411: the region admin must see the ledger row';
  ASSERT (v_after->>'merchant_ledger:other_admin')::int = 0, '1411: the other region admin must see nothing';
  ASSERT (v_after->>'merchant_ledger:owner')::int = 1, '1411: the owner must see the ledger row';
  ASSERT (v_after->>'driver_obligation:driver')::int = 1, '1411: the driver must see his own obligation';
  ASSERT (v_after->>'order_tracking_view:customer')::int = 1, '1411: the order participant must see the tracking row';
  ASSERT (v_after->>'order_tracking_insert:merchant_owner')::int = 1, '1411: the merchant owner must be able to insert tracking';
  ASSERT (v_after->>'order_tracking_insert:other_admin')::int = -1, '1411: the other region admin must be refused the insert';

  -- The helper answers without deciding what a NULL region means.
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  SELECT public._admin_scope_guard(mA) INTO v;
  ASSERT v IS TRUE, '1411: the guard must answer true for the owner';
  PERFORM set_config('request.jwt.claim.sub', cu::text, true);
  SELECT public._admin_scope_guard(mA) INTO v;
  ASSERT v IS FALSE, '1411: the guard must answer false for a customer';
  PERFORM set_config('request.jwt.claim.sub', adA::text, true);
  SELECT public._admin_scope_guard(mA) INTO v;
  ASSERT v IS TRUE, '1411: the guard must answer true for the admin assigned to the region';
  PERFORM set_config('request.jwt.claim.sub', adB::text, true);
  SELECT public._admin_scope_guard(mA) INTO v;
  ASSERT v IS FALSE, '1411: the guard must answer false for an admin of another region';
  PERFORM set_config('role', 'none', true);

  RAISE NOTICE '1411 admin-scope-guard test: every actor answered identically before and after';
END $$;

ROLLBACK;
