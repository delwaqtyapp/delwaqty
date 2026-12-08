-- 1163: a refusal pays the captain in waived commission and asks the customer
-- instead of charging him.
--
-- It must: write no driver_earnings compensation row and no customer debt; grant
-- one waiver per refusal, on every reason, including the third in a month; ask the
-- customer only from the third not_wanted refusal of the calendar month; keep the
-- merchant charge for short/wrong/damaged; leave nothing blocking a new order; and
-- spend the waiver where the earnings are written, post no commission row for a
-- waived order, and charge nothing at the remittance - two commissions, then the
-- charge comes back.
--
-- Run after 1163.
BEGIN;
SELECT plan(13);

CREATE TEMP TABLE _t1118 (cu uuid, d1 uuid, m1 uuid, ow uuid,
                         o1 uuid, o2 uuid, o3 uuid, o4 uuid, o5 uuid,
                         o6 uuid, o7 uuid, o8 uuid,
                         r6 uuid, r7 uuid, r8 uuid);
CREATE TEMP TABLE _t1118_fxerr (step text, msg text);

DO $fx$
DECLARE
  v_step text := 'declare';
  cu uuid := gen_random_uuid(); d1 uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); ow uuid := gen_random_uuid();
  o1 uuid := gen_random_uuid(); o2 uuid := gen_random_uuid(); o3 uuid := gen_random_uuid();
  o4 uuid := gen_random_uuid(); o5 uuid := gen_random_uuid();
  o6 uuid := gen_random_uuid(); o7 uuid := gen_random_uuid(); o8 uuid := gen_random_uuid();
  r6 uuid := gen_random_uuid(); r7 uuid := gen_random_uuid(); r8 uuid := gen_random_uuid();
BEGIN
  v_step := 'users';
  INSERT INTO public.users(id, email, full_name, role) VALUES
    (cu, cu::text||'@example.invalid', 'Refusing Customer', 'customer'),
    (ow, ow::text||'@example.invalid', 'Shop Owner', 'merchant')
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
  v_step := 'merchant';
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (m1, ow, 'Refusal Shop', 15, 0, 'active', true);
  v_step := 'orders';
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, subtotal,
                            delivery_fee, total_amount, payment_status, payment_method)
    VALUES (o1, cu, m1, d1, 'delivering', 25, 15, 40, 'pending', 'cash'),
           (o2, cu, m1, d1, 'delivering', 25, 15, 40, 'pending', 'cash'),
           (o3, cu, m1, d1, 'delivering', 25, 15, 40, 'pending', 'cash'),
           (o4, cu, m1, d1, 'delivering', 25, 15, 40, 'pending', 'cash'),
           (o5, cu, m1, d1, 'delivering', 25, 15, 40, 'pending', 'cash'),
           (o6, cu, m1, d1, 'delivered', 25, 15, 40, 'paid', 'cash'),
           (o7, cu, m1, d1, 'delivered', 25, 15, 40, 'paid', 'cash'),
           (o8, cu, m1, d1, 'delivered', 25, 15, 40, 'paid', 'cash');
  v_step := 'captain and rides';
  INSERT INTO public.drivers(id, user_id, full_name) VALUES (d1, cu, 'Captain') ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.rides(id, order_id, driver_id, fare, currency, payment_method, pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude)
    VALUES (r6, o6, d1, 15, 'EGP', 'cash', 0, 0, 0, 0),
           (r7, o7, d1, 15, 'EGP', 'cash', 0, 0, 0, 0),
           (r8, o8, d1, 15, 'EGP', 'cash', 0, 0, 0, 0);
  v_step := 'fixture table';
  INSERT INTO _t1118 VALUES (cu, d1, m1, ow, o1, o2, o3, o4, o5, o6, o7, o8, r6, r7, r8);
EXCEPTION WHEN OTHERS THEN
  INSERT INTO _t1118_fxerr VALUES (v_step, SQLSTATE || ' ' || SQLERRM);
END
$fx$;

SELECT ok(NOT EXISTS (SELECT 1 FROM _t1118_fxerr),
  'fixture: ' || COALESCE((SELECT 'died at ' || step || ': ' || left(msg, 70) FROM _t1118_fxerr LIMIT 1),
                          'a customer, a captain, a shop and eight orders'));

CREATE OR REPLACE FUNCTION pg_temp.t1118_refuse(p_order uuid, p_reason text)
RETURNS text LANGUAGE plpgsql AS $fn$
DECLARE v_user uuid;
BEGIN
  SELECT user_id INTO v_user FROM public.orders WHERE id = p_order;
  INSERT INTO public.delivery_incidents (order_id, ride_id, reporter_user_id, reporter_role, kind, refusal_reason_code)
  VALUES (p_order, gen_random_uuid(), v_user, 'customer', 'customer_refused', p_reason);
  UPDATE public.orders SET status = 'cancelled', cancelled_by = 'customer' WHERE id = p_order;
  RETURN 'ok';
END
$fn$;

-- ── the captain is made whole on every refusal, and nobody is charged ─────
SELECT pg_temp.t1118_refuse((SELECT o1 FROM _t1118), 'not_wanted');

SELECT is((SELECT count(*)::text FROM public.refusal_waivers w, _t1118 t WHERE w.driver_id = t.d1),
  '1', 'a refusal grants the captain one waiver');

SELECT is((SELECT count(*)::text FROM public.refusal_fee_asks) || '/'
          || (SELECT count(*)::text FROM public.customer_delivery_debts),
  '0/0', 'the first refusal asks the customer for nothing and writes no debt');

SELECT pg_temp.t1118_refuse((SELECT o2 FROM _t1118), 'not_wanted');

SELECT is((SELECT count(*)::text FROM public.refusal_fee_asks), '0',
  'the second refusal of the month is absorbed too, with nothing asked');

SELECT pg_temp.t1118_refuse((SELECT o3 FROM _t1118), 'not_wanted');

SELECT is((SELECT a.amount::text FROM public.refusal_fee_asks a, _t1118 t WHERE a.order_id = t.o3),
  '15.00', 'the third refusal of the month asks for the delivery fee');

SELECT is((SELECT (n.body LIKE '%اختياري%')::text || '/' || (n.body LIKE '%محفظة%')::text
             FROM public.notifications n, _t1118 t
            WHERE n.user_id = t.cu AND n.data ->> 'order_id' = t.o3::text),
  'true/false', 'the ask says it is optional and names no destination');

SELECT is((SELECT count(*)::text FROM public.customer_delivery_debts), '0',
  'no customer debt row exists anywhere on the refusal path');

SELECT is((SELECT count(*)::text FROM pg_trigger
            WHERE tgname = 'trg_orders_refuse_while_indebted'
              AND tgrelid = 'public.orders'::regclass), '0',
  'nothing blocks a new order for an unpaid courtesy ask');

-- ── the merchant still bears short/wrong/damaged, and the captain is paid ─
SELECT pg_temp.t1118_refuse((SELECT o4 FROM _t1118), 'short');

SELECT is((SELECT (SELECT count(*) FROM public.refusal_waivers w, _t1118 t WHERE w.driver_id = t.d1)::text
           || '/' || (SELECT coalesce(sum(l.amount), 0)::text FROM public.merchant_commission_ledger l, _t1118 t
                       WHERE l.merchant_id = t.m1 AND l.kind = 'refusal_delivery_fee')),
  '4/-15.00', 'a short delivery charges the merchant and still pays the captain');

-- ── the waiver is spent where the earnings are written ────────────────────
SELECT public._record_delivery_earnings((SELECT r6 FROM _t1118));

SELECT is((SELECT (SELECT count(*) FROM public.refusal_waiver_uses u, _t1118 t WHERE u.driver_id = t.d1)::text
           || '/' || (SELECT e.amount::text FROM public.driver_earnings e, _t1118 t WHERE e.ride_id = t.r6)
           || '/' || (SELECT count(*)::text FROM public.platform_commissions p, _t1118 t WHERE p.reference_id = t.r6)),
  '1/15.00/0', 'the first delivered order pays the full fare, posts no commission row, and spends the waiver');

SELECT public._749_post_remittance_commissions((SELECT d1 FROM _t1118), (SELECT m1 FROM _t1118),
                                               (SELECT o6 FROM _t1118), 25);

SELECT is((SELECT count(*)::text FROM public.driver_commission_ledger l, _t1118 t
            WHERE l.driver_id = t.d1 AND l.order_id = t.o6),
  '0', 'the remittance does not charge back what the earnings said he kept');

SELECT public._record_delivery_earnings((SELECT r7 FROM _t1118));

SELECT is((SELECT (SELECT count(*) FROM public.refusal_waiver_uses u, _t1118 t WHERE u.driver_id = t.d1)::text
           || '/' || (SELECT sum(w.waived_orders)::text FROM public.refusal_waivers w, _t1118 t WHERE w.driver_id = t.d1)),
  '2/2', 'the second order spends the second commission and closes the first waiver');

SELECT public._record_delivery_earnings((SELECT r8 FROM _t1118));

SELECT is((SELECT (SELECT count(*) FROM public.refusal_waiver_uses u, _t1118 t WHERE u.driver_id = t.d1)::text
           || '/' || (SELECT count(*)::text FROM public.refusal_waivers w, _t1118 t
                       WHERE w.driver_id = t.d1 AND w.waived_orders = 2)
           || '/' || (SELECT count(*)::text FROM public.driver_commission_ledger l, _t1118 t
                       WHERE l.driver_id = t.d1 AND l.kind = 'commission')),
  '3/1/0', 'two commissions per waiver: the first stops at two, the third order starts the next, nothing is charged');

SELECT * FROM finish();
ROLLBACK;
