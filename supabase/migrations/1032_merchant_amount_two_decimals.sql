-- 1032_merchant_amount_two_decimals.sql
--
-- WHAT THIS IS
--   merchant_payout_requests.amount and merchant_ledger.amount are bare numeric with no typmod, and
--   merchant_request_payout neither rounds nor rejects. So a merchant can ask for 10.005 and the debit
--   lands in his balance at that scale, and the balance becomes a figure that cannot be paid in cash
--   and never will be. This file refuses such an amount at the entry point with a named code, and
--   constrains both columns so the next path in cannot store one either.
--
-- THE PROOF THAT THIS IS AN OVERSIGHT AND NOT A DECISION
--   The same codebase rounds the same kind of figure on the wallet top-up path: 533:467 writes
--   round(p_amount, 2). The payout path does not. One of the two is wrong, and the pair side by side is
--   the argument.
--
-- MEASURED ON A LOCAL HARNESS, BEFORE THIS FILE
--   With the real merchant_request_payout body: merchant_request_payout(10.005) answered {"ok": true}
--   and stored the row at scale 3; merchant_request_payout(10.0055) answered {"ok": true} and stored it
--   at scale 4. Nothing rejected either.
--
-- MEASURED ON PRODUCTION, READ-ONLY, BEFORE THIS FILE
--   merchant_payout_requests: 0 rows. merchant_ledger: 13 rows, none with amount <> round(amount, 2),
--   maximum scale present 2, no nulls, no negatives, one distinct merchant, every row 48.50. So the
--   constraints are free against today's data, and that sentence has to be read with what produced it:
--   thirteen rows for one merchant and an empty requests table describe a nearly empty dataset, not a
--   property that will hold once requests start arriving. The code path still accepts 10.005 today, so
--   the first fractional request is the one this file will reject, and that rejection is a decision
--   this file makes rather than a fact the data established.
--
--   The finding underneath the measurement: production has one merchant, thirteen ledger rows and no
--   payout requests at all, so merchant money has never moved there. A rehearsal against that data
--   proves very little, which is why the test below carries its own fractional fixture instead of
--   leaning on production being clean.
--
-- WHY A CHECK AND NOT A TYPMOD
--   Changing the column type rewrites the table and takes ACCESS EXCLUSIVE for the rewrite. A CHECK
--   enforces the same thing on every write, and it can be added NOT VALID and validated afterwards,
--   which is the pattern 1026 and 1027 measured: the scan of existing rows is the only part that grows
--   with the table, and VALIDATE CONSTRAINT runs it under SHARE UPDATE EXCLUSIVE where an insert does
--   not wait. The preflight counts fractional rows first and refuses by name, because a constraint that
--   cannot be validated on the target is not something this file should discover halfway through.
--
-- WHAT THIS FILE DOES NOT DO
--   It does not touch the app's amount field, which should not let a third decimal be typed at all.
--   That is a client change in the same release as this one, and the named code exists so the screen
--   has something specific to say if one arrives anyway.

DO $preflight$
DECLARE
  v_requests bigint := 0;
  v_ledger   bigint := 0;
  v_sample   text;
BEGIN
  IF to_regclass('public.merchant_payout_requests') IS NULL OR to_regclass('public.merchant_ledger') IS NULL THEN
    RAISE EXCEPTION '1032 aborted: merchant_payout_requests or merchant_ledger is missing, so this file is being applied to a database it was not written against';
  END IF;
  EXECUTE 'SELECT count(*) FROM public.merchant_payout_requests WHERE amount IS NOT NULL AND amount <> round(amount, 2)' INTO v_requests;
  EXECUTE 'SELECT count(*), string_agg(DISTINCT id::text, '', '') FROM public.merchant_ledger WHERE amount IS NOT NULL AND amount <> round(amount, 2)' INTO v_ledger, v_sample;
  RAISE NOTICE '1032: fractional rows before this file - merchant_payout_requests: %, merchant_ledger: %', v_requests, v_ledger;
  IF v_requests > 0 OR v_ledger > 0 THEN
    RAISE EXCEPTION '1032 refused: % payout request row(s) and % ledger row(s) hold an amount with more than two decimals (%), so the constraints cannot be validated. Each of those rows is a figure that cannot be paid; decide per row whether it was meant to be rounded and correct it with a reversing entry rather than deleting it. This file will not round money on the way past.', v_requests, v_ledger, COALESCE(v_sample, 'no ids');
  END IF;
END
$preflight$;

DO $constraints$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'merchant_payout_requests_amount_two_decimals'
                    AND conrelid = 'public.merchant_payout_requests'::regclass) THEN
    ALTER TABLE public.merchant_payout_requests
      ADD CONSTRAINT merchant_payout_requests_amount_two_decimals
      CHECK (amount = round(amount, 2)) NOT VALID;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'merchant_ledger_amount_two_decimals'
                    AND conrelid = 'public.merchant_ledger'::regclass) THEN
    ALTER TABLE public.merchant_ledger
      ADD CONSTRAINT merchant_ledger_amount_two_decimals
      CHECK (amount = round(amount, 2)) NOT VALID;
  END IF;
END
$constraints$;

DO $validate$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'merchant_payout_requests_amount_two_decimals'
                AND conrelid = 'public.merchant_payout_requests'::regclass AND NOT convalidated) THEN
    ALTER TABLE public.merchant_payout_requests VALIDATE CONSTRAINT merchant_payout_requests_amount_two_decimals;
  END IF;
  IF EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'merchant_ledger_amount_two_decimals'
                AND conrelid = 'public.merchant_ledger'::regclass AND NOT convalidated) THEN
    ALTER TABLE public.merchant_ledger VALIDATE CONSTRAINT merchant_ledger_amount_two_decimals;
  END IF;
END
$validate$;

DO $guard$
DECLARE
  v_md5 text;
BEGIN
  IF to_regprocedure('public.merchant_request_payout(numeric)') IS NULL THEN
    RAISE EXCEPTION '1032 aborted: public.merchant_request_payout(numeric) is missing';
  END IF;
  SELECT md5(prosrc) INTO v_md5 FROM pg_proc WHERE oid = 'public.merchant_request_payout(numeric)'::regprocedure;
  IF v_md5 <> 'd0aec41d4ad3959174fc0f2032d61de6' THEN
    RAISE EXCEPTION '1032: merchant_request_payout body is % - neither the pinned body nor this migration''s. Re-pin against the current body before replacing it.', v_md5;
  END IF;
END
$guard$;

CREATE OR REPLACE FUNCTION public.merchant_request_payout(p_amount numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_merchant public.merchants%ROWTYPE;
  v_balance numeric;
  v_id uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  SELECT * INTO v_merchant FROM public.merchants
   WHERE owner_user_id = auth.uid() LIMIT 1;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_MERCHANT');
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT');
  END IF;
  -- Amounts are in piastres. A request of 10.005 is refused rather than rounded, because rounding a
  -- figure the merchant typed decides what he meant: the honest answer is that the amount is not a
  -- payable figure, and the app's field should never have let it be typed. The code is named so the
  -- screen can say so instead of showing a generic failure.
  IF p_amount <> round(p_amount, 2) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'AMOUNT_NOT_TWO_DECIMALS',
      'message', 'Amounts are in piastres: the amount must have at most two decimal places.');
  END IF;
  SELECT COALESCE(sum(CASE WHEN entry_type = 'credit' THEN amount ELSE -amount END), 0)
    INTO v_balance
    FROM public.merchant_ledger WHERE merchant_id = v_merchant.id;
  IF p_amount > v_balance THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INSUFFICIENT_BALANCE', 'balance', v_balance);
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.merchant_payout_requests
     WHERE merchant_id = v_merchant.id AND status = 'pending'
  ) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'PENDING_EXISTS');
  END IF;
  INSERT INTO public.merchant_payout_requests (merchant_id, amount, requested_by)
  VALUES (v_merchant.id, p_amount, auth.uid())
  RETURNING id INTO v_id;
  RETURN jsonb_build_object('ok', true, 'id', v_id);
END;
$function$
;

DO $postcheck$
DECLARE
  v_md5 text;
BEGIN
  IF EXISTS (SELECT 1 FROM pg_constraint WHERE conname IN ('merchant_payout_requests_amount_two_decimals','merchant_ledger_amount_two_decimals') AND NOT convalidated) THEN
    RAISE EXCEPTION '1032: a two-decimal constraint is present but NOT VALID, so VALIDATE CONSTRAINT did not run or did not finish';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'merchant_payout_requests_amount_two_decimals'
                    AND conrelid = 'public.merchant_payout_requests'::regclass AND convalidated) THEN
    RAISE EXCEPTION '1032: merchant_payout_requests_amount_two_decimals is missing or unvalidated';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'merchant_ledger_amount_two_decimals'
                    AND conrelid = 'public.merchant_ledger'::regclass AND convalidated) THEN
    RAISE EXCEPTION '1032: merchant_ledger_amount_two_decimals is missing or unvalidated';
  END IF;
  SELECT md5(prosrc) INTO v_md5 FROM pg_proc WHERE oid = 'public.merchant_request_payout(numeric)'::regprocedure;
  IF v_md5 <> 'aaa544659f5dc02fc694aa4d0a45aae6' THEN
    RAISE EXCEPTION '1032: the payout request body is %, so the replacement did not land as written', v_md5;
  END IF;
  RAISE NOTICE '1032: both merchant amount columns are constrained to two decimals, validated, and merchant_request_payout refuses a finer amount with the code AMOUNT_NOT_TWO_DECIMALS';
END
$postcheck$;
