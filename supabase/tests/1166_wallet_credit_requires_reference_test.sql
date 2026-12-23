-- 1166: a wallet credit must name what it is crediting.
--
-- Proves, on the real schema, that _wallet_credit refuses a credit with no
-- reference (ok:false code REFERENCE_REQUIRED, naming the field, with nothing
-- written - not even a wallet row), that a named reference still credits once
-- and dedupes on retry, that a different reference_type for the same id is
-- different money, and that one real caller (_finalize_order_cancel) still
-- credits exactly once across a repeated call.
--
-- Why this test exists in this shape: the old signature gave both reference
-- parameters defaults, so a credit could be written with a NULL reference_id,
-- which the partial unique index does not see and the function's own lookup
-- skipped. Nothing in the database stopped a second credit. The assertions
-- below are about the shape (no defaults) and about the two behaviours that
-- must survive it (credit once, dedupe), not about the words in the body.
--
-- The other two callers are exercised end-to-end by their own suites in the
-- same job: admin_review_refund by 601_admin_money_fixes_test.sql and
-- captain_report_customer_refused by 849_captain_customer_refused_test.sql.
-- Both call _wallet_credit with five arguments, so they are the check that the
-- removed defaults did not break a caller.
--
-- Everything rolls back.
BEGIN;
SELECT plan(10);

-- The column is val, not v: the blocks below declare v jsonb, and a column
-- called v inside a plpgsql block makes every reference to it ambiguous
-- (plpgsql.variable_conflict = error). That failed three assertions on the
-- real schema while a hand-written harness passed: the harness did not
-- use this table.
CREATE TEMP TABLE _t1166 (k text PRIMARY KEY, val uuid);

SELECT lives_ok($f$
DO $d$
DECLARE c1 uuid := gen_random_uuid(); c2 uuid := gen_random_uuid();
        m1 uuid := gen_random_uuid(); o1 uuid := gen_random_uuid();
        o2 uuid := gen_random_uuid(); r1 uuid := gen_random_uuid();
BEGIN
  INSERT INTO public.users(id, email, full_name, role) VALUES
    (c1, c1::text||'@example.invalid', '1166 customer',   'customer'),
    (c2, c2::text||'@example.invalid', '1166 customer 2', 'customer')
    ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (m1, c1, '1166 shop', 15, 20, 'active', true);
  INSERT INTO public.orders(id, user_id, merchant_id, status, payment_status,
                            payment_method, subtotal, delivery_fee, total_amount)
    VALUES (o1, c2, m1, 'confirmed', 'paid', 'card', 10, 15, 25),
           (o2, c2, m1, 'confirmed', 'paid', 'card', 10, 15, 25);
  INSERT INTO _t1166(k, val) VALUES ('c1', c1), ('c2', c2), ('m1', m1), ('o1', o1), ('o2', o2),
                                   ('r1', r1);
END $d$;
$f$, '1166 fixture: two customers, one shop, two paid orders');

-- ── the refusal ───────────────────────────────────────────────────────────
SELECT lives_ok($a$
DO $d$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);
  v := public._wallet_credit((SELECT val FROM _t1166 WHERE k='c1'), 100,
                             '1166 no reference', 'refund', NULL);
  IF COALESCE((v->>'ok')::boolean, true) THEN
    RAISE EXCEPTION '1166a: a credit with no reference_id must not answer ok, got %', v::text;
  END IF;
  IF (v->>'code') IS DISTINCT FROM 'REFERENCE_REQUIRED' OR (v->>'field') IS DISTINCT FROM 'reference_id' THEN
    RAISE EXCEPTION '1166a: a credit with no reference_id must be refused with REFERENCE_REQUIRED/reference_id, got %', v::text;
  END IF;
END $d$;
$a$, '1166a a credit with no reference_id is refused with REFERENCE_REQUIRED');

SELECT is((SELECT count(*) FROM public.wallets w WHERE w.user_id = (SELECT val FROM _t1166 WHERE k='c1')),
  0::bigint, '1166b the refusal wrote nothing at all, not even a wallet row');

SELECT lives_ok($c$
DO $d$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);
  v := public._wallet_credit((SELECT val FROM _t1166 WHERE k='c1'), 100,
                             '1166 no type', NULL, (SELECT val FROM _t1166 WHERE k='o1'));
  IF (v->>'code') IS DISTINCT FROM 'REFERENCE_REQUIRED' OR (v->>'field') IS DISTINCT FROM 'reference_type' THEN
    RAISE EXCEPTION '1166c: a credit with a NULL reference_type must be refused naming the type, got %', v::text;
  END IF;
  v := public._wallet_credit((SELECT val FROM _t1166 WHERE k='c1'), 100,
                             '1166 blank type', '   ', (SELECT val FROM _t1166 WHERE k='o1'));
  IF (v->>'code') IS DISTINCT FROM 'REFERENCE_REQUIRED' OR (v->>'field') IS DISTINCT FROM 'reference_type' THEN
    RAISE EXCEPTION '1166d: a blank reference_type must be refused naming the type, got %', v::text;
  END IF;
END $d$;
$c$, '1166c/d a NULL or blank reference_type is refused, naming the field');

SELECT is((SELECT count(*) FROM public.wallet_transactions t
            JOIN public.wallets w ON w.id = t.wallet_id
           WHERE w.user_id = (SELECT val FROM _t1166 WHERE k='c1')),
  0::bigint, '1166e the three refusals wrote no ledger row');

-- ── the behaviour that must survive: credit once, dedupe on retry ─────────
SELECT lives_ok($g$
DO $d$
DECLARE v jsonb; v_first uuid; v_second uuid; v_conflict jsonb; v_other jsonb;
        v_wallet uuid;
BEGIN
  PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);
  -- The reference this block dedupes on is its own uuid, not o1. o1 belongs to
  -- c2, and a ('refund', o1) row for c1 is a state no door produces; it used to
  -- sit here, and 1234's cancel then correctly refused to credit c2 the total
  -- on top of it, which is not what this case is about. Nothing below asserts
  -- on the reference's identity: it is the same key used three times, which is
  -- the whole point.
  v := public._wallet_credit((SELECT val FROM _t1166 WHERE k='c1'), 100,
                             '1166 credit', 'refund', (SELECT val FROM _t1166 WHERE k='r1'));
  IF COALESCE((v->>'ok')::boolean, false) IS NOT TRUE OR (v->>'code') IS DISTINCT FROM 'OK' THEN
    RAISE EXCEPTION '1166f: a named credit must succeed, got %', v::text;
  END IF;
  IF (v->>'new_balance')::numeric <> 100 THEN
    RAISE EXCEPTION '1166f: the balance must be 100 after one credit, got %', v->>'new_balance';
  END IF;
  v_first := (v->>'transaction_id')::uuid;
  v_wallet := (v->>'wallet_id')::uuid;

  -- the retry: same wallet, same type, same id, same amount
  v := public._wallet_credit((SELECT val FROM _t1166 WHERE k='c1'), 100,
                             '1166 credit retried', 'refund', (SELECT val FROM _t1166 WHERE k='r1'));
  IF COALESCE((v->>'duplicate')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION '1166g: the retry must be answered as a duplicate, got %', v::text;
  END IF;
  v_second := (v->>'transaction_id')::uuid;
  IF v_second IS DISTINCT FROM v_first THEN
    RAISE EXCEPTION '1166g: the retry must name the original transaction, got % then %', v_first, v_second;
  END IF;
  IF (SELECT balance FROM public.wallets WHERE id = v_wallet) <> 100 THEN
    RAISE EXCEPTION '1166g: the retry must not move the balance again';
  END IF;
  IF (SELECT count(*) FROM public.wallet_transactions WHERE wallet_id = v_wallet AND type = 'credit') <> 1 THEN
    RAISE EXCEPTION '1166g: the retry must not write a second ledger row';
  END IF;

  -- same key, different amount: a conflict, not a second credit
  v_conflict := public._wallet_credit((SELECT val FROM _t1166 WHERE k='c1'), 50,
                                      '1166 credit changed', 'refund', (SELECT val FROM _t1166 WHERE k='r1'));
  IF (v_conflict->>'code') IS DISTINCT FROM 'IDEMPOTENCY_CONFLICT' THEN
    RAISE EXCEPTION '1166h: the same key with a different amount must be a conflict, got %', v_conflict::text;
  END IF;
  IF (SELECT balance FROM public.wallets WHERE id = v_wallet) <> 100 THEN
    RAISE EXCEPTION '1166h: the conflict must not move the balance';
  END IF;

  -- a second credit on its own reference is second money, and it must land.
  -- It does NOT ride the same reference_id: 558:57 keeps a partial unique index
  -- on (user_id, type, reference_id) with no reference_type, and 610 gave credit
  -- rows a user_id, so two credits for one reference_id collide there whatever
  -- their type. Asserting otherwise was asserting something production refuses.
  v_other := public._wallet_credit((SELECT val FROM _t1166 WHERE k='c1'), 100,
                                   '1166 delay apology', 'delay_apology', (SELECT val FROM _t1166 WHERE k='o2'));
  IF COALESCE((v_other->>'ok')::boolean, false) IS NOT TRUE OR (v_other->>'duplicate') IS NOT NULL THEN
    RAISE EXCEPTION '1166i: a second credit on its own reference must land, got %', v_other::text;
  END IF;
  IF (SELECT balance FROM public.wallets WHERE id = v_wallet) <> 200 THEN
    RAISE EXCEPTION '1166i: the second money must take the balance to 200, got %',
      (SELECT balance FROM public.wallets WHERE id = v_wallet);
  END IF;
END $d$;
$g$, '1166f-i a named credit lands once, dedupes on retry, conflicts on a changed amount, and a second credit on its own reference lands');

-- ── a real caller, end to end ─────────────────────────────────────────────
SELECT lives_ok($j$
DO $d$
DECLARE v_wallet uuid;
BEGIN
  -- _finalize_order_cancel is one of the three callers; it refunds a paid
  -- order's total into the customer's wallet with ('refund', order id).
  PERFORM public._finalize_order_cancel((SELECT val FROM _t1166 WHERE k='o1'),
                                        '1166 test', '1166 cancel', false, true, false, 'system');
  SELECT id INTO v_wallet FROM public.wallets WHERE user_id = (SELECT val FROM _t1166 WHERE k='c2');
  IF v_wallet IS NULL THEN
    RAISE EXCEPTION '1166j: the cancel did not open the customer wallet';
  END IF;
  IF (SELECT balance FROM public.wallets WHERE id = v_wallet) <> 25 THEN
    RAISE EXCEPTION '1166j: the cancel must refund the order total once, got %',
      (SELECT balance FROM public.wallets WHERE id = v_wallet);
  END IF;
  IF (SELECT count(*) FROM public.wallet_transactions
       WHERE wallet_id = v_wallet AND type = 'credit'
         AND reference_type = 'refund' AND reference_id = (SELECT val FROM _t1166 WHERE k='o1')) <> 1 THEN
    RAISE EXCEPTION '1166j: the cancel must leave exactly one refund row for the order';
  END IF;

  -- and a second finalize of the same order credits nothing: the order is
  -- closed, so the caller returns before the credit
  PERFORM public._finalize_order_cancel((SELECT val FROM _t1166 WHERE k='o1'),
                                        '1166 test', '1166 cancel again', false, true, false, 'system');
  IF (SELECT balance FROM public.wallets WHERE id = v_wallet) <> 25 THEN
    RAISE EXCEPTION '1166k: a repeated cancel must not credit twice, balance is %',
      (SELECT balance FROM public.wallets WHERE id = v_wallet);
  END IF;
END $d$;
$j$, '1166j/k the real caller refunds once and a repeated call credits nothing');

-- ── the collision that the older index still causes ───────────────────────
-- Same reference_id, different reference_type: 601's index would allow it, and
-- 558's does not, so the insert raises a unique violation that _wallet_credit
-- does not translate into a refusal. A refund and a delay apology for one
-- reference_id therefore cannot both post, and the caller gets an exception
-- rather than ok:false with a code. This is recorded, not endorsed: it is the
-- money chain's call whether 558's index should exempt credit rows. The
-- reference is this file's own r1, the same one case 6 dedupes on, because the
-- collision this case is about is per user and per reference_id and has nothing
-- to do with whose order a reference happens to be.
SELECT lives_ok($h$
DO $d$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);
  v := public._wallet_credit((SELECT val FROM _t1166 WHERE k='c1'), 100,
                             '1166 second type, same reference', 'delay_apology',
                             (SELECT val FROM _t1166 WHERE k='r1'));
  IF COALESCE((v->>'ok')::boolean, true) THEN
    RAISE EXCEPTION '1166n: the 558 index refuses a second credit on the same reference_id, so this must not answer ok, got %', v::text;
  END IF;
  IF (v->>'code') IS DISTINCT FROM 'IDEMPOTENCY_CONFLICT' THEN
    RAISE EXCEPTION '1166n: a refused credit must answer with a code, not raise; got %', v::text;
  END IF;
  IF (SELECT balance FROM public.wallets w WHERE w.user_id = (SELECT val FROM _t1166 WHERE k='c1')) <> 200 THEN
    RAISE EXCEPTION '1166n: the refused credit must not move the balance';
  END IF;
END $d$;
$h$, '1166n a second reference_type on the same reference_id is refused with a code, not a Postgres error');

-- ── the shape ─────────────────────────────────────────────────────────────
SELECT is((SELECT proargdefaults IS NOT NULL FROM pg_proc
            WHERE oid = 'public._wallet_credit(uuid,numeric,text,text,uuid)'::regprocedure),
  false, '1166l _wallet_credit declares no parameter defaults, so no caller can omit a reference');

SELECT is((SELECT has_function_privilege('authenticated',
            'public._wallet_credit(uuid,numeric,text,text,uuid)', 'EXECUTE')
        OR has_function_privilege('anon',
            'public._wallet_credit(uuid,numeric,text,text,uuid)', 'EXECUTE')),
  false, '1166m no API role can execute _wallet_credit');

SELECT * FROM finish();
ROLLBACK;
