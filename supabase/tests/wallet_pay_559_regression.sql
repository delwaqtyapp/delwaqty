-- Run after migration 559. Everything is rolled back.
-- wallet_pay (both overloads): a retry with the same reference returns the
-- first result and debits once, even when the balance is now too low.
BEGIN;

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims', CASE WHEN u IS NULL THEN '' ELSE json_build_object('sub',u,'role','authenticated')::text END, true);
  PERFORM set_config('request.jwt.claim.sub', coalesce(u::text,''), true);
END $f$;

DO $$
DECLARE
  u  uuid := gen_random_uuid();
  r4 uuid := gen_random_uuid();
  r5 uuid := gen_random_uuid();
  j  jsonb;
  j2 jsonb;
  n  int;
  bal numeric;
  uid_null int;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (u,u::text||'@example.invalid');
  INSERT INTO public.users(id,email,role) SELECT id,email,'customer' FROM auth.users WHERE id = u ON CONFLICT (id) DO NOTHING;
  PERFORM pg_temp.as_user(u);
  -- fund the wallet through the 5-arg topup (self-only, no reference)
  PERFORM public.wallet_topup(u, 100, 'seed', 'topup', NULL);

  -- 4-arg
  j := public.wallet_pay(30, 'order', 'order', r4::text);
  IF (j->>'balance')::numeric <> 70 THEN RAISE EXCEPTION '4-arg first pay should leave 70, got %', j; END IF;
  j2 := public.wallet_pay(30, 'order', 'order', r4::text);
  IF (j2->>'duplicate')::boolean IS NOT TRUE OR j2->>'transaction_id' <> j->>'transaction_id' THEN
    RAISE EXCEPTION '4-arg retry must return the first result, got %', j2;
  END IF;
  SELECT balance INTO bal FROM public.wallets WHERE user_id = u;
  IF bal IS NULL THEN RAISE EXCEPTION 'wallet_pay_559_regression: bal came back NULL, so this session could not see the wallets row and the assertion below would have compared nothing'; END IF;
  IF bal <> 70 THEN RAISE EXCEPTION '4-arg retry must not debit again, balance %', bal; END IF;
  -- 601: the 4-arg overload now writes the canonical 'debit' type (was 'payment')
  SELECT count(*) INTO n FROM public.wallet_transactions WHERE user_id = u AND type = 'debit' AND reference_id = r4;
  IF n <> 1 THEN RAISE EXCEPTION 'one payment row expected, got %', n; END IF;

  -- same reference, different amount: conflict, nothing moves
  j2 := public.wallet_pay(31, 'order', 'order', r4::text);
  IF j2->>'code' <> 'IDEMPOTENCY_CONFLICT' OR (j2->>'ok')::boolean IS NOT FALSE THEN
    RAISE EXCEPTION '4-arg same reference with another amount must conflict, got %', j2;
  END IF;
  SELECT balance INTO bal FROM public.wallets WHERE user_id = u;
  IF bal IS NULL THEN RAISE EXCEPTION 'wallet_pay_559_regression: bal came back NULL, so this session could not see the wallets row and the assertion below would have compared nothing'; END IF;
  IF bal <> 70 THEN RAISE EXCEPTION '4-arg conflict must not move money, balance %', bal; END IF;

  -- no reference: every call debits
  PERFORM public.wallet_pay(5, 'a', 'order', NULL);
  PERFORM public.wallet_pay(5, 'a', 'order', NULL);
  SELECT balance INTO bal FROM public.wallets WHERE user_id = u;
  IF bal IS NULL THEN RAISE EXCEPTION 'wallet_pay_559_regression: bal came back NULL, so this session could not see the wallets row and the assertion below would have compared nothing'; END IF;
  IF bal <> 60 THEN RAISE EXCEPTION 'two referenceless pays should both debit, balance %', bal; END IF;

  -- a retry of a paid request is not INSUFFICIENT_BALANCE even when funds ran out
  PERFORM public.wallet_pay(u, 60, 'drain', 'payment', r5);
  SELECT balance INTO bal FROM public.wallets WHERE user_id = u;
  IF bal IS NULL THEN RAISE EXCEPTION 'wallet_pay_559_regression: bal came back NULL, so this session could not see the wallets row and the assertion below would have compared nothing'; END IF;
  IF bal <> 0 THEN RAISE EXCEPTION 'drain should leave 0, got %', bal; END IF;
  j := public.wallet_pay(u, 60, 'drain', 'payment', r5);
  IF (j->>'duplicate')::boolean IS NOT TRUE THEN RAISE EXCEPTION '5-arg retry must be the first result, got %', j; END IF;
  SELECT balance INTO bal FROM public.wallets WHERE user_id = u;
  IF bal IS NULL THEN RAISE EXCEPTION 'wallet_pay_559_regression: bal came back NULL, so this session could not see the wallets row and the assertion below would have compared nothing'; END IF;
  IF bal <> 0 THEN RAISE EXCEPTION '5-arg retry must not debit, balance %', bal; END IF;
  SELECT count(*) INTO n FROM public.wallet_transactions WHERE user_id = u AND type = 'debit' AND reference_id = r5;
  IF n <> 1 THEN RAISE EXCEPTION 'one debit row expected, got %', n; END IF;

  j2 := public.wallet_pay(u, 61, 'drain', 'payment', r5);
  IF j2->>'code' <> 'IDEMPOTENCY_CONFLICT' OR (j2->>'ok')::boolean IS NOT FALSE THEN
    RAISE EXCEPTION '5-arg same reference with another amount must conflict, got %', j2;
  END IF;

  -- a new reference with no funds is still refused
  j := public.wallet_pay(u, 1, 'x', 'payment', gen_random_uuid());
  IF j->>'code' <> 'INSUFFICIENT_BALANCE' THEN RAISE EXCEPTION 'no funds must be refused, got %', j; END IF;
  j := public.wallet_pay(1, 'x', 'order', gen_random_uuid()::text);
  IF j->>'code' <> 'INSUFFICIENT_BALANCE' THEN RAISE EXCEPTION '4-arg no funds must be refused, got %', j; END IF;

  -- 5-arg debit rows carry the user id (so the index covers them)
  SELECT count(*) INTO uid_null FROM public.wallet_transactions WHERE wallet_id = (SELECT id FROM public.wallets WHERE user_id = u) AND type = 'debit' AND user_id IS NULL;
  IF uid_null <> 0 THEN RAISE EXCEPTION 'ledger rows must carry user_id, % without', uid_null; END IF;

  -- other callers are still refused
  PERFORM pg_temp.as_user(gen_random_uuid());
  j := public.wallet_pay(u, 1, 'x', 'payment', gen_random_uuid());
  IF j->>'code' <> 'FORBIDDEN' THEN RAISE EXCEPTION 'paying from another wallet must be refused, got %', j; END IF;
  PERFORM pg_temp.as_user(NULL);
  j := public.wallet_pay(u, 1, 'x', 'payment', gen_random_uuid());
  IF j->>'code' <> 'FORBIDDEN' THEN RAISE EXCEPTION 'anonymous must be refused, got %', j; END IF;
END
$$;

ROLLBACK;
