-- 927: a refund and a delay apology for one order are two obligations, and
-- both must be able to post.
--
-- Proves, on the real schema, the four things this change is:
--   * a refund credit and a delay apology credit on the same reference_id both
--     land, which is what 558's (user_id, type, reference_id) index refused;
--   * the same refund retried is still answered as a duplicate by
--     _wallet_credit and does not move the balance;
--   * the index itself still refuses a genuine duplicate - same user, same
--     type, same reference_type, same reference_id - by a direct INSERT that
--     never goes through the function, so this is the backstop and not the
--     lookup;
--   * a row that names no reference_type is still deduplicated, because the
--     key COALESCEs it instead of leaving a NULL that a unique index treats as
--     distinct. That is the 558 guard the 4-arg wallet_pay / wallet_topup
--     overloads depend on.
--
-- 926n recorded the collision by name and expected a refusal; that assertion is
-- turned around in 926_wallet_credit_requires_reference_test.sql in this same
-- change. This file is the index's own proof, so a future edit to the index is
-- caught even if the function's lookup changes shape.
--
-- Everything rolls back.
BEGIN;
SELECT plan(9);

CREATE TEMP TABLE _t927 (k text PRIMARY KEY, val uuid);

SELECT lives_ok($f$
DO $d$
DECLARE c1 uuid := gen_random_uuid(); m1 uuid := gen_random_uuid();
        o1 uuid := gen_random_uuid();
BEGIN
  INSERT INTO public.users(id, email, full_name, role) VALUES
    (c1, c1::text||'@example.invalid', '927 customer', 'customer')
    ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (m1, c1, '927 shop', 15, 20, 'active', true);
  INSERT INTO public.orders(id, user_id, merchant_id, status, payment_status,
                            payment_method, subtotal, delivery_fee, total_amount)
    VALUES (o1, c1, m1, 'confirmed', 'paid', 'card', 10, 15, 25);
  INSERT INTO _t927(k, val) VALUES ('c1', c1), ('m1', m1), ('o1', o1);
END $d$;
$f$, '927 fixture: one customer, one shop, one paid order');

-- ── the first obligation: the refund ─────────────────────────────────────
SELECT lives_ok($a$
DO $d$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);
  v := public._wallet_credit((SELECT val FROM _t927 WHERE k='c1'), 100,
                             '927 refund', 'refund', (SELECT val FROM _t927 WHERE k='o1'));
  IF COALESCE((v->>'ok')::boolean, false) IS NOT TRUE OR (v->>'code') IS DISTINCT FROM 'OK' THEN
    RAISE EXCEPTION '927a: the refund credit must post, got %', v::text;
  END IF;
  IF (v->>'new_balance')::numeric <> 100 THEN
    RAISE EXCEPTION '927a: the balance must be 100 after the refund, got %', v->>'new_balance';
  END IF;
END $d$;
$a$, '927a a refund credit for an order posts');

-- ── the second obligation on the same reference: the apology ─────────────
-- This is the assertion 926n made in the negative. Same user, same type
-- 'credit', same reference_id, a different reference_type: 601's index and
-- _wallet_credit's lookup both call that different money, and after 927 the
-- user-level index agrees.
SELECT lives_ok($b$
DO $d$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);
  v := public._wallet_credit((SELECT val FROM _t927 WHERE k='c1'), 100,
                             '927 delay apology, same order', 'delay_apology',
                             (SELECT val FROM _t927 WHERE k='o1'));
  IF COALESCE((v->>'ok')::boolean, false) IS NOT TRUE OR (v->>'code') IS DISTINCT FROM 'OK' THEN
    RAISE EXCEPTION '927b: a delay apology on the same reference_id must post, got %', v::text;
  END IF;
  IF (v->>'duplicate') IS NOT NULL THEN
    RAISE EXCEPTION '927b: the apology is second money, not a duplicate of the refund: %', v::text;
  END IF;
  IF (SELECT balance FROM public.wallets WHERE user_id = (SELECT val FROM _t927 WHERE k='c1')) <> 200 THEN
    RAISE EXCEPTION '927b: both obligations must reach the balance, it is %',
      (SELECT balance FROM public.wallets WHERE user_id = (SELECT val FROM _t927 WHERE k='c1'));
  END IF;
END $d$;
$b$, '927b a delay apology for the same order posts, and both reach the balance');

SELECT is((SELECT count(*) FROM public.wallet_transactions t
            JOIN public.wallets w ON w.id = t.wallet_id
           WHERE w.user_id = (SELECT val FROM _t927 WHERE k='c1')
             AND t.reference_id = (SELECT val FROM _t927 WHERE k='o1')),
  2::bigint, '927c the order carries two ledger rows, one per obligation');

-- ── idempotency that must survive: the same refund twice ─────────────────
SELECT lives_ok($d$
DO $d$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);
  v := public._wallet_credit((SELECT val FROM _t927 WHERE k='c1'), 100,
                             '927 refund retried', 'refund', (SELECT val FROM _t927 WHERE k='o1'));
  IF COALESCE((v->>'duplicate')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION '927d: the retried refund must be answered as a duplicate, got %', v::text;
  END IF;
  IF (SELECT balance FROM public.wallets WHERE user_id = (SELECT val FROM _t927 WHERE k='c1')) <> 200 THEN
    RAISE EXCEPTION '927d: the retry must not move the balance';
  END IF;
  IF (SELECT count(*) FROM public.wallet_transactions t
        JOIN public.wallets w ON w.id = t.wallet_id
       WHERE w.user_id = (SELECT val FROM _t927 WHERE k='c1')
         AND t.reference_type = 'refund' AND t.reference_id = (SELECT val FROM _t927 WHERE k='o1')) <> 1 THEN
    RAISE EXCEPTION '927d: the retry must not write a second refund row';
  END IF;
END $d$;
$d$, '927d the same refund retried is a duplicate and does not move the balance');

-- ── the index, without the function: a genuine duplicate is still refused ─
-- Same user, same type, same reference_type, same reference_id as the refund
-- row that is already there. This INSERT never touches _wallet_credit, so what
-- refuses it is the index.
SELECT lives_ok($e$
DO $d$
DECLARE v_wallet uuid; v_refused boolean := false;
BEGIN
  SELECT id INTO v_wallet FROM public.wallets WHERE user_id = (SELECT val FROM _t927 WHERE k='c1');
  BEGIN
    INSERT INTO public.wallet_transactions
      (wallet_id, user_id, type, amount, reference_type, reference_id, description, balance_after)
    VALUES (v_wallet, (SELECT val FROM _t927 WHERE k='c1'), 'credit', 100, 'refund',
            (SELECT val FROM _t927 WHERE k='o1'), '927 genuine duplicate', 200);
  EXCEPTION WHEN unique_violation THEN
    v_refused := true;
  END;
  IF NOT v_refused THEN
    RAISE EXCEPTION '927e: the index accepted a genuine duplicate (same user, type, reference_type and reference_id)';
  END IF;
  IF (SELECT balance FROM public.wallets WHERE id = v_wallet) <> 200 THEN
    RAISE EXCEPTION '927e: the refused insert must not move the balance';
  END IF;
END $d$;
$e$, '927e the index still refuses a genuine duplicate, inserted without the function');

-- ── the 558 guard that must survive: a row with no reference_type ────────
-- The 4-arg wallet_pay and wallet_topup overloads can write a NULL
-- reference_type. The key COALESCEs it, so two such rows on one reference are
-- still a duplicate; a bare reference_type column would let both in.
SELECT lives_ok($g$
DO $d$
DECLARE v_wallet uuid; v_ref uuid := gen_random_uuid(); v_refused boolean := false;
BEGIN
  SELECT id INTO v_wallet FROM public.wallets WHERE user_id = (SELECT val FROM _t927 WHERE k='c1');
  INSERT INTO public.wallet_transactions
    (wallet_id, user_id, type, amount, reference_type, reference_id, description, balance_after)
  VALUES (v_wallet, (SELECT val FROM _t927 WHERE k='c1'), 'debit', 5, NULL, v_ref,
          '927 untyped reference, first', 200);
  BEGIN
    INSERT INTO public.wallet_transactions
      (wallet_id, user_id, type, amount, reference_type, reference_id, description, balance_after)
    VALUES (v_wallet, (SELECT val FROM _t927 WHERE k='c1'), 'debit', 5, NULL, v_ref,
            '927 untyped reference, second', 200);
  EXCEPTION WHEN unique_violation THEN
    v_refused := true;
  END;
  IF NOT v_refused THEN
    RAISE EXCEPTION '927g: a row with no reference_type is no longer deduplicated, so the 558 guard is gone for debit rows';
  END IF;
END $d$;
$g$, '927g a NULL reference_type is still deduplicated');

-- ── the shape ────────────────────────────────────────────────────────────
SELECT is((SELECT position('COALESCE(reference_type' in indexdef) > 0
              FROM pg_indexes
             WHERE schemaname = 'public'
               AND indexname = 'wallet_transactions_user_type_ref_uniq'),
  true, '927h the index key carries the reference type');

SELECT is((SELECT i.indisunique AND i.indisvalid
              FROM pg_index i
              JOIN pg_class c ON c.oid = i.indexrelid
             WHERE c.relname = 'wallet_transactions_user_type_ref_uniq'),
  true, '927i the index is a valid unique index');

SELECT * FROM finish();
ROLLBACK;
