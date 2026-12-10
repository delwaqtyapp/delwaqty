-- 1273_rls_admin_branch_equivalence_test.sql
--
-- WHAT THIS PROVES. The admin-branch gate and the settlements rewrite change no row
-- visibility for anybody. For eight named identities and anon, the rows visible on
-- orders, order_payments and platform_settlements are identical with the
-- pre-migration policies and with the post-migration policies.
--
-- WHY IT IS SHAPED THIS WAY. "Zero access change" is a claim about behaviour, and a
-- comparison of policy text cannot carry it: pg_policies.qual is a deparsed
-- expression whose spelling depends on the session search_path and on the server
-- version, so equal text means less than equal rows. This test swaps the policies
-- back to their pre-migration text inside one transaction, measures both states, and
-- compares what each identity can actually see.
--
-- THE PRE-MIGRATION STATEMENTS are the rollback's four ALTER POLICY lines. The
-- post-migration definitions are captured from pg_policies at the start and restored
-- from that capture, so this file does not re-type them and does not need editing when
-- the migration's own text changes.
--
-- THE OWNER CASE IS LOAD-BEARING, and it is asserted rather than argued.
-- _region_in_scope (358:19) short-circuits true for users.role = 'owner', and
-- _admin_scope_region_ids has no owner arm, so the settlements rewrite survives only
-- because _is_country_admin_uid (356:33) is `_is_owner_uid(p_uid) OR (...)` and the
-- first branch the policy keeps covers the owner. The owner rows below are what make
-- that a fact instead of a sentence.
--
-- ANON IS ASSERTED AS AN OUTCOME, NOT AS A ROW SET, because anon cannot read these
-- tables today and does not get an empty answer - it gets an error. 000_baseline.sql
-- grants anon SELECT on orders (22160) and platform_settlements (22304) and nothing in
-- the chain revokes it, but the policies those tables carry call functions anon cannot
-- execute: admin_has_row_permission is revoked from anon at 655:119, and
-- is_admin_for_region is granted to authenticated only (000_baseline.sql:24390). So an
-- anon read raises 42501 rather than returning zero rows, before and after. The
-- assertion below is "no rows and no success", which is true in both states and stays
-- true if someone later shuts the anon grants properly.
--
-- THE OVER-FIRE ASSERTIONS. A guard that compares policy text refuses a
-- behaviour-identical rewrite. Two rewrites are asserted, each followed by the same two
-- questions: did any row set move, and does the migration's pre-state guard still pass.
-- That requires the guard to be callable: this file expects the migration to expose it
-- as public._rls_admin_gate_ok() RETURNS boolean (true when the pre-state is intact,
-- false when a policy has moved). If the migration names it differently, change the
-- references here and nothing else.
--
--   * EXISTS form: `region_id IN (SELECT _admin_scope_region_ids())` becomes
--     `EXISTS (SELECT 1 FROM _admin_scope_region_ids() s WHERE s = region_id)`.
--   * = ANY form: the same predicate becomes
--     `region_id = ANY (ARRAY(SELECT _admin_scope_region_ids()))`.
--     Written as a bare `= ANY (SELECT ...)` this assertion would prove nothing:
--     PostgreSQL parses IN (subquery) and = ANY (subquery) into the same sublink and
--     deparses both as `= ANY (...)`, so the guard would be reading identical text in
--     both cases. The ARRAY constructor is a different expression that means the same
--     thing here, because region_id IS NOT NULL is asserted immediately before it - an
--     empty set and a NULL element cannot differ between the two forms under that guard.
--
-- THE PLAN COUNT. 1 (the four policies are present) + 27 (nine identities x three
-- tables, after vs before) + 8 (the equality is not the equality of two empty sets) +
-- 2 (the EXISTS rewrite: no row set moved, guard passes) + 2 (the = ANY rewrite, same
-- two questions) + 1 (the guard refuses a policy that lost a predicate) = 41.
--
-- NOT EXECUTED when written: this environment has no PostgreSQL server, so CI's pgTAP
-- job is this file's first run.
--
-- Depends on: the migration that gates the admin branches (1273). Requires 367, 358,
-- 356, 652 - the files that last wrote these four policies and the helpers they call.

BEGIN;
SELECT plan(41);

-- ── seed ──────────────────────────────────────────────────────────────────
-- Small enough to run as a test, shaped like the measurement set: shops near one
-- point, orders spread over customers and shops, payments on every order, settlements
-- spread across twenty markaz regions so a regional admin's scope is a strict subset.
SET LOCAL session_replication_role = replica;

INSERT INTO public.users(id, email, full_name, role, user_type) VALUES
  ('00000000-0000-0000-0000-00000000a001','owner@x.test','Owner','owner','owner'),
  ('00000000-0000-0000-0000-00000000a002','country@x.test','Country admin','admin','admin'),
  ('00000000-0000-0000-0000-00000000a003','region@x.test','Regional admin','admin','admin');

INSERT INTO public.admin_management(admin_id, supervisor_id) VALUES
  ('00000000-0000-0000-0000-00000000a002','00000000-0000-0000-0000-00000000a001'),
  ('00000000-0000-0000-0000-00000000a003','00000000-0000-0000-0000-00000000a002');

INSERT INTO public.admin_region_assignments(admin_id, region_id, scope)
SELECT '00000000-0000-0000-0000-00000000a002', id, 'descendants'
  FROM public.regions WHERE parent_region_id IS NULL;

INSERT INTO public.admin_region_assignments(admin_id, region_id, scope)
SELECT '00000000-0000-0000-0000-00000000a003', r.id, 'descendants'
  FROM public.regions r WHERE r.type = 'markaz' ORDER BY r.id LIMIT 1;

CREATE TEMP TABLE p AS
SELECT (SELECT ST_Y(ST_PointOnSurface(geometry)) FROM public.geo_admin_boundaries WHERE level = 3 ORDER BY region_id LIMIT 1 OFFSET 2000) lat,
       (SELECT ST_X(ST_PointOnSurface(geometry)) FROM public.geo_admin_boundaries WHERE level = 3 ORDER BY region_id LIMIT 1 OFFSET 2000) lon;

INSERT INTO public.users(id, email, full_name, role, user_type)
SELECT ('00000000-0000-0000-0001-'||lpad(g::text,12,'0'))::uuid, 'c'||g||'@x.test', 'Customer '||g, 'customer', 'customer'
  FROM generate_series(1,3) g;

INSERT INTO public.users(id, email, full_name, role, user_type)
SELECT ('00000000-0000-0000-0002-'||lpad(g::text,12,'0'))::uuid, 'm'||g||'@x.test', 'Owner '||g, 'merchant', 'merchant'
  FROM generate_series(1,3) g;

INSERT INTO public.merchants(id, owner_user_id, name, type, status, latitude, longitude, is_open, settlement_model, fulfillment_type, is_demo, is_demo_hidden)
SELECT ('00000000-0000-0000-0003-'||lpad(g::text,12,'0'))::uuid,
       ('00000000-0000-0000-0002-'||lpad(g::text,12,'0'))::uuid,
       'Shop '||g, 'food', 'active',
       p.lat + (random()-0.5)*0.06, p.lon + (random()-0.5)*0.06, true, 'platform', 'delivery', false, false
  FROM generate_series(1,3) g, p;

INSERT INTO public.orders(id, user_id, merchant_id, status, payment_status, payment_method,
                          subtotal, total_amount, delivery_fee, created_at, updated_at,
                          delivery_address, stock_decremented, platform_credit_applied, source,
                          delivery_price_status, delivery_code_attempts)
SELECT gen_random_uuid(),
       ('00000000-0000-0000-0001-'||lpad((1 + floor(3*power(random(),1.4)))::int::text,12,'0'))::uuid,
       ('00000000-0000-0000-0003-'||lpad((1 + floor(3*power(random(),2.2)))::int::text,12,'0'))::uuid,
       (ARRAY['delivered','delivered','delivered','cancelled','pending'])[1+floor(random()*5)::int],
       'unpaid', (ARRAY['cash','instapay','vodafone_cash'])[1+floor(random()*3)::int],
       s.t, s.t + 15, 15, now() - random()*interval '180 days', now(), 'addr '||g, false, 0, 'app', 'agreed', 0
  FROM generate_series(1,120) g, LATERAL (SELECT round((20 + random()*400)::numeric,2) t) s;

INSERT INTO public.order_items(order_id, product_id, quantity, unit_price, total_price, product_name)
SELECT o.id, NULL, 1, 30, 30, 'item' FROM public.orders o;

INSERT INTO public.order_payments(id, order_id, kind, amount, method, status, created_by, created_at)
SELECT gen_random_uuid(), o.id, 'deposit', round((10 + random()*200)::numeric,2), 'instapay',
       (ARRAY['confirmed','confirmed','pending'])[1+floor(random()*3)::int], o.user_id, o.created_at
  FROM public.orders o;

INSERT INTO public.platform_settlements(id, admin_id, region_id, amount, currency, payment_method, status, created_at)
SELECT gen_random_uuid(),
       (ARRAY['00000000-0000-0000-0000-00000000a002','00000000-0000-0000-0000-00000000a003'])[1+g%2]::uuid,
       (SELECT id FROM public.regions WHERE type = 'markaz' ORDER BY id LIMIT 1 OFFSET (g % 20)),
       100 + g, 'EGP', 'instapay', (ARRAY['pending','approved','rejected'])[1+g%3],
       now() - random()*interval '180 days'
  FROM generate_series(1,60) g;

INSERT INTO public.users(id, email, full_name, role, user_type)
VALUES ('00000000-0000-0000-0000-00000000a004','village@x.test','Village admin','admin','admin');
INSERT INTO public.admin_management(admin_id, supervisor_id)
VALUES ('00000000-0000-0000-0000-00000000a004','00000000-0000-0000-0000-00000000a002');
INSERT INTO public.admin_region_assignments(admin_id, region_id, scope)
SELECT '00000000-0000-0000-0000-00000000a004', public._point_region_id(latitude::float8, longitude::float8), 'descendants'
  FROM public.merchants LIMIT 1;

ANALYZE public.orders, public.order_payments, public.platform_settlements;

-- ── measurement ───────────────────────────────────────────────────────────
-- One row per identity and table: a hash of the visible id set and the row count, so
-- two states match only if they show the same rows, not merely as many. An identity
-- that cannot read a table at all records the SQLSTATE instead, because that is its
-- real outcome and it must match in both states too.
CREATE TEMP TABLE snap(phase text, identity text, tbl text, sig text, n integer);

CREATE OR REPLACE FUNCTION pg_temp.snap_visible(p_uid uuid, p_anon boolean)
RETURNS TABLE(tbl text, sig text, n integer) LANGUAGE plpgsql AS $fn$
DECLARE v_o text; v_p text; v_s text; n_o integer; n_p integer; n_s integer;
BEGIN
  IF p_anon THEN
    SET LOCAL ROLE anon;
    PERFORM set_config('request.jwt.claims', '{"role":"anon"}', true);
  ELSE
    SET LOCAL ROLE authenticated;
    PERFORM set_config('request.jwt.claims',
                       json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
  END IF;

  BEGIN
    SELECT md5(coalesce(string_agg(id::text, ',' ORDER BY id),'')), count(*) INTO v_o, n_o FROM public.orders;
  EXCEPTION WHEN insufficient_privilege THEN v_o := 'ERR:42501'; n_o := -1;
  END;
  BEGIN
    SELECT md5(coalesce(string_agg(id::text, ',' ORDER BY id),'')), count(*) INTO v_p, n_p FROM public.order_payments;
  EXCEPTION WHEN insufficient_privilege THEN v_p := 'ERR:42501'; n_p := -1;
  END;
  BEGIN
    SELECT md5(coalesce(string_agg(id::text, ',' ORDER BY id),'')), count(*) INTO v_s, n_s FROM public.platform_settlements;
  EXCEPTION WHEN insufficient_privilege THEN v_s := 'ERR:42501'; n_s := -1;
  END;

  RESET ROLE;
  PERFORM set_config('request.jwt.claims', '', true);
  RETURN QUERY VALUES ('orders', v_o, n_o), ('order_payments', v_p, n_p), ('platform_settlements', v_s, n_s);
END $fn$;

CREATE OR REPLACE FUNCTION pg_temp.take_snapshot(p_phase text) RETURNS void LANGUAGE plpgsql AS $fn$
DECLARE r record;
BEGIN
  FOR r IN SELECT * FROM (VALUES
      ('owner',            '00000000-0000-0000-0000-00000000a001'::uuid, false),
      ('country_admin',    '00000000-0000-0000-0000-00000000a002'::uuid, false),
      ('regional_admin',   '00000000-0000-0000-0000-00000000a003'::uuid, false),
      ('village_admin',    '00000000-0000-0000-0000-00000000a004'::uuid, false),
      ('merchant_owner_1', '00000000-0000-0000-0002-000000000001'::uuid, false),
      ('merchant_owner_2', '00000000-0000-0000-0002-000000000002'::uuid, false),
      ('customer_1',       '00000000-0000-0000-0001-000000000001'::uuid, false),
      ('customer_2',       '00000000-0000-0000-0001-000000000002'::uuid, false),
      ('anon',             NULL::uuid,                                    true)
    ) AS v(identity, uid, is_anon) LOOP
    INSERT INTO snap(phase, identity, tbl, sig, n)
    SELECT p_phase, r.identity, s.tbl, s.sig, s.n FROM pg_temp.snap_visible(r.uid, r.is_anon) s;
  END LOOP;
END $fn$;

-- The post-migration definitions, captured so this file never re-types them.
CREATE TEMP TABLE pol_new AS
SELECT tablename, policyname, qual, with_check
  FROM pg_policies
 WHERE schemaname = 'public'
   AND (tablename, policyname) IN (
     ('orders','Admins can view all orders'),
     ('orders','Admins can update any order'),
     ('order_payments','order_payments_select'),
     ('platform_settlements','settlements_admin_region'));

SELECT is((SELECT count(*)::int FROM pol_new), 4,
          'the four policies this test swaps are present, so the comparison is not vacuous');

-- AFTER: the policies as the migration leaves them.
SELECT pg_temp.take_snapshot('after');

-- BEFORE: the pre-migration policies, exactly as the rollback restates them.
ALTER POLICY "Admins can view all orders" ON public.orders
  USING (admin_has_row_permission('ORDER_VIEW'::text, _merchant_region_id(merchant_id)) AND _admin_write_scope(_merchant_region_id(merchant_id)));
ALTER POLICY "Admins can update any order" ON public.orders
  USING (admin_has_row_permission('ORDER_MANAGE'::text, _merchant_region_id(merchant_id)) AND _admin_write_scope(_merchant_region_id(merchant_id)))
  WITH CHECK (admin_has_row_permission('ORDER_MANAGE'::text, _merchant_region_id(merchant_id)) AND _admin_write_scope(_merchant_region_id(merchant_id)));
ALTER POLICY order_payments_select ON public.order_payments
  USING (EXISTS (SELECT 1 FROM public.orders o WHERE o.id = order_payments.order_id
    AND (o.user_id = (SELECT auth.uid()) OR _is_merchant_owner_only(o.merchant_id)
         OR (admin_has_row_permission('ORDER_VIEW'::text, _merchant_region_id(o.merchant_id)) AND _admin_write_scope(_merchant_region_id(o.merchant_id))))));
ALTER POLICY settlements_admin_region ON public.platform_settlements
  USING (_is_country_admin_uid(auth.uid()) OR (_is_active_admin_uid(auth.uid()) AND region_id IS NOT NULL AND is_admin_for_region(region_id)));

SELECT pg_temp.take_snapshot('before');

-- Put the migration's own definitions back, from the capture, so nothing after this
-- point in the transaction sees the old policies.
DO $restore$
DECLARE r record;
BEGIN
  FOR r IN SELECT * FROM pol_new LOOP
    IF r.with_check IS NULL THEN
      EXECUTE format('ALTER POLICY %I ON public.%I USING (%s)', r.policyname, r.tablename, r.qual);
    ELSE
      EXECUTE format('ALTER POLICY %I ON public.%I USING (%s) WITH CHECK (%s)', r.policyname, r.tablename, r.qual, r.with_check);
    END IF;
  END LOOP;
END $restore$;

-- ── the comparison: same rows, identity by identity, table by table ───────
-- One top-level SELECT, not a loop that PERFORMs ok(). The twenty-seven assertions are the
-- same assertions in the same order, but printed as twenty-seven `ok N` lines, which is what
-- the pgTAP job's counter reads: in a DO block they print from inside plpgsql and the count
-- line for this file reads `plan=40 ok=13 mismatch=1`, which is a true count of the lines and
-- a false picture of what ran. A count the harness cannot see is a count nobody can check.
SELECT ok(a.sig IS NOT DISTINCT FROM b.sig AND a.n = b.n,
          format('%s on %s: %s row(s) before, %s after, same set', a.identity, a.tbl, b.n, a.n))
  FROM snap a
  JOIN snap b ON b.identity = a.identity AND b.tbl = a.tbl AND b.phase = 'before'
 WHERE a.phase = 'after'
 ORDER BY a.identity, a.tbl;

-- ── the equality must not be the equality of two empty sets ───────────────
SELECT ok((SELECT n FROM snap WHERE phase='after' AND identity='owner' AND tbl='platform_settlements') > 0,
          'the owner sees settlements, which is what _is_country_admin_uid has to keep doing for the rewrite to hold');
SELECT ok((SELECT n FROM snap WHERE phase='after' AND identity='owner' AND tbl='orders') > 0,
          'the owner sees orders');
SELECT ok((SELECT n FROM snap WHERE phase='after' AND identity='country_admin' AND tbl='platform_settlements') > 0,
          'the country admin sees settlements at all');
SELECT ok((SELECT n FROM snap WHERE phase='after' AND identity='regional_admin' AND tbl='platform_settlements') > 0,
          'the regional admin sees settlements at all');
SELECT ok((SELECT n FROM snap WHERE phase='after' AND identity='regional_admin' AND tbl='platform_settlements')
        < (SELECT n FROM snap WHERE phase='after' AND identity='country_admin' AND tbl='platform_settlements'),
          'the regional admin sees strictly fewer settlements than the country admin, so scope is exercised');
SELECT ok((SELECT n FROM snap WHERE phase='after' AND identity='merchant_owner_1' AND tbl='order_payments') > 0,
          'merchant owner 1 sees order payments for his own shop');
SELECT ok((SELECT n FROM snap WHERE phase='after' AND identity='customer_1' AND tbl='orders') > 0,
          'customer 1 sees his own orders');
SELECT ok((SELECT n FROM snap WHERE phase='after' AND identity='anon' AND tbl='platform_settlements') <= 0,
          'anon gets no settlement rows, whether as zero rows or as 42501 - it gets neither today nor after');

-- ── the guard must not refuse a behaviour-identical rewrite ───────────────
-- `region_id IN (SELECT _admin_scope_region_ids())` becomes the EXISTS form: same
-- result set, different text. A text pin refuses this; a semantic guard passes it.
ALTER POLICY settlements_admin_region ON public.platform_settlements
  USING ((SELECT public._is_country_admin_uid((SELECT auth.uid())))
         OR ((SELECT public._is_active_admin_uid((SELECT auth.uid())))
             AND region_id IS NOT NULL
             AND EXISTS (SELECT 1 FROM public._admin_scope_region_ids() s WHERE s = region_id)));

SELECT pg_temp.take_snapshot('rewritten');

SELECT is((SELECT count(*)::int FROM snap a JOIN snap b
             ON b.identity = a.identity AND b.tbl = a.tbl AND b.phase = 'rewritten'
            WHERE a.phase = 'after'
              AND a.sig IS NOT DISTINCT FROM b.sig AND a.n = b.n),
          27,
          'the EXISTS rewrite of the settlements predicate shows every identity exactly the rows the IN form showed');

SELECT ok(public._rls_admin_gate_ok(),
          'the pre-state guard passes a policy rewritten to mean the same thing, so it is not a text pin');

-- ── and the same for the second rewrite, IN -> = ANY over an array ────────
-- A bare `= ANY (SELECT ...)` would be the same parse tree as IN and would prove
-- nothing (PostgreSQL deparses both as `= ANY (...)`). The ARRAY form is a different
-- expression with the same meaning under the `region_id IS NOT NULL` guard above.
ALTER POLICY settlements_admin_region ON public.platform_settlements
  USING ((SELECT public._is_country_admin_uid((SELECT auth.uid())))
         OR ((SELECT public._is_active_admin_uid((SELECT auth.uid())))
             AND region_id IS NOT NULL
             AND region_id = ANY (ARRAY(SELECT public._admin_scope_region_ids()))));

SELECT pg_temp.take_snapshot('rewritten_any');

SELECT is((SELECT count(*)::int FROM snap a JOIN snap b
             ON b.identity = a.identity AND b.tbl = a.tbl AND b.phase = 'rewritten_any'
            WHERE a.phase = 'after'
              AND a.sig IS NOT DISTINCT FROM b.sig AND a.n = b.n),
          27,
          'the = ANY (ARRAY(...)) rewrite of the settlements predicate shows every identity exactly the rows the IN form showed');

SELECT ok(public._rls_admin_gate_ok(),
          'the pre-state guard passes the = ANY (ARRAY(...)) form too, so the guard is not pinned to one spelling');

-- ── the guard must be able to say no ──────────────────────────────────────
-- Everything above asks the guard to accept something. A guard that only ever answers true is
-- indistinguishable from `RETURN true`, and that is the one thing a guard in this file must not
-- be: it is the only thing standing between a drifted policy and four ALTER POLICY statements
-- applied on top of it. So feed it the state it exists to reject - a policy that still carries
-- the gate but has lost _admin_write_scope, which is exactly an edit that would leave the policy
-- broader for admins - and require it to refuse.
ALTER POLICY "Admins can view all orders" ON public.orders
  USING ((SELECT public._is_active_admin_uid((SELECT auth.uid())))
         AND admin_has_row_permission('ORDER_VIEW'::text, _merchant_region_id(merchant_id)));

SELECT ok(NOT public._rls_admin_gate_ok(),
          'the guard refuses a policy that lost a predicate its branch depends on, so it can fail');

-- Put the migration's own definition back, from the capture, so the file ends where it started.
DO $restore_one$
DECLARE r record;
BEGIN
  SELECT * INTO r FROM pol_new WHERE tablename = 'orders' AND policyname = 'Admins can view all orders';
  IF r.with_check IS NULL THEN
    EXECUTE format('ALTER POLICY %I ON public.%I USING (%s)', r.policyname, r.tablename, r.qual);
  ELSE
    EXECUTE format('ALTER POLICY %I ON public.%I USING (%s) WITH CHECK (%s)', r.policyname, r.tablename, r.qual, r.with_check);
  END IF;
END $restore_one$;

SELECT * FROM finish();
ROLLBACK;
