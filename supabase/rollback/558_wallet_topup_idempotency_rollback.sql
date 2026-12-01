-- Rollback for 558: restores the 410 bodies and drops the index.

DROP INDEX IF EXISTS public.wallet_transactions_user_type_ref_uniq;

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
BEGIN
  PERFORM set_config('delwaqty.ledger_write', 'on', true);
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  IF p_amount IS NULL OR p_amount <= 0 THEN
    RAISE EXCEPTION 'Amount must be positive';
  END IF;

  -- Idempotency: a retried request must never credit twice.
  IF p_idempotency_key IS NOT NULL THEN
    SELECT id INTO v_tx_id
      FROM public.wallet_transactions
     WHERE user_id = v_uid
       AND reference_id = 'topup:' || p_idempotency_key
     LIMIT 1;
    IF v_tx_id IS NOT NULL THEN
      SELECT * INTO v_wallet FROM public.wallets WHERE user_id = v_uid;
      RETURN jsonb_build_object(
        'ok', true, 'duplicate', true, 'balance', v_wallet.balance,
        'transaction_id', v_tx_id
      );
    END IF;
  END IF;

  SELECT * INTO v_wallet
    FROM public.wallets
   WHERE user_id = v_uid
   FOR UPDATE;

  IF NOT FOUND THEN
    INSERT INTO public.wallets (user_id, balance, currency)
         VALUES (v_uid, 0, 'EGP')
      RETURNING * INTO v_wallet;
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
     'Top up via ' || COALESCE(p_method, 'manual'),
     'topup:' || COALESCE(p_idempotency_key, gen_random_uuid()::text))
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

DECLARE v_wallet_id uuid; v_balance numeric; v_after numeric; v_tx_id uuid;
BEGIN
  PERFORM set_config('delwaqty.ledger_write', 'on', true);
  -- Fail closed. The previous form (`auth.uid() IS NOT NULL AND ...`)
  -- was skipped entirely for an anonymous caller, which made this
  -- function reachable by `anon` and let a signed-out request credit
  -- or debit an arbitrary wallet. A wallet RPC is never anonymous:
  -- a top-up has to be distinguishable from a platform grant, so it
  -- stays behind an authenticated, self-only caller.
  IF auth.uid() IS NULL OR p_user_id IS DISTINCT FROM auth.uid() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF p_user_id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_USER'); END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT'); END IF;
  v_wallet_id := public._ensure_wallet(p_user_id);
  SELECT balance INTO v_balance FROM public.wallets WHERE id = v_wallet_id FOR UPDATE;
  v_after := COALESCE(v_balance, 0) + p_amount;
  UPDATE public.wallets SET balance = v_after, updated_at = now() WHERE id = v_wallet_id;
  INSERT INTO public.wallet_transactions (wallet_id, type, amount, reference_type, reference_id, description, balance_after) VALUES (v_wallet_id, 'credit', p_amount, p_reference_type, p_reference_id, p_description, v_after) RETURNING id INTO v_tx_id;
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'wallet_id', v_wallet_id, 'new_balance', v_after, 'transaction_id', v_tx_id);
END;
$function$;
