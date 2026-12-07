-- 1127: a cancelled paid order leaves the money it owes written down.
--
-- It must: keep the answer _wallet_credit gave instead of throwing it away; when
-- that answer is ok=false, leave the order at payment_status 'paid' (the money
-- did not move) and write a pending refund_requests row the admin review can
-- settle; when it is ok=true, flip the order to 'refunded' and write no row at
-- all, so a refund that landed can never also look payable in cash; leave an
-- unpaid order untouched; and make cancel_order and merchant_reject_order answer
-- with what actually happened rather than with the order's status before the
-- attempt.
--
-- How the refusal is produced: an earlier wallet credit for the same order with a
-- different amount makes _wallet_credit answer IDEMPOTENCY_CONFLICT, which is one
-- of the four ok=false answers that already exist today. 968's customer-wallet
-- refusal takes the same branch - the code branches on ok=false, never on a
-- string - so this proves the branch without waiting for 968.
--
-- Run after migration 1127.
BEGIN;
SELECT plan(34);

CREATE TEMP TABLE _t1127 (cu uuid, cu2 uuid, mow uuid, own uuid, m1 uuid,
                         o_a uuid, o_b uuid, o_c uuid, o_d uuid, o_e uuid, o_f uuid,
                         o_h uuid, o_k uuid);
GRANT SELECT ON _t1127 TO anon, authenticated;
CREATE TEMP TABLE _t1127_fxerr (step text, msg text);
CREATE TEMP TABLE _t1127_out (k text PRIMARY KEY, v jsonb);

DO $fx$
DECLARE
  v_step text := 'declare';
  cu uuid := gen_random_uuid(); cu2 uuid := gen_random_uuid();
  mow uuid := gen_random_uuid(); own uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid();
  o_a uuid := gen_random_uuid(); o_b uuid := gen_random_uuid();
  o_c uuid := gen_random_uuid(); o_d uuid := gen_random_uuid();
  o_e uuid := gen_random_uuid(); o_f uuid := gen_random_uuid();
  o_h uuid := gen_random_uuid();
  o_k uuid := gen_random_uuid();
BEGIN
  v_step := 'auth.users';
  INSERT INTO auth.users(id, email)
    SELECT g, g::text || '@example.invalid' FROM unnest(ARRAY[cu, cu2, mow, own]) g
    ON CONFLICT (id) DO NOTHING;

  v_step := 'users';
  INSERT INTO public.users(id, email, full_name, role) VALUES
    (cu,  cu::text||'@example.invalid',  'Refund Customer',   'customer'),
    (cu2, cu2::text||'@example.invalid', 'Second Customer',   'customer'),
    (mow, mow::text||'@example.invalid', 'Shop Owner',        'merchant'),
    (own, own::text||'@example.invalid', 'Owner',             'owner')
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;

  v_step := 'merchants';
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (m1, mow, 'Refund Shop', 15, 20, 'active', true);

  v_step := 'orders';
  INSERT INTO public.orders(id, user_id, merchant_id, status, subtotal, delivery_fee,
                            total_amount, payment_status)
    VALUES (o_a, cu,  m1, 'pending', 25, 15, 40, 'paid'),
           (o_b, cu2, m1, 'pending', 15, 15, 30, 'paid'),
           (o_c, cu,  m1, 'pending',  5, 15, 20, 'pending'),
           (o_d, cu2, m1, 'pending', 35, 15, 50, 'paid'),
           (o_e, cu,  m1, 'pending', 45, 15, 60, 'paid'),
           (o_f, cu2, m1, 'pending', 55, 15, 70, 'paid'),
           (o_h, cu,  m1, 'pending', 15, 15, 30, 'paid'),
           (o_k, cu,  m1, 'pending', 40, 15, 55, 'paid');

  -- the refusals: an earlier credit for the same order, for a different amount
  v_step := 'wallet conflicts';
  INSERT INTO public.wallet_transactions (wallet_id, type, amount, reference_type, reference_id, description)
    VALUES (public._ensure_wallet(cu),  'credit', 39, 'refund', o_a, 'earlier partial credit'),
           (public._ensure_wallet(cu2), 'credit', 49, 'refund', o_d, 'earlier partial credit'),
           (public._ensure_wallet(cu2), 'credit', 69, 'refund', o_f, 'earlier partial credit');

  -- a refund the CUSTOMER asked for: obligation_kind stays NULL
  v_step := 'customer refund request';
  INSERT INTO public.refund_requests (order_id, user_id, amount, reason_code, details, status)
    VALUES (o_h, cu, 30, 'other', 'customer asked for a refund', 'pending');

  -- o_k: the refund for this order is already APPROVED, and an earlier credit
  -- for a different amount exists, so the helper's idempotency branch runs with a
  -- shortfall and nowhere to file it.
  v_step := 'approved refund for o_k';
  INSERT INTO public.refund_requests (order_id, user_id, amount, reason_code, status, approved_amount)
    VALUES (o_k, cu, 40, 'other', 'approved', 40);
  INSERT INTO public.wallet_transactions (wallet_id, type, amount, reference_type, reference_id, description)
    VALUES (public._ensure_wallet(cu), 'credit', 20, 'refund', o_k, 'earlier partial credit');

  v_step := 'fixture table';
  INSERT INTO _t1127 VALUES (cu, cu2, mow, own, m1, o_a, o_b, o_c, o_d, o_e, o_f, o_h, o_k);
EXCEPTION WHEN OTHERS THEN
  INSERT INTO _t1127_fxerr VALUES (v_step, SQLSTATE || ' ' || SQLERRM);
END
$fx$;

CREATE TEMP TABLE _t978b (du uuid, d1 uuid, o_g uuid, r_g uuid);
DO $fx2$
DECLARE
  du uuid := gen_random_uuid(); d1 uuid := gen_random_uuid();
  og uuid := gen_random_uuid(); rg uuid := gen_random_uuid();
  m1 uuid; cu uuid; v_step text := 'declare';
BEGIN
  SELECT t.m1, t.cu INTO m1, cu FROM _t1127 t;
  v_step := 'captain';
  INSERT INTO auth.users(id, email) VALUES (du, du::text || '@example.invalid');
  INSERT INTO public.users(id, email, full_name, role)
    VALUES (du, du::text || '@example.invalid', 'Captain 1127', 'driver');
  INSERT INTO public.drivers(id, user_id, full_name) VALUES (d1, du, 'Captain 1127');
  v_step := 'order and ride';
  INSERT INTO public.orders(id, user_id, merchant_id, status, subtotal, delivery_fee,
                            total_amount, payment_status, driver_id)
    VALUES (og, cu, m1, 'delivering', 55, 15, 70, 'paid', d1);
  INSERT INTO public.rides(id, order_id, rider_id, driver_id,
                           pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude)
    VALUES (rg, og, cu, d1, 0, 0, 0, 0);
  v_step := 'earlier credit';
  INSERT INTO public.wallet_transactions (wallet_id, type, amount, reference_type, reference_id, description)
    VALUES (public._ensure_wallet(cu), 'credit', 10, 'refund', og, 'earlier partial credit');
  INSERT INTO _t978b VALUES (du, d1, og, rg);
EXCEPTION WHEN OTHERS THEN
  INSERT INTO _t1127_fxerr VALUES ('captain fixture: ' || v_step, SQLSTATE || ' ' || SQLERRM);
END
$fx2$;

SELECT ok(NOT EXISTS (SELECT 1 FROM _t1127_fxerr),
  'fixture: ' || COALESCE((SELECT 'died at ' || step || ': ' || left(msg, 70)
                             FROM _t1127_fxerr LIMIT 1),
                          'two customers, a shop, six orders, three earlier partial credits'));

-- ── the credit is refused: the order stays paid and the money is written down ──
SELECT lives_ok($t$
DO $f$
DECLARE t _t1127%ROWTYPE;
BEGIN
  SELECT * INTO t FROM _t1127;
  PERFORM public._finalize_order_cancel(t.o_a, 'system', 'customer changed mind', true, true, true, 'system');
END
$f$;
$t$, 'a paid order still cancels when the credit is refused');

SELECT is((SELECT o.status FROM public.orders o, _t1127 t WHERE o.id = t.o_a),
  'cancelled', 'the order is cancelled');

SELECT is((SELECT o.payment_status FROM public.orders o, _t1127 t WHERE o.id = t.o_a),
  'paid', 'payment_status is not flipped to refunded when nothing was credited');

SELECT is((SELECT count(*) FROM public.refund_requests r, _t1127 t
            WHERE r.order_id = t.o_a AND r.status = 'pending'),
  1::bigint, 'the obligation is a pending refund request the admin review can see');

SELECT is((SELECT r.amount::text || '/' || r.reason_code FROM public.refund_requests r, _t1127 t
            WHERE r.order_id = t.o_a),
  '1.00/other', 'IDEMPOTENCY_CONFLICT owes the shortfall (40 - 39 already credited), never the whole total again');

SELECT is((SELECT (r.details LIKE '%IDEMPOTENCY_CONFLICT%')::text
             FROM public.refund_requests r, _t1127 t WHERE r.order_id = t.o_a),
  'true', 'the failing credit code is in the details, so the reviewer knows why');

SELECT is((SELECT count(*) FROM public.activity_logs a, _t1127 t
            WHERE a.action = 'REFUND_OBLIGATION_RECORDED' AND a.resource_id = t.o_a::text),
  1::bigint, 'the record is in the audit log as well');

-- ── the credit lands: the order is refunded and no row is written ────────────
SELECT lives_ok($t$
DO $f$
DECLARE t _t1127%ROWTYPE;
BEGIN
  SELECT * INTO t FROM _t1127;
  PERFORM public._finalize_order_cancel(t.o_b, 'system', 'shop closed', true, true, true, 'system');
END
$f$;
$t$, 'a paid order cancels when the credit lands');

SELECT is((SELECT o.payment_status FROM public.orders o, _t1127 t WHERE o.id = t.o_b),
  'refunded', 'payment_status says refunded only because the money moved');

SELECT is((SELECT count(*) FROM public.refund_requests r, _t1127 t WHERE r.order_id = t.o_b),
  0::bigint, 'a refund that landed leaves no payable row behind');

-- ── an unpaid order has nothing to refund ───────────────────────────────────
SELECT lives_ok($t$
DO $f$
DECLARE t _t1127%ROWTYPE;
BEGIN
  SELECT * INTO t FROM _t1127;
  PERFORM public._finalize_order_cancel(t.o_c, 'system', 'never paid', true, true, true, 'system');
END
$f$;
$t$, 'an unpaid order cancels');

SELECT is((SELECT o.payment_status || '/' ||
                  (SELECT count(*) FROM public.refund_requests r WHERE r.order_id = t.o_c)::text
             FROM public.orders o, _t1127 t WHERE o.id = t.o_c),
  'pending/0', 'an unpaid order keeps its payment status and owes nothing');

-- ── what the customer is told, and what the merchant is told ────────────────
CREATE OR REPLACE FUNCTION pg_temp.t1127_as(p_uid uuid, p_order uuid)
RETURNS jsonb LANGUAGE plpgsql AS $fn$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', p_uid::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.cancel_order(p_order);
  PERFORM set_config('role', 'postgres', true);
  RETURN v;
END
$fn$;

CREATE OR REPLACE FUNCTION pg_temp.t1127_reject(p_uid uuid, p_order uuid)
RETURNS jsonb LANGUAGE plpgsql AS $fn$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', p_uid::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_reject_order(p_order);
  PERFORM set_config('role', 'postgres', true);
  RETURN v;
END
$fn$;

INSERT INTO _t1127_out SELECT 'cancel_pending', pg_temp.t1127_as((SELECT cu2 FROM _t1127), (SELECT o_d FROM _t1127));
INSERT INTO _t1127_out SELECT 'cancel_clean',   pg_temp.t1127_as((SELECT cu FROM _t1127),  (SELECT o_e FROM _t1127));

SELECT is((SELECT v ->> 'refunded' FROM _t1127_out WHERE k = 'cancel_pending'),
  'false', 'a cancel whose refund was refused no longer answers refunded: true');

SELECT is((SELECT v ->> 'refund' FROM _t1127_out WHERE k = 'cancel_pending'),
  'pending', 'it answers that the refund is pending');

SELECT is((SELECT (v ->> 'refunded') || '/' || (v ->> 'refund') FROM _t1127_out WHERE k = 'cancel_clean'),
  'true/refunded', 'a cancel whose refund landed answers refunded and refunded');

SELECT is((pg_temp.t1127_reject((SELECT mow FROM _t1127), (SELECT o_f FROM _t1127)) ->> 'refund'),
  'pending', 'a merchant rejection whose refund was refused answers refund pending');

SELECT is((SELECT (n.body LIKE '%مستحق%')::text || '/' || (n.body LIKE '%محفظتك%')::text
             FROM public.notifications n, _t1127 t
            WHERE n.user_id = t.cu2 AND n.data ->> 'order_id' = t.o_f::text),
  'true/false', 'the customer is told the amount is owed, and is not pointed at a wallet');

SELECT is(has_function_privilege('anon', 'public.cancel_order(uuid,text)', 'EXECUTE'),
  false, 'anon cannot cancel an order');

CREATE OR REPLACE FUNCTION pg_temp.t1127_review(p_uid uuid, p_request uuid)
RETURNS jsonb LANGUAGE plpgsql AS $fn$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', p_uid::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_review_refund(p_request, true, 't1127 review');
  PERFORM set_config('role', 'postgres', true);
  RETURN v;
END
$fn$;

CREATE OR REPLACE FUNCTION pg_temp.t1127_captain(p_uid uuid, p_order uuid)
RETURNS jsonb LANGUAGE plpgsql AS $fn$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', p_uid::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.captain_report_customer_refused(p_order);
  PERFORM set_config('role', 'postgres', true);
  RETURN v;
END
$fn$;

-- ── the admin door cannot pay the same order twice ──────────────────────────
INSERT INTO _t1127_out SELECT 'review_a', pg_temp.t1127_review(
  (SELECT own FROM _t1127),
  (SELECT r.id FROM public.refund_requests r, _t1127 t WHERE r.order_id = t.o_a));

SELECT is((SELECT v ->> 'code' FROM _t1127_out WHERE k = 'review_a'),
  'SETTLE_IN_CASH', 'approving an obligation whose order already has a refund credited refuses instead of paying twice');

SELECT is((SELECT sum(w.balance)::text FROM public.wallets w, _t1127 t WHERE w.user_id = t.cu),
  '39.00', 'and the customer is not credited a second time');

-- ── 849: a refused refund no longer takes the captain report down with it ───
SELECT lives_ok($t$
DO $f$
DECLARE t _t978b%ROWTYPE;
BEGIN
  SELECT * INTO t FROM _t978b;
  PERFORM pg_temp.t1127_captain(t.du, t.o_g);
END
$f$;
$t$, '849: the captain report survives a refused refund instead of raising REFUND_CREDIT_FAILED');

SELECT is((SELECT o.status || '/' || o.payment_status FROM public.orders o, _t978b t WHERE o.id = t.o_g),
  'cancelled/paid', '849: the order is closed and still says paid, because nothing was credited');

SELECT is((SELECT r.amount::text || '/' || coalesce(r.obligation_kind, 'null')
             FROM public.refund_requests r, _t978b t WHERE r.order_id = t.o_g),
  '45.00/cancel_refund', '849: the delivery-fee-kept refund is recorded as a platform obligation, shortfall only');

SELECT is(pg_temp.t1127_captain((SELECT du FROM _t978b), (SELECT o_g FROM _t978b)) ->> 'code',
  'ALREADY_REPORTED', '849: a second tap answers the first report rather than recording a second obligation');

CREATE OR REPLACE FUNCTION pg_temp.t1127_audits(p_uid uuid)
RETURNS jsonb LANGUAGE plpgsql AS $fn$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', p_uid::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_list_refund_obligation_audits(50);
  PERFORM set_config('role', 'postgres', true);
  RETURN v;
END
$fn$;

CREATE OR REPLACE FUNCTION pg_temp.t1127_list(p_uid uuid)
RETURNS jsonb LANGUAGE plpgsql AS $fn$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', p_uid::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_list_refund_requests('all', 200);
  PERFORM set_config('role', 'postgres', true);
  RETURN v;
END
$fn$;

-- ── a customer-initiated refund: refused, named, never an exception ─────────
SELECT lives_ok($t$
DO $f$
DECLARE t _t1127%ROWTYPE; v jsonb;
BEGIN
  SELECT * INTO t FROM _t1127;
  v := pg_temp.t1127_review(t.own,
    (SELECT r.id FROM public.refund_requests r, _t1127 t2 WHERE r.order_id = t2.o_h));
  INSERT INTO _t1127_out VALUES ('review_cust', v);
END
$f$;
$t$, 'admin_review_refund: a customer-initiated refund no longer raises when the credit is refused');

SELECT ok(
  (SELECT (r.status = 'approved')
      OR (r.status = 'pending' AND (o.v ->> 'code') IS NOT NULL)
     FROM public.refund_requests r, _t1127_out o, _t1127 t
    WHERE r.order_id = t.o_h AND o.k = 'review_cust'),
  'admin_review_refund: the request is either settled or still pending with a named code, never stuck behind an exception');

-- ── the audit-only rows are readable and counted where the reviewer looks ───
SELECT is(pg_temp.t1127_audits((SELECT cu FROM _t1127)) ->> 'code', 'FORBIDDEN',
  'the audit list is refused to a user without review_refund');

SELECT is(pg_temp.t1127_audits((SELECT own FROM _t1127)) ->> 'ok', 'true',
  'the reviewer can read the audit-only rows');

SELECT is(pg_temp.t1127_list((SELECT own FROM _t1127)) ->> 'obligation_audit_count',
         pg_temp.t1127_audits((SELECT own FROM _t1127)) ->> 'count',
  'the refunds list carries the audit-only count, so the fallback is seen where the rows are reviewed');

-- ── an approved row is not "on the queue" ───────────────────────────────────
INSERT INTO _t1127_out SELECT 'approved_live', public._refund_obligation_record(
  (SELECT o_k FROM _t1127), (SELECT cu FROM _t1127), 55, 't1127 approved live');

SELECT is((SELECT (v ->> 'recorded')::boolean::text FROM _t1127_out WHERE k = 'approved_live'),
  'false', 'an approved refund row is not counted as the obligation being on the queue');

SELECT is((SELECT a.action FROM public.activity_logs a, _t1127 t
            WHERE a.resource_id = t.o_k::text
            ORDER BY a."timestamp" DESC LIMIT 1),
  'REFUND_OBLIGATION_UNRECORDED_SHORTFALL',
  'the shortfall that could not be filed gets its own audit action instead of a recorded line');

SELECT is((SELECT (a.details ->> 'live_request_id') IS NOT NULL
                  AND (a.details ->> 'unrecorded_owed')::numeric > 0
             FROM public.activity_logs a, _t1127 t
            WHERE a.resource_id = t.o_k::text
            ORDER BY a."timestamp" DESC LIMIT 1)::text,
  'true', 'and that audit line names the approved row and the amount left unrecorded');

-- ── the invariant, not the current callers ──────────────────────────────────
SELECT is((SELECT count(*)::int
             FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
            WHERE n.nspname = 'public' AND p.prokind = 'f'
              AND p.proname <> '_finalize_order_cancel'
              AND position('_finalize_order_cancel(' in p.prosrc) > 0
              AND position(', false, false,' in p.prosrc) > 0
              AND position('_refund_obligation_record' in p.prosrc) = 0),
  0, 'no caller skips the refund branch without recording the obligation itself');

SELECT * FROM finish();
ROLLBACK;
