-- 1121: the insurance payout records what is owed. It does not say the customer
-- was paid.
--
-- It must: debit the merchant's insurance balance once; leave a PENDING
-- refund_requests row for the shortfall; leave orders.payment_status at 'paid',
-- because the customer has not been handed anything yet; notify the customer;
-- answer a second call without taking a second pound; and refuse outright, before
-- any money moves, when the order already has a live request - the customer's own
-- request is never touched or overwritten.
--
-- Run after migration 1121. This file has never been executed - there is no
-- Postgres server on the machine it was written on, only the client - so CI is
-- its first real run. If it fails, look at the fixture first.

BEGIN;
SELECT plan(11);

CREATE TEMP TABLE _t1121 (ow uuid, cu uuid, mu uuid, m1 uuid, o1 uuid, o2 uuid);
GRANT SELECT ON _t1121 TO anon, authenticated;
CREATE TEMP TABLE _t1121_out (k text PRIMARY KEY, v jsonb);
GRANT SELECT ON _t1121_out TO anon, authenticated;
CREATE TEMP TABLE _t1121_err (step text, msg text);

DO $fx$
DECLARE
  ow uuid := gen_random_uuid();
  cu uuid := gen_random_uuid();
  mu uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid();
  o1 uuid := gen_random_uuid();
  o2 uuid := gen_random_uuid();
  v_step text := 'declare';
BEGIN
  v_step := 'auth.users';
  INSERT INTO auth.users(id, email)
    SELECT g, g::text || '@example.invalid' FROM unnest(ARRAY[ow, cu, mu]) g
    ON CONFLICT (id) DO NOTHING;

  v_step := 'users';
  INSERT INTO public.users(id, email, full_name, role) VALUES
    (ow, ow::text || '@example.invalid', 'Owner 1121',    'owner'),
    (cu, cu::text || '@example.invalid', 'Customer 1121', 'customer'),
    (mu, mu::text || '@example.invalid', 'Shop 1121',     'merchant')
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;

  v_step := 'merchant';
  INSERT INTO public.merchants(id, owner_user_id, name, status, is_open,
                               latitude, longitude, delivery_fee)
    VALUES (m1, mu, '1121 shop', 'active', true, 0, 0, 15);

  v_step := 'orders';
  INSERT INTO public.orders(id, user_id, merchant_id, status, payment_status,
                            payment_method, subtotal, delivery_fee, total_amount)
    VALUES (o1, cu, m1, 'cancelled', 'paid', 'cash', 150, 15, 165),
           (o2, cu, m1, 'cancelled', 'paid', 'cash', 100, 15, 115);

  -- o2 already has the customer's own request open
  v_step := 'customer request';
  INSERT INTO public.refund_requests (order_id, user_id, amount, reason_code, details, status)
    VALUES (o2, cu, 40, 'quality', 'the customer asked first', 'pending');

  -- the product ships the insurance feature off; this suite exercises it
  v_step := 'insurance on';
  INSERT INTO public.insurance_settings(id, insurance_enabled) VALUES (1, true)
    ON CONFLICT (id) DO UPDATE SET insurance_enabled = true;

  v_step := 'insurance balance';
  INSERT INTO public.merchant_insurance_accounts(merchant_id, balance) VALUES (m1, 400)
    ON CONFLICT (merchant_id) DO UPDATE SET balance = 400, updated_at = now();

  v_step := 'fixture table';
  INSERT INTO _t1121 VALUES (ow, cu, mu, m1, o1, o2);
EXCEPTION WHEN OTHERS THEN
  INSERT INTO _t1121_err VALUES (v_step, SQLSTATE || ' ' || SQLERRM);
END
$fx$;

SELECT ok(NOT EXISTS (SELECT 1 FROM _t1121_err),
  'fixture: ' || COALESCE((SELECT 'died at ' || step || ': ' || left(msg, 90)
                             FROM _t1121_err LIMIT 1),
                          'an owner, a customer, a shop, two cancelled paid orders, one with the customer''s own request open'));

CREATE OR REPLACE FUNCTION pg_temp.t1121_settle(p_uid uuid, p_order uuid, p_amount numeric)
RETURNS jsonb LANGUAGE plpgsql AS $fn$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', p_uid::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_settle_customer_refund_from_merchant_insurance(p_order, p_amount, 't1121 payout');
  PERFORM set_config('role', 'postgres', true);
  RETURN v;
END
$fn$;

-- ── the payout records the debt ────────────────────────────────────────────
INSERT INTO _t1121_out SELECT 'payout', pg_temp.t1121_settle(
  (SELECT ow FROM _t1121), (SELECT o1 FROM _t1121), 150);

SELECT is((SELECT v ->> 'ok' FROM _t1121_out WHERE k = 'payout'), 'true',
  'a cancelled paid order pays out of the merchant insurance balance');

SELECT is((SELECT v ->> 'owed' FROM _t1121_out WHERE k = 'payout'), '150.00',
  'and it answers with what is now owed');

SELECT is((SELECT count(*)::int FROM public.refund_requests r, _t1121 t
            WHERE r.order_id = t.o1 AND r.status = 'pending' AND r.amount = 150),
  1, 'the payout leaves a PENDING obligation row for the shortfall');

SELECT is((SELECT count(*)::int FROM public.refund_requests r, _t1121 t
            WHERE r.order_id = t.o1 AND r.status = 'approved'),
  0, 'and it does not write approved: the customer has not been paid yet');

SELECT is((SELECT o.payment_status FROM public.orders o, _t1121 t WHERE o.id = t.o1),
  'paid', 'the order still says paid, because no money reached the customer');

SELECT is((SELECT a.balance::text FROM public.merchant_insurance_accounts a, _t1121 t
            WHERE a.merchant_id = t.m1),
  '250.00', 'the merchant insurance balance took the payout, once');

SELECT is((SELECT count(*)::int FROM public.notifications n, _t1121 t
            WHERE n.user_id = t.cu AND n.data ->> 'refund_request_id' IS NOT NULL
              AND n.data ->> 'status' = 'pending'),
  1, 'and the customer is told what is owed and that it comes in cash');

-- ── a second call takes nothing ────────────────────────────────────────────
INSERT INTO _t1121_out SELECT 'again', pg_temp.t1121_settle(
  (SELECT ow FROM _t1121), (SELECT o1 FROM _t1121), 150);

SELECT is((SELECT a.balance::text FROM public.merchant_insurance_accounts a, _t1121 t
            WHERE a.merchant_id = t.m1),
  '250.00', 'a second call for the same order takes nothing more from the balance');

-- ── the customer's own request is never touched ────────────────────────────
INSERT INTO _t1121_out SELECT 'blocked', pg_temp.t1121_settle(
  (SELECT ow FROM _t1121), (SELECT o2 FROM _t1121), 115);

SELECT is((SELECT v ->> 'code' FROM _t1121_out WHERE k = 'blocked'), 'OBLIGATION_ALREADY_OPEN',
  'an order with the customer''s own request open is refused by name');

SELECT is((SELECT r.status || '/' || r.amount::text || '/' || coalesce(r.details, '')
             FROM public.refund_requests r, _t1121 t WHERE r.order_id = t.o2),
  'pending/40.00/the customer asked first',
  'and that request is left exactly as the customer filed it');

SELECT * FROM finish();
ROLLBACK;
