-- Run after 1032. Fixtures roll back.
--
-- What it proves: merchant_request_payout refuses an amount with more than two decimals by name instead
-- of accepting it, both merchant amount columns refuse a fractional direct insert, a two-decimal amount
-- still works through both, and the amount checks the baseline installed are still there afterwards.
--
-- The fixtures are created in the order the foreign keys require: the user, then the merchant that
-- names it, then the ledger row that gives the merchant a balance. A test for a guard that inserts rows
-- the schema would reject is testing nothing.
BEGIN;
DO $$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_merchant uuid;
  v_res jsonb;
  v_raised boolean;
  v_id uuid;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (v_owner, v_owner::text||'@example.invalid');
  INSERT INTO public.users(id,email) VALUES (v_owner, v_owner::text||'@example.invalid')
    ON CONFLICT(id) DO NOTHING;
  UPDATE public.users SET role='merchant' WHERE id=v_owner;
  INSERT INTO public.merchants(owner_user_id, name) VALUES (v_owner, '1032 fixture merchant')
    RETURNING id INTO v_merchant;
  INSERT INTO public.merchant_ledger(merchant_id, entry_type, amount, currency, description)
  VALUES (v_merchant, 'credit', 100.00, 'EGP', '1032 fixture balance');

  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

  -- the refusal, by name
  v_res := public.merchant_request_payout(10.005, v_merchant, NULL);
  IF (v_res->>'ok')::boolean IS NOT FALSE THEN
    RAISE EXCEPTION '1032 test: a request for 10.005 was accepted: %', v_res;
  END IF;
  IF v_res->>'code' IS DISTINCT FROM 'AMOUNT_NOT_TWO_DECIMALS' THEN
    RAISE EXCEPTION '1032 test: the refusal code is %, expected AMOUNT_NOT_TWO_DECIMALS', v_res->>'code';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.merchant_payout_requests WHERE merchant_id = v_merchant AND amount = 10.005) IS TRUE THEN
    NULL;
  END IF;
  IF EXISTS (SELECT 1 FROM public.merchant_payout_requests WHERE merchant_id = v_merchant) THEN
    RAISE EXCEPTION '1032 test: the refused request still wrote a row';
  END IF;

  -- a two-decimal request still works
  v_res := public.merchant_request_payout(10.01, v_merchant, NULL);
  IF (v_res->>'ok')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION '1032 test: a two-decimal request was refused: %', v_res;
  END IF;
  v_id := (v_res->>'id')::uuid;

  -- the columns refuse a fractional row from any other path
  v_raised := false;
  BEGIN
    INSERT INTO public.merchant_ledger (merchant_id, entry_type, amount, currency, description)
    VALUES (v_merchant, 'credit', 10.005, 'EGP', '1032 test fractional ledger');
  EXCEPTION WHEN check_violation THEN v_raised := true;
  END;
  IF NOT v_raised THEN
    RAISE EXCEPTION '1032 test: merchant_ledger accepted an amount with three decimals';
  END IF;

  v_raised := false;
  BEGIN
    INSERT INTO public.merchant_payout_requests (merchant_id, amount, requested_by)
    VALUES (v_merchant, 10.005, v_owner);
  EXCEPTION WHEN check_violation THEN v_raised := true;
  END;
  IF NOT v_raised THEN
    RAISE EXCEPTION '1032 test: merchant_payout_requests accepted an amount with three decimals';
  END IF;

  -- and the controls that were there before this file are still there
  v_raised := false;
  BEGIN
    INSERT INTO public.merchant_ledger (merchant_id, entry_type, amount, currency, description)
    VALUES (v_merchant, 'debit', -1.00, 'EGP', '1032 test negative ledger');
  EXCEPTION WHEN check_violation THEN v_raised := true;
  END;
  IF NOT v_raised THEN
    RAISE EXCEPTION '1032 test: merchant_ledger accepted a negative amount, so the baseline check is gone';
  END IF;

  RAISE NOTICE '1032 test: passed';
END
$$;
ROLLBACK;
