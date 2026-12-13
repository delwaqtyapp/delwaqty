-- 1258_cancel_remainder_claimable_test.sql
--
-- One property: a customer who was partly refunded and then cancels can claim
-- the rest through the request door, and no other cancelled order can use that
-- door. Each case builds its own order and its own credits, so no case inherits a
-- balance from the one before it; balances are asserted as deltas measured inside
-- the case, and the per-order facts are asserted absolutely.
-- Agent: money-chain

BEGIN;
SELECT plan(6);

-- ── fixture: the actors and the wallet, once. Orders are per case. ─────────
INSERT INTO auth.users (id, email) VALUES
  ('1a000000-0000-0000-0000-000000000001','1258-owner@example.test'),
  ('1a000000-0000-0000-0000-000000000002','1258-customer@example.test'),
  ('1a000000-0000-0000-0000-000000000003','1258-merchant@example.test'),
  ('1a000000-0000-0000-0000-000000000005','1258-captain@example.test')
ON CONFLICT DO NOTHING;

-- handle_new_user creates the public.users row with the default role, so the
-- owner role has to be set on the row that exists.
INSERT INTO public.users (id, email, full_name, role, user_type) VALUES
  ('1a000000-0000-0000-0000-000000000001','1258-owner@example.test','1258 owner','owner','admin'),
  ('1a000000-0000-0000-0000-000000000002','1258-customer@example.test','1258 customer','customer','customer'),
  ('1a000000-0000-0000-0000-000000000003','1258-merchant@example.test','1258 merchant owner','customer','customer'),
  ('1a000000-0000-0000-0000-000000000005','1258-captain@example.test','1258 captain','customer','customer')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, user_type = EXCLUDED.user_type, email = EXCLUDED.email;
UPDATE public.users SET role = 'owner' WHERE id = '1a000000-0000-0000-0000-000000000001';

INSERT INTO public.merchants (id, owner_user_id, name, delivery_fee, min_order, status, is_open)
VALUES ('1a000000-0000-0000-0000-000000000004','1a000000-0000-0000-0000-000000000003','1258 merchant',0,0,'active',true)
ON CONFLICT DO NOTHING;

INSERT INTO public.merchant_insurance_accounts (merchant_id, balance)
VALUES ('1a000000-0000-0000-0000-000000000004', 10000)
ON CONFLICT (merchant_id) DO UPDATE SET balance = 10000;

INSERT INTO public.wallets (user_id, balance)
VALUES ('1a000000-0000-0000-0000-000000000002', 0)
ON CONFLICT (user_id) DO UPDATE SET balance = 0;

INSERT INTO public.drivers (id, user_id, full_name)
VALUES ('1a000000-0000-0000-0000-000000000006','1a000000-0000-0000-0000-000000000005','1258 captain')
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

CREATE OR REPLACE FUNCTION pg_temp.wallet() RETURNS numeric
LANGUAGE sql AS $h$
  SELECT balance FROM public.wallets WHERE user_id = '1a000000-0000-0000-0000-000000000002';
$h$;

CREATE OR REPLACE FUNCTION pg_temp.credit_rows(p_order uuid) RETURNS int
LANGUAGE sql AS $h$
  SELECT count(*)::int FROM public.wallet_transactions
   WHERE reference_type = 'refund' AND reference_id = p_order AND type = 'credit';
$h$;

-- Settles p_amount on an order and cancels it as the customer would, leaving the
-- stranded state: cancelled, still paid, a partial credit behind it.
CREATE OR REPLACE FUNCTION pg_temp.strand(p_order uuid, p_amount numeric) RETURNS void
LANGUAGE plpgsql AS $h$
DECLARE v jsonb;
BEGIN
  PERFORM pg_temp.as_user('1a000000-0000-0000-0000-000000000001');
  v := public.admin_settle_customer_refund_from_merchant_insurance(p_order, p_amount, '1258 fixture settle');
  IF coalesce((v ->> 'ok')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION '1258 fixture: the settle was refused: %', v;
  END IF;
  PERFORM public._finalize_order_cancel(p_order, 'customer', '1258 fixture cancel', true, true, true, 'customer');
END $h$;

-- ── preconditions, asserted before any case runs (not a test) ──────────────
DO $pre$
BEGIN
  PERFORM pg_temp.as_user('1a000000-0000-0000-0000-000000000001');
  IF NOT public._is_country_admin_uid('1a000000-0000-0000-0000-000000000001') THEN
    RAISE EXCEPTION '1258 precondition: the owner does not pass _is_country_admin_uid';
  END IF;
  IF NOT public.has_financial_permission('1a000000-0000-0000-0000-000000000001','review_refund') THEN
    RAISE EXCEPTION '1258 precondition: the owner does not pass has_financial_permission(review_refund)';
  END IF;
  IF NOT public._merchant_insurance_enabled() THEN
    RAISE EXCEPTION '1258 precondition: _merchant_insurance_enabled() is false';
  END IF;
END $pre$;

-- ── 1 ─────────────────────────────────────────────────────────────────────
-- The walk: 40 credited, cancelled, the customer asks for the 60 that is left,
-- the review approves it, the wallet moves by 60 and the order flips.
SELECT lives_ok($c1$
DO $b1$
DECLARE v_w0 numeric; v jsonb; v_req uuid; v_ps text; v_st text; v_sum numeric;
BEGIN
  PERFORM pg_temp.as_user('1a000000-0000-0000-0000-000000000001');
  PERFORM pg_temp.mk_order('1a000000-0000-0000-0000-000000000201','preparing');
  PERFORM pg_temp.strand('1a000000-0000-0000-0000-000000000201', 40);
  SELECT status, payment_status INTO v_st, v_ps FROM public.orders WHERE id = '1a000000-0000-0000-0000-000000000201';
  IF v_st <> 'cancelled' THEN RAISE EXCEPTION '1258 case 1 setup: the order is % not cancelled', v_st; END IF;
  IF v_ps <> 'paid' THEN RAISE EXCEPTION '1258 case 1 setup: the cancel left the order % - this case needs the state 1234 leaves behind, cancelled with 40 of 100 credited', v_ps; END IF;

  v_w0 := pg_temp.wallet();
  PERFORM pg_temp.as_user('1a000000-0000-0000-0000-000000000002');
  v := public.request_refund('1a000000-0000-0000-0000-000000000201','other','1258 case 1');
  IF coalesce((v ->> 'ok')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION '1258 case 1: the request on a cancelled order with 60 owed was refused: %', v;
  END IF;
  IF (v ->> 'amount')::numeric <> 60 THEN
    RAISE EXCEPTION '1258 case 1: the request is for % not the 60 that is left', v ->> 'amount';
  END IF;
  v_req := (v ->> 'request_id')::uuid;

  PERFORM pg_temp.as_user('1a000000-0000-0000-0000-000000000001');
  v := public.admin_review_refund(v_req, true, '1258 case 1');
  IF coalesce((v ->> 'ok')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION '1258 case 1: the approval was refused: %', v;
  END IF;
  IF pg_temp.wallet() - v_w0 <> 60 THEN
    RAISE EXCEPTION '1258 case 1: the customer moved % not 60', pg_temp.wallet() - v_w0;
  END IF;
  v_sum := public._order_refund_credited('1a000000-0000-0000-0000-000000000201');
  IF v_sum <> 100 THEN RAISE EXCEPTION '1258 case 1: the order carries % in refunds, not 100', v_sum; END IF;
  SELECT payment_status INTO v_ps FROM public.orders WHERE id = '1a000000-0000-0000-0000-000000000201';
  IF v_ps <> 'refunded' THEN RAISE EXCEPTION '1258 case 1: 40 + 60 did not flip the order, it is %', v_ps; END IF;
END $b1$;
$c1$, 'a cancelled order with a prior partial credit pays its remainder through the request door');

-- ── 2 ─────────────────────────────────────────────────────────────────────
-- The twice-check: once the remainder is paid, a second request is refused by
-- name and a second approval of the same request pays nothing.
SELECT lives_ok($c2$
DO $b2$
DECLARE v_w0 numeric; v jsonb; v_req uuid; v_rows int;
BEGIN
  PERFORM pg_temp.as_user('1a000000-0000-0000-0000-000000000001');
  PERFORM pg_temp.mk_order('1a000000-0000-0000-0000-000000000202','preparing');
  PERFORM pg_temp.strand('1a000000-0000-0000-0000-000000000202', 40);

  PERFORM pg_temp.as_user('1a000000-0000-0000-0000-000000000002');
  v := public.request_refund('1a000000-0000-0000-0000-000000000202','other','1258 case 2');
  IF coalesce((v ->> 'ok')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION '1258 case 2 setup: the first request was refused: %', v;
  END IF;
  v_req := (v ->> 'request_id')::uuid;
  PERFORM pg_temp.as_user('1a000000-0000-0000-0000-000000000001');
  v := public.admin_review_refund(v_req, true, '1258 case 2');
  IF coalesce((v ->> 'ok')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION '1258 case 2 setup: the approval was refused: %', v;
  END IF;
  v_w0 := pg_temp.wallet();

  -- The remainder is paid by now, so the order is 'refunded' and the paid guard
  -- answers before the pending/approved refusal: a second request is refused
  -- NOT_REFUNDABLE rather than ALREADY_REQUESTED. The first execution of this
  -- case asserted the other name and was wrong about the guard order, not about
  -- the property; what matters is that it is refused and writes no row.
  PERFORM pg_temp.as_user('1a000000-0000-0000-0000-000000000002');
  v := public.request_refund('1a000000-0000-0000-0000-000000000202','other','1258 case 2 twice');
  IF coalesce((v ->> 'code'), '') <> 'NOT_REFUNDABLE' THEN
    RAISE EXCEPTION '1258 case 2: a second request on the same order answered % not NOT_REFUNDABLE', v;
  END IF;
  SELECT count(*) INTO v_rows FROM public.refund_requests WHERE order_id = '1a000000-0000-0000-0000-000000000202';
  IF v_rows <> 1 THEN
    RAISE EXCEPTION '1258 case 2: % request row(s) exist for one order after the second attempt', v_rows;
  END IF;

  PERFORM pg_temp.as_user('1a000000-0000-0000-0000-000000000001');
  v := public.admin_review_refund(v_req, true, '1258 case 2 twice');
  IF coalesce((v ->> 'code'), '') <> 'INVALID_STATUS' THEN
    RAISE EXCEPTION '1258 case 2: a second approval answered % not INVALID_STATUS', v;
  END IF;
  IF pg_temp.wallet() <> v_w0 THEN
    RAISE EXCEPTION '1258 case 2: the second attempt moved the wallet by %', pg_temp.wallet() - v_w0;
  END IF;
END $b2$;
$c2$, 'the door cannot be used twice: a second request and a second approval both pay nothing');

-- ── 3 ─────────────────────────────────────────────────────────────────────
-- The hole a status-only predicate would open: a cancellation where the platform
-- decided no refund was due carries no credit row, and the door stays shut.
SELECT lives_ok($c3$
DO $b3$
DECLARE v_w0 numeric; v jsonb; v_rows int; v_ps text;
BEGIN
  PERFORM pg_temp.as_user('1a000000-0000-0000-0000-000000000001');
  PERFORM pg_temp.mk_order('1a000000-0000-0000-0000-000000000203','preparing');
  PERFORM public._finalize_order_cancel('1a000000-0000-0000-0000-000000000203','customer','1258 case 3', true, false, true, 'customer');
  SELECT payment_status INTO v_ps FROM public.orders WHERE id = '1a000000-0000-0000-0000-000000000203';
  IF v_ps <> 'paid' THEN RAISE EXCEPTION '1258 case 3 setup: the order is % not paid', v_ps; END IF;
  IF pg_temp.credit_rows('1a000000-0000-0000-0000-000000000203') <> 0 THEN
    RAISE EXCEPTION '1258 case 3 setup: the cancellation wrote a refund credit, so this is not the no-refund shape';
  END IF;

  v_w0 := pg_temp.wallet();
  PERFORM pg_temp.as_user('1a000000-0000-0000-0000-000000000002');
  v := public.request_refund('1a000000-0000-0000-0000-000000000203','other','1258 case 3');
  IF coalesce((v ->> 'code'), '') <> 'NOT_DELIVERED' THEN
    RAISE EXCEPTION '1258 case 3: a cancelled order with no prior credit answered % not NOT_DELIVERED', v;
  END IF;
  SELECT count(*) INTO v_rows FROM public.refund_requests WHERE order_id = '1a000000-0000-0000-0000-000000000203';
  IF v_rows <> 0 THEN RAISE EXCEPTION '1258 case 3: % request row(s) exist for a refused order', v_rows; END IF;
  IF pg_temp.wallet() <> v_w0 THEN
    RAISE EXCEPTION '1258 case 3: the refused request moved the wallet by %', pg_temp.wallet() - v_w0;
  END IF;
END $b3$;
$c3$, 'a cancelled order with no prior credit is still refused at the request door');

-- ── 4 ─────────────────────────────────────────────────────────────────────
-- The remainder is the cap on this door too: asking for more is refused by name
-- with the maximum, and nothing is written.
SELECT lives_ok($c4$
DO $b4$
DECLARE v jsonb; v_rows int;
BEGIN
  PERFORM pg_temp.as_user('1a000000-0000-0000-0000-000000000001');
  PERFORM pg_temp.mk_order('1a000000-0000-0000-0000-000000000204','preparing');
  PERFORM pg_temp.strand('1a000000-0000-0000-0000-000000000204', 40);

  PERFORM pg_temp.as_user('1a000000-0000-0000-0000-000000000002');
  v := public.request_refund('1a000000-0000-0000-0000-000000000204','other','1258 case 4', 70);
  IF coalesce((v ->> 'code'), '') <> 'INVALID_AMOUNT' THEN
    RAISE EXCEPTION '1258 case 4: asking 70 of a 60 remainder answered % not INVALID_AMOUNT', v;
  END IF;
  IF (v ->> 'max')::numeric <> 60 THEN
    RAISE EXCEPTION '1258 case 4: the refusal reports max % not 60', v ->> 'max';
  END IF;
  SELECT count(*) INTO v_rows FROM public.refund_requests WHERE order_id = '1a000000-0000-0000-0000-000000000204';
  IF v_rows <> 0 THEN RAISE EXCEPTION '1258 case 4: % request row(s) exist for a refused amount', v_rows; END IF;
END $b4$;
$c4$, 'the stranded path is capped at the remainder, not at the total');

-- ── 5 ─────────────────────────────────────────────────────────────────────
-- A cancelled order whose money is already fully back is not refundable at all:
-- the door is about money owed, and there is none.
SELECT lives_ok($c5$
DO $b5$
DECLARE v jsonb; v_ps text; v_sum numeric;
BEGIN
  PERFORM pg_temp.as_user('1a000000-0000-0000-0000-000000000001');
  PERFORM pg_temp.mk_order('1a000000-0000-0000-0000-000000000205','preparing');
  v := public.admin_settle_customer_refund_from_merchant_insurance('1a000000-0000-0000-0000-000000000205', 100, '1258 case 5 setup');
  IF coalesce((v ->> 'ok')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION '1258 case 5 setup: the full settle was refused: %', v;
  END IF;
  PERFORM public._finalize_order_cancel('1a000000-0000-0000-0000-000000000205','customer','1258 case 5', true, true, true, 'customer');
  SELECT payment_status INTO v_ps FROM public.orders WHERE id = '1a000000-0000-0000-0000-000000000205';
  IF v_ps <> 'refunded' THEN RAISE EXCEPTION '1258 case 5 setup: the order is % not refunded', v_ps; END IF;
  v_sum := public._order_refund_credited('1a000000-0000-0000-0000-000000000205');
  IF v_sum <> 100 THEN RAISE EXCEPTION '1258 case 5 setup: the order carries % not 100', v_sum; END IF;

  PERFORM pg_temp.as_user('1a000000-0000-0000-0000-000000000002');
  v := public.request_refund('1a000000-0000-0000-0000-000000000205','other','1258 case 5');
  IF coalesce((v ->> 'code'), '') <> 'NOT_REFUNDABLE' THEN
    RAISE EXCEPTION '1258 case 5: an order that is already fully back answered % not NOT_REFUNDABLE', v;
  END IF;
END $b5$;
$c5$, 'a cancelled order with everything already refunded is not refundable');

-- ── 6 ─────────────────────────────────────────────────────────────────────
-- The delivered path is unchanged: the door still opens on it and still asks for
-- the whole total when nothing has been credited.
SELECT lives_ok($c6$
DO $b6$
DECLARE v jsonb;
BEGIN
  PERFORM pg_temp.as_user('1a000000-0000-0000-0000-000000000001');
  PERFORM pg_temp.mk_order('1a000000-0000-0000-0000-000000000206','delivered');

  PERFORM pg_temp.as_user('1a000000-0000-0000-0000-000000000002');
  v := public.request_refund('1a000000-0000-0000-0000-000000000206','other','1258 case 6');
  IF coalesce((v ->> 'ok')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION '1258 case 6: the request on a delivered order was refused: %', v;
  END IF;
  IF (v ->> 'amount')::numeric <> 100 THEN
    RAISE EXCEPTION '1258 case 6: the request is for % not the 100 total', v ->> 'amount';
  END IF;
END $b6$;
$c6$, 'a delivered order with nothing credited still asks for the total');

SELECT * FROM finish();
ROLLBACK;
