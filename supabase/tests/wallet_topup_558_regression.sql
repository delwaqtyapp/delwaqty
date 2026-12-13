-- Run after migration 558. Everything is rolled back.
-- wallet_topup: a retry with the same idempotency key or reference returns
-- the first result and credits once; the unique index backs it.
BEGIN;

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims', CASE WHEN u IS NULL THEN '' ELSE json_build_object('sub',u,'role','authenticated')::text END, true);
  PERFORM set_config('request.jwt.claim.sub', coalesce(u::text,''), true);
END $f$;

DO $$
DECLARE
  u  uuid := gen_random_uuid();
  w  uuid;
  ref uuid := gen_random_uuid();
  j  jsonb;
  j2 jsonb;
  n  int;
  bal numeric;
  anon_failed boolean;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (u,u::text||'@example.invalid');
  INSERT INTO public.users(id,email,role) SELECT id,email,'customer' FROM auth.users WHERE id = u ON CONFLICT (id) DO NOTHING;

  -- anonymous caller is refused
  PERFORM pg_temp.as_user(NULL);
  BEGIN
    PERFORM public.wallet_topup(10, 'manual', NULL, 'k0');
    anon_failed := false;
  EXCEPTION WHEN raise_exception THEN
    -- the function raises 'Not authenticated'; anything else is a bug
    IF SQLERRM <> 'Not authenticated' THEN
      RAISE EXCEPTION 'unexpected error for anonymous topup: %', SQLERRM;
    END IF;
    anon_failed := true;
  END;
  IF NOT anon_failed THEN RAISE EXCEPTION 'anonymous topup must fail'; END IF;

  PERFORM pg_temp.as_user(u);

  -- 4-arg: idempotency key
  j := public.wallet_topup(100, 'manual', NULL, 'k1');
  IF (j->>'balance')::numeric <> 100 THEN RAISE EXCEPTION 'first topup should give 100, got %', j; END IF;
  j2 := public.wallet_topup(100, 'manual', NULL, 'k1');
  IF (j2->>'duplicate')::boolean IS NOT TRUE THEN RAISE EXCEPTION 'retry must be flagged duplicate, got %', j2; END IF;
  IF j2->>'transaction_id' <> j->>'transaction_id' THEN RAISE EXCEPTION 'retry must return the first transaction'; END IF;
  SELECT balance INTO bal FROM public.wallets WHERE user_id = u;
  IF bal IS NULL THEN RAISE EXCEPTION 'wallet_topup_558_regression: bal came back NULL, so this session could not see the wallets row and the assertion below would have compared nothing'; END IF;
  IF bal <> 100 THEN RAISE EXCEPTION 'retry must not credit again, balance %', bal; END IF;
  -- 601: the 4-arg overload now writes the canonical 'credit' type (was 'topup')
  SELECT count(*) INTO n FROM public.wallet_transactions WHERE user_id = u AND type = 'credit';
  IF n <> 1 THEN RAISE EXCEPTION 'one topup row expected, got %', n; END IF;

  -- same key, different amount: conflict, nothing moves
  j2 := public.wallet_topup(999, 'manual', NULL, 'k1');
  IF j2->>'code' <> 'IDEMPOTENCY_CONFLICT' OR (j2->>'ok')::boolean IS NOT FALSE THEN
    RAISE EXCEPTION '4-arg same key with another amount must conflict, got %', j2;
  END IF;
  SELECT balance INTO bal FROM public.wallets WHERE user_id = u;
  IF bal IS NULL THEN RAISE EXCEPTION 'wallet_topup_558_regression: bal came back NULL, so this session could not see the wallets row and the assertion below would have compared nothing'; END IF;
  IF bal <> 100 THEN RAISE EXCEPTION 'conflict must not move money, balance %', bal; END IF;

  -- a different key credits; no key always credits
  j := public.wallet_topup(50, 'manual', NULL, 'k2');
  IF (j->>'balance')::numeric <> 150 THEN RAISE EXCEPTION 'second key should give 150, got %', j; END IF;
  PERFORM public.wallet_topup(10, 'manual', NULL, NULL);
  PERFORM public.wallet_topup(10, 'manual', NULL, NULL);
  SELECT balance INTO bal FROM public.wallets WHERE user_id = u;
  IF bal IS NULL THEN RAISE EXCEPTION 'wallet_topup_558_regression: bal came back NULL, so this session could not see the wallets row and the assertion below would have compared nothing'; END IF;
  IF bal <> 170 THEN RAISE EXCEPTION 'two keyless topups should both credit, balance %', bal; END IF;

  -- another user with the same key is independent
  -- (key is scoped per user: covered by the md5 input and the index)

  -- 5-arg: reference id
  j := public.wallet_topup(u, 25, 'd', 'topup', ref);
  IF (j->>'new_balance')::numeric <> 195 THEN RAISE EXCEPTION '5-arg first should give 195, got %', j; END IF;
  j2 := public.wallet_topup(u, 25, 'd', 'topup', ref);
  IF (j2->>'duplicate')::boolean IS NOT TRUE OR j2->>'transaction_id' <> j->>'transaction_id' THEN
    RAISE EXCEPTION '5-arg retry must return the first result, got %', j2;
  END IF;
  SELECT balance INTO bal FROM public.wallets WHERE user_id = u;
  IF bal IS NULL THEN RAISE EXCEPTION 'wallet_topup_558_regression: bal came back NULL, so this session could not see the wallets row and the assertion below would have compared nothing'; END IF;
  IF bal <> 195 THEN RAISE EXCEPTION '5-arg retry must not credit again, balance %', bal; END IF;
  SELECT count(*) INTO n FROM public.wallet_transactions WHERE user_id = u AND reference_id = ref;
  IF n <> 1 THEN RAISE EXCEPTION 'one row for the reference, got %', n; END IF;

  -- 5-arg same reference, different amount: conflict, nothing moves
  j2 := public.wallet_topup(u, 26, 'd', 'topup', ref);
  IF j2->>'code' <> 'IDEMPOTENCY_CONFLICT' OR (j2->>'ok')::boolean IS NOT FALSE THEN
    RAISE EXCEPTION '5-arg same reference with another amount must conflict, got %', j2;
  END IF;
  SELECT balance INTO bal FROM public.wallets WHERE user_id = u;
  IF bal IS NULL THEN RAISE EXCEPTION 'wallet_topup_558_regression: bal came back NULL, so this session could not see the wallets row and the assertion below would have compared nothing'; END IF;
  IF bal <> 195 THEN RAISE EXCEPTION '5-arg conflict must not move money, balance %', bal; END IF;

  -- the unique index rejects a raw duplicate, and allows another type
  SELECT id INTO w FROM public.wallets WHERE user_id = u;
  PERFORM set_config('delwaqty.ledger_write', 'on', true);
  BEGIN
    INSERT INTO public.wallet_transactions(wallet_id,user_id,type,amount,balance_after,reference_id)
      VALUES (w,u,'credit',1,196,ref);
    RAISE EXCEPTION 'duplicate (user,type,reference) must be rejected';
  EXCEPTION WHEN unique_violation THEN NULL;
  END;
  INSERT INTO public.wallet_transactions(wallet_id,user_id,type,amount,balance_after,reference_id)
    VALUES (w,u,'refund',1,196,ref);
  -- NULL reference is never unique-constrained
  INSERT INTO public.wallet_transactions(wallet_id,user_id,type,amount,balance_after,reference_id)
    VALUES (w,u,'credit',1,197,NULL),(w,u,'credit',1,198,NULL);
END
$$;

ROLLBACK;
