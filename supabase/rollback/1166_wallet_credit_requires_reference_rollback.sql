-- 1166 rollback: give _wallet_credit its parameter defaults back
--
-- Restores the live pre-1166 body exactly: 601's body, with 610 Part 2 M4/M7's
-- user_id ledger insert and its "-- 610 M4" marker, and the three parameter
-- defaults 601 declared. CREATE OR REPLACE can add defaults back (PostgreSQL
-- only refuses to *remove* them), so the rollback needs no drop and keeps the
-- oid and the grants 1166 restored.
--
-- Refuses to run when the body is not 1166's, so a rollback aimed at the wrong
-- database changes nothing instead of silently replacing somebody else's
-- function.
--
-- A rollback that cannot be re-applied is a demolition: 1166 re-applies clean on
-- top of this file (its precondition checks for the defaults this restores).
--
-- No top-level BEGIN/COMMIT (migration_txn_lint).

-- ── guard: only 1166's body is reversed here ───────────────────────────────
DO $guard$
DECLARE v_def text;
BEGIN
  SELECT pg_get_functiondef('public._wallet_credit(uuid,numeric,text,text,uuid)'::regprocedure)
    INTO v_def;
  IF v_def IS NULL THEN
    RAISE EXCEPTION '1166 rollback: public._wallet_credit(uuid,numeric,text,text,uuid) is missing; nothing has been changed by this attempt.';
  END IF;
  IF position('REFERENCE_REQUIRED' in v_def) = 0 THEN
    RAISE EXCEPTION '1166 rollback: public._wallet_credit(uuid,numeric,text,text,uuid) is not 1166''s (no REFERENCE_REQUIRED refusal). Either 1166 was never applied or somebody changed the body since; nothing has been changed by this attempt.';
  END IF;
END $guard$;

-- ── restore the pre-1166 body: 601 + 610 M4, with the defaults ─────────────
CREATE OR REPLACE FUNCTION public._wallet_credit(p_user_id uuid, p_amount numeric, p_description text DEFAULT 'Credit'::text, p_reference_type text DEFAULT 'credit'::text, p_reference_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_wallet_id uuid;
  v_balance numeric;
  v_after numeric;
  v_tx_id uuid;
  v_existing_id uuid;
  v_existing_amount numeric;
begin
  PERFORM set_config('delwaqty.ledger_write', 'on', true);
  -- 601 (H4): _wallet_credit is internal-only. It runs only inside a trusted
  -- caller (cancel / refund review) that sets the
  -- delwaqty.wallet_credit_internal flag for its own transaction. A direct
  -- RPC call cannot set that flag (PostgREST runs one statement per
  -- transaction), so a future grant regression can no longer mint money.
  -- NOTE: current_user cannot be used as the gate: this function is
  -- SECURITY DEFINER, so current_user is always the function owner.
  IF current_setting('delwaqty.wallet_credit_internal', true) IS DISTINCT FROM 'on' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN_INTERNAL_ONLY');
  END IF;
  if p_user_id is null then return jsonb_build_object('ok', false, 'code', 'INVALID_USER'); end if;
  if p_amount is null or p_amount <= 0 then return jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT'); end if;
  v_wallet_id := public._ensure_wallet(p_user_id);
  select balance into v_balance from public.wallets where id = v_wallet_id for update;
  v_balance := coalesce(v_balance, 0);
  -- 601 (H4/M4): the same (wallet, reference) must never credit twice. The
  -- reference_type is part of the key: a cancel refund ('refund') and a
  -- delay apology ('delay_apology') for the same order are different money
  -- and must both be able to credit. Checked under the wallet row lock,
  -- like 558/559 do; the partial unique index below is the DB backstop.
  IF p_reference_id IS NOT NULL THEN
    SELECT id, amount INTO v_existing_id, v_existing_amount
      FROM public.wallet_transactions
     WHERE wallet_id = v_wallet_id AND type = 'credit'
       AND reference_type IS NOT DISTINCT FROM p_reference_type
       AND reference_id = p_reference_id
     LIMIT 1;
    IF v_existing_id IS NOT NULL THEN
      IF v_existing_amount IS DISTINCT FROM p_amount THEN
        RETURN jsonb_build_object('ok', false, 'code', 'IDEMPOTENCY_CONFLICT');
      END IF;
      RETURN jsonb_build_object('ok', true, 'code', 'OK', 'duplicate', true,
        'wallet_id', v_wallet_id, 'new_balance', v_balance, 'transaction_id', v_existing_id);
    END IF;
  END IF;
  v_after := v_balance + p_amount;
  update public.wallets set balance = v_after, updated_at = now() where id = v_wallet_id;
  insert into public.wallet_transactions (wallet_id, user_id, type, amount, reference_type, reference_id, description, balance_after) -- 610 M4
  values (v_wallet_id, p_user_id, 'credit', p_amount, p_reference_type, p_reference_id, p_description, v_after)
  returning id into v_tx_id;
  return jsonb_build_object('ok', true, 'code', 'OK', 'wallet_id', v_wallet_id, 'new_balance', v_after, 'transaction_id', v_tx_id);
end;
$function$
;

-- ── postcheck: the pre-1166 shape is back ──────────────────────────────────
DO $post$
DECLARE
  v_oid oid;
  v_def text;
  v_has_defaults boolean;
BEGIN
  v_oid := to_regprocedure('public._wallet_credit(uuid,numeric,text,text,uuid)');
  v_def := pg_get_functiondef(v_oid);
  IF position('REFERENCE_REQUIRED' in v_def) > 0 THEN
    RAISE EXCEPTION '1166 rollback postcheck: the 1166 refusal survived the rollback';
  END IF;
  IF position('p_reference_id IS NOT NULL' in v_def) = 0 THEN
    RAISE EXCEPTION '1166 rollback postcheck: 601''s idempotency wrapper did not come back';
  END IF;
  IF position('-- 610 M4' in v_def) = 0 OR position('user_id' in v_def) = 0 THEN
    RAISE EXCEPTION '1166 rollback postcheck: 610''s user_id patch is missing from the restored body';
  END IF;
  SELECT proargdefaults IS NOT NULL INTO v_has_defaults FROM pg_proc WHERE oid = v_oid;
  IF NOT v_has_defaults THEN
    RAISE EXCEPTION '1166 rollback postcheck: the parameter defaults did not come back';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM unnest((SELECT proconfig FROM pg_proc WHERE oid = v_oid)) c
                  WHERE c LIKE 'search_path=%pg_temp%') THEN
    RAISE EXCEPTION '1166 rollback postcheck: the restored body lost 840''s pg_temp search_path';
  END IF;
  IF has_function_privilege('authenticated', v_oid, 'EXECUTE')
     OR has_function_privilege('anon', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION '1166 rollback postcheck: an API role can execute _wallet_credit';
  END IF;
END $post$;
