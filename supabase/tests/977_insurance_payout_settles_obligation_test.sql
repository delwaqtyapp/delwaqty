-- 977: a payout settles an obligation, so the status flip has a row behind it.
--
-- It must: pay out of the merchant's insurance balance and leave an APPROVED
-- refund_requests row for the order; flip payment_status to 'refunded' only with
-- that row present; refuse a second payout for an order that is already settled,
-- taking nothing from the balance; and settle a pending customer request in
-- place instead of filing a second row for the same order.
--
-- Run after migration 977. This file has never been executed - there is no
-- Postgres server on the machine it was written on, only the client - so CI is
-- its first real run. If it fails, look at the fixture first.

BEGIN;
SELECT plan(8);

CREATE TEMP TABLE _t977 (ow uuid, cu uuid, mu uuid, m1 uuid, o1 uuid, o2 uuid);
GRANT SELECT ON _t977 TO anon, authenticated;
CREATE TEMP TABLE _t977_out (k text PRIMARY KEY, v jsonb);
GRANT SELECT ON _t977_out TO anon, authenticated;
CREATE TEMP TABLE _t977_err (step text, msg text);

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
    (ow, ow::text || '@example.invalid', 'Owner 977',    'owner'),
    (cu, cu::text || '@example.invalid', 'Customer 977', 'customer'),
    (mu, mu::text || '@example.invalid', 'Shop 977',     'merchant')
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;

  v_step := 'merchant';
  INSERT INTO public.merchants(id, owner_user_id, name, status, is_open,
                               latitude, longitude, delivery_fee)
    VALUES (m1, mu, '977 shop', 'active', true, 0, 0, 15);

  v_step := 'orders';
  INSERT INTO public.orders(id, user_id, merchant_id, status, payment_status,
                            payment_method, subtotal, delivery_fee, total_amount)
    VALUES (o1, cu, m1, 'delivered', 'paid', 'cash', 150, 15, 165),
           (o2, cu, m1, 'delivered', 'paid', 'cash', 100, 15, 115);

  -- the product ships the insurance feature off; this suite exercises it
  v_step := 'insurance on';
  INSERT INTO public.insurance_settings(id, insurance_enabled) VALUES (1, true)
    ON CONFLICT (id) DO UPDATE SET insurance_enabled = true;

  v_step := 'insurance balance';
  INSERT INTO public.merchant_insurance_accounts(merchant_id, balance) VALUES (m1, 400)
    ON CONFLICT (merchant_id) DO UPDATE SET balance = 400, updated_at = now();

  v_step := 'fixture table';
  INSERT INTO _t977 VALUES (ow, cu, mu, m1, o1, o2);
EXCEPTION WHEN OTHERS THEN
  INSERT INTO _t977_err VALUES (v_step, SQLSTATE || ' ' || SQLERRM);
END
$fx$;

SELECT ok(NOT EXISTS (SELECT 1 FROM _t977_err),
  'fixture: ' || COALESCE((SELECT 'died at ' || step || ': ' || left(msg, 90)
                             FROM _t977_err LIMIT 1),
                          'an owner, a customer, a shop, two paid orders, insurance on with 400'));

CREATE OR REPLACE FUNCTION pg_temp.t977_settle(p_uid uuid, p_order uuid, p_amount numeric)
RETURNS jsonb LANGUAGE plpgsql AS $fn$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', p_uid::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_settle_customer_refund_from_merchant_insurance(p_order, p_amount, 't977 payout');
  PERFORM set_config('role', 'postgres', true);
  RETURN v;
END
$fn$;

-- ── the payout leaves the obligation behind it ──────────────────────────────
INSERT INTO _t977_out SELECT 'payout', pg_temp.t977_settle(
  (SELECT ow FROM _t977), (SELECT o1 FROM _t977), 150);

SELECT is((SELECT v ->> 'ok' FROM _t977_out WHERE k = 'payout'), 'true',
  'a paid order pays out of the merchant insurance balance');

SELECT is((SELECT count(*)::int FROM public.refund_requests r, _t977 t
            WHERE r.order_id = t.o1 AND r.status = 'approved' AND r.approved_amount = 150),
  1, 'the payout leaves one approved obligation row for the order');

SELECT is((SELECT o.payment_status FROM public.orders o, _t977 t WHERE o.id = t.o1),
  'refunded', 'and the order says refunded only with that row in place');

SELECT is((SELECT a.balance::text FROM public.merchant_insurance_accounts a, _t977 t
            WHERE a.merchant_id = t.m1),
  '250.00', 'the merchant insurance balance took the payout, once');

-- ── the same order cannot be paid twice ─────────────────────────────────────
-- Drop the ledger row so the ledger's own guard cannot answer first: this is the
-- case where the payout runs again with the obligation row already there.
DELETE FROM public.merchant_insurance_ledger
 WHERE order_id = (SELECT o1 FROM _t977) AND kind = 'refund_payout';

INSERT INTO _t977_out SELECT 'payout_again', pg_temp.t977_settle(
  (SELECT ow FROM _t977), (SELECT o1 FROM _t977), 150);

SELECT is((SELECT v ->> 'code' FROM _t977_out WHERE k = 'payout_again'),
  'REFUND_ALREADY_SETTLED', 'a second payout for a settled order is refused, not paid again');

SELECT is((SELECT a.balance::text FROM public.merchant_insurance_accounts a, _t977 t
            WHERE a.merchant_id = t.m1),
  '250.00', 'and the refused second payout takes nothing from the balance');

-- ── a pending customer request is settled in place ──────────────────────────
INSERT INTO public.refund_requests (order_id, user_id, amount, reason_code, details, status)
  SELECT o2, cu, 40, 'other', 'customer asked for a refund', 'pending' FROM _t977;

INSERT INTO _t977_out SELECT 'settle_pending', pg_temp.t977_settle(
  (SELECT ow FROM _t977), (SELECT o2 FROM _t977), 40);

SELECT is((SELECT count(*)::int || '/' || max(r.status) || '/' || max(r.approved_amount)::text
             FROM public.refund_requests r, _t977 t WHERE r.order_id = t.o2),
  '1/approved/40.00', 'a pending customer request is settled in place, not filed a second time');

SELECT * FROM finish();
ROLLBACK;
