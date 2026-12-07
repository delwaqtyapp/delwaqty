-- Run after 1030. Fixtures roll back.
--
-- What it proves: a ledger row that records an order's money cannot be deleted and the refusal names
-- the order; a standalone ledger row cannot be deleted and the refusal says plainly that nothing
-- depends on it and that the rule is a policy; neither message makes the other's claim; TRUNCATE is
-- refused; authenticated holds neither privilege; the trigger is never disabled; and the demo purge's
-- exception is scoped - naming one merchant in the transaction-local setting does not let another
-- merchant's ledger rows go, and clearing it puts the guard back.
--
-- The purge itself is proven by 726's own test, case D: it purges a demo shop holding a ledger row and
-- asserts the row is gone. If 1030's re-emission ever loses the DISABLE around that statement, case D
-- goes red, and that is the regression test for the exception rather than this file.
--
-- What this file cannot prove: 1030's dependency guard. The file refuses to run when
-- public.migration_grant_snapshots is absent (1030_merchant_ledger_append_only.sql, the $snapshot$
-- block: two to_regclass checks that raise by name before anything is revoked). This test runs
-- against a database where 1028 has already run, so that table is always there and the guard can
-- never fire here. Its refusal is proven where the state can be reached: tool/apply_migration.py
-- --self-test, cases "the dependency gate refuses an unsatisfied dependency" and "the dependency
-- gate passes a recorded dependency".
BEGIN;
DO $$
DECLARE
  v_user uuid := gen_random_uuid();
  v_merchant uuid := gen_random_uuid();
  v_order uuid := gen_random_uuid();
  v_linked uuid;
  v_loose uuid;
  v_msg text;
  v_raised boolean;
  v_state "char";
  v_enabled "char";
BEGIN
  -- The parents come first, and in the shape the app produces them. merchant_ledger has foreign keys
  -- to merchants and orders, so a row naming a merchant that does not exist fails on the key before the
  -- trigger is ever reached - and a test for a guard that cannot get past its own fixture is testing
  -- nothing. The user is created in auth.users only: that fires handle_new_user, which writes the
  -- public.users row, and writing it here as well would collide on the primary key. The app never
  -- inserts public.users directly, so neither does this fixture.
  INSERT INTO auth.users(id,email) VALUES (v_user, v_user::text||'@example.invalid');
  IF NOT EXISTS (SELECT 1 FROM public.users WHERE id = v_user) THEN
    RAISE EXCEPTION '1030 test: handle_new_user did not create the public.users row, so the fixture is not the shape the app produces';
  END IF;
  INSERT INTO public.merchants(id, name, owner_user_id, status, is_demo)
  VALUES (v_merchant, '1030 test shop', v_user, 'active', true);
  INSERT INTO public.orders(id, user_id, merchant_id, status, subtotal, total_amount)
  VALUES (v_order, v_user, v_merchant, 'delivered', 12.50, 12.50);

  INSERT INTO public.merchant_ledger (merchant_id, order_id, entry_type, amount, currency, description)
  VALUES (v_merchant, v_order, 'credit', 12.50, 'EGP', '1030 test order credit')
  RETURNING id INTO v_linked;
  INSERT INTO public.merchant_ledger (merchant_id, order_id, entry_type, amount, currency, description)
  VALUES (v_merchant, NULL, 'debit', 5.00, 'EGP', '1030 test payout debit')
  RETURNING id INTO v_loose;

  v_raised := false;
  BEGIN
    DELETE FROM public.merchant_ledger WHERE id = v_linked;
  EXCEPTION WHEN restrict_violation THEN
    v_raised := true; v_msg := SQLERRM;
  END;
  IF NOT v_raised THEN
    RAISE EXCEPTION '1030 test: a ledger row recording an order''s money was deleted';
  END IF;
  IF v_msg NOT LIKE '%records the money for order%' OR v_msg NOT LIKE '%reversing entry%' THEN
    RAISE EXCEPTION '1030 test: the order-linked refusal does not name the order: %', v_msg;
  END IF;
  IF v_msg LIKE '%Nothing else depends on it%' THEN
    RAISE EXCEPTION '1030 test: the order-linked refusal claims nothing depends on it: %', v_msg;
  END IF;

  v_raised := false;
  BEGIN
    DELETE FROM public.merchant_ledger WHERE id = v_loose;
  EXCEPTION WHEN restrict_violation THEN
    v_raised := true; v_msg := SQLERRM;
  END;
  IF NOT v_raised THEN
    RAISE EXCEPTION '1030 test: a standalone ledger row was deleted';
  END IF;
  IF v_msg NOT LIKE '%Nothing else depends on it%' OR v_msg NOT LIKE '%policy and not a constraint%' THEN
    RAISE EXCEPTION '1030 test: the standalone refusal does not say the rule is a policy: %', v_msg;
  END IF;
  IF v_msg LIKE '%records the money for order%' THEN
    RAISE EXCEPTION '1030 test: the standalone refusal sends the operator after an order that does not exist: %', v_msg;
  END IF;
  IF v_msg NOT LIKE '%DISABLE TRIGGER%' THEN
    RAISE EXCEPTION '1030 test: the refusal does not say how to proceed deliberately: %', v_msg;
  END IF;

  v_raised := false;
  BEGIN
    UPDATE public.merchant_ledger SET amount = amount + 1 WHERE id = v_linked;
  EXCEPTION WHEN restrict_violation THEN
    v_raised := true; v_msg := SQLERRM;
  END;
  IF NOT v_raised THEN
    RAISE EXCEPTION '1030 test: a ledger row recording an order''s money had its amount edited in place';
  END IF;
  IF v_msg NOT LIKE '%amount or currency changed%' OR v_msg NOT LIKE '%reversing entry%' THEN
    RAISE EXCEPTION '1030 test: the update refusal does not say what it refused: %', v_msg;
  END IF;

  v_raised := false;
  BEGIN
    UPDATE public.merchant_ledger SET description = 'edited in place' WHERE id = v_loose;
  EXCEPTION WHEN restrict_violation THEN
    v_raised := true; v_msg := SQLERRM;
  END;
  IF NOT v_raised THEN
    RAISE EXCEPTION '1030 test: a standalone ledger row was edited in place';
  END IF;
  IF v_msg NOT LIKE '%cannot be updated%' OR v_msg NOT LIKE '%policy and not a constraint%' THEN
    RAISE EXCEPTION '1030 test: the update refusal does not say the rule is a policy: %', v_msg;
  END IF;

  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role')
     AND has_table_privilege('service_role', 'public.merchant_ledger', 'UPDATE') THEN
    RAISE EXCEPTION '1030 test: service_role still holds UPDATE on merchant_ledger';
  END IF;

  v_raised := false;
  BEGIN
    TRUNCATE public.merchant_ledger;
  EXCEPTION WHEN restrict_violation THEN
    v_raised := true; v_msg := SQLERRM;
  END;
  IF NOT v_raised THEN
    RAISE EXCEPTION '1030 test: merchant_ledger was truncated';
  END IF;
  IF v_msg NOT LIKE '%cannot be truncated%' THEN
    RAISE EXCEPTION '1030 test: the truncate refusal does not say what it refused: %', v_msg;
  END IF;

  SELECT tgenabled INTO v_enabled FROM pg_trigger
   WHERE tgname = 'merchant_ledger_no_delete' AND tgrelid = 'public.merchant_ledger'::regclass;
  IF v_enabled IS DISTINCT FROM 'O' THEN
    RAISE EXCEPTION '1030 test: the delete trigger is in state %, so a purge that disables it would leave it off', v_enabled;
  END IF;

  -- The purge's exception is scoped to the merchant it names. A setting that let any delete through
  -- once it was set would be a table-wide switch with a merchant name written in front of it.
  PERFORM set_config('delwaqty.merchant_ledger_purge', gen_random_uuid()::text, true);
  v_raised := false;
  BEGIN
    DELETE FROM public.merchant_ledger WHERE id = v_loose;
  EXCEPTION WHEN restrict_violation THEN
    v_raised := true;
  END;
  IF NOT v_raised THEN
    RAISE EXCEPTION '1030 test: the purge setting naming a different merchant let this row be deleted';
  END IF;

  -- Naming the right merchant lets exactly that merchant's row go, which is the exception the purge
  -- needs and the only one it gets.
  PERFORM set_config('delwaqty.merchant_ledger_purge', v_merchant::text, true);
  DELETE FROM public.merchant_ledger WHERE id = v_loose;
  IF EXISTS (SELECT 1 FROM public.merchant_ledger WHERE id = v_loose) THEN
    RAISE EXCEPTION '1030 test: the purge setting naming this merchant did not allow its own ledger row to be deleted';
  END IF;

  -- Cleared, the guard is back for the rest of the transaction rather than the exception lasting it.
  PERFORM set_config('delwaqty.merchant_ledger_purge', '', true);
  v_raised := false;
  BEGIN
    DELETE FROM public.merchant_ledger WHERE id = v_linked;
  EXCEPTION WHEN restrict_violation THEN
    v_raised := true;
  END;
  IF NOT v_raised THEN
    RAISE EXCEPTION '1030 test: the purge setting outlived its own reset, so a later delete in the same transaction was allowed';
  END IF;

  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
    IF has_table_privilege('authenticated', 'public.merchant_ledger', 'DELETE') THEN
      RAISE EXCEPTION '1030 test: authenticated still holds DELETE';
    END IF;
    IF has_table_privilege('authenticated', 'public.merchant_ledger', 'TRUNCATE') THEN
      RAISE EXCEPTION '1030 test: authenticated still holds TRUNCATE';
    END IF;
  END IF;
  -- service_role too: if the key the server runs with can delete, the setting in the trigger is a door
  -- for exactly that key, and the append-only claim is only about roles that could not rewrite the
  -- table anyway. The purge deletes through its SECURITY DEFINER owner, not through this grant.
  -- ENABLE ALWAYS is the only thing that keeps the guard up under session_replication_role = replica,
  -- and a state assertion alone would not prove it does anything. So: assert the state, then do it.
  SELECT tgenabled INTO v_state FROM pg_trigger
    WHERE tgname = 'merchant_ledger_no_delete' AND tgrelid = 'public.merchant_ledger'::regclass;
  IF v_state IS DISTINCT FROM 'A' THEN
    RAISE EXCEPTION '1030 test: the delete trigger is %, expected A (ENABLE ALWAYS)', v_state;
  END IF;
  SELECT tgenabled INTO v_state FROM pg_trigger
    WHERE tgname = 'merchant_ledger_no_update' AND tgrelid = 'public.merchant_ledger'::regclass;
  IF v_state IS DISTINCT FROM 'A' THEN
    RAISE EXCEPTION '1030 test: the update trigger is %, expected A (ENABLE ALWAYS)', v_state;
  END IF;

  PERFORM set_config('session_replication_role', 'replica', true);
  v_raised := false;
  BEGIN
    DELETE FROM public.merchant_ledger WHERE id = v_linked;
  EXCEPTION WHEN restrict_violation THEN
    v_raised := true; v_msg := SQLERRM;
  END;
  IF NOT v_raised THEN
    RAISE EXCEPTION '1030 test: a ledger row was deleted with session_replication_role = replica, so the trigger is not ENABLE ALWAYS and replica mode bypasses the guard';
  END IF;
  v_raised := false;
  BEGIN
    UPDATE public.merchant_ledger SET amount = amount + 1 WHERE id = v_linked;
  EXCEPTION WHEN restrict_violation THEN
    v_raised := true;
  END;
  IF NOT v_raised THEN
    RAISE EXCEPTION '1030 test: a ledger amount was edited with session_replication_role = replica, so the update guard is bypassed in replica mode';
  END IF;
  PERFORM set_config('session_replication_role', 'origin', true);

  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN
    IF has_table_privilege('service_role', 'public.merchant_ledger', 'DELETE') THEN
      RAISE EXCEPTION '1030 test: service_role still holds DELETE, so the trigger''s setting is a door for the server key';
    END IF;
    IF has_table_privilege('service_role', 'public.merchant_ledger', 'TRUNCATE') THEN
      RAISE EXCEPTION '1030 test: service_role still holds TRUNCATE';
    END IF;
  END IF;
  RAISE NOTICE '1030 test: passed';
END
$$;
ROLLBACK;
