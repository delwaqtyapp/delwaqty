-- 1228_settle_credits_the_customer_test.sql
--
-- Six cases for the settle that now credits the customer in the same
-- transaction as the merchant-insurance debit. Each case is its own lives_ok
-- block, so one failure does not hide the rest, and every assertion is made
-- from the tables rather than from the RPC's return payload.
--
-- Fixture: an owner (the only actor that passes both the country-admin and the
-- region-scoped FINANCIAL_SETTLEMENT_APPROVE check), a customer, a merchant,
-- its insurance account, one PAID order of 100, and a wallet at 0.
-- Everything rolls back.
-- Agent: money-chain

BEGIN;
SELECT plan(11);

CREATE TEMP TABLE _1228_fx AS
SELECT
  '11111111-1111-1111-1111-111111111111'::uuid AS owner_uid,
  '22222222-2222-2222-2222-222222222222'::uuid AS customer_uid,
  '33333333-3333-3333-3333-333333333333'::uuid AS merchant_owner_uid,
  '44444444-4444-4444-4444-444444444444'::uuid AS merchant_id,
  '55555555-5555-5555-5555-555555555555'::uuid AS order_a,
  '66666666-6666-6666-6666-666666666666'::uuid AS order_b,
  '77777777-7777-7777-7777-777777777777'::uuid AS order_c,
  '88888888-8888-8888-8888-888888888888'::uuid AS order_d,
  '99999999-9999-9999-9999-999999999999'::uuid AS order_e,
  'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'::uuid AS order_f;

INSERT INTO auth.users (id, email) VALUES
  ('11111111-1111-1111-1111-111111111111','1228-owner@example.test'),
  ('22222222-2222-2222-2222-222222222222','1228-customer@example.test'),
  ('33333333-3333-3333-3333-333333333333','1228-merchant@example.test')
ON CONFLICT DO NOTHING;

-- auth.users has a handle_new_user trigger that creates the public.users row
-- with a default role, so an INSERT ... ON CONFLICT DO NOTHING leaves the owner
-- as 'customer' and every settle call dies on FORBIDDEN at the country-admin
-- gate. The roles have to be set on the row that exists, not on a row the
-- trigger has already made.
INSERT INTO public.users (id, email, full_name, role, user_type) VALUES
  ('11111111-1111-1111-1111-111111111111','1228-owner@example.test','1228 owner','owner','admin'),
  ('22222222-2222-2222-2222-222222222222','1228-customer@example.test','1228 customer','customer','customer'),
  ('33333333-3333-3333-3333-333333333333','1228-merchant@example.test','1228 merchant owner','customer','customer')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, user_type = EXCLUDED.user_type, email = EXCLUDED.email;
UPDATE public.users SET role = 'owner' WHERE id = '11111111-1111-1111-1111-111111111111';

INSERT INTO public.merchants (id, owner_user_id, name, delivery_fee, min_order, status, is_open)
VALUES ('44444444-4444-4444-4444-444444444444','33333333-3333-3333-3333-333333333333','1228 merchant',0,0,'active',true)
ON CONFLICT DO NOTHING;

INSERT INTO public.merchant_insurance_accounts (merchant_id, balance)
VALUES ('44444444-4444-4444-4444-444444444444', 500)
ON CONFLICT (merchant_id) DO UPDATE SET balance = 500;

-- The merchant insurance switch is OFF by default (1227 makes
-- merchant_insurance_enabled NOT NULL DEFAULT false), and the settle answers
-- {"ok": true, "insurance_disabled": true} and returns before any money moves
-- when it is off. _merchant_insurance_enabled() reads insurance_settings.id = 1,
-- so the switch is turned on here; without this every case passes the permission
-- gate and then does nothing.
DO $sw$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.insurance_settings WHERE id = 1) THEN
    INSERT INTO public.insurance_settings (id) VALUES (1);
  END IF;
  UPDATE public.insurance_settings SET merchant_insurance_enabled = true, insurance_enabled = true WHERE id = 1;
END $sw$;

INSERT INTO public.wallets (user_id, balance) VALUES ('22222222-2222-2222-2222-222222222222', 0);

INSERT INTO public.orders (id, user_id, merchant_id, status, payment_status, subtotal, total_amount) VALUES
  ('55555555-5555-5555-5555-555555555555','22222222-2222-2222-2222-222222222222','44444444-4444-4444-4444-444444444444','delivered','paid',100,100),
  ('66666666-6666-6666-6666-666666666666','22222222-2222-2222-2222-222222222222','44444444-4444-4444-4444-444444444444','delivered','paid',100,100),
  ('77777777-7777-7777-7777-777777777777','22222222-2222-2222-2222-222222222222','44444444-4444-4444-4444-444444444444','delivered','refunded',100,100),
  ('88888888-8888-8888-8888-888888888888','22222222-2222-2222-2222-222222222222','44444444-4444-4444-4444-444444444444','delivered','paid',100,100),
  ('99999999-9999-9999-9999-999999999999','22222222-2222-2222-2222-222222222222','44444444-4444-4444-4444-444444444444','delivered','paid',100,100),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa','22222222-2222-2222-2222-222222222222','44444444-4444-4444-4444-444444444444','delivered','paid',100,100);

INSERT INTO public.refund_requests (order_id, user_id, amount, reason_code, details, status)
VALUES ('66666666-6666-6666-6666-666666666666','22222222-2222-2222-2222-222222222222',100,'other','1228 live request','pending');

SELECT set_config('request.jwt.claim.sub','11111111-1111-1111-1111-111111111111', true);
-- auth.uid() reads the single claim in older Supabase and the claims JSON in
-- newer, so both are set rather than assuming which this deployment has.
SELECT set_config('request.jwt.claims',
  json_build_object('sub','11111111-1111-1111-1111-111111111111','role','authenticated')::text, true);

-- 0. PRECONDITIONS. The settle evaluates thirteen conditions before it moves
-- money, and each early return reads as a failing case rather than as a missing
-- fixture. Three CI runs were spent that way. This case asserts every input the
-- settle checks, so the next red names the precondition instead of the settle.
--
-- body line -> condition -> what the fixture sets
--   69  auth.uid() and _is_country_admin_uid  -> owner row with role 'owner' (the
--       handle_new_user trigger creates it, so the role is set on that row)
--   73  _749_order_merchant_region not null   -> merchant with no region falls
--       back to the root region; asserted here rather than assumed
--   75  has_permission(FINANCIAL_SETTLEMENT_APPROVE, region) -> owner passes
--   76  _merchant_insurance_enabled()         -> insurance_settings.id = 1
--   77  amount > 0                            -> 40/100/120 as each case needs
--   78  reason length >= 3                    -> every case passes a reason
--   80  order exists, merchant_id not null    -> the fixture orders
--   83  order.user_id not null                -> customer uuid
--   90  no existing refund_payout row         -> none, except case 7 and case 9
--       which are about the duplicate
--   94  amount <= order total                 -> totals 100; case 10 asks 120
--  100  payment_status = 'paid'               -> paid, except order_c (case 5)
--  104  insurance balance >= amount           -> merchant_insurance_accounts 500
--  107  no existing ('refund', order) credit  -> none, except case 7
SELECT lives_ok($c0$
DECLARE v_region uuid; v_bal numeric; v_ps text; v_total numeric;
BEGIN
  IF NOT public._is_owner_uid('11111111-1111-1111-1111-111111111111') THEN
    RAISE EXCEPTION '1228 precondition: public.users role for the owner is not owner (the handle_new_user trigger wins over a plain INSERT)';
  END IF;
  IF NOT public._is_country_admin_uid('11111111-1111-1111-1111-111111111111') THEN
    RAISE EXCEPTION '1228 precondition: the owner does not pass _is_country_admin_uid';
  END IF;
  IF NOT public._merchant_insurance_enabled() THEN
    RAISE EXCEPTION '1228 precondition: _merchant_insurance_enabled() is false, so the settle returns insurance_disabled before moving money';
  END IF;
  v_region := public._749_order_merchant_region('55555555-5555-5555-5555-555555555555');
  IF v_region IS NULL THEN
    RAISE EXCEPTION '1228 precondition: the merchant region does not resolve and there is no root region to fall back to';
  END IF;
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE', v_region) THEN
    RAISE EXCEPTION '1228 precondition: the owner has no FINANCIAL_SETTLEMENT_APPROVE over the resolved region';
  END IF;
  SELECT balance INTO v_bal FROM public.merchant_insurance_accounts WHERE merchant_id='44444444-4444-4444-4444-444444444444';
  IF COALESCE(v_bal,0) < 100 THEN
    RAISE EXCEPTION '1228 precondition: the insurance wallet holds %, less than the 100 the cases debit', COALESCE(v_bal,0);
  END IF;
  SELECT payment_status, total_amount INTO v_ps, v_total FROM public.orders WHERE id='55555555-5555-5555-5555-555555555555';
  IF v_ps <> 'paid' OR v_total <> 100 THEN
    RAISE EXCEPTION '1228 precondition: the order is % with total %, expected paid and 100', v_ps, v_total;
  END IF;
  IF EXISTS (SELECT 1 FROM public.merchant_insurance_ledger WHERE order_id='55555555-5555-5555-5555-555555555555' AND kind='refund_payout') THEN
    RAISE EXCEPTION '1228 precondition: a refund_payout row already exists for the order the first case refunds';
  END IF;
  IF EXISTS (SELECT 1 FROM public.wallet_transactions WHERE reference_type='refund' AND reference_id='55555555-5555-5555-5555-555555555555' AND type='credit') THEN
    RAISE EXCEPTION '1228 precondition: a (refund, order) wallet credit already exists for the order the first case refunds';
  END IF;
END $c0$, 'the fixture satisfies every precondition the settle checks before it moves money');

-- 1. the settle credits the customer, debits the insurance, and flips the order
SELECT lives_ok($c1$
DO $b1$
DECLARE v jsonb;
BEGIN
  v := public.admin_settle_customer_refund_from_merchant_insurance(
         '55555555-5555-5555-5555-555555555555', 100, '1228 case 1');
  IF COALESCE((v->>'ok')::boolean,false) IS NOT TRUE THEN
    RAISE EXCEPTION '1228 case 1: settle refused: %', v;
  END IF;
  IF (SELECT balance FROM public.wallets WHERE user_id='22222222-2222-2222-2222-222222222222') <> 100 THEN
    RAISE EXCEPTION '1228 case 1: the customer was not credited 100, wallet is %',
      (SELECT balance FROM public.wallets WHERE user_id='22222222-2222-2222-2222-222222222222');
  END IF;
  IF (SELECT payment_status FROM public.orders WHERE id='55555555-5555-5555-5555-555555555555') <> 'refunded' THEN
    RAISE EXCEPTION '1228 case 1: the order was not flipped to refunded';
  END IF;
  IF (SELECT balance FROM public.merchant_insurance_accounts WHERE merchant_id='44444444-4444-4444-4444-444444444444') <> 400 THEN
    RAISE EXCEPTION '1228 case 1: the merchant insurance was not debited to 400, it is %',
      (SELECT balance FROM public.merchant_insurance_accounts WHERE merchant_id='44444444-4444-4444-4444-444444444444');
  END IF;
END $b1$;
$c1$, 'settle credits the customer, debits the insurance and flips the order');

-- 2. settle twice is a no-op: nothing is debited or credited a second time
SELECT lives_ok($c2$
DO $b2$
DECLARE v jsonb; w numeric; b numeric;
BEGIN
  v := public.admin_settle_customer_refund_from_merchant_insurance(
         '55555555-5555-5555-5555-555555555555', 100, '1228 case 2');
  IF COALESCE((v->>'already')::boolean,false) IS NOT TRUE THEN
    RAISE EXCEPTION '1228 case 2: the second settle was not reported as already done: %', v;
  END IF;
  SELECT balance INTO w FROM public.wallets WHERE user_id='22222222-2222-2222-2222-222222222222';
  SELECT balance INTO b FROM public.merchant_insurance_accounts WHERE merchant_id='44444444-4444-4444-4444-444444444444';
  IF w <> 100 OR b <> 400 THEN
    RAISE EXCEPTION '1228 case 2: a second settle moved money - wallet % insurance %', w, b;
  END IF;
END $b2$;
$c2$, 'a second settle is a no-op');

-- 3. a second credit under the same reference is a no-op, which is what stops a
--    cancel after a settle from crediting twice
SELECT lives_ok($c3$
DO $b3$
DECLARE v jsonb; w numeric;
BEGIN
  PERFORM set_config('delwaqty.wallet_credit_internal','on',true);
  v := public._wallet_credit('22222222-2222-2222-2222-222222222222', 100,
        '1228 case 3 duplicate', 'refund', '55555555-5555-5555-5555-555555555555');
  SELECT balance INTO w FROM public.wallets WHERE user_id='22222222-2222-2222-2222-222222222222';
  IF w <> 100 THEN
    RAISE EXCEPTION '1228 case 3: the same (refund, order) reference credited again - wallet % (returned %)', w, v;
  END IF;
END $b3$;
$c3$, 'a second credit under the same (refund, order) reference credits once');

-- 4. a settle with a live request closes it as approved
SELECT lives_ok($c4$
DO $b4$
DECLARE v jsonb; s text;
BEGIN
  v := public.admin_settle_customer_refund_from_merchant_insurance(
         '66666666-6666-6666-6666-666666666666', 100, '1228 case 4');
  IF COALESCE((v->>'ok')::boolean,false) IS NOT TRUE THEN
    RAISE EXCEPTION '1228 case 4: settle refused: %', v;
  END IF;
  SELECT status INTO s FROM public.refund_requests WHERE order_id='66666666-6666-6666-6666-666666666666';
  IF s IS DISTINCT FROM 'approved' THEN
    RAISE EXCEPTION '1228 case 4: the live request was left as % instead of approved', COALESCE(s,'(absent)');
  END IF;
END $b4$;
$c4$, 'a settle with a live request closes it as approved');

-- 5. cancel then settle refuses, and leaves everything where it was
SELECT lives_ok($c5$
DO $b5$
DECLARE v jsonb; w numeric; b numeric;
BEGIN
  v := public.admin_settle_customer_refund_from_merchant_insurance(
         '77777777-7777-7777-7777-777777777777', 100, '1228 case 5');
  IF (v->>'code') IS DISTINCT FROM 'ORDER_NOT_PAID' THEN
    RAISE EXCEPTION '1228 case 5: an already refunded order was settled again: %', v;
  END IF;
  SELECT balance INTO w FROM public.wallets WHERE user_id='22222222-2222-2222-2222-222222222222';
  SELECT balance INTO b FROM public.merchant_insurance_accounts WHERE merchant_id='44444444-4444-4444-4444-444444444444';
  IF b <> 400 THEN
    RAISE EXCEPTION '1228 case 5: the refusal still debited the insurance - balance %', b;
  END IF;
END $b5$;
$c5$, 'cancel then settle refuses and leaves the merchant unchanged');

-- 6. a PARTIAL is allowed: the customer is credited, the merchant debited, the
--    request path untouched, and the order stays PAID because the money did not
--    all come back. The flip is what must not lie, not the partial.
SELECT lives_ok($c6$
DO $b6$
DECLARE v jsonb; w numeric; b numeric; ps text;
BEGIN
  v := public.admin_settle_customer_refund_from_merchant_insurance(
         '99999999-9999-9999-9999-999999999999', 40, '1228 case 6 partial');
  IF COALESCE((v->>'ok')::boolean,false) IS NOT TRUE THEN
    RAISE EXCEPTION '1228 case 6: a partial refund was refused: %', v;
  END IF;
  IF COALESCE((v->>'order_refunded')::boolean,true) IS NOT FALSE THEN
    RAISE EXCEPTION '1228 case 6: a 40 of 100 refund reported the order as refunded: %', v;
  END IF;
  SELECT balance INTO w FROM public.wallets WHERE user_id='22222222-2222-2222-2222-222222222222';
  SELECT balance INTO b FROM public.merchant_insurance_accounts WHERE merchant_id='44444444-4444-4444-4444-444444444444';
  SELECT payment_status INTO ps FROM public.orders WHERE id='99999999-9999-9999-9999-999999999999';
  IF w <> 240 OR b <> 260 THEN
    RAISE EXCEPTION '1228 case 6: a partial moved the wrong money - wallet % insurance %', w, b;
  END IF;
  IF ps <> 'paid' THEN
    RAISE EXCEPTION '1228 case 6: the order is % after a partial refund, and only a full one may flip it', ps;
  END IF;
END $b6$;
$c6$, 'a partial refund credits and debits but leaves the order paid');

-- 7. a STANDING credit for the same (refund, order) reference refuses, and the
--    merchant is not debited for a credit that will not be made
SELECT lives_ok($c7$
DO $b7$
DECLARE v jsonb; b numeric; ps text; w numeric;
BEGIN
  PERFORM set_config('delwaqty.wallet_credit_internal','on',true);
  -- the cancellation path got there first: a credit for ('refund', order_d)
  PERFORM public._wallet_credit('22222222-2222-2222-2222-222222222222', 100,
    '1228 case 7 standing credit', 'refund', '88888888-8888-8888-8888-888888888888');
  v := public.admin_settle_customer_refund_from_merchant_insurance(
         '88888888-8888-8888-8888-888888888888', 100, '1228 case 7');
  IF (v->>'code') IS DISTINCT FROM 'REFUND_ALREADY_CREDITED' THEN
    RAISE EXCEPTION '1228 case 7: a settle over an existing credit did not refuse by name: %', v;
  END IF;
  SELECT balance INTO b FROM public.merchant_insurance_accounts WHERE merchant_id='44444444-4444-4444-4444-444444444444';
  SELECT payment_status INTO ps FROM public.orders WHERE id='88888888-8888-8888-8888-888888888888';
  SELECT balance INTO w FROM public.wallets WHERE user_id='22222222-2222-2222-2222-222222222222';
  IF b <> 300 THEN
    RAISE EXCEPTION '1228 case 7: the merchant was debited for a credit that was not made - insurance %', b;
  END IF;
  IF ps <> 'paid' THEN
    RAISE EXCEPTION '1228 case 7: the order was flipped to % for a credit that was not made', ps;
  END IF;
  IF w <> 300 THEN
    RAISE EXCEPTION '1228 case 7: the standing credit was applied twice - wallet %', w;
  END IF;
  IF EXISTS (SELECT 1 FROM public.merchant_insurance_ledger WHERE order_id='88888888-8888-8888-8888-888888888888' AND kind='refund_payout') THEN
    RAISE EXCEPTION '1228 case 7: a refund_payout ledger row was written for a credit that was not made';
  END IF;
END $b7$;
$c7$, 'a standing credit refuses and the merchant is not debited for it');

-- 8. the function stays callable by the caller 749 granted it to
SELECT lives_ok($c8$
DO $b8$
BEGIN
  IF NOT has_function_privilege('authenticated',
       'public.admin_settle_customer_refund_from_merchant_insurance(uuid,numeric,text)','EXECUTE') THEN
    RAISE EXCEPTION '1228 case 8: authenticated cannot execute the settle, so the RPC is callable by nobody: the body needs auth.uid() and only an authenticated caller has one';
  END IF;
  IF has_function_privilege('anon',
       'public.admin_settle_customer_refund_from_merchant_insurance(uuid,numeric,text)','EXECUTE') THEN
    RAISE EXCEPTION '1228 case 8: anon can execute the settle';
  END IF;
END $b8$;
$c8$, 'authenticated can execute the settle and anon cannot');

-- 9. LIMIT PINNED, NOT A RULE ASSERTED. A second settle on the same order is a
--    no-op because the one-refund-per-order limit is structural today: the
--    refund_payout row, the (order_id, kind) conflict key and the
--    ('refund', order_id) credit all make a second refund unreachable. This case
--    exists so that if that limit ever changes, the change has to come here and
--    say so - it is not a statement that one refund per order is correct.
SELECT lives_ok($c9$
DO $b9$
DECLARE v jsonb; w numeric; b numeric; ps text;
BEGIN
  v := public.admin_settle_customer_refund_from_merchant_insurance(
         '99999999-9999-9999-9999-999999999999', 60, '1228 case 9 second partial');
  IF COALESCE((v->>'already')::boolean,false) IS NOT TRUE THEN
    RAISE EXCEPTION '1228 case 9: a second settle on the same order was not reported as already done: %', v;
  END IF;
  SELECT balance INTO w FROM public.wallets WHERE user_id='22222222-2222-2222-2222-222222222222';
  SELECT balance INTO b FROM public.merchant_insurance_accounts WHERE merchant_id='44444444-4444-4444-4444-444444444444';
  SELECT payment_status INTO ps FROM public.orders WHERE id='99999999-9999-9999-9999-999999999999';
  IF w <> 240 OR b <> 260 OR ps <> 'paid' THEN
    RAISE EXCEPTION '1228 case 9: the second settle moved something - wallet % insurance % order %', w, b, ps;
  END IF;
END $b9$;
$c9$, 'a second settle on the same order is a no-op');

-- 10. an amount over the order total is refused by name and changes nothing
SELECT lives_ok($c10$
DO $b10$
DECLARE v jsonb; w numeric; b numeric; ps text;
BEGIN
  v := public.admin_settle_customer_refund_from_merchant_insurance(
         'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 120, '1228 case 10 over total');
  IF (v->>'code') IS DISTINCT FROM 'AMOUNT_EXCEEDS_ORDER_TOTAL' THEN
    RAISE EXCEPTION '1228 case 10: an over-total refund was not refused by name: %', v;
  END IF;
  SELECT balance INTO w FROM public.wallets WHERE user_id='22222222-2222-2222-2222-222222222222';
  SELECT balance INTO b FROM public.merchant_insurance_accounts WHERE merchant_id='44444444-4444-4444-4444-444444444444';
  SELECT payment_status INTO ps FROM public.orders WHERE id='aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
  IF w <> 240 OR b <> 260 OR ps <> 'paid' THEN
    RAISE EXCEPTION '1228 case 10: the refusal moved something - wallet % insurance % order %', w, b, ps;
  END IF;
END $b10$;
$c10$, 'an amount over the order total is refused and changes nothing');

SELECT * FROM finish();
ROLLBACK;
