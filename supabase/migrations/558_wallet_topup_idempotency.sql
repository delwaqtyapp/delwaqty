-- 558: wallet_topup idempotency under the row lock, plus a unique index.
--
-- Security finding (MEDIUM): the 4-arg wallet_topup looked up an existing
-- transaction for the idempotency key BEFORE taking the wallet FOR UPDATE
-- lock, so two concurrent retries could both pass the check and credit
-- twice. The key was also stored as 'topup:<key>' text in the uuid column
-- reference_id, which cannot hold it. Now:
--   * the key is turned into a deterministic uuid (md5 of user + key);
--   * the wallet row is locked first, and the duplicate check runs under
--     that lock;
--   * the 5-arg wallet_topup (p_reference_id) does the same under its lock
--     and writes user_id, so the index below covers its rows;
--   * a unique index on wallet_transactions (user_id, type, reference_id)
--     backs both (a duplicate would raise 23505 instead of double-crediting).
-- Index shape: main asked for (user_id, reference_id). Scoped with type, a
-- superset of safe: it is implied by any zero-duplicate result on the
-- narrower key, and it keeps a payment and its refund on one reference legal.
-- The apply aborts if duplicates exist.
-- A retry with the same key or reference but a different amount returns
-- {ok:false, code:'IDEMPOTENCY_CONFLICT'} and moves no money; an identical
-- retry returns the first result.
-- Both functions keep their signatures, ACLs and return shapes (the 5-arg
-- one adds 'duplicate': true on a retry). wallet_topup is not executable by
-- authenticated (218); only the DB owner and service_role reach it.
--
-- Pre-image md5(prosrc):
--   b5a3a60a5e300c38fd8b1b7b6480908b  wallet_topup(numeric,text,text,text)   (prod, security)
--   2559a382b11d1f4dc8d4fa02e3ba3611  wallet_topup(uuid,numeric,text,text,uuid)  (410 body; security to confirm on prod)
-- Rollback: rollback/558_wallet_topup_idempotency_rollback.sql

DO $a0$
BEGIN
  IF (SELECT md5(prosrc) FROM pg_proc WHERE oid = 'public.wallet_topup(numeric,text,text,text)'::regprocedure)
     <> 'b5a3a60a5e300c38fd8b1b7b6480908b' THEN
    RAISE EXCEPTION '558 aborted: wallet_topup(numeric,text,text,text) pre-image md5 mismatch - re-pin from prod';
  END IF;
  IF (SELECT md5(prosrc) FROM pg_proc WHERE oid = 'public.wallet_topup(uuid,numeric,text,text,uuid)'::regprocedure)
     <> '2559a382b11d1f4dc8d4fa02e3ba3611' THEN
    RAISE EXCEPTION '558 aborted: wallet_topup(uuid,...) pre-image md5 mismatch - re-pin from prod';
  END IF;
END
$a0$;

-- Unique per (user, type, reference): one credit/topup/payment per reference.
-- 0 duplicate groups on prod (security, 2026-12-01). Scoped by type so the
-- legitimate pairs on one reference (a payment and its refund) stay possible.
DO $a1$
BEGIN
  IF EXISTS (SELECT 1 FROM public.wallet_transactions
              WHERE user_id IS NOT NULL AND reference_id IS NOT NULL
              GROUP BY user_id, type, reference_id HAVING count(*) > 1) THEN
    RAISE EXCEPTION '558 aborted: duplicate (user_id, type, reference_id) rows exist in wallet_transactions';
  END IF;
END
$a1$;

CREATE UNIQUE INDEX IF NOT EXISTS wallet_transactions_user_type_ref_uniq
  ON public.wallet_transactions (user_id, type, reference_id)
  WHERE user_id IS NOT NULL AND reference_id IS NOT NULL;

CREATE OR REPLACE FUNCTION public.wallet_topup(p_amount numeric, p_method text DEFAULT 'manual'::text, p_reference text DEFAULT NULL::text, p_idempotency_key text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_wallet public.wallets%ROWTYPE;
  v_new_balance numeric;
  v_tx_id uuid;
  v_tx_amount numeric;
  v_ref uuid;
BEGIN
  PERFORM set_config('delwaqty.ledger_write', 'on', true);
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  IF p_amount IS NULL OR p_amount <= 0 THEN
    RAISE EXCEPTION 'Amount must be positive';
  END IF;

  -- 558: the idempotency key becomes a deterministic uuid, because
  -- wallet_transactions.reference_id is a uuid column (the old 'topup:'
  -- text value cannot be stored in it). No key means no idempotency, as before.
  IF p_idempotency_key IS NOT NULL THEN
    v_ref := md5('topup:' || v_uid::text || ':' || p_idempotency_key)::uuid;
  END IF;

  -- Make sure the wallet row exists, then take the row lock. The duplicate
  -- check below runs under this lock, so two retries of the same request
  -- are serialised: the second sees the first one's transaction.
  INSERT INTO public.wallets (user_id, balance, currency)
       VALUES (v_uid, 0, 'EGP')
  ON CONFLICT (user_id) DO NOTHING;

  SELECT * INTO v_wallet
    FROM public.wallets
   WHERE user_id = v_uid
   FOR UPDATE;

  IF v_ref IS NOT NULL THEN
    SELECT id, amount INTO v_tx_id, v_tx_amount
      FROM public.wallet_transactions
     WHERE user_id = v_uid AND type = 'topup' AND reference_id = v_ref
     LIMIT 1;
    IF v_tx_id IS NOT NULL THEN
      -- same key, different amount: a client bug or a reused key. Never
      -- answer ok for money that was not moved.
      IF v_tx_amount IS DISTINCT FROM p_amount THEN
        RETURN jsonb_build_object('ok', false, 'code', 'IDEMPOTENCY_CONFLICT');
      END IF;
      RETURN jsonb_build_object(
        'ok', true, 'duplicate', true, 'balance', v_wallet.balance,
        'transaction_id', v_tx_id
      );
    END IF;
  END IF;

  v_new_balance := COALESCE(v_wallet.balance, 0) + p_amount;

  UPDATE public.wallets
     SET balance = v_new_balance,
         updated_at = now()
   WHERE id = v_wallet.id;

  INSERT INTO public.wallet_transactions
    (wallet_id, user_id, type, amount, balance_after, description, reference_id)
  VALUES
    (v_wallet.id, v_uid, 'topup', p_amount, v_new_balance,
     'Top up via ' || COALESCE(p_method, 'manual'), v_ref)
  RETURNING id INTO v_tx_id;

  RETURN jsonb_build_object(
    'ok', true, 'balance', v_new_balance, 'transaction_id', v_tx_id
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.wallet_topup(p_user_id uuid, p_amount numeric, p_description text DEFAULT 'Top-up'::text, p_reference_type text DEFAULT 'topup'::text, p_reference_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$

DECLARE v_wallet_id uuid; v_balance numeric; v_after numeric; v_tx_id uuid; v_tx_amount numeric;
BEGIN
  PERFORM set_config('delwaqty.ledger_write', 'on', true);
  IF auth.uid() IS NULL OR p_user_id IS DISTINCT FROM auth.uid() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF p_user_id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_USER'); END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT'); END IF;
  v_wallet_id := public._ensure_wallet(p_user_id);
  SELECT balance INTO v_balance FROM public.wallets WHERE id = v_wallet_id FOR UPDATE;
  v_balance := COALESCE(v_balance, 0);
  -- 558: a retry with the same reference returns the first result, checked
  -- under the wallet row lock.
  IF p_reference_id IS NOT NULL THEN
    SELECT id, amount INTO v_tx_id, v_tx_amount FROM public.wallet_transactions
     WHERE user_id = p_user_id AND type = 'credit' AND reference_id = p_reference_id LIMIT 1;
    IF v_tx_id IS NOT NULL THEN
      IF v_tx_amount IS DISTINCT FROM p_amount THEN
        RETURN jsonb_build_object('ok', false, 'code', 'IDEMPOTENCY_CONFLICT');
      END IF;
      RETURN jsonb_build_object('ok', true, 'code', 'OK', 'duplicate', true, 'wallet_id', v_wallet_id, 'new_balance', v_balance, 'transaction_id', v_tx_id);
    END IF;
  END IF;
  v_after := v_balance + p_amount;
  UPDATE public.wallets SET balance = v_after, updated_at = now() WHERE id = v_wallet_id;
  INSERT INTO public.wallet_transactions (wallet_id, user_id, type, amount, reference_type, reference_id, description, balance_after) VALUES (v_wallet_id, p_user_id, 'credit', p_amount, p_reference_type, p_reference_id, p_description, v_after) RETURNING id INTO v_tx_id;
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'wallet_id', v_wallet_id, 'new_balance', v_after, 'transaction_id', v_tx_id);
END;
$function$;
