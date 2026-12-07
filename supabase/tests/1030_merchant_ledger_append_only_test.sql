-- Run after 1030. Fixtures roll back.
--
-- What it proves: a ledger row that records an order's money cannot be deleted and the refusal names
-- the order; a standalone ledger row cannot be deleted and the refusal says plainly that nothing
-- depends on it and that the rule is a policy; neither message makes the other's claim; TRUNCATE is
-- refused; authenticated holds neither privilege; and the trigger is left enabled, which is the state
-- the demo purge must leave behind after it disables it for its own statement.
--
-- The purge itself is proven by 726's own test, case D: it purges a demo shop holding a ledger row and
-- asserts the row is gone. If 1030's re-emission ever loses the DISABLE around that statement, case D
-- goes red, and that is the regression test for the exception rather than this file.
BEGIN;
DO $$
DECLARE
  v_merchant uuid := gen_random_uuid();
  v_order uuid := gen_random_uuid();
  v_linked uuid;
  v_loose uuid;
  v_msg text;
  v_raised boolean;
  v_enabled "char";
BEGIN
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

  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
    IF has_table_privilege('authenticated', 'public.merchant_ledger', 'DELETE') THEN
      RAISE EXCEPTION '1030 test: authenticated still holds DELETE';
    END IF;
    IF has_table_privilege('authenticated', 'public.merchant_ledger', 'TRUNCATE') THEN
      RAISE EXCEPTION '1030 test: authenticated still holds TRUNCATE';
    END IF;
  END IF;
  RAISE NOTICE '1030 test: passed';
END
$$;
ROLLBACK;
