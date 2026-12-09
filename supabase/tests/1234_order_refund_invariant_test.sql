-- 1234_order_refund_invariant_test.sql
--
-- One invariant: the refunds against an order, through every door, never pass
-- what that door may refund, and the order is marked refunded only when they
-- reach it. Each case builds its own order and its own credits, so no case
-- inherits a balance from the one before it; balances are asserted as deltas
-- measured inside the case, and the per-order facts (status, rows, the sum
-- itself) are asserted absolutely.
-- Agent: money-chain

BEGIN;
SELECT plan(14);

-- ── fixture: the actors and the wallet, once. Orders are per case. ─────────
INSERT INTO auth.users (id, email) VALUES
  ('1a000000-0000-0000-0000-000000000001','1229-owner@example.test'),
  ('1a000000-0000-0000-0000-000000000002','1229-customer@example.test'),
  ('1a000000-0000-0000-0000-000000000003','1229-merchant@example.test'),
  ('1a000000-0000-0000-0000-000000000005','1229-captain@example.test')
ON CONFLICT DO NOTHING;

-- handle_new_user creates the public.users row with the default role, so the
-- owner role has to be set on the row that exists.
INSERT INTO public.users (id, email, full_name, role, user_type) VALUES
  ('1a000000-0000-0000-0000-000000000001','1229-owner@example.test','1229 owner','owner','admin'),
  ('1a000000-0000-0000-0000-000000000002','1229-customer@example.test','1229 customer','customer','customer'),
  ('1a000000-0000-0000-0000-000000000003','1229-merchant@example.test','1229 merchant owner','customer','customer'),
  ('1a000000-0000-0000-0000-000000000005','1229-captain@example.test','1229 captain','customer','customer')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, user_type = EXCLUDED.user_type, email = EXCLUDED.email;
UPDATE public.users SET role = 'owner' WHERE id = '1a000000-0000-0000-0000-000000000001';

INSERT INTO public.merchants (id, owner_user_id, name, delivery_fee, min_order, status, is_open)
VALUES ('1a000000-0000-0000-0000-000000000004','1a000000-0000-0000-0000-000000000003','1229 merchant',0,0,'active',true)
ON CONFLICT DO NOTHING;

INSERT INTO public.merchant_insurance_accounts (merchant_id, balance)
VALUES ('1a000000-0000-0000-0000-000000000004', 10000)
ON CONFLICT (merchant_id) DO UPDATE SET balance = 10000;

INSERT INTO public.wallets (user_id, balance)
VALUES ('1a000000-0000-0000-0000-000000000002', 0)
ON CONFLICT (user_id) DO UPDATE SET balance = 0;

INSERT INTO public.drivers (id, user_id, full_name)
VALUES ('1a000000-0000-0000-0000-000000000006','1a000000-0000-0000-0000-000000000005','1229 captain')
ON CONFLICT DO NOTHING;

-- 1227 makes the insurance switch default false; the settle returns
-- insurance_disabled before moving money when it is off.
DO $sw$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.insurance_settings WHERE id = 1) THEN
    INSERT INTO public.insurance_settings (id) VALUES (1);
  END IF;
  UPDATE public.insurance_settings SET merchant_insurance_enabled = true, insurance_enabled = true WHERE id = 1;
END $sw$;

-- ── helpers the cases share: they build state, they never assert ───────────
CREATE OR REPLACE FUNCTION pg_temp.as_user(p_uid uuid) RETURNS void
LANGUAGE plpgsql AS $h$
BEGIN
  PERFORM set_config('request.jwt.claim.sub', p_uid::text, true);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', p_uid::text, 'role', 'authenticated')::text, true);
END $h$;

CREATE OR REPLACE FUNCTION pg_temp.mk_order(p_id uuid, p_status text DEFAULT 'delivered',
  p_ps text DEFAULT 'paid', p_fee numeric DEFAULT 0, p_driver uuid DEFAULT NULL) RETURNS void
LANGUAGE plpgsql AS $h$
BEGIN
  INSERT INTO public.orders (id, user_id, merchant_id, status, payment_status,
                             subtotal, total_amount, delivery_fee, driver_id)
  VALUES (p_id, '1a000000-0000-0000-0000-000000000002', '1a000000-0000-0000-0000-000000000004',
          p_status, p_ps, 100, 100, p_fee, p_driver);
END $h$;

CREATE OR REPLACE FUNCTION pg_temp.credit(p_ref_type text, p_ref uuid, p_amount numeric) RETURNS void
LANGUAGE plpgsql AS $h$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);
  v := public._wallet_credit('1a000000-0000-0000-0000-000000000002', p_amount,
        '1229 fixture credit', p_ref_type, p_ref);
  IF coalesce((v ->> 'ok')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION '1229 fixture: the credit under (%) was refused: %', p_ref_type, v;
  END IF;
END $h$;

CREATE OR REPLACE FUNCTION pg_temp.mk_request(p_order uuid, p_amount numeric) RETURNS uuid
LANGUAGE plpgsql AS $h$
DECLARE v_id uuid;
BEGIN
  INSERT INTO public.refund_requests (order_id, user_id, amount, reason_code, details, status)
  VALUES (p_order, '1a000000-0000-0000-0000-000000000002', p_amount, 'other', '1229 fixture request', 'pending')
  RETURNING id INTO v_id;
  RETURN v_id;
END $h$;

CREATE OR REPLACE FUNCTION pg_temp.wallet() RETURNS numeric
LANGUAGE sql AS $h$
  SELECT balance FROM public.wallets WHERE user_id = '1a000000-0000-0000-0000-000000000002';
$h$;

CREATE OR REPLACE FUNCTION pg_temp.insurance() RETURNS numeric
LANGUAGE sql AS $h$
  SELECT balance FROM public.merchant_insurance_accounts WHERE merchant_id = '1a000000-0000-0000-0000-000000000004';
$h$;

-- ── preconditions, asserted before any case runs (not a test) ──────────────
DO $pre$
DECLARE v_ps text;
BEGIN
  PERFORM pg_temp.as_user('1a000000-0000-0000-0000-000000000001');
  IF NOT public._is_country_admin_uid('1a000000-0000-0000-0000-000000000001') THEN
    RAISE EXCEPTION '1229 precondition: the owner does not pass _is_country_admin_uid';
  END IF;
  IF NOT public.has_financial_permission('1a000000-0000-0000-0000-000000000001','review_refund') THEN
    RAISE EXCEPTION '1229 precondition: the owner does not pass has_financial_permission(review_refund), so admin_review_refund refuses before its cap';
  END IF;
  IF NOT public._merchant_insurance_enabled() THEN
    RAISE EXCEPTION '1229 precondition: _merchant_insurance_enabled() is false';
  END IF;
  PERFORM pg_temp.mk_order('1a000000-0000-0000-0000-000000000199');
  IF public._749_order_merchant_region('1a000000-0000-0000-0000-000000000199') IS NULL THEN
    RAISE EXCEPTION '1229 precondition: no region resolves for a fixture order and there is no root region to fall back to';
  END IF;
  DELETE FROM public.orders WHERE id = '1a000000-0000-0000-0000-000000000199';
  IF public._is_country_admin_uid('1a000000-0000-0000-0000-000000000002') THEN
    RAISE EXCEPTION '1229 precondition: the customer passes _is_country_admin_uid';
  END IF;
END $pre$;

-- ── 1 ─────────────────────────────────────────────────────────────────────
SELECT lives_ok($c1$
DO $b1$
DECLARE v_a numeric; v_b numeric; v_req uuid;
BEGIN
  PERFORM pg_temp.as_user('1a000000-0000-0000-0000-000000000001');
  PERFORM pg_temp.mk_order('1a000000-0000-0000-0000-000000000101');
  PERFORM pg_temp.mk_order('1a000000-0000-0000-0000-000000000102');
  PERFORM pg_temp.credit('refund', '1a000000-0000-0000-0000-000000000101', 30);
  v_req := pg_temp.mk_request('1a000000-0000-0000-0000-000000000101', 20);
  PERFORM pg_temp.credit('refund_request', v_req, 20);
  PERFORM pg_temp.credit('refund', '1a000000-0000-0000-0000-000000000102', 70);
  v_a := public._order_refund_credited('1a000000-0000-0000-0000-000000000101');
  v_b := public._order_refund_credited('1a000000-0000-0000-0000-000000000102');
  IF v_a <> 50 THEN RAISE EXCEPTION '1229 case 1: the order carrying both keys sums to % not 50', v_a; END IF;
  IF v_b <> 70 THEN RAISE EXCEPTION '1229 case 1: the sum took in another order''s credit: % not 70', v_b; END IF;
END $b1$;
$c1$, 'the helper sums both refund keys and only the order it was asked about');

-- ── 2 ─────────────────────────────────────────────────────────────────────
SELECT lives_ok($c2$
DO $b2$
DECLARE v jsonb; v_w numeric; v_i numeric; v_req uuid; v_ps text;
BEGIN
  PERFORM pg_temp.as_user('1a000000-0000-0000-0000-000000000001');
  PERFORM pg_temp.mk_order('1a000000-0000-0000-0000-000000000103');
  v_req := pg_temp.mk_request('1a000000-0000-0000-0000-000000000103', 40);
  PERFORM pg_temp.credit('refund_request', v_req, 40);
  v_w := pg_temp.wallet(); v_i := pg_temp.insurance();
  v := public.admin_settle_customer_refund_from_merchant_insurance('1a000000-0000-0000-0000-000000000103', 70, '1229 case 2');
  IF (v ->> 'code') IS DISTINCT FROM 'REFUND_EXCEEDS_ORDER_TOTAL' THEN
    RAISE EXCEPTION '1229 case 2: 40 already credited and 70 more was not refused by name: %', v;
  END IF;
  IF (v ->> 'already_credited')::numeric <> 40 THEN
    RAISE EXCEPTION '1229 case 2: the refusal reports already_credited % not 40: %', v ->> 'already_credited', v;
  END IF;
  IF (v ->> 'order_total')::numeric <> 100 THEN
    RAISE EXCEPTION '1229 case 2: the refusal reports order_total % not 100: %', v ->> 'order_total', v;
  END IF;
  IF pg_temp.wallet() <> v_w THEN RAISE EXCEPTION '1229 case 2: the refusal moved the wallet % -> %', v_w, pg_temp.wallet(); END IF;
  IF pg_temp.insurance() <> v_i THEN RAISE EXCEPTION '1229 case 2: the refusal moved the insurance % -> %', v_i, pg_temp.insurance(); END IF;
  SELECT payment_status INTO v_ps FROM public.orders WHERE id = '1a000000-0000-0000-0000-000000000103';
  IF v_ps <> 'paid' THEN RAISE EXCEPTION '1229 case 2: the refusal changed the order to %', v_ps; END IF;
  IF EXISTS (SELECT 1 FROM public.merchant_insurance_ledger
              WHERE order_id = '1a000000-0000-0000-0000-000000000103' AND kind = 'refund_payout') THEN
    RAISE EXCEPTION '1229 case 2: a refund_payout ledger row was written for a refused settle';
  END IF;
END $b2$;
$c2$, 'the settle refuses an amount above what is left, by name, and moves nothing');

-- ── 3 ─────────────────────────────────────────────────────────────────────
SELECT lives_ok($c3$
DO $b3$
DECLARE v jsonb; v_w0 numeric; v_i0 numeric; v_req uuid; v_ps text; v_sum numeric;
BEGIN
  PERFORM pg_temp.as_user('1a000000-0000-0000-0000-000000000001');
  PERFORM pg_temp.mk_order('1a000000-0000-0000-0000-000000000104');
  v_req := pg_temp.mk_request('1a000000-0000-0000-0000-000000000104', 40);
  PERFORM pg_temp.credit('refund_request', v_req, 40);
  v_w0 := pg_temp.wallet(); v_i0 := pg_temp.insurance();
  v := public.admin_settle_customer_refund_from_merchant_insurance('1a000000-0000-0000-0000-000000000104', 60, '1229 case 3');
  IF coalesce((v ->> 'ok')::boolean, false) IS NOT TRUE THEN RAISE EXCEPTION '1229 case 3: the settle refused the exact remainder: %', v; END IF;
  IF coalesce((v ->> 'order_refunded')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION '1229 case 3: 40 + 60 against a 100 order did not flip it: %', v;
  END IF;
  IF pg_temp.wallet() - v_w0 <> 60 THEN RAISE EXCEPTION '1229 case 3: the wallet moved % not 60', pg_temp.wallet() - v_w0; END IF;
  IF v_i0 - pg_temp.insurance() <> 60 THEN RAISE EXCEPTION '1229 case 3: the insurance moved % not 60', v_i0 - pg_temp.insurance(); END IF;
  SELECT payment_status INTO v_ps FROM public.orders WHERE id = '1a000000-0000-0000-0000-000000000104';
  IF v_ps <> 'refunded' THEN RAISE EXCEPTION '1229 case 3: the order is % not refunded', v_ps; END IF;
  v_sum := public._order_refund_credited('1a000000-0000-0000-0000-000000000104');
  IF v_sum <> 100 THEN RAISE EXCEPTION '1229 case 3: the order has % refunded against it, not 100', v_sum; END IF;
END $b3$;
$c3$, 'the settle credits exactly the remainder and flips the order at the total');

-- ── 4 ─────────────────────────────────────────────────────────────────────
SELECT lives_ok($c4$
DO $b4$
DECLARE v jsonb; v_ps text; v_sum numeric;
BEGIN
  PERFORM pg_temp.as_user('1a000000-0000-0000-0000-000000000001');
  PERFORM pg_temp.mk_order('1a000000-0000-0000-0000-000000000105');
  v := public.admin_settle_customer_refund_from_merchant_insurance('1a000000-0000-0000-0000-000000000105', 40, '1229 case 4');
  IF coalesce((v ->> 'ok')::boolean, false) IS NOT TRUE THEN RAISE EXCEPTION '1229 case 4: the partial was refused: %', v; END IF;
  IF coalesce((v ->> 'order_refunded')::boolean, true) IS NOT FALSE THEN
    RAISE EXCEPTION '1229 case 4: a 40 of 100 refund reported the order refunded: %', v;
  END IF;
  SELECT payment_status INTO v_ps FROM public.orders WHERE id = '1a000000-0000-0000-0000-000000000105';
  IF v_ps <> 'paid' THEN RAISE EXCEPTION '1229 case 4: a partial left the order % and only the total may flip it', v_ps; END IF;
  v_sum := public._order_refund_credited('1a000000-0000-0000-0000-000000000105');
  IF v_sum <> 40 THEN RAISE EXCEPTION '1229 case 4: the order has % refunded against it, not 40', v_sum; END IF;
END $b4$;
$c4$, 'a partial settle credits and leaves the order paid');

-- ── 5 ─────────────────────────────────────────────────────────────────────
SELECT lives_ok($c5$
DO $b5$
DECLARE v jsonb; v_req uuid; v_w0 numeric; v_ps text;
BEGIN
  PERFORM pg_temp.as_user('1a000000-0000-0000-0000-000000000001');
  PERFORM pg_temp.mk_order('1a000000-0000-0000-0000-000000000106');
  v := public.admin_settle_customer_refund_from_merchant_insurance('1a000000-0000-0000-0000-000000000106', 40, '1229 case 5 setup');
  IF coalesce((v ->> 'ok')::boolean, false) IS NOT TRUE THEN RAISE EXCEPTION '1229 case 5 setup: the partial settle was refused: %', v; END IF;
  -- the request row is inserted directly: request_refund would refuse it now,
  -- and this case is about the review door defending itself anyway
  v_req := pg_temp.mk_request('1a000000-0000-0000-0000-000000000106', 100);
  v_w0 := pg_temp.wallet();
  v := public.admin_review_refund(v_req, true, '1229 case 5');
  IF (v ->> 'code') IS DISTINCT FROM 'AMOUNT_EXCEEDS_REMAINING' THEN
    RAISE EXCEPTION '1229 case 5: approving 100 with 40 already refunded was not refused by name: %', v;
  END IF;
  IF (v ->> 'remaining')::numeric <> 60 THEN
    RAISE EXCEPTION '1229 case 5: the refusal reports remaining % not 60: %', v ->> 'remaining', v;
  END IF;
  IF pg_temp.wallet() <> v_w0 THEN RAISE EXCEPTION '1229 case 5: the refused approval credited % anyway', pg_temp.wallet() - v_w0; END IF;
  SELECT payment_status INTO v_ps FROM public.orders WHERE id = '1a000000-0000-0000-0000-000000000106';
  IF v_ps <> 'paid' THEN RAISE EXCEPTION '1229 case 5: the refused approval changed the order to %', v_ps; END IF;
END $b5$;
$c5$, 'the review refuses an amount above what is left, by name');

-- ── 6 ─────────────────────────────────────────────────────────────────────
SELECT lives_ok($c6$
DO $b6$
DECLARE v jsonb;
BEGIN
  PERFORM pg_temp.as_user('1a000000-0000-0000-0000-000000000001');
  PERFORM pg_temp.mk_order('1a000000-0000-0000-0000-000000000107');
  v := public.admin_settle_customer_refund_from_merchant_insurance('1a000000-0000-0000-0000-000000000107', 40, '1229 case 6 setup');
  IF coalesce((v ->> 'ok')::boolean, false) IS NOT TRUE THEN RAISE EXCEPTION '1229 case 6 setup: the partial settle was refused: %', v; END IF;

  PERFORM pg_temp.as_user('1a000000-0000-0000-0000-000000000002');
  v := public.request_refund('1a000000-0000-0000-0000-000000000107', 'other', '1229 case 6', 100);
  IF (v ->> 'code') IS DISTINCT FROM 'INVALID_AMOUNT' THEN
    RAISE EXCEPTION '1229 case 6: a request for the whole 100 with 40 already refunded was not refused: %', v;
  END IF;
  IF (v ->> 'max')::numeric <> 60 THEN RAISE EXCEPTION '1229 case 6: the refusal offers max % not 60: %', v ->> 'max', v; END IF;
  v := public.request_refund('1a000000-0000-0000-0000-000000000107', 'other', '1229 case 6');
  IF coalesce((v ->> 'ok')::boolean, false) IS NOT TRUE THEN RAISE EXCEPTION '1229 case 6: the request for the remainder was refused: %', v; END IF;
  IF (v ->> 'amount')::numeric <> 60 THEN
    RAISE EXCEPTION '1229 case 6: the default request amount is % and should be the remaining 60', v ->> 'amount';
  END IF;

  -- an order already fully credited but still paid: nothing left to ask for
  PERFORM pg_temp.mk_order('1a000000-0000-0000-0000-000000000108');
  PERFORM pg_temp.credit('refund', '1a000000-0000-0000-0000-000000000108', 100);
  v := public.request_refund('1a000000-0000-0000-0000-000000000108', 'other', '1229 case 6');
  IF (v ->> 'code') IS DISTINCT FROM 'NOT_REFUNDABLE' THEN
    RAISE EXCEPTION '1229 case 6: a request on a fully credited order was not refused: %', v;
  END IF;
END $b6$;
$c6$, 'the customer can ask only for what is left, and not at all when nothing is');

-- ── 7 ─────────────────────────────────────────────────────────────────────
SELECT lives_ok($c7$
DO $b7$
DECLARE v jsonb; v_req uuid; v_w0 numeric; v_ps text; v_sum numeric;
BEGIN
  PERFORM pg_temp.as_user('1a000000-0000-0000-0000-000000000001');
  PERFORM pg_temp.mk_order('1a000000-0000-0000-0000-000000000109');
  v_w0 := pg_temp.wallet();
  v := public.admin_settle_customer_refund_from_merchant_insurance('1a000000-0000-0000-0000-000000000109', 40, '1229 case 7 settle');
  IF coalesce((v ->> 'ok')::boolean, false) IS NOT TRUE THEN RAISE EXCEPTION '1229 case 7: the partial settle was refused: %', v; END IF;

  PERFORM pg_temp.as_user('1a000000-0000-0000-0000-000000000002');
  v := public.request_refund('1a000000-0000-0000-0000-000000000109', 'other', '1229 case 7', 100);
  IF (v ->> 'code') IS DISTINCT FROM 'INVALID_AMOUNT' THEN
    RAISE EXCEPTION '1229 case 7: the finding''s request for the whole total was not refused: %', v;
  END IF;
  v := public.request_refund('1a000000-0000-0000-0000-000000000109', 'other', '1229 case 7');
  IF coalesce((v ->> 'ok')::boolean, false) IS NOT TRUE THEN RAISE EXCEPTION '1229 case 7: the request for the remainder was refused: %', v; END IF;
  v_req := (v ->> 'request_id')::uuid;

  PERFORM pg_temp.as_user('1a000000-0000-0000-0000-000000000001');
  v := public.admin_review_refund(v_req, true, '1229 case 7');
  IF coalesce((v ->> 'ok')::boolean, false) IS NOT TRUE THEN RAISE EXCEPTION '1229 case 7: approving the remainder was refused: %', v; END IF;
  IF (v ->> 'amount')::numeric <> 60 THEN RAISE EXCEPTION '1229 case 7: the approval credited % not 60', v ->> 'amount'; END IF;

  IF pg_temp.wallet() - v_w0 <> 100 THEN
    RAISE EXCEPTION '1229 case 7: the customer moved % against a 100 order - the double credit the finding describes', pg_temp.wallet() - v_w0;
  END IF;
  v_sum := public._order_refund_credited('1a000000-0000-0000-0000-000000000109');
  IF v_sum <> 100 THEN RAISE EXCEPTION '1229 case 7: the order carries % in refunds, not 100', v_sum; END IF;
  SELECT payment_status INTO v_ps FROM public.orders WHERE id = '1a000000-0000-0000-0000-000000000109';
  IF v_ps <> 'refunded' THEN RAISE EXCEPTION '1229 case 7: 40 + 60 did not flip the order, it is %', v_ps; END IF;
END $b7$;
$c7$, 'a partial settle plus an approved request pays the order once, not twice');

-- ── 8 ─────────────────────────────────────────────────────────────────────
SELECT lives_ok($c8$
DO $b8$
DECLARE v_w0 numeric; v_st text; v_ps text; v_sum numeric;
BEGIN
  PERFORM pg_temp.as_user('1a000000-0000-0000-0000-000000000001');
  PERFORM pg_temp.mk_order('1a000000-0000-0000-0000-000000000110', 'preparing');
  v_w0 := pg_temp.wallet();
  PERFORM public._finalize_order_cancel('1a000000-0000-0000-0000-000000000110', 'customer', '1229 case 8', true, true, true, 'customer');
  IF pg_temp.wallet() - v_w0 <> 100 THEN RAISE EXCEPTION '1229 case 8: the cancel credited % not the full 100', pg_temp.wallet() - v_w0; END IF;
  SELECT status, payment_status INTO v_st, v_ps FROM public.orders WHERE id = '1a000000-0000-0000-0000-000000000110';
  IF v_st <> 'cancelled' THEN RAISE EXCEPTION '1229 case 8: the order is % not cancelled', v_st; END IF;
  IF v_ps <> 'refunded' THEN RAISE EXCEPTION '1229 case 8: a full cancel refund left the order %', v_ps; END IF;
  v_sum := public._order_refund_credited('1a000000-0000-0000-0000-000000000110');
  IF v_sum <> 100 THEN RAISE EXCEPTION '1229 case 8: the order carries % in refunds, not 100', v_sum; END IF;
END $b8$;
$c8$, 'a cancel with nothing credited refunds the full total and flips the order');

-- ── 9 ─────────────────────────────────────────────────────────────────────
SELECT lives_ok($c9$
DO $b9$
DECLARE v jsonb; v_w0 numeric; v_st text; v_ps text; v_sum numeric; v_rows int;
BEGIN
  PERFORM pg_temp.as_user('1a000000-0000-0000-0000-000000000001');
  PERFORM pg_temp.mk_order('1a000000-0000-0000-0000-000000000111', 'preparing');
  v := public.admin_settle_customer_refund_from_merchant_insurance('1a000000-0000-0000-0000-000000000111', 40, '1229 case 9 setup');
  IF coalesce((v ->> 'ok')::boolean, false) IS NOT TRUE THEN RAISE EXCEPTION '1229 case 9 setup: the partial settle was refused: %', v; END IF;
  v_w0 := pg_temp.wallet();
  PERFORM public._finalize_order_cancel('1a000000-0000-0000-0000-000000000111', 'customer', '1229 case 9', true, true, true, 'customer');
  IF pg_temp.wallet() <> v_w0 THEN
    RAISE EXCEPTION '1229 case 9: the cancel credited % on top of a 40 partial', pg_temp.wallet() - v_w0;
  END IF;
  SELECT status, payment_status INTO v_st, v_ps FROM public.orders WHERE id = '1a000000-0000-0000-0000-000000000111';
  IF v_st <> 'cancelled' THEN RAISE EXCEPTION '1229 case 9: the order is % not cancelled', v_st; END IF;
  IF v_ps <> 'paid' THEN
    RAISE EXCEPTION '1229 case 9: the cancel claimed a refund it did not make - the order is % with 40 of 100 credited', v_ps;
  END IF;
  v_sum := public._order_refund_credited('1a000000-0000-0000-0000-000000000111');
  IF v_sum <> 40 THEN RAISE EXCEPTION '1229 case 9: the order carries % in refunds, not the 40 that was credited', v_sum; END IF;
  SELECT count(*) INTO v_rows FROM public.wallet_transactions
   WHERE reference_type = 'refund' AND reference_id = '1a000000-0000-0000-0000-000000000111' AND type = 'credit';
  IF v_rows <> 1 THEN RAISE EXCEPTION '1229 case 9: % refund credit rows exist for one order', v_rows; END IF;
END $b9$;
$c9$, 'a cancel over an existing refund credit credits nothing and does not claim a refund');

-- ── 10 ────────────────────────────────────────────────────────────────────
SELECT lives_ok($c10$
DO $b10$
DECLARE v jsonb; v_w0 numeric; v_st text; v_ps text; v_rows int;
BEGIN
  PERFORM pg_temp.as_user('1a000000-0000-0000-0000-000000000001');
  PERFORM pg_temp.mk_order('1a000000-0000-0000-0000-000000000112', 'delivering', 'paid', 10,
                           '1a000000-0000-0000-0000-000000000006');
  INSERT INTO public.rides (id, order_id, driver_id, rider_id, pickup_latitude, pickup_longitude,
                            dropoff_latitude, dropoff_longitude, status)
  VALUES ('1a000000-0000-0000-0000-000000000007','1a000000-0000-0000-0000-000000000112',
          '1a000000-0000-0000-0000-000000000006','1a000000-0000-0000-0000-000000000002',
          30.0, 31.0, 30.1, 31.1, 'inTrip');
  v := public.admin_settle_customer_refund_from_merchant_insurance('1a000000-0000-0000-0000-000000000112', 40, '1229 case 10 setup');
  IF coalesce((v ->> 'ok')::boolean, false) IS NOT TRUE THEN RAISE EXCEPTION '1229 case 10 setup: the partial settle was refused: %', v; END IF;
  v_w0 := pg_temp.wallet();

  PERFORM pg_temp.as_user('1a000000-0000-0000-0000-000000000005');
  -- 1274: the third argument says whether the captain collected the delivery fee
  -- in cash. This case is about the refund invariant, so it takes the
  -- platform-borne path the case was written against.
  v := public.captain_report_customer_refused('1a000000-0000-0000-0000-000000000112', '1229 case 10', false);
  IF coalesce((v ->> 'ok')::boolean, false) IS NOT TRUE THEN RAISE EXCEPTION '1229 case 10: the report was refused: %', v; END IF;
  IF (v ->> 'refunded')::numeric <> 0 THEN
    RAISE EXCEPTION '1229 case 10: the report claims a refund of % on an order that was already credited', v ->> 'refunded';
  END IF;
  IF pg_temp.wallet() <> v_w0 THEN RAISE EXCEPTION '1229 case 10: the report credited % on top of the existing credit', pg_temp.wallet() - v_w0; END IF;
  SELECT status, payment_status INTO v_st, v_ps FROM public.orders WHERE id = '1a000000-0000-0000-0000-000000000112';
  IF v_st <> 'cancelled' THEN RAISE EXCEPTION '1229 case 10: the order is % not cancelled', v_st; END IF;
  IF v_ps <> 'paid' THEN RAISE EXCEPTION '1229 case 10: the report claimed a refund it did not make - the order is %', v_ps; END IF;
  SELECT count(*) INTO v_rows FROM public.wallet_transactions
   WHERE reference_type = 'refund' AND reference_id = '1a000000-0000-0000-0000-000000000112' AND type = 'credit';
  IF v_rows <> 1 THEN RAISE EXCEPTION '1229 case 10: % refund credit rows exist for one order', v_rows; END IF;
END $b10$;
$c10$, 'the captain report over an existing refund credit reports zero, not a refund it did not make');

-- ── 11 ────────────────────────────────────────────────────────────────────
SELECT lives_ok($c11$
DO $b11$
DECLARE v_order uuid := '1a000000-0000-0000-0000-000000000113';
        v_req uuid; v_def numeric; v_inv numeric;
BEGIN
  PERFORM pg_temp.as_user('1a000000-0000-0000-0000-000000000001');
  PERFORM pg_temp.mk_order(v_order);
  v_req := pg_temp.mk_request(v_order, 40);
  PERFORM pg_temp.credit('refund_request', v_req, 40);
  v_def := public._order_refund_credited(v_order);
  IF v_def <> 40 THEN RAISE EXCEPTION '1229 case 11 setup: the helper sees % not 40 for the credit it was given', v_def; END IF;

  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 't1229_probe') THEN
    EXECUTE 'CREATE ROLE t1229_probe NOLOGIN';
  END IF;
  -- A session user that may create a role is not automatically a member of it,
  -- and SET ROLE needs the membership. Grant it to the session user first, so
  -- the switch below is permitted whatever role the harness connects as.
  EXECUTE 'GRANT t1229_probe TO CURRENT_USER';
  EXECUTE 'GRANT USAGE ON SCHEMA public TO t1229_probe';
  -- wallets is granted as well: the wallet_transactions SELECT policy reads it,
  -- so a caller without SELECT on wallets gets "permission denied for table
  -- wallets" instead of an RLS-filtered answer, and the twin would fail rather
  -- than return 0.
  EXECUTE 'GRANT SELECT ON public.wallet_transactions, public.refund_requests, public.wallets TO t1229_probe';
  EXECUTE 'GRANT EXECUTE ON FUNCTION public._order_refund_credited(uuid) TO t1229_probe';
  EXECUTE 'ALTER TABLE public.refund_requests ENABLE ROW LEVEL SECURITY';
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'public'
                  AND tablename = 'refund_requests' AND policyname = 't1229_hide') THEN
    EXECUTE 'CREATE POLICY t1229_hide ON public.refund_requests AS RESTRICTIVE FOR SELECT TO t1229_probe USING (false)';
  END IF;
  -- The same query with invoker rights, so the caller's view is the one that
  -- counts. It is what makes this case able to fail: if the helper's answer came
  -- from the caller's RLS, this twin and the helper would agree.
  EXECUTE $q$CREATE OR REPLACE FUNCTION public._t1229_invoker_sum(p_order_id uuid)
  RETURNS numeric LANGUAGE sql SECURITY INVOKER AS $qq$
    SELECT coalesce(sum(wt.amount), 0)::numeric
      FROM public.wallet_transactions wt
     WHERE wt.type = 'credit' AND wt.reference_id IS NOT NULL
       AND ((wt.reference_type = 'refund' AND wt.reference_id = p_order_id)
         OR (wt.reference_type = 'refund_request'
             AND wt.reference_id IN (SELECT r.id FROM public.refund_requests r
                                      WHERE r.order_id = p_order_id)));
  $qq$$q$;
  EXECUTE 'GRANT EXECUTE ON FUNCTION public._t1229_invoker_sum(uuid) TO t1229_probe';

  EXECUTE 'SET LOCAL ROLE t1229_probe';
  v_def := public._order_refund_credited(v_order);
  v_inv := public._t1229_invoker_sum(v_order);
  EXECUTE 'RESET ROLE';

  IF v_def <> 40 THEN
    RAISE EXCEPTION '1229 case 11: the definer sum under a caller whose RLS hides the request is % not 40, so the refund cap would depend on who asks', v_def;
  END IF;
  IF v_inv <> 0 THEN
    RAISE EXCEPTION '1229 case 11: the invoker twin returned % and was expected to return 0 under that caller - the arm cannot fail, so this case proves nothing', v_inv;
  END IF;
END $b11$;
$c11$, 'the refund sum is a property of the function, not of the caller''s view under RLS');

-- ── 12 ────────────────────────────────────────────────────────────────────
SELECT lives_ok($c12$
DO $b12$
DECLARE v_secdef boolean; v_cfg text;
BEGIN
  SELECT p.prosecdef, array_to_string(p.proconfig, ' ') INTO v_secdef, v_cfg
    FROM pg_proc p WHERE p.oid = 'public._order_refund_credited(uuid)'::regprocedure;
  IF v_secdef IS NOT TRUE THEN RAISE EXCEPTION '1229 case 12: the helper is not SECURITY DEFINER'; END IF;
  IF coalesce(v_cfg, '') NOT LIKE '%search_path=%' THEN RAISE EXCEPTION '1229 case 12: the helper has no pinned search_path'; END IF;
  IF has_function_privilege('anon', 'public._order_refund_credited(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION '1229 case 12: anon can execute the refund sum';
  END IF;
  IF has_function_privilege('authenticated', 'public._order_refund_credited(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION '1229 case 12: authenticated can execute the refund sum';
  END IF;
END $b12$;
$c12$, 'the helper is definer, pinned, and executable by no client role');

-- ── 13 ────────────────────────────────────────────────────────────────────
-- The duplicate guard is per wallet and the cap is per order, and this is the
-- case that tells the two apart. The order belongs to the customer, and a
-- refund row for a DIFFERENT customer already references it - the state 1166's
-- fixture used to create to prove the ledger's uniqueness key is per user. A
-- case where the existing row belongs to the same customer would pass under
-- both scopes and pin nothing.
--
-- It discriminates both dimensions of the fix, which is why it is here:
--   wallet-scoped guard + order-wide helper -> the customer is credited 60 (asserted below)
--   order-wide guard                        -> credited 0, and the case fails
--   customer-scoped helper                  -> credited 100, and the case fails
-- The helper's own answer is asserted at 40 as well, so a later simplification
-- of the helper to per-customer cannot pass by making the credit larger.
SELECT lives_ok($c13$
DO $b13$
DECLARE v_order uuid := '1a000000-0000-0000-0000-000000000114';
        v jsonb; v_w0 numeric; v_sum numeric; v_st text; v_ps text; v_rows int;
BEGIN
  PERFORM pg_temp.as_user('1a000000-0000-0000-0000-000000000001');
  PERFORM pg_temp.mk_order(v_order, 'preparing');
  PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);
  v := public._wallet_credit('1a000000-0000-0000-0000-000000000003', 40,
        '1229 case 13 foreign refund', 'refund', v_order);
  IF coalesce((v ->> 'ok')::boolean, false) IS NOT TRUE THEN RAISE EXCEPTION '1229 case 13 setup: the foreign credit was refused: %', v; END IF;
  v_sum := public._order_refund_credited(v_order);
  IF v_sum <> 40 THEN
    RAISE EXCEPTION '1229 case 13: the cap sees % not 40 - it is a sum over the order, whichever customer holds the row', v_sum;
  END IF;
  v_w0 := pg_temp.wallet();

  PERFORM public._finalize_order_cancel(v_order, 'customer', '1229 case 13', true, true, true, 'customer');
  IF pg_temp.wallet() - v_w0 <> 60 THEN
    RAISE EXCEPTION '1229 case 13: the cancel credited % not the 60 left of a 100 order that carries a 40 refund for another customer', pg_temp.wallet() - v_w0;
  END IF;
  SELECT status, payment_status INTO v_st, v_ps FROM public.orders WHERE id = v_order;
  IF v_st <> 'cancelled' THEN RAISE EXCEPTION '1229 case 13: the order is % not cancelled', v_st; END IF;
  IF v_ps <> 'refunded' THEN RAISE EXCEPTION '1229 case 13: 40 + 60 did not flip the order, it is %', v_ps; END IF;
  SELECT count(*) INTO v_rows FROM public.wallet_transactions
   WHERE reference_type = 'refund' AND reference_id = v_order AND type = 'credit';
  IF v_rows <> 2 THEN
    RAISE EXCEPTION '1229 case 13: % refund rows exist for the order, expected the other customer''s and this customer''s', v_rows;
  END IF;
END $b13$;
$c13$, 'the duplicate guard is per wallet: a refund row for another customer does not stop the customer''s cancel credit');

-- ── 14 ────────────────────────────────────────────────────────────────────
-- A paid order with no customer has no wallet to credit. No path in the tree
-- produces that state, but orders.user_id has never carried NOT NULL, so the
-- cancel has to do something with such a row: it closes the order, credits
-- nothing, leaves it 'paid', and writes the audit row that says the refund is
-- owed. Raising instead would leave an order nobody can cancel.
SELECT lives_ok($c14$
DO $b14$
DECLARE v_order uuid := '1a000000-0000-0000-0000-000000000115';
        v_st text; v_ps text; v_rows int; v_audit int; v_owed numeric;
BEGIN
  PERFORM pg_temp.as_user('1a000000-0000-0000-0000-000000000001');
  INSERT INTO public.orders (id, user_id, merchant_id, status, payment_status,
                             subtotal, total_amount, delivery_fee)
  VALUES (v_order, NULL, '1a000000-0000-0000-0000-000000000004', 'preparing', 'paid', 100, 100, 0);
  PERFORM public._finalize_order_cancel(v_order, 'customer', '1229 case 14', false, true, false, 'customer');
  SELECT status, payment_status INTO v_st, v_ps FROM public.orders WHERE id = v_order;
  IF v_st <> 'cancelled' THEN
    RAISE EXCEPTION '1229 case 14: an order with no customer was not cancelled, it is %', v_st;
  END IF;
  IF v_ps <> 'paid' THEN
    RAISE EXCEPTION '1229 case 14: the cancel flipped a no-customer order to % with no refund made', v_ps;
  END IF;
  SELECT count(*) INTO v_rows FROM public.wallet_transactions
   WHERE reference_type = 'refund' AND reference_id = v_order AND type = 'credit';
  IF v_rows <> 0 THEN RAISE EXCEPTION '1229 case 14: % refund rows exist for an order with no customer', v_rows; END IF;
  SELECT count(*), max((details ->> 'amount_owed')::numeric) INTO v_audit, v_owed
    FROM public.activity_logs
   WHERE action = 'REFUND_OWED_NO_CUSTOMER' AND resource_id = v_order::text;
  IF v_audit <> 1 THEN
    RAISE EXCEPTION '1229 case 14: % REFUND_OWED_NO_CUSTOMER audit rows exist, expected exactly one', v_audit;
  END IF;
  -- the row is half the fact; the number in it is the other half, and an audit
  -- that records the wrong amount is worse than none
  IF v_owed IS DISTINCT FROM 100 THEN
    RAISE EXCEPTION '1229 case 14: the audit row says % is owed, not the 100 the order carries', v_owed;
  END IF;
END $b14$;
$c14$, 'a paid order with no customer is closed without a refund, stays paid, and records the refund as owed');

SELECT * FROM finish();
ROLLBACK;
