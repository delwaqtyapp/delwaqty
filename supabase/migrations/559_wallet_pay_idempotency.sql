-- 559: wallet_pay (both overloads) reference idempotency.
--
-- Security finding (MEDIUM): wallet_pay had no idempotency. A client retry
-- (or a double tap) with the same reference debited the wallet twice. Now,
-- under the wallet FOR UPDATE lock and before the balance test, a payment
-- that already exists for (user, reference) returns the first result with
-- 'duplicate': true instead of debiting again. The 5-arg overload now also
-- writes user_id on its ledger row, so the unique index covers it.
--   * 4-arg (text reference): keeps its shape; the reference is cast to uuid
--     once, up front (an invalid uuid still raises, as before).
--   * 5-arg: same, on type 'debit'.
-- Backed by a unique index on wallet_transactions (user_id, type,
-- reference_id) WHERE both ids are not null. It is identical to the index in
-- 558 (CREATE ... IF NOT EXISTS, so either order applies). Scoped with type
-- so a payment and its refund on one reference stay legal; 0 duplicate
-- groups on prod (security, 2026-12-01), so it is safe to create. The apply
-- aborts if duplicates exist.
-- A retry with the same reference but a different amount returns
-- {ok:false, code:'IDEMPOTENCY_CONFLICT'} and moves no money; an identical
-- retry returns the first result.
-- Same ACLs and signatures. A repeated reference with no new funds is no
-- longer INSUFFICIENT_BALANCE: the original result comes back.
--
-- Pre-image md5(prosrc):
--   9280c3ab8b02220fde6f6e25e5a17b21  wallet_pay(numeric,text,text,text)               (prod, security)
--   f7626fc55d71f65603b3de538a58b124  wallet_pay(uuid,numeric,text,text,uuid)          (prod, security)
-- Rollback: rollback/559_wallet_pay_idempotency_rollback.sql (drops no index:
-- the index may be shared with 558).

DO $a0$
BEGIN
  IF (SELECT md5(prosrc) FROM pg_proc WHERE oid = 'public.wallet_pay(numeric,text,text,text)'::regprocedure)
     <> '9280c3ab8b02220fde6f6e25e5a17b21' THEN
    RAISE EXCEPTION '559 aborted: wallet_pay(numeric,text,text,text) pre-image md5 mismatch - re-pin from prod';
  END IF;
  IF (SELECT md5(prosrc) FROM pg_proc WHERE oid = 'public.wallet_pay(uuid,numeric,text,text,uuid)'::regprocedure)
     <> 'f7626fc55d71f65603b3de538a58b124' THEN
    RAISE EXCEPTION '559 aborted: wallet_pay(uuid,...) pre-image md5 mismatch - re-pin from prod';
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
    RAISE EXCEPTION '559 aborted: duplicate (user_id, type, reference_id) rows exist in wallet_transactions';
  END IF;
END
$a1$;

CREATE UNIQUE INDEX IF NOT EXISTS wallet_transactions_user_type_ref_uniq
  ON public.wallet_transactions (user_id, type, reference_id)
  WHERE user_id IS NOT NULL AND reference_id IS NOT NULL;

CREATE OR REPLACE FUNCTION public.wallet_pay(p_amount numeric, p_description text DEFAULT NULL::text, p_reference_type text DEFAULT NULL::text, p_reference_id text DEFAULT NULL::text)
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

  v_ref := p_reference_id::uuid;

  SELECT * INTO v_wallet
    FROM public.wallets
   WHERE user_id = v_uid
   FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'No wallet';
  END IF;

  -- 559: a retry with the same reference returns the first result, checked
  -- under the wallet row lock and before the balance test (a retry of a paid
  -- request must not turn into INSUFFICIENT_BALANCE).
  IF v_ref IS NOT NULL THEN
    SELECT id, amount INTO v_tx_id, v_tx_amount FROM public.wallet_transactions
     WHERE user_id = v_uid AND type = 'payment' AND reference_id = v_ref LIMIT 1;
    IF v_tx_id IS NOT NULL THEN
      IF v_tx_amount IS DISTINCT FROM p_amount THEN
        RETURN jsonb_build_object('ok', false, 'code', 'IDEMPOTENCY_CONFLICT');
      END IF;
      RETURN jsonb_build_object(
        'ok', true, 'duplicate', true, 'balance', v_wallet.balance,
        'transaction_id', v_tx_id
      );
    END IF;
  END IF;

  IF COALESCE(v_wallet.balance, 0) < p_amount THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INSUFFICIENT_BALANCE');
  END IF;

  v_new_balance := v_wallet.balance - p_amount;

  UPDATE public.wallets
     SET balance = v_new_balance,
         updated_at = now()
   WHERE id = v_wallet.id;

  INSERT INTO public.wallet_transactions
    (wallet_id, user_id, type, amount, balance_after, description,
     reference_type, reference_id)
  VALUES
    (v_wallet.id, v_uid, 'payment', p_amount, v_new_balance,
     COALESCE(p_description, 'Wallet payment'),
     p_reference_type, v_ref)
  RETURNING id INTO v_tx_id;

  RETURN jsonb_build_object(
    'ok', true, 'balance', v_new_balance, 'transaction_id', v_tx_id
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.wallet_pay(p_user_id uuid, p_amount numeric, p_description text DEFAULT 'Payment'::text, p_reference_type text DEFAULT 'payment'::text, p_reference_id uuid DEFAULT NULL::uuid)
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
  -- 559: a retry with the same reference returns the first result, checked
  -- under the wallet row lock and before the balance test.
  IF p_reference_id IS NOT NULL THEN
    SELECT id, amount INTO v_tx_id, v_tx_amount FROM public.wallet_transactions
     WHERE user_id = p_user_id AND type = 'debit' AND reference_id = p_reference_id LIMIT 1;
    IF v_tx_id IS NOT NULL THEN
      IF v_tx_amount IS DISTINCT FROM p_amount THEN
        RETURN jsonb_build_object('ok', false, 'code', 'IDEMPOTENCY_CONFLICT');
      END IF;
      RETURN jsonb_build_object('ok', true, 'code', 'OK', 'duplicate', true, 'wallet_id', v_wallet_id, 'new_balance', v_balance, 'transaction_id', v_tx_id);
    END IF;
  END IF;
  IF v_balance < p_amount THEN RETURN jsonb_build_object('ok', false, 'code', 'INSUFFICIENT_BALANCE', 'current_balance', v_balance, 'required', p_amount); END IF;
  v_after := v_balance - p_amount;
  UPDATE public.wallets SET balance = v_after, updated_at = now() WHERE id = v_wallet_id;
  INSERT INTO public.wallet_transactions (wallet_id, user_id, type, amount, reference_type, reference_id, description, balance_after) VALUES (v_wallet_id, p_user_id, 'debit', p_amount, p_reference_type, p_reference_id, p_description, v_after) RETURNING id INTO v_tx_id;
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'wallet_id', v_wallet_id, 'new_balance', v_after, 'transaction_id', v_tx_id);
END;
$function$;
