-- 1003: paying a customer in cash leaves a record, and the record cannot be paid
-- twice.
--
-- It must: refuse a settle with no reference; settle a pending obligation and
-- write amount, time, actor and reference; write an audit row; refuse a second
-- settle by name rather than by amount; refuse an amount above what is owed;
-- refuse to settle a rejected request; settle a pending customer top-up the same
-- way; and leave the live-per-order index correct, so the settled row no longer
-- occupies the order and a new obligation can be filed for it.
--
-- Nothing here needs 978: it reads status, amount and the cash columns only, and
-- it never writes obligation_kind.
--
-- Run after migration 1003. This file has never been executed - there is no
-- Postgres server on the machine it was written on, only the client - so CI is
-- its first real run. If it fails, look at the fixture first.

BEGIN;
SELECT plan(15);

CREATE TEMP TABLE _t1003 (ow uuid, cu uuid, mu uuid, m1 uuid, o1 uuid, o2 uuid, r1 uuid, r2 uuid, t1 uuid);
GRANT SELECT ON _t1003 TO anon, authenticated;
CREATE TEMP TABLE _t1003_out (k text PRIMARY KEY, v jsonb);
GRANT SELECT ON _t1003_out TO anon, authenticated;
CREATE TEMP TABLE _t1003_err (step text, msg text);

DO $fx$
DECLARE
  ow uuid := gen_random_uuid();
  cu uuid := gen_random_uuid();
  mu uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid();
  o1 uuid := gen_random_uuid();
  o2 uuid := gen_random_uuid();
  r1 uuid := gen_random_uuid();
  r2 uuid := gen_random_uuid();
  t1 uuid := gen_random_uuid();
  v_step text := 'declare';
BEGIN
  v_step := 'auth.users';
  INSERT INTO auth.users(id, email)
    SELECT g, g::text || '@example.invalid' FROM unnest(ARRAY[ow, cu, mu]) g
    ON CONFLICT (id) DO NOTHING;

  v_step := 'users';
  INSERT INTO public.users(id, email, full_name, role) VALUES
    (ow, ow::text || '@example.invalid', 'Owner 1003',    'owner'),
    (cu, cu::text || '@example.invalid', 'Customer 1003', 'customer'),
    (mu, mu::text || '@example.invalid', 'Shop 1003',     'merchant')
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;

  v_step := 'merchant';
  INSERT INTO public.merchants(id, owner_user_id, name, status, is_open,
                               latitude, longitude, delivery_fee)
    VALUES (m1, mu, '1003 shop', 'active', true, 0, 0, 15);

  v_step := 'orders';
  INSERT INTO public.orders(id, user_id, merchant_id, status, payment_status,
                            payment_method, subtotal, delivery_fee, total_amount)
    VALUES (o1, cu, m1, 'cancelled', 'paid', 'cash', 150, 15, 165),
           (o2, cu, m1, 'delivered', 'paid', 'cash', 20, 15, 35);

  v_step := 'refund requests';
  -- r1: an obligation waiting to be paid in cash, on the cancelled order
  -- r2: one already rejected, which must never be settled
  INSERT INTO public.refund_requests (id, order_id, user_id, amount, reason_code, details, status)
    VALUES (r1, o1, cu, 165, 'other', 'cancel refund credit refused', 'pending'),
           (r2, o2, cu, 10, 'other', 'already decided', 'rejected');

  v_step := 'topup request';
  INSERT INTO public.topup_requests (id, account_id, amount, currency, payment_method, status)
    VALUES (t1, cu, 200, 'EGP', 'bank_transfer', 'pending');

  v_step := 'fixture table';
  INSERT INTO _t1003 VALUES (ow, cu, mu, m1, o1, o2, r1, r2, t1);
EXCEPTION WHEN OTHERS THEN
  INSERT INTO _t1003_err VALUES (v_step, SQLSTATE || ' ' || SQLERRM);
END
$fx$;

SELECT ok(NOT EXISTS (SELECT 1 FROM _t1003_err),
  'fixture: ' || COALESCE((SELECT 'died at ' || step || ': ' || left(msg, 90)
                             FROM _t1003_err LIMIT 1),
                          'an owner, a customer, a cancelled paid order with a pending obligation, a rejected request, a pending top-up'));

CREATE OR REPLACE FUNCTION pg_temp.t1003_refund(p_uid uuid, p_req uuid, p_ref text, p_amount numeric DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql AS $fn$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', p_uid::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_settle_refund_in_cash(p_req, p_ref, p_amount, 't989 settle');
  PERFORM set_config('role', 'postgres', true);
  RETURN v;
END
$fn$;

CREATE OR REPLACE FUNCTION pg_temp.t1003_topup(p_uid uuid, p_req uuid, p_ref text)
RETURNS jsonb LANGUAGE plpgsql AS $fn$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', p_uid::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_settle_topup_in_cash(p_req, p_ref, NULL, 't989 settle');
  PERFORM set_config('role', 'postgres', true);
  RETURN v;
END
$fn$;

-- ── a cash payment needs a reference ───────────────────────────────────────
INSERT INTO _t1003_out SELECT 'no_ref', pg_temp.t1003_refund(
  (SELECT ow FROM _t1003), (SELECT r1 FROM _t1003), 'x');

SELECT is((SELECT v ->> 'code' FROM _t1003_out WHERE k = 'no_ref'), 'REFERENCE_REQUIRED',
  'a settle with no usable reference is refused: a cash payment without one is a claim, not a record');

-- ── an amount above what is owed is refused ────────────────────────────────
INSERT INTO _t1003_out SELECT 'too_much', pg_temp.t1003_refund(
  (SELECT ow FROM _t1003), (SELECT r1 FROM _t1003), 'CASH-1003-1', 200);

SELECT is((SELECT v ->> 'code' FROM _t1003_out WHERE k = 'too_much'), 'INVALID_AMOUNT',
  'a settle above the amount owed is refused');

-- ── the real settle ────────────────────────────────────────────────────────
INSERT INTO _t1003_out SELECT 'settle', pg_temp.t1003_refund(
  (SELECT ow FROM _t1003), (SELECT r1 FROM _t1003), 'CASH-1003-1');

SELECT is((SELECT v ->> 'ok' FROM _t1003_out WHERE k = 'settle'), 'true',
  'a pending obligation settles in cash');

SELECT is((SELECT r.status || '/' || r.cash_reference || '/' || r.approved_amount::text
             FROM public.refund_requests r, _t1003 t WHERE r.id = t.r1),
  'settled_cash/CASH-1003-1/165.00',
  'the row carries the status, the reference and the amount paid');

SELECT is((SELECT (r.settled_in_cash_at IS NOT NULL)::text || '/' || (r.settled_in_cash_by = t.ow)::text
             FROM public.refund_requests r, _t1003 t WHERE r.id = t.r1),
  'true/true', 'and it names when the money was handed over and who handed it over');

SELECT is((SELECT count(*)::int FROM public.activity_logs a, _t1003 t
            WHERE a.action = 'REFUND_SETTLED_IN_CASH' AND a.resource_id = t.r1::text),
  1, 'the settle writes its audit row');

SELECT is((SELECT o.payment_status FROM public.orders o, _t1003 t WHERE o.id = t.o1),
  'refunded', 'and the order finally says refunded, because the money went back');

-- ── the status, not the amount, stops a second payment ─────────────────────
INSERT INTO _t1003_out SELECT 'again', pg_temp.t1003_refund(
  (SELECT ow FROM _t1003), (SELECT r1 FROM _t1003), 'CASH-1003-2');

SELECT is((SELECT v ->> 'code' FROM _t1003_out WHERE k = 'again'), 'ALREADY_SETTLED_IN_CASH',
  'a second settle is refused by status, before any amount is compared');

SELECT is((SELECT r.cash_reference FROM public.refund_requests r, _t1003 t WHERE r.id = t.r1),
  'CASH-1003-1', 'and the first payment record is untouched');

SELECT is((SELECT count(*)::int FROM public.activity_logs a, _t1003 t
            WHERE a.action = 'REFUND_SETTLED_IN_CASH' AND a.resource_id = t.r1::text),
  1, 'and the refused second settle writes no second audit row');

-- ── a rejected request is not payable ──────────────────────────────────────
INSERT INTO _t1003_out SELECT 'rejected', pg_temp.t1003_refund(
  (SELECT ow FROM _t1003), (SELECT r2 FROM _t1003), 'CASH-1003-3');

SELECT is((SELECT v ->> 'code' FROM _t1003_out WHERE k = 'rejected'), 'ALREADY_REJECTED',
  'a rejected request cannot be settled in cash');

-- ── the top-up door ────────────────────────────────────────────────────────
INSERT INTO _t1003_out SELECT 'topup', pg_temp.t1003_topup(
  (SELECT ow FROM _t1003), (SELECT t1 FROM _t1003), 'CASH-1003-T1');

SELECT is((SELECT v ->> 'ok' FROM _t1003_out WHERE k = 'topup'), 'true',
  'a pending customer top-up settles in cash the same way');

SELECT is((SELECT r.status || '/' || r.cash_reference
             FROM public.topup_requests r, _t1003 t WHERE r.id = t.t1),
  'settled_cash/CASH-1003-T1', 'and it carries the same record');

-- ── the live-per-order index still does its job ────────────────────────────
SELECT lives_ok($t$
INSERT INTO public.refund_requests (order_id, user_id, amount, reason_code)
  SELECT o1, cu, 40, 'other' FROM _t1003;
$t$, 'a settled row leaves the live set, so a new obligation can be filed for the same order');

SELECT * FROM finish();
ROLLBACK;
