-- 912 review fixes, each proven against the row the fix is about.
--   1. admin_settle_customer_debt refuses a top-up request id (the wallet already holds that money; the customer pays with pay_my_delivery_debt), and its reference form still works;
--   2. an unconfirmed paid_marked transfer does not stop the debt, and the shop's
--      later confirmation voids it instead of charging twice.
-- Small on purpose: two orders, one captain. If the fixture dies, its title names the
-- step. Run after migration 912. Everything rolls back.
BEGIN;
SELECT plan(9);

CREATE TEMP TABLE _t912r (cap uuid, cu uuid, cu2 uuid, fin uuid, own uuid, mow uuid, m1 uuid, d1 uuid,
                          o1 uuid, o2 uuid, tr_pending uuid, tr_other uuid, tr_own uuid);
GRANT SELECT ON _t912r TO anon, authenticated;
CREATE TEMP TABLE _t912r_err (step text, msg text);

DO $fx$
DECLARE v_step text := 'declare'; v_reg uuid := gen_random_uuid();
  cap uuid := gen_random_uuid(); cu uuid := gen_random_uuid(); cu2 uuid := gen_random_uuid();
  fin uuid := gen_random_uuid(); own uuid := gen_random_uuid(); mow uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); d1 uuid := gen_random_uuid();
  o1 uuid := gen_random_uuid(); o2 uuid := gen_random_uuid();
  r1 uuid := gen_random_uuid(); r2 uuid := gen_random_uuid();
  t1 uuid := gen_random_uuid(); t2 uuid := gen_random_uuid(); t3 uuid := gen_random_uuid();
BEGIN
  -- financial_permissions has foreign keys to auth.users: the ids exist there first.
  v_step := 'auth.users';
  INSERT INTO auth.users(id, email)
    SELECT g, g::text || '@example.invalid' FROM unnest(ARRAY[cap, cu, cu2, fin, own, mow]) g
    ON CONFLICT (id) DO NOTHING;
  v_step := 'users';
  INSERT INTO public.users(id, email, full_name, role) VALUES
    (cap, cap::text||'@example.invalid', 'Captain', 'driver'),
    (cu,  cu::text||'@example.invalid',  'Customer', 'customer'),
    (cu2, cu2::text||'@example.invalid', 'Other Customer', 'customer'),
    (fin, fin::text||'@example.invalid', 'Finance Staff', 'admin'),
    (own, own::text||'@example.invalid', 'Owner', 'owner'),
    (mow, mow::text||'@example.invalid', 'Shop Owner', 'merchant')
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
  v_step := 'financial_permissions';
  INSERT INTO public.financial_permissions (user_id, permission, granted_by) VALUES
    (fin, 'settle_customer_debt', own);

  -- 361's _admin_scope_allows: is_admin() (675: admin_management row), then an assignment that
  -- covers the customer's region (scope set explicitly: 860 made the default 'self'), and the
  -- region on users AND on user_region_preferences. Without these fin gets a denial that looks like a bug.
  v_step := 'finance admin scope';
  INSERT INTO public.regions(id, code, name_ar, type) VALUES (v_reg, 'fx912-' || v_reg::text, 'منطقة اختبار', 'city');
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active) VALUES (fin, own, true);
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by) VALUES (fin, v_reg, 'descendants', own);
  UPDATE public.users SET region_id = v_reg WHERE id IN (cu, cu2);
  INSERT INTO public.user_region_preferences(user_id, region_id, source)
    SELECT g, v_reg, 'verified' FROM unnest(ARRAY[cu, cu2]) g;
  v_step := 'merchants';
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (m1, mow, 'Review Shop', 15, 20, 'active', true);
  v_step := 'drivers';
  INSERT INTO public.drivers(id, user_id, full_name) VALUES (d1, cap, 'Captain');
  v_step := 'orders';
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, subtotal,
                            delivery_fee, total_amount, payment_status)
    VALUES (o1, cu, m1, d1, 'delivering', 10, 15, 25, 'pending'),
           (o2, cu, m1, d1, 'delivering', 10, 15, 25, 'pending');
  v_step := 'rides';
  INSERT INTO public.rides(id, driver_id, order_id, status,
                           pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude)
    VALUES (r1, d1, o1, 'inTrip', 30.0, 31.0, 30.1, 31.1),
           (r2, d1, o2, 'inTrip', 30.0, 31.0, 30.1, 31.1);
  -- the captain is at the door: the arrival check is what decides whether
  -- the fee is paid at report time or held for review
  INSERT INTO public.driver_locations(driver_id, latitude, longitude, updated_at)
    VALUES (d1, 30.1, 31.1, now())
  ON CONFLICT (driver_id) DO UPDATE
    SET latitude = EXCLUDED.latitude, longitude = EXCLUDED.longitude,
        updated_at = EXCLUDED.updated_at;
  v_step := 'direct payment';
  INSERT INTO public.order_direct_payments(order_id, merchant_id, method_kind, payee_snapshot, state)
    VALUES (o1, m1, 'instapay', 'review fixture', 'paid_marked');
  v_step := 'topup requests';
  INSERT INTO public.topup_requests(id, account_id, amount, status) VALUES
    (t1, cu,  15, 'pending'), (t2, cu2, 15, 'approved'), (t3, cu, 15, 'approved');
  v_step := 'fixture table';
  INSERT INTO _t912r VALUES (cap, cu, cu2, fin, own, mow, m1, d1, o1, o2, t1, t2, t3);
EXCEPTION WHEN OTHERS THEN
  INSERT INTO _t912r_err VALUES (v_step, SQLSTATE || ' ' || SQLERRM);
END
$fx$;
SELECT ok(NOT EXISTS (SELECT 1 FROM _t912r_err),
  'review fixture: ' || COALESCE((SELECT 'died at ' || step || ': ' || left(msg, 70) FROM _t912r_err LIMIT 1),
                                 'two orders, one captain, one direct payment, three top-up requests'));

CREATE OR REPLACE FUNCTION pg_temp.t912r_report(p_order uuid) RETURNS jsonb
LANGUAGE plpgsql AS $fn$
DECLARE t _t912r%ROWTYPE; v jsonb;
BEGIN
  SELECT * INTO t FROM _t912r;
  PERFORM set_config('request.jwt.claim.sub', t.cap::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.captain_report_customer_refused(p_order, 'review', 'not_wanted');
  PERFORM set_config('role', 'postgres', true);
  RETURN v;
END
$fn$;

-- ── 2. an unconfirmed paid_marked claim does not stop the debt ────────────
SELECT is((pg_temp.t912r_report((SELECT o1 FROM _t912r)) ->> 'ok'), 'true',
  'a refusal on an order whose direct transfer is only marked paid is recorded');
SELECT is((SELECT d.status FROM public.customer_delivery_debts d, _t912r t WHERE d.order_id = t.o1),
  'open', 'the debt exists: the customer''s claim of payment is not the shop''s receipt');

UPDATE public.order_direct_payments SET state = 'confirmed', confirmed_at = now()
 WHERE order_id = (SELECT o1 FROM _t912r);
SELECT is((SELECT d.status FROM public.customer_delivery_debts d, _t912r t WHERE d.order_id = t.o1),
  'void', 'when the shop confirms the transfer later, the debt is void, not charged twice');

-- ── 1. settlement evidence must be his own approved request ───────────────
SELECT is((pg_temp.t912r_report((SELECT o2 FROM _t912r)) ->> 'ok'), 'true',
  'the second refusal leaves a debt to settle');
SELECT set_config('request.jwt.claim.sub', (SELECT fin FROM _t912r)::text, true);
SELECT throws_ok(
  $q$SELECT public.admin_settle_customer_debt((SELECT d.id FROM public.customer_delivery_debts d, _t912r t WHERE d.order_id = t.o2), 'ref', NULL, (SELECT tr_pending FROM _t912r))$q$,
  'P0001', NULL, 'a pending top-up request id is not accepted');
SELECT throws_ok(
  $q$SELECT public.admin_settle_customer_debt((SELECT d.id FROM public.customer_delivery_debts d, _t912r t WHERE d.order_id = t.o2), 'ref', NULL, (SELECT tr_other FROM _t912r))$q$,
  'P0001', NULL, 'another customers top-up request id is not accepted');
SELECT throws_ok(
  $q$SELECT public.admin_settle_customer_debt((SELECT d.id FROM public.customer_delivery_debts d, _t912r t WHERE d.order_id = t.o2), 'ref', NULL, (SELECT tr_own FROM _t912r))$q$,
  'P0001', NULL, 'his own approved top-up request id is not accepted either: the wallet holds that money, pay_my_delivery_debt takes it');
SELECT is(
  (public.admin_settle_customer_debt((SELECT d.id FROM public.customer_delivery_debts d, _t912r t WHERE d.order_id = t.o2),
     'bank transfer seen outside the app', NULL, NULL) ->> 'code'),
  'OK', 'the reference form still settles money that arrived outside the wallet');

SELECT * FROM finish();
ROLLBACK;
