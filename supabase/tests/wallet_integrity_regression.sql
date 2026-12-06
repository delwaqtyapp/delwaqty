-- Run after migration 145. Every fixture and resulting row is rolled back.
-- Verifies the three closed credit-forgery paths stay closed and the
-- legitimate wallet flows (zero-balance creation, self-payment, RPC ledger
-- writes) still work.
BEGIN;
-- Rollback-only synthetic fixtures. Never use real user accounts or money.
DO $$
DECLARE
  u uuid := gen_random_uuid();
  v_wallet uuid;
  v_balance_before numeric;
  a jsonb;
  v_denied boolean;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (u, u::text || '@example.invalid');
  INSERT INTO public.users(id, email) VALUES (u, u::text || '@example.invalid') ON CONFLICT (id) DO NOTHING;

  -- Become the synthetic user.
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
  PERFORM set_config('role', 'authenticated', true);

  -- (1) wallet_refund must not be executable by a client any more.
  -- 601 dropped the function entirely (fail-open, no live caller); a call
  -- that cannot even resolve is denied at least as strongly as a revoked one.
  v_denied := false;
  BEGIN
    PERFORM public.wallet_refund(u, 500, 'forgery attempt', 'refund', NULL);
  EXCEPTION WHEN insufficient_privilege OR undefined_function THEN
    v_denied := true;
  END;
  IF NOT v_denied THEN
    RAISE EXCEPTION 'wallet_refund still executable by authenticated caller';
  END IF;

  -- (2) A wallet with a forged starting balance must be rejected; a
  -- zero-balance wallet must be accepted.
  v_denied := false;
  BEGIN
    INSERT INTO public.wallets (user_id, balance, currency) VALUES (u, 9999, 'EGP');
  EXCEPTION WHEN insufficient_privilege OR check_violation THEN
    v_denied := true;
  WHEN OTHERS THEN
    IF SQLERRM ILIKE '%row-level security%' OR SQLERRM ILIKE '%row security%' THEN
      v_denied := true;
    ELSE
      RAISE;
    END IF;
  END;
  IF NOT v_denied THEN
    RAISE EXCEPTION 'wallet INSERT with non-zero balance was allowed';
  END IF;
  INSERT INTO public.wallets (user_id, balance, currency) VALUES (u, 0, 'EGP');
  SELECT id INTO v_wallet FROM public.wallets WHERE user_id = u;
  IF v_wallet IS NULL THEN
    RAISE EXCEPTION 'zero-balance wallet creation failed';
  END IF;

  -- (3) Direct client ledger writes must be rejected.
  v_denied := false;
  BEGIN
    INSERT INTO public.wallet_transactions (wallet_id, user_id, type, amount, description, balance_after)
    VALUES (v_wallet, u, 'credit', 1234, 'forged ledger row', 1234);
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM ILIKE '%row-level security%' OR SQLERRM ILIKE '%row security%' OR SQLSTATE = '42501' THEN
      v_denied := true;
    ELSE
      RAISE;
    END IF;
  END;
  IF NOT v_denied THEN
    RAISE EXCEPTION 'direct wallet_transactions INSERT was allowed';
  END IF;

  -- Legitimate flows still work. The starting balance is seeded through the
  -- user-facing top-up RPC, not a back-door UPDATE: 601 gates every wallet
  -- balance write behind the transaction-local delwaqty.ledger_write flag,
  -- which only the sanctioned ledger callers (558/559/601) set, so a plain
  -- UPDATE is refused even for the owner. Seeding through an admin-only path
  -- would prove the invariants hold on a route no customer ever uses;
  -- wallet_topup is the route real money takes, so this is where the ledger
  -- invariants below get checked.
  a := public.wallet_topup(100::numeric, 'manual'::text, NULL::text, 'seed-wallet-integrity'::text);
  IF a->>'ok' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'wallet_topup seed failed: %', a;
  END IF;

  a := public.wallet_pay(40, 'synthetic fare', 'test', NULL);
  IF a->>'ok' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'wallet_pay self-payment broke: %', a;
  END IF;
  SELECT balance INTO v_balance_before FROM public.wallets WHERE id = v_wallet;
  IF v_balance_before IS DISTINCT FROM 60::numeric THEN
    RAISE EXCEPTION 'wallet_pay did not debit exactly once, balance=%', v_balance_before;
  END IF;
  IF NOT EXISTS (
    -- 601: the 4-arg wallet_pay now writes the canonical 'debit' type (was 'payment')
    SELECT 1 FROM public.wallet_transactions
    WHERE wallet_id = v_wallet AND amount = 40 AND type = 'debit'
  ) THEN
    RAISE EXCEPTION 'RPC ledger write missing after client INSERT policy drop';
  END IF;

  -- Overspend still refused.
  a := public.wallet_pay(1000, 'too much', 'test', NULL);
  IF a->>'code' IS DISTINCT FROM 'INSUFFICIENT_BALANCE' THEN
    RAISE EXCEPTION 'overspend not refused: %', a;
  END IF;

  PERFORM set_config('role', 'none', true);
END;
$$;
ROLLBACK;
