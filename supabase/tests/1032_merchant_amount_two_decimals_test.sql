-- Run after 1032. Fixtures roll back.
--
-- What it proves: both merchant amount columns refuse a figure with more than two decimals, and a
-- two-decimal figure still inserts. The fixture is deliberate - production holds thirteen ledger rows
-- for one merchant, all 48.50, and no payout requests, so a rehearsal against that data proves nothing
-- about the constraint. This test brings its own fractional amount.
--
-- The function's named refusal is asserted structurally here (the code is in the body) and proven
-- behaviourally on a local harness, because merchant_request_payout answers UNAUTHENTICATED before it
-- reads an amount when auth.uid() is NULL, which is what a harness call without JWT claims looks like.
BEGIN;
DO $$
DECLARE
  v_merchant uuid := gen_random_uuid();
  v_raised boolean;
  v_ok boolean;
BEGIN
  v_raised := false;
  BEGIN
    INSERT INTO public.merchant_ledger (merchant_id, entry_type, amount, currency, description)
    VALUES (v_merchant, 'credit', 10.005, 'EGP', '1032 test fractional credit');
  EXCEPTION WHEN check_violation THEN v_raised := true;
  END;
  IF NOT v_raised THEN
    RAISE EXCEPTION '1032 test: merchant_ledger accepted an amount with three decimals';
  END IF;

  v_raised := false;
  BEGIN
    INSERT INTO public.merchant_payout_requests (merchant_id, amount, currency, requested_by)
    VALUES (v_merchant, 10.005, 'EGP', gen_random_uuid());
  EXCEPTION WHEN check_violation THEN v_raised := true;
  END;
  IF NOT v_raised THEN
    RAISE EXCEPTION '1032 test: merchant_payout_requests accepted an amount with three decimals';
  END IF;

  v_ok := false;
  BEGIN
    INSERT INTO public.merchant_ledger (merchant_id, entry_type, amount, currency, description)
    VALUES (v_merchant, 'credit', 10.01, 'EGP', '1032 test two-decimal credit');
    INSERT INTO public.merchant_payout_requests (merchant_id, amount, currency, requested_by)
    VALUES (v_merchant, 10.01, 'EGP', gen_random_uuid());
    v_ok := true;
  EXCEPTION WHEN others THEN
    RAISE EXCEPTION '1032 test: a two-decimal amount was refused: %', SQLERRM;
  END;
  IF NOT v_ok THEN
    RAISE EXCEPTION '1032 test: a two-decimal amount did not insert';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_proc
     WHERE oid = 'public.merchant_request_payout(numeric)'::regprocedure
       AND prosrc LIKE '%AMOUNT_NOT_TWO_DECIMALS%'
  ) THEN
    RAISE EXCEPTION '1032 test: merchant_request_payout does not carry the named refusal code';
  END IF;

  RAISE NOTICE '1032 test: passed';
END
$$;
ROLLBACK;
