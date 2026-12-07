-- 1119: the goods a refused delivery leaves with the captain come back to the shop.
--
-- It must: open a return the moment a refusal is recorded, and for nothing else;
-- let the shop's own owner close it once and tell a second tap what happened;
-- restore stock exactly once, through 967's pos_stock_apply, with no second writer
-- and no direct products.stock_quantity UPDATE in 1119; let the same goods go to a
-- second customer of the same shop and to nobody else; close a return the shop
-- never confirmed once the window passes, and say so to the shop; and keep each of
-- those answers readable to the three people involved and to nobody else.
--
-- What this file does NOT prove, on purpose: it inserts the refusal incident
-- rather than driving captain_report_customer_refused, because 912's own test
-- proves the real path and the attach point here is a trigger on that insert.
-- The stock movement is 967's behaviour: the assertion that the units came back
-- is here because a return that only moves rows is not a return, and if it fails
-- the answer is in pos_stock_apply, not in this migration. product_inventory is
-- 967's column to assert; this file reads products.stock_quantity, the column the
-- order path decrements and 601 restores.
--
-- Run after migration 1119, which itself refuses to apply until 967 is on master.

BEGIN;
SELECT plan(33);

CREATE TEMP TABLE _t1119 (cap uuid, cu_a uuid, cu_b uuid, oth uuid, own uuid,
                         mow uuid, mow2 uuid, m1 uuid, m2 uuid, d1 uuid,
                         p1 uuid, p3 uuid,
                         o_a uuid, o_a3 uuid, o_a4 uuid, o_a5 uuid, o_a6 uuid,
                         o_b uuid, o_other uuid, o_same uuid, o_noret uuid);
GRANT SELECT ON _t1119 TO anon, authenticated;
-- The fixture records which step died, and why, in the test's own title: the CI
-- log cuts a failing line at about 120 characters and drops the diagnostic.
CREATE TEMP TABLE _t1119_fxerr (step text, msg text);

DO $fx$
DECLARE
  v_step text := 'declare';
  cap uuid := gen_random_uuid(); cu_a uuid := gen_random_uuid(); cu_b uuid := gen_random_uuid();
  oth uuid := gen_random_uuid(); own uuid := gen_random_uuid();
  mow uuid := gen_random_uuid(); mow2 uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); m2 uuid := gen_random_uuid(); d1 uuid := gen_random_uuid();
  p1 uuid := gen_random_uuid(); p3 uuid := gen_random_uuid();
  o_a uuid := gen_random_uuid(); o_a3 uuid := gen_random_uuid();
  o_a4 uuid := gen_random_uuid(); o_a5 uuid := gen_random_uuid();
  o_a6 uuid := gen_random_uuid(); o_b uuid := gen_random_uuid();
  o_other uuid := gen_random_uuid(); o_same uuid := gen_random_uuid();
  o_noret uuid := gen_random_uuid();
  r_a uuid; r_a3 uuid; r_a4 uuid; r_a5 uuid; r_a6 uuid; r_noret uuid;
BEGIN
  v_step := 'auth.users';
  INSERT INTO auth.users(id, email)
    SELECT g, g::text || '@example.invalid'
      FROM unnest(ARRAY[cap, cu_a, cu_b, oth, own, mow, mow2]) g
    ON CONFLICT (id) DO NOTHING;

  v_step := 'users';
  INSERT INTO public.users(id, email, full_name, role) VALUES
    (cap,  cap::text||'@example.invalid',  'Return Captain',    'driver'),
    (cu_a, cu_a::text||'@example.invalid','Refusing Customer', 'customer'),
    (cu_b, cu_b::text||'@example.invalid','Second Customer',   'customer'),
    (oth,  oth::text||'@example.invalid', 'Bystander',         'customer'),
    (own,  own::text||'@example.invalid', 'Owner',             'owner'),
    (mow,  mow::text||'@example.invalid', 'Shop Owner',        'merchant'),
    (mow2, mow2::text||'@example.invalid','Other Shop Owner',  'merchant')
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;

  v_step := 'merchants';
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (m1, mow,  'Return Shop', 15, 20, 'active', true),
           (m2, mow2, 'Other Shop',  15, 20, 'active', true);

  v_step := 'drivers';
  INSERT INTO public.drivers(id, user_id, full_name) VALUES (d1, cap, 'Return Captain');

  v_step := 'products';
  -- p1 is counted (the order path decrements products.stock_quantity); p3 is not,
  -- and a return of uncounted goods must close without an error, exactly as the
  -- old set-based restock skipped rows whose stock_quantity was NULL.
  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity) VALUES
    (p1, m1, 'Returned Goods', 10, 100),
    (p3, m1, 'Uncounted Goods', 5, NULL);
  INSERT INTO public.product_inventory(product_id, merchant_id, stock_quantity)
    VALUES (p1, m1, 100)
    ON CONFLICT (product_id) DO UPDATE SET stock_quantity = 100;

  v_step := 'orders';
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, subtotal,
                            delivery_fee, total_amount, payment_status)
    VALUES (o_a,     cu_a, m1, d1,   'delivering', 25, 15, 40, 'paid'),
           (o_a3,    cu_a, m1, d1,   'delivering', 10, 15, 25, 'paid'),
           (o_a4,    cu_a, m1, d1,   'delivering', 10, 15, 25, 'paid'),
           (o_a5,    cu_a, m1, d1,   'delivering', 10, 15, 25, 'paid'),
           (o_a6,    cu_a, m1, d1,   'delivering', 10, 15, 25, 'paid'),
           (o_b,     cu_b, m1, NULL, 'pending',    20, 15, 35, 'pending'),
           (o_other, cu_b, m2, NULL, 'pending',    10, 15, 25, 'pending'),
           (o_same,  cu_a, m1, NULL, 'pending',    10, 15, 25, 'pending'),
           (o_noret, cu_a, m1, NULL, 'pending',    10, 15, 25, 'pending');

  v_step := 'order_items';
  INSERT INTO public.order_items(order_id, product_id, quantity, unit_price, total_price, product_name)
    VALUES (o_a,  p1, 2, 10, 20, 'Returned Goods'),
           (o_a,  p3, 1,  5,  5, 'Uncounted Goods'),
           (o_a3, p1, 1, 10, 10, 'Returned Goods'),
           (o_a4, p1, 1, 10, 10, 'Returned Goods'),
           (o_a5, p1, 1, 10, 10, 'Returned Goods'),
           (o_a6, p1, 1, 10, 10, 'Returned Goods'),
           (o_b,  p1, 2, 10, 20, 'Returned Goods');

  v_step := 'rides';
  INSERT INTO public.rides(id, driver_id, order_id, status,
                           pickup_latitude, pickup_longitude,
                           dropoff_latitude, dropoff_longitude)
    VALUES (gen_random_uuid(), d1, o_a,     'inTrip', 30.0, 31.0, 30.1, 31.1),
           (gen_random_uuid(), d1, o_a3,    'inTrip', 30.0, 31.0, 30.1, 31.1),
           (gen_random_uuid(), d1, o_a4,    'inTrip', 30.0, 31.0, 30.1, 31.1),
           (gen_random_uuid(), d1, o_a5,    'inTrip', 30.0, 31.0, 30.1, 31.1),
           (gen_random_uuid(), d1, o_a6,    'inTrip', 30.0, 31.0, 30.1, 31.1),
           (gen_random_uuid(), d1, o_noret, 'inTrip', 30.0, 31.0, 30.1, 31.1);
  SELECT id INTO r_a     FROM public.rides WHERE order_id = o_a;
  SELECT id INTO r_a3    FROM public.rides WHERE order_id = o_a3;
  SELECT id INTO r_a4    FROM public.rides WHERE order_id = o_a4;
  SELECT id INTO r_a5    FROM public.rides WHERE order_id = o_a5;
  SELECT id INTO r_a6    FROM public.rides WHERE order_id = o_a6;
  SELECT id INTO r_noret FROM public.rides WHERE order_id = o_noret;

  v_step := 'incidents';
  -- One refusal per order, plus two rows that must open nothing: a non-refusal
  -- incident on o_noret, and a second refusal on o_a (one order, one return).
  INSERT INTO public.delivery_incidents
    (ride_id, order_id, reporter_user_id, reporter_role, kind, note, status, refusal_reason_code)
    VALUES (r_a,     o_a,     cap, 'driver', 'customer_refused', 'مش عايزه', 'open', 'not_wanted'),
           (r_noret, o_noret, cap, 'driver', 'delay',            'اتأخر',    'open', NULL),
           (r_a,     o_a,     cap, 'driver', 'customer_refused', 'مش عايزه', 'open', 'not_wanted'),
           (r_a3,    o_a3,    cap, 'driver', 'customer_refused', 'مش عايزه', 'open', 'not_wanted'),
           (r_a4,    o_a4,    cap, 'driver', 'customer_refused', 'مش عايزه', 'open', 'not_wanted'),
           (r_a5,    o_a5,    cap, 'driver', 'customer_refused', 'مش عايزه', 'open', 'not_wanted'),
           (r_a6,    o_a6,    cap, 'driver', 'customer_refused', 'مش عايزه', 'open', 'not_wanted');

  v_step := 'fixture table';
  INSERT INTO _t1119 VALUES (cap, cu_a, cu_b, oth, own, mow, mow2, m1, m2, d1,
    p1, p3, o_a, o_a3, o_a4, o_a5, o_a6, o_b, o_other, o_same, o_noret);
EXCEPTION WHEN OTHERS THEN
  INSERT INTO _t1119_fxerr VALUES (v_step, SQLSTATE || ' ' || SQLERRM);
END
$fx$;

SELECT ok(NOT EXISTS (SELECT 1 FROM _t1119_fxerr),
  'fixture: ' || COALESCE((SELECT 'died at ' || step || ': ' || left(msg, 70)
                             FROM _t1119_fxerr LIMIT 1),
                          'two customers, two shops, a captain, nine orders, seven incidents'));

-- helpers: call each function as a named person, the way the app does
CREATE OR REPLACE FUNCTION pg_temp.t1119_confirm(p_uid uuid, p_order uuid)
RETURNS jsonb LANGUAGE plpgsql AS $fn$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', p_uid::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_confirm_return(p_order);
  PERFORM set_config('role', 'postgres', true);
  RETURN v;
END
$fn$;

CREATE OR REPLACE FUNCTION pg_temp.t1119_link(p_uid uuid, p_a uuid, p_b uuid)
RETURNS jsonb LANGUAGE plpgsql AS $fn$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', p_uid::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.link_redelivery(p_a, p_b);
  PERFORM set_config('role', 'postgres', true);
  RETURN v;
END
$fn$;

CREATE OR REPLACE FUNCTION pg_temp.t1119_status(p_uid uuid, p_order uuid)
RETURNS jsonb LANGUAGE plpgsql AS $fn$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', p_uid::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.get_return_status(p_order);
  PERFORM set_config('role', 'postgres', true);
  RETURN v;
END
$fn$;

CREATE OR REPLACE FUNCTION pg_temp.t1119_read_returns()
RETURNS text LANGUAGE plpgsql AS $fn$
DECLARE v_n bigint;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', (SELECT cu_a FROM _t1119)::text, true);
  PERFORM set_config('role', 'authenticated', true);
  BEGIN
    SELECT count(*) INTO v_n FROM public.goods_returns;
  EXCEPTION WHEN insufficient_privilege THEN
    PERFORM set_config('role', 'postgres', true);
    RETURN 'DENIED';
  END;
  PERFORM set_config('role', 'postgres', true);
  RETURN 'READ ' || v_n;
END
$fn$;

CREATE OR REPLACE FUNCTION pg_temp.t1119_window(p_uid uuid, p_hours integer)
RETURNS jsonb LANGUAGE plpgsql AS $fn$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', p_uid::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.set_refusal_return_window(p_hours);
  PERFORM set_config('role', 'postgres', true);
  RETURN v;
END
$fn$;

-- ── the row opens itself, once, and only for a refusal ───────────────────
SELECT is((SELECT g.status FROM public.goods_returns g, _t1119 t WHERE g.order_id = t.o_a),
  'returning', 'a refusal opens a return for the order the captain kept the goods of');

SELECT is((SELECT count(*) FROM public.goods_returns g, _t1119 t WHERE g.order_id = t.o_noret),
  0::bigint, 'an incident that is not a refusal opens no return');

SELECT is((SELECT count(*) FROM public.goods_returns g, _t1119 t WHERE g.order_id = t.o_a),
  1::bigint, 'a second refusal on the same order leaves one return, not two');

-- ── the shop's own owner closes it, once ─────────────────────────────────
SELECT is((pg_temp.t1119_confirm((SELECT oth FROM _t1119), (SELECT o_a FROM _t1119)) ->> 'code'),
  'FORBIDDEN', 'another shop''s owner cannot close this shop''s return');

SELECT is((SELECT g.status FROM public.goods_returns g, _t1119 t WHERE g.order_id = t.o_a),
  'returning', 'the refused close changed nothing');

SELECT is((pg_temp.t1119_confirm((SELECT mow FROM _t1119), (SELECT o_a FROM _t1119)) ->> 'ok'),
  'true', 'the shop''s owner closes the return');

SELECT is((SELECT g.status || '/' || (g.restocked_at IS NOT NULL)::text
             FROM public.goods_returns g, _t1119 t WHERE g.order_id = t.o_a),
  'returned/true', 'the return is closed and records that the goods were restocked');

SELECT is((pg_temp.t1119_confirm((SELECT mow FROM _t1119), (SELECT o_a FROM _t1119)) ->> 'code'),
  'ALREADY_CLOSED', 'a second tap is told it is already closed, not silently ignored');

SELECT is((SELECT p.stock_quantity FROM public.products p, _t1119 t WHERE p.id = t.p1),
  102, 'the two units came back to the shelf through 967''s pos_stock_apply (if this fails, read pos_stock_apply, not 1119)');

SELECT is((SELECT p.stock_quantity FROM public.products p, _t1119 t WHERE p.id = t.p3),
  NULL::integer, 'an uncounted product is skipped, never counted from nothing');

SELECT is((SELECT count(*) FROM public.activity_logs a, _t1119 t
            WHERE a.action = 'GOODS_RETURNED'
              AND a.resource_id = (SELECT g.id::text FROM public.goods_returns g WHERE g.order_id = t.o_a)),
  1::bigint, 'the close is in the audit log');

-- ── the same goods go to a second customer, and to nobody else ───────────
SELECT is((pg_temp.t1119_link((SELECT mow FROM _t1119), (SELECT o_a3 FROM _t1119),
                             (SELECT o_other FROM _t1119)) ->> 'code'),
  'OTHER_MERCHANT', 'a redelivery cannot point at another shop''s order');

SELECT is((pg_temp.t1119_link((SELECT mow FROM _t1119), (SELECT o_a3 FROM _t1119),
                             (SELECT o_same FROM _t1119)) ->> 'code'),
  'SAME_CUSTOMER', 'a redelivery cannot point at the same customer''s next order');

SELECT is((pg_temp.t1119_link((SELECT mow FROM _t1119), (SELECT o_a3 FROM _t1119),
                             (SELECT o_a3 FROM _t1119)) ->> 'code'),
  'SAME_ORDER', 'an order cannot be a redelivery of itself');

SELECT is((pg_temp.t1119_link((SELECT oth FROM _t1119), (SELECT o_a3 FROM _t1119),
                             (SELECT o_b FROM _t1119)) ->> 'code'),
  'FORBIDDEN', 'someone outside the shop cannot link a redelivery');

SELECT is((pg_temp.t1119_link((SELECT mow FROM _t1119), (SELECT o_a3 FROM _t1119),
                             (SELECT o_b FROM _t1119)) ->> 'ok'),
  'true', 'the shop links the same goods to a second customer''s order');

SELECT is((SELECT o.redelivery_of::text || '/' || g.redelivery_order_id::text
             FROM public.orders o, public.goods_returns g, _t1119 t
            WHERE o.id = t.o_b AND g.order_id = t.o_a3),
  (SELECT o_a3::text || '/' || o_b::text FROM _t1119),
  'both rows say which order came from which');

SELECT is((pg_temp.t1119_link((SELECT mow FROM _t1119), (SELECT o_a6 FROM _t1119),
                             (SELECT o_b FROM _t1119)) ->> 'code'),
  'ALREADY_A_REDELIVERY', 'one order cannot be the redelivery of two returns');

SELECT is((pg_temp.t1119_link((SELECT mow FROM _t1119), (SELECT o_a FROM _t1119),
                             (SELECT o_b FROM _t1119)) ->> 'code'),
  'INVALID_STATUS', 'a return that is already closed cannot be linked again');

-- ── a shop that never confirms does not hold the record open ─────────────
UPDATE public.goods_returns SET opened_at = now() - interval '13 hours'
 WHERE order_id = (SELECT o_a4 FROM _t1119);

SELECT is(public.refusal_return_autoclose_sweep(), 1,
  'the sweep closes the one return that outlived the window, and only that one');

SELECT is((SELECT g.status || '/' || g.auto_closed::text
             FROM public.goods_returns g, _t1119 t WHERE g.order_id = t.o_a4),
  'returned/true', 'the swept return is closed as returned and says it closed itself');

SELECT is((SELECT count(*) FROM public.notifications n, _t1119 t
            WHERE n.user_id = t.mow
              AND n.data ->> 'event' = 'goods_return_autoclosed'
              AND n.data ->> 'order_id' = t.o_a4::text),
  1::bigint, 'the shop is told in Arabic that the return closed itself');

SELECT is((SELECT g.status FROM public.goods_returns g, _t1119 t WHERE g.order_id = t.o_a5),
  'returning', 'a return still inside the window is left alone');

-- ── what each of the three people can read ───────────────────────────────
SELECT is((v ->> 'ok') || '/' || (v ->> 'exists') || '/' || (v ->> 'status')
          || '/' || (v ->> 'restocked'),
  'true/true/returned/true',
  'the customer reads his own return, and sees what the row says')
  FROM (SELECT pg_temp.t1119_status((SELECT cu_a FROM _t1119), (SELECT o_a FROM _t1119)) AS v) q;

SELECT is((pg_temp.t1119_status((SELECT oth FROM _t1119), (SELECT o_a FROM _t1119)) ->> 'code'),
  'FORBIDDEN', 'a stranger reads no return');

SELECT is((v ->> 'ok') || '/' || (v ->> 'exists'), 'true/false',
  'an order with no return answers that there is none')
  FROM (SELECT pg_temp.t1119_status((SELECT cu_a FROM _t1119), (SELECT o_noret FROM _t1119)) AS v) q;

-- ── the window is a setting, and only the owner sets it ──────────────────
SELECT is((pg_temp.t1119_window((SELECT mow FROM _t1119), 12) ->> 'code'),
  'FORBIDDEN', 'a merchant owner cannot change the platform window');

SELECT is((pg_temp.t1119_window((SELECT own FROM _t1119), 0) ->> 'code'),
  'OUT_OF_RANGE', 'a window of zero hours is refused');

-- The call and the read-back are two statements on purpose: in one statement the
-- planner is free to evaluate the setting before the function that changes it.
CREATE TEMP TABLE _t1119_out (k text PRIMARY KEY, v jsonb);
INSERT INTO _t1119_out
  SELECT 'window', pg_temp.t1119_window((SELECT own FROM _t1119), 18);
SELECT is((v ->> 'ok') || '/' || (SELECT s.refusal_return_window_hours::text
                                    FROM public.platform_settings s WHERE s.id = 'default'),
  'true/18', 'the owner sets the window and the setting reads back')
  FROM _t1119_out WHERE k = 'window';

-- ── nobody without a session touches a return ────────────────────────────
SELECT is(has_function_privilege('anon', 'public.merchant_confirm_return(uuid)', 'EXECUTE'),
  false, 'anon cannot close a return');
SELECT is(has_function_privilege('anon', 'public.link_redelivery(uuid,uuid)', 'EXECUTE'),
  false, 'anon cannot link a redelivery');

SELECT is(pg_temp.t1119_read_returns(), 'DENIED',
  'a signed-in client cannot read the returns table directly');

SELECT * FROM finish();
ROLLBACK;
