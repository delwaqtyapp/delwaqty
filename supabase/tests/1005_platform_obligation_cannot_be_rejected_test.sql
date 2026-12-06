-- 1005: a debt the platform filed is never rejected, and withdrawing one takes two
-- people.
--
-- It must: refuse reject on a row the platform filed, by name, and leave the row
-- exactly as it was; still reject a row the customer filed; let one admin ask for a
-- withdrawal with a reason and refuse to let the same admin confirm it; refuse a
-- confirmation nobody asked for; on confirmation, keep the row, the amount, the
-- order and the reason, take it out of the live set, and tell the customer it was
-- withdrawn and why, never that it was rejected; and tell the admin screen which
-- rows are the platform's.
--
-- How a row is known to be platform-filed, and what this exercises: obligation_kind
-- set by 978 (the cancelled order), a 'refund_payout' insurance ledger row from 749
-- (the delivered order), and neither of the two (the customer's own request).
--
-- One assumption worth naming: the confirmation path resolves the order's merchant
-- region through 749's helper, which falls back to the root region, and the owner
-- holds FINANCIAL_SETTLEMENT_APPROVE there. On a database with no region rows at all
-- that path answers REGION_UNRESOLVED and the three assertions after it fail loudly
-- rather than silently passing.
--
-- Run after migration 1005.
BEGIN;
SELECT plan(24);

CREATE TEMP TABLE _t1005 (cu uuid, own uuid, a1 uuid, mow uuid, m1 uuid,
                          o_c uuid, o_i uuid, o_u uuid, r_c uuid, r_i uuid, r_u uuid);
GRANT SELECT ON _t1005 TO anon, authenticated;
CREATE TEMP TABLE _t1005_fxerr (step text, msg text);
CREATE TEMP TABLE _t1005_out (k text PRIMARY KEY, v jsonb);

DO $fx$
DECLARE
  v_step text := 'declare';
  cu uuid := gen_random_uuid(); own uuid := gen_random_uuid();
  a1 uuid := gen_random_uuid(); mow uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid();
  o_c uuid := gen_random_uuid(); o_i uuid := gen_random_uuid(); o_u uuid := gen_random_uuid();
  r_c uuid := gen_random_uuid(); r_i uuid := gen_random_uuid(); r_u uuid := gen_random_uuid();
BEGIN
  v_step := 'auth.users';
  INSERT INTO auth.users(id, email)
    SELECT g, g::text || '@example.invalid' FROM unnest(ARRAY[cu, own, a1, mow]) g
    ON CONFLICT (id) DO NOTHING;

  v_step := 'users';
  INSERT INTO public.users(id, email, full_name, role) VALUES
    (cu,  cu::text||'@example.invalid',  'Owed Customer',  'customer'),
    (own, own::text||'@example.invalid', 'Owner',          'owner'),
    (a1,  a1::text||'@example.invalid',  'Finance Admin',  'admin'),
    (mow, mow::text||'@example.invalid', 'Shop Owner',     'merchant')
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;

  v_step := 'review_refund for the first admin';
  INSERT INTO public.financial_permissions (user_id, permission)
    VALUES (a1, 'review_refund')
    ON CONFLICT DO NOTHING;

  v_step := 'merchant';
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (m1, mow, 'Obligation Shop', 15, 20, 'active', true);

  v_step := 'orders';
  INSERT INTO public.orders(id, user_id, merchant_id, status, subtotal, delivery_fee,
                            total_amount, payment_status)
    VALUES (o_c, cu, m1, 'cancelled', 25, 15, 40, 'paid'),
           (o_i, cu, m1, 'delivered', 35, 15, 50, 'paid'),
           (o_u, cu, m1, 'delivered', 45, 15, 60, 'paid');

  v_step := 'the three pending rows';
  INSERT INTO public.refund_requests (id, order_id, user_id, amount, reason_code, details, status, obligation_kind)
    VALUES (r_c, o_c, cu, 40, 'other', 'Order cancelled: refund not credited (CUSTOMER_WALLET_RETIRED).', 'pending', 'cancel_refund'),
           (r_i, o_i, cu, 20, 'other', 'Insurance payout from the merchant balance: partial cover (paid out 30.00)', 'pending', NULL),
           (r_u, o_u, cu, 60, 'missing_item', 'customer asked for a refund', 'pending', NULL);

  v_step := 'the insurance payout row that makes o_i the platform''s';
  INSERT INTO public.merchant_insurance_ledger (merchant_id, kind, order_id, amount, balance_after, reason)
    VALUES (m1, 'refund_payout', o_i, -30, 0, 'customer refund');

  v_step := 'fixture table';
  INSERT INTO _t1005 VALUES (cu, own, a1, mow, m1, o_c, o_i, o_u, r_c, r_i, r_u);
EXCEPTION WHEN OTHERS THEN
  INSERT INTO _t1005_fxerr VALUES (v_step, SQLSTATE || ' ' || SQLERRM);
END
$fx$;

SELECT ok(NOT EXISTS (SELECT 1 FROM _t1005_fxerr),
  'fixture: ' || COALESCE((SELECT 'died at ' || step || ': ' || left(msg, 70)
                             FROM _t1005_fxerr LIMIT 1),
                          'a customer, an owner, a finance admin, a shop, three pending rows'));

-- ── how a row is known to be the platform''s ────────────────────────────────
SELECT is(public._refund_platform_filed((SELECT o_c FROM _t1005), 'cancel_refund'),
  true, 'a row 978 filed for a cancelled order is the platform''s');

SELECT is(public._refund_platform_filed((SELECT o_i FROM _t1005), NULL),
  true, 'a row on an order with an insurance refund_payout is the platform''s, even unmarked');

SELECT is(public._refund_platform_filed((SELECT o_u FROM _t1005), NULL),
  false, 'a customer''s own request on a delivered order is not');

-- ── the reject door ─────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION pg_temp.t1005_review(p_uid uuid, p_request uuid, p_approve boolean, p_note text)
RETURNS jsonb LANGUAGE plpgsql AS $fn$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', p_uid::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_review_refund(p_request, p_approve, p_note);
  PERFORM set_config('role', 'postgres', true);
  RETURN v;
END
$fn$;

INSERT INTO _t1005_out
  SELECT 'reject_platform', pg_temp.t1005_review((SELECT own FROM _t1005), (SELECT r_c FROM _t1005), false, 'no proof needed');

SELECT is((SELECT v ->> 'code' FROM _t1005_out WHERE k = 'reject_platform'),
  'PLATFORM_OBLIGATION_NOT_REJECTABLE', 'reject on a platform obligation is refused by name');

SELECT is((SELECT status FROM public.refund_requests WHERE id = (SELECT r_c FROM _t1005)),
  'pending', 'and the row is left pending');

SELECT is((SELECT count(*) FROM public.activity_logs
            WHERE action = 'REFUND_REJECTED' AND resource_id = (SELECT r_c FROM _t1005)::text),
  0::bigint, 'and nothing is written to the audit log as a rejection');

SELECT is((SELECT count(*) FROM public.notifications
            WHERE user_id = (SELECT cu FROM _t1005) AND title LIKE '%رفض%'),
  0::bigint, 'and the customer is not told his request was rejected');

SELECT is(pg_temp.t1005_review((SELECT own FROM _t1005), (SELECT r_u FROM _t1005), false, 'no proof') ->> 'status',
  'rejected', 'the customer''s own request is still rejected, exactly as 457 wrote it');

-- ── withdrawing one: one asks, another confirms ────────────────────────────
CREATE OR REPLACE FUNCTION pg_temp.t1005_ask(p_uid uuid, p_request uuid, p_reason text)
RETURNS jsonb LANGUAGE plpgsql AS $fn$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', p_uid::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_request_refund_obligation_cancel(p_request, p_reason);
  PERFORM set_config('role', 'postgres', true);
  RETURN v;
END
$fn$;

CREATE OR REPLACE FUNCTION pg_temp.t1005_confirm(p_uid uuid, p_request uuid)
RETURNS jsonb LANGUAGE plpgsql AS $fn$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', p_uid::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_confirm_refund_obligation_cancel(p_request);
  PERFORM set_config('role', 'postgres', true);
  RETURN v;
END
$fn$;

INSERT INTO _t1005_out SELECT 'confirm_unasked', pg_temp.t1005_confirm((SELECT own FROM _t1005), (SELECT r_i FROM _t1005));
SELECT is((SELECT v ->> 'code' FROM _t1005_out WHERE k = 'confirm_unasked'),
  'CANCEL_NOT_REQUESTED', 'a withdrawal nobody asked for cannot be confirmed');

INSERT INTO _t1005_out SELECT 'ask_customer', pg_temp.t1005_ask((SELECT a1 FROM _t1005), (SELECT r_u FROM _t1005), 'not needed');
SELECT is((SELECT v ->> 'code' FROM _t1005_out WHERE k = 'ask_customer'),
  'NOT_AN_OBLIGATION', 'a customer''s own request is reviewed, not withdrawn');

INSERT INTO _t1005_out SELECT 'ask', pg_temp.t1005_ask((SELECT a1 FROM _t1005), (SELECT r_c FROM _t1005), 'duplicate of the insurance payout');
SELECT is((SELECT (v ->> 'ok') || '/' || (v ->> 'status') FROM _t1005_out WHERE k = 'ask'),
  'true/pending', 'the first admin can ask, and the row stays pending until someone else confirms');

SELECT is((SELECT cancel_requested_by::text || '/' || (cancel_reason IS NOT NULL)::text
             FROM public.refund_requests WHERE id = (SELECT r_c FROM _t1005)),
  (SELECT a1::text FROM _t1005) || '/true', 'the row names who asked and keeps the reason');

SELECT is((SELECT count(*) FROM public.activity_logs
            WHERE action = 'REFUND_OBLIGATION_CANCEL_REQUESTED'
              AND resource_id = (SELECT r_c FROM _t1005)::text),
  1::bigint, 'the request is in the audit log with the row');

INSERT INTO _t1005_out SELECT 'confirm_self', pg_temp.t1005_confirm((SELECT a1 FROM _t1005), (SELECT r_c FROM _t1005));
SELECT is((SELECT v ->> 'code' FROM _t1005_out WHERE k = 'confirm_self'),
  'SECOND_APPROVER_REQUIRED', 'the admin who asked cannot confirm it');

INSERT INTO _t1005_out SELECT 'confirm_other', pg_temp.t1005_confirm((SELECT own FROM _t1005), (SELECT r_c FROM _t1005));
SELECT is((SELECT (v ->> 'ok') || '/' || (v ->> 'status') FROM _t1005_out WHERE k = 'confirm_other'),
  'true/cancelled', 'a different admin with settlement authority confirms it');

SELECT is((SELECT status || '/' || amount::text || '/' || (cancelled_by = (SELECT own FROM _t1005))::text
                  || '/' || (cancel_reason IS NOT NULL)::text
             FROM public.refund_requests WHERE id = (SELECT r_c FROM _t1005)),
  'cancelled/40.00/true/true', 'the row survives with its amount, the reason and who withdrew it');

SELECT is((SELECT (details ->> 'requested_by') || '/' || (details ->> 'cancelled_by')
             FROM public.activity_logs
            WHERE action = 'REFUND_OBLIGATION_CANCELLED'
              AND resource_id = (SELECT r_c FROM _t1005)::text),
  (SELECT a1::text || '/' || own::text FROM _t1005), 'the audit names both people');

SELECT is((SELECT (body LIKE '%اتلغى%')::text || '/' || (body LIKE '%رفض%')::text
             FROM public.notifications
            WHERE user_id = (SELECT cu FROM _t1005)
              AND data ->> 'refund_request_id' = (SELECT r_c FROM _t1005)::text),
  'true/false', 'the customer is told the obligation was withdrawn, and never that it was rejected');

-- ── it is out of the live set, and the queue says whose each row is ────────
SELECT lives_ok($t$
INSERT INTO public.refund_requests (order_id, user_id, amount, reason_code, status)
  VALUES ((SELECT o_c FROM _t1005), (SELECT cu FROM _t1005), 5, 'other', 'pending')
$t$, 'a withdrawn obligation no longer holds the live slot for its order');

CREATE OR REPLACE FUNCTION pg_temp.t1005_list(p_uid uuid)
RETURNS jsonb LANGUAGE plpgsql AS $fn$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', p_uid::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_list_refund_requests('all', 50);
  PERFORM set_config('role', 'postgres', true);
  RETURN v;
END
$fn$;

INSERT INTO _t1005_out SELECT 'list', pg_temp.t1005_list((SELECT own FROM _t1005));
SELECT is((SELECT string_agg(x ->> 'platform_filed', ',' ORDER BY x ->> 'order_id')
             FROM _t1005_out o, jsonb_array_elements(o.v -> 'requests') x
            WHERE o.k = 'list'
              AND x ->> 'order_id' IN ((SELECT o_c FROM _t1005)::text, (SELECT o_u FROM _t1005)::text)),
  'true,false', 'the queue tells the screen which rows are the platform''s and which are the customer''s');

SELECT is(has_function_privilege('anon', 'public.admin_confirm_refund_obligation_cancel(uuid)', 'EXECUTE'),
  false, 'anon cannot confirm a withdrawal');

SELECT is(has_function_privilege('authenticated', 'public._refund_platform_filed(uuid,text)', 'EXECUTE'),
  false, 'an API role cannot call the platform-filed helper directly');

SELECT throws_ok($t$
INSERT INTO public.refund_requests (order_id, user_id, amount, reason_code, status)
  VALUES ((SELECT o_u FROM _t1005), (SELECT cu FROM _t1005), 5, 'other', 'withdrawn')
$t$, '23514', NULL, 'the status check allows the four statuses and nothing else');

SELECT * FROM finish();
ROLLBACK;
