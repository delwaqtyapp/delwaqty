-- 826: a wallet ledger row names the person it belongs to.
--
-- THE BUG (customer-visible, one column)
--   approve_topup_request credits the wallet and writes its wallet_transactions row without
--   user_id, and wallet_adjust does the same. The ledger row is correct in amount and balance_after
--   and belongs to nobody: every read that filters on wallet_transactions.user_id — the customer's
--   own history query, wallet_transactions_select_own, and anything built on the user_id index —
--   cannot see it. The customer gets "Top-up approved", his balance moves, he opens Transactions
--   and finds nothing. On day one that is a customer screenshotting an empty history.
--
--   Note the second policy, so nobody reads this as a claim that RLS alone hid the row:
--   "Users can view own wallet transactions" grants SELECT through wallet ownership, so a row
--   without user_id can still be visible when wallets.user_id matches the reader. Whether the
--   symptom appears therefore depends on the reader's own filter. Writing the owner makes the row
--   self-describing in every case, which is what the column is for.
--
-- WHAT THIS CHANGES (two inserts, nothing else)
--   1. approve_topup_request writes user_id = r.account_id on its credit row.
--   2. wallet_adjust writes user_id = p_account_id on its adjustment row.
--
-- NO BACKFILL. The ledger is append-only by trigger, and rewriting history is a bigger decision
-- than this bug: the affected rows are invisible rather than wrong, and the platform is
-- pre-launch. If the count turns out to be large, that is a separate decision with the keeper.
--
-- NOT IN SCOPE, reported rather than fixed: 410 rewrites nine wallet_transactions inserts and
-- several of them still omit user_id (wallet_topup, the withdrawal paths and others). This file
-- fixes the two that a customer meets first, as instructed. The rest is its own migration.
--
-- NOT APPLIED TO PROD without the keeper. Rollback:
-- supabase/rollback/826_wallet_ledger_rows_name_their_owner_rollback.sql removes the column from
-- both inserts again.
--
-- Method: the live bodies come from 410_wallet_balance_ledger_guard.sql, so this patches by exact
-- anchor inside pg_get_functiondef with a one-hit count check, a re-run notice, and a postcheck that
-- fails loudly if either body is not what was installed.

-- ─── 1. approve_topup_request: the credit row names the account ────────────
DO $p1$
DECLARE
  v_def text;
  v_hits integer;
  v_a constant text := $q$  INSERT INTO public.wallet_transactions
    (wallet_id, type, amount, reference_type, reference_id, description, balance_after)
  VALUES
    (v_wallet_id, 'credit', r.amount, 'topup', r.id,
     'Wallet top-up approved (request ' || r.id::text || ')', v_after);$q$;
  v_r constant text := $q$  INSERT INTO public.wallet_transactions
    (wallet_id, user_id, type, amount, reference_type, reference_id, description, balance_after)
  VALUES
    (v_wallet_id, r.account_id, 'credit', r.amount, 'topup', r.id,
     'Wallet top-up approved (request ' || r.id::text || ')', v_after);$q$;
BEGIN
  v_def := pg_get_functiondef('public.approve_topup_request(uuid)'::regprocedure);
  IF position('(wallet_id, user_id, type, amount, reference_type, reference_id, description, balance_after)' in v_def) > 0 THEN
    RAISE NOTICE '826: approve_topup_request already names the account on its ledger row';
    RETURN;
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '826: the approve_topup_request ledger anchor was found % times, expected 1', v_hits;
  END IF;
  EXECUTE replace(v_def, v_a, v_r);
  v_def := pg_get_functiondef('public.approve_topup_request(uuid)'::regprocedure);
  IF position('(wallet_id, user_id, type, amount' in v_def) = 0
     OR position('v_wallet_id, r.account_id, ''credit''' in v_def) = 0 THEN
    RAISE EXCEPTION '826 A1: the installed approve_topup_request does not carry the fix';
  END IF;
END $p1$;

-- ─── 2. wallet_adjust: the adjustment row names the account ────────────────
DO $p2$
DECLARE
  v_def text;
  v_hits integer;
  v_a constant text := $q$  insert into public.wallet_transactions
    (wallet_id, type, amount, reference_type, reference_id, description, balance_after)
  values
    (v_wallet_id, case when p_amount > 0 then 'credit' else 'debit' end,
     abs(p_amount), 'admin_adjustment', v_caller,
     'Owner adjustment' || coalesce(' - ' || p_note, ''), v_after)
  returning id into v_txn_id;$q$;
  v_r constant text := $q$  insert into public.wallet_transactions
    (wallet_id, user_id, type, amount, reference_type, reference_id, description, balance_after)
  values
    (v_wallet_id, p_account_id, case when p_amount > 0 then 'credit' else 'debit' end,
     abs(p_amount), 'admin_adjustment', v_caller,
     'Owner adjustment' || coalesce(' - ' || p_note, ''), v_after)
  returning id into v_txn_id;$q$;
BEGIN
  v_def := pg_get_functiondef('public.wallet_adjust(uuid,numeric,text)'::regprocedure);
  IF position('(wallet_id, user_id, type, amount, reference_type, reference_id, description, balance_after)' in v_def) > 0 THEN
    RAISE NOTICE '826: wallet_adjust already names the account on its ledger row';
    RETURN;
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '826: the wallet_adjust ledger anchor was found % times, expected 1', v_hits;
  END IF;
  EXECUTE replace(v_def, v_a, v_r);
  v_def := pg_get_functiondef('public.wallet_adjust(uuid,numeric,text)'::regprocedure);
  IF position('(wallet_id, user_id, type, amount' in v_def) = 0
     OR position('v_wallet_id, p_account_id, case when' in v_def) = 0 THEN
    RAISE EXCEPTION '826 A2: the installed wallet_adjust does not carry the fix';
  END IF;
END $p2$;
