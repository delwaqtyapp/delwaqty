-- 1399 pay_my_delivery_debt, against the real wallet ledger (410 guards, real wallet_pay).
-- Re-cut of #1814's 1345 test; the function body is byte-identical to the
-- old file's (its pin did not move), so the assertions are the old file's.
-- Run after migrations 1398 and 1399. Everything rolls back. If the fixture dies, its title names the step.
-- Not covered here: the rollback file (a test file cannot run it); the cycle-test stage runs it.
BEGIN;
SELECT plan(22);

CREATE TEMP TABLE _t970 (cu uuid, cu2 uuid, mow uuid, m1 uuid, o1 uuid, o2 uuid, d1 uuid, d2 uuid, o3 uuid, d3 uuid);
GRANT SELECT ON _t970 TO anon, authenticated;
CREATE TEMP TABLE _t970_err (step text, msg text);

DO $fx$
DECLARE v_step text := 'declare';
  cu uuid := gen_random_uuid(); cu2 uuid := gen_random_uuid(); mow uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); o1 uuid := gen_random_uuid(); o2 uuid := gen_random_uuid();
  o3 uuid := gen_random_uuid();
  d1 uuid := gen_random_uuid(); d2 uuid := gen_random_uuid(); d3 uuid := gen_random_uuid();
BEGIN
  v_step := 'auth.users';
  INSERT INTO auth.users(id, email)
    SELECT g, g::text || '@example.invalid' FROM unnest(ARRAY[cu, cu2, mow]) g ON CONFLICT (id) DO NOTHING;
  v_step := 'users';
  INSERT INTO public.users(id, email, full_name, role) VALUES
    (cu,  cu::text||'@example.invalid',  'Customer', 'customer'),
    (cu2, cu2::text||'@example.invalid', 'Other Customer', 'customer'),
    (mow, mow::text||'@example.invalid', 'Shop Owner', 'merchant')
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
  v_step := 'merchants';
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (m1, mow, 'Pay Shop', 15, 20, 'active', true);
  v_step := 'orders';
  INSERT INTO public.orders(id, user_id, merchant_id, status, subtotal, delivery_fee, total_amount, payment_status)
    VALUES (o1, cu, m1, 'cancelled', 10, 15, 25, 'pending'),
           (o2, cu, m1, 'cancelled', 10, 15, 25, 'pending'),
           (o3, cu, m1, 'cancelled', 10, 15, 25, 'pending');
  v_step := 'debts';
  INSERT INTO public.customer_delivery_debts(id, user_id, order_id, amount) VALUES (d1, cu, o1, 15), (d2, cu, o2, 15), (d3, cu, o3, 15);
  v_step := 'wallets';
  -- 601 H4: _wallet_credit refuses unless the trusted-caller flag is on for the transaction.
  PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);
  PERFORM public._ensure_wallet(cu);
  PERFORM public._ensure_wallet(cu2);
  PERFORM public._wallet_credit(cu2, 100, 'fixture credit', 'credit', gen_random_uuid());
  PERFORM public._wallet_credit(cu, 10, 'fixture credit', 'credit', gen_random_uuid());
  v_step := 'credits landed';
  IF (SELECT balance FROM public.wallets WHERE user_id = cu) <> 10 OR (SELECT balance FROM public.wallets WHERE user_id = cu2) <> 100 THEN
    RAISE EXCEPTION 'credits did not land';
  END IF;
  v_step := 'fixture table';
  INSERT INTO _t970 VALUES (cu, cu2, mow, m1, o1, o2, d1, d2, o3, d3);
EXCEPTION WHEN OTHERS THEN
  INSERT INTO _t970_err VALUES (v_step, SQLSTATE || ' ' || SQLERRM);
END
$fx$;
SELECT ok(NOT EXISTS (SELECT 1 FROM _t970_err),
  'pay fixture: ' || COALESCE((SELECT 'died at ' || step || ': ' || left(msg, 70) FROM _t970_err LIMIT 1),
                              'three debts of 15, a customer with 10, another with 100'));

CREATE OR REPLACE FUNCTION pg_temp.bal(p_user uuid) RETURNS numeric LANGUAGE sql AS
  $$ SELECT balance FROM public.wallets WHERE user_id = p_user $$;
CREATE OR REPLACE FUNCTION pg_temp.pay(p_who uuid, p_debt uuid) RETURNS jsonb LANGUAGE plpgsql AS $fn$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', coalesce(p_who::text, ''), true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.pay_my_delivery_debt(p_debt);
  PERFORM set_config('role', 'postgres', true);
  RETURN v;
END $fn$;

-- unauthenticated and wrong customer
SELECT is((pg_temp.pay(NULL, (SELECT d1 FROM _t970)) ->> 'code'), 'UNAUTHENTICATED', 'no session: refused');
SELECT is((pg_temp.pay((SELECT cu2 FROM _t970), (SELECT d1 FROM _t970)) ->> 'code'), 'NOT_FOUND',
  'another customer cannot reach the debt');
SELECT ok(pg_temp.bal((SELECT cu2 FROM _t970)) = 100 AND pg_temp.bal((SELECT cu FROM _t970)) = 10
  AND (SELECT count(*) FROM public.wallet_transactions WHERE reference_id = (SELECT d1 FROM _t970)) = 0,
  'a refused call moved nothing');

-- short balance
SELECT is((pg_temp.pay((SELECT cu FROM _t970), (SELECT d1 FROM _t970)) ->> 'code'), 'INSUFFICIENT_BALANCE',
  'a short balance is refused');
SELECT ok(pg_temp.bal((SELECT cu FROM _t970)) = 10
  AND (SELECT status FROM public.customer_delivery_debts WHERE id = (SELECT d1 FROM _t970)) = 'open'
  AND (SELECT count(*) FROM public.wallet_transactions WHERE reference_id = (SELECT d1 FROM _t970)) = 0,
  'a short balance changed nothing and the debt stays open');

-- a covering balance does not clear it by itself
SELECT set_config('delwaqty.wallet_credit_internal', 'on', true);
SELECT ok((public._wallet_credit((SELECT cu FROM _t970), 30, 'fixture credit', 'credit', gen_random_uuid()) ->> 'ok') = 'true' AND pg_temp.bal((SELECT cu FROM _t970)) = 40,
  'fixture: the second credit landed (balance 40)');
SELECT ok((SELECT status FROM public.customer_delivery_debts WHERE id = (SELECT d1 FROM _t970)) = 'open',
  'a balance that covers the debt does not clear it on its own');

-- pays
SELECT is((pg_temp.pay((SELECT cu FROM _t970), (SELECT d1 FROM _t970)) ->> 'code'), 'OK', 'pay succeeds');
SELECT ok(pg_temp.bal((SELECT cu FROM _t970)) = 25
  AND (SELECT count(*) FROM public.wallet_transactions WHERE type = 'debit'
        AND reference_type = 'customer_delivery_debt' AND reference_id = (SELECT d1 FROM _t970) AND amount = 15) = 1,
  'exactly one debit of 15 against the debt id');
SELECT ok((SELECT status = 'settled' AND settled_by = (SELECT cu FROM _t970)
             FROM public.customer_delivery_debts WHERE id = (SELECT d1 FROM _t970)),
  'the debt is settled and the payer is recorded as settled_by');

-- second call
SELECT is((pg_temp.pay((SELECT cu FROM _t970), (SELECT d1 FROM _t970)) ->> 'code'), 'INVALID_STATUS',
  'a second call is INVALID_STATUS');

-- crash then retry: the debit exists, the debt reads open again
UPDATE public.customer_delivery_debts SET status = 'open', settled_at = NULL, settled_by = NULL, settle_reference = NULL
 WHERE id = (SELECT d1 FROM _t970);
SELECT ok((pg_temp.pay((SELECT cu FROM _t970), (SELECT d1 FROM _t970)) ->> 'code') = 'OK'
  AND pg_temp.bal((SELECT cu FROM _t970)) = 25
  AND (SELECT count(*) FROM public.wallet_transactions WHERE reference_id = (SELECT d1 FROM _t970)) = 1,
  'a retry after a crash returns the duplicate: the debit count stays at 1');

-- ── an unresolved direct transfer stops the wallet debit ──────────────────
-- o3's transfer was cancelled out of paid_marked by 528's cancel trigger:
-- the row reads 'cancelled' and the claim survives only in
-- direct_payment_events. The merchant may still hold the customer's money
-- and can no longer confirm, so the wallet must not debit on top of it.
INSERT INTO public.order_direct_payments(order_id, merchant_id, method_kind, payee_snapshot, state)
SELECT o3, m1, 'instapay', 'fixture payee', 'cancelled' FROM _t970;
INSERT INTO public.direct_payment_events(order_id, merchant_id, actor, action, meta)
SELECT o3, m1, cu, 'order_cancelled',
       jsonb_build_object('previous_state', 'paid_marked', 'refund_by_merchant', true) FROM _t970;
SELECT is((pg_temp.pay((SELECT cu FROM _t970), (SELECT d3 FROM _t970)) ->> 'code'), 'TRANSFER_PENDING',
  'a transfer cancelled out of paid_marked still stops the wallet debit');
SELECT ok(pg_temp.bal((SELECT cu FROM _t970)) = 25
  AND (SELECT status FROM public.customer_delivery_debts WHERE id = (SELECT d3 FROM _t970)) = 'open'
  AND (SELECT count(*) FROM public.wallet_transactions WHERE reference_id = (SELECT d3 FROM _t970)) = 0,
  'nothing was debited and the debt stays open while the claim is unresolved');
SELECT lives_ok($t$
DO $f$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', (SELECT cu FROM _t970)::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.get_my_order_block();
  PERFORM set_config('role', 'postgres', true);
  IF (v ->> 'transfer_pending')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION 'the order block does not say a transfer is pending: %', v;
  END IF;
END
$f$;
$t$, 'and the order block says the cancelled claim is still pending');

-- the live claim shape, and its resolution
INSERT INTO public.order_direct_payments(order_id, merchant_id, method_kind, payee_snapshot, state)
SELECT o2, m1, 'instapay', 'fixture payee', 'paid_marked' FROM _t970;
SELECT is((pg_temp.pay((SELECT cu FROM _t970), (SELECT d2 FROM _t970)) ->> 'code'), 'TRANSFER_PENDING',
  'a live paid_marked transfer stops the wallet debit');
UPDATE public.order_direct_payments SET state = 'closed_unpaid' WHERE order_id = (SELECT o2 FROM _t970);
SELECT is((pg_temp.pay((SELECT cu FROM _t970), (SELECT d2 FROM _t970)) ->> 'code'), 'OK',
  'once the transfer closes unpaid, the wallet pays');
SELECT ok(pg_temp.bal((SELECT cu FROM _t970)) = 10
  AND (SELECT status FROM public.customer_delivery_debts WHERE id = (SELECT d2 FROM _t970)) = 'settled',
  'the debit landed once and the debt settled');

SELECT ok(pg_temp.bal((SELECT cu2 FROM _t970)) = 100
  AND NOT has_function_privilege('anon', 'public.pay_my_delivery_debt(uuid)', 'EXECUTE'),
  'the other wallet is untouched and anon cannot execute the function');

RESET ROLE;
CREATE TEMP TABLE _1399_before AS
SELECT pg_get_functiondef('public.pay_my_delivery_debt(uuid)'::regprocedure) AS def,
       (SELECT count(*) FROM public.wallet_transactions) AS tx,
       (SELECT count(*) FROM public.customer_delivery_debts WHERE status = 'settled') AS settled;
\i supabase/migrations/1399_pay_my_delivery_debt.sql
SELECT is(pg_get_functiondef('public.pay_my_delivery_debt(uuid)'::regprocedure),
          (SELECT def FROM _1399_before), '1399 reapply preserves the exact function definition');
SELECT ok((SELECT count(*) FROM public.wallet_transactions) = (SELECT tx FROM _1399_before)
  AND (SELECT count(*) FROM public.customer_delivery_debts WHERE status = 'settled') = (SELECT settled FROM _1399_before),
  '1399 reapply creates no wallet entry and changes no settled count');

SELECT * FROM finish();
ROLLBACK;
