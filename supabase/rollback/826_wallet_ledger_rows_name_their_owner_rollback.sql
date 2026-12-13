-- Rollback of 826: removes user_id from both ledger inserts again.
-- A rollback restores the invisible-history bug for new rows. It does not touch rows already
-- written: they keep the user_id they were given, which is the point of the fix.
DO $p1$
DECLARE
  v_def text; v_hits integer;
  v_r constant text := $q$  INSERT INTO public.wallet_transactions
    (wallet_id, user_id, type, amount, reference_type, reference_id, description, balance_after)
  VALUES
    (v_wallet_id, r.account_id, 'credit', r.amount, 'topup', r.id,
     'Wallet top-up approved (request ' || r.id::text || ')', v_after);$q$;
  v_a constant text := $q$  INSERT INTO public.wallet_transactions
    (wallet_id, type, amount, reference_type, reference_id, description, balance_after)
  VALUES
    (v_wallet_id, 'credit', r.amount, 'topup', r.id,
     'Wallet top-up approved (request ' || r.id::text || ')', v_after);$q$;
BEGIN
  v_def := pg_get_functiondef('public.approve_topup_request(uuid)'::regprocedure);
  v_hits := (length(v_def) - length(replace(v_def, v_r, ''))) / length(v_r);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '826 rollback: the patched anchor was found % times, expected 1', v_hits;
  END IF;
  EXECUTE replace(v_def, v_r, v_a);
END $p1$;

DO $p2$
DECLARE
  v_def text; v_hits integer;
  v_r constant text := $q$  insert into public.wallet_transactions
    (wallet_id, user_id, type, amount, reference_type, reference_id, description, balance_after)
  values
    (v_wallet_id, p_account_id, case when p_amount > 0 then 'credit' else 'debit' end,
     abs(p_amount), 'admin_adjustment', v_caller,
     'Owner adjustment' || coalesce(' - ' || p_note, ''), v_after)
  returning id into v_txn_id;$q$;
  v_a constant text := $q$  insert into public.wallet_transactions
    (wallet_id, type, amount, reference_type, reference_id, description, balance_after)
  values
    (v_wallet_id, case when p_amount > 0 then 'credit' else 'debit' end,
     abs(p_amount), 'admin_adjustment', v_caller,
     'Owner adjustment' || coalesce(' - ' || p_note, ''), v_after)
  returning id into v_txn_id;$q$;
BEGIN
  v_def := pg_get_functiondef('public.wallet_adjust(uuid,numeric,text)'::regprocedure);
  v_hits := (length(v_def) - length(replace(v_def, v_r, ''))) / length(v_r);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '826 rollback: the patched anchor was found % times, expected 1', v_hits;
  END IF;
  EXECUTE replace(v_def, v_r, v_a);
END $p2$;
