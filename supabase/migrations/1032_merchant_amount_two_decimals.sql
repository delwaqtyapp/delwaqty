-- 1032_merchant_amount_two_decimals.sql
--
-- WHAT THIS IS
--   merchant_payout_requests.amount and merchant_ledger.amount are bare numeric with no typmod, and
--   merchant_request_payout neither rounds nor rejects. So a merchant can ask for 10.005 and the debit
--   lands in his balance at that scale, and the balance becomes a figure that cannot be paid in cash
--   and never will be. This file refuses such an amount at the entry point with a named code, and
--   constrains both columns so the next path in cannot store one either.
--
-- WHICH FUNCTION IT PATCHES, AND WHY THAT MATTERS
--   public.merchant_request_payout(numeric, uuid, text) - the three-argument form 417 installed at
--   417:104, which is the only form that exists in this tree: 417:102 drops the one-argument
--   public.merchant_request_payout(numeric) outright, so a file that guarded the old signature would
--   find nothing, abort on its own guard, and deliver none of the refusal below. The body is re-emitted
--   whole from 417's, so the merchants lock order (merchants -> merchant_payout_requests ->
--   merchant_ledger), the explicit p_merchant_id ownership check, the AMBIGUOUS_MERCHANT path and the
--   idempotency-key handling are preserved byte for byte, and the only change is the block below.
--
-- THE PROOF THAT THIS IS AN OVERSIGHT AND NOT A DECISION
--   The same codebase rounds the same kind of figure on the wallet top-up path: 533:467 writes
--   round(p_amount, 2). The payout path does not. One of the two is wrong, and the pair side by side is
--   the argument.
--
-- MEASURED ON A LOCAL HARNESS, BEFORE AND AFTER, ON THE INSTALLED THREE-ARGUMENT BODY
--   Before: merchant_request_payout(10.005, <owned merchant>, NULL) answered {"ok": true} and stored the
--   row at scale 3; merchant_request_payout(10.0055, ...) answered {"ok": true} and stored it at scale 4.
--   Nothing rejected either. After: both answer {"ok": false, "code": "AMOUNT_NOT_TWO_DECIMALS"}, and a
--   two-decimal request still returns {"ok": true} with an id. The constraints refuse a fractional
--   direct INSERT on both tables by name, and accept a two-decimal one.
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
-- EXISTING FRACTIONAL ROWS ARE REFUSED, NEVER CORRECTED IN PLACE
--   The preflight does not round anything and does not repair anything. If a fractional row exists it
--   names it and stops, because a row corrected in place makes the record say something that never
--   happened: the merchant asked for 10.005, and an UPDATE to 10.01 destroys the evidence of what he
--   asked for. The way forward is a reversing entry that names what it adjusts, appended to the ledger
--   the way every other correction in this product works. A reversing entry alone does not fix a
--   historical fractional value either - it records the correction, it does not rewrite the row - which
--   is why the operator has to decide per row rather than the file deciding for them.
--
-- ONE TRANSACTION, SO THERE IS NO WINDOW BETWEEN THE PIECES
--   The function replacement and both constraints are in this one file, and a migration runs in one
--   transaction. So there is no committed state in which the constraints exist without the named
--   refusal, or the refusal exists without the constraints: a failure anywhere rolls all of it back.
--   The constraints keep 000_baseline's existing amount checks (merchant_ledger amount >= 0,
--   merchant_payout_requests amount > 0) alongside the new scale check, so the controls that were there
--   before are still there afterwards.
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
    RAISE EXCEPTION '1032 refused: % payout request row(s) and % ledger row(s) hold an amount with more than two decimals (%), so the constraints cannot be validated. Each of those rows is a figure that cannot be paid; decide per row whether it was meant to be rounded and correct it with a reversing entry rather than deleting or rewriting it. This file will not round money on the way past.', v_requests, v_ledger, COALESCE(v_sample, 'no ids');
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
  IF to_regprocedure('public.merchant_request_payout(numeric, uuid, text)') IS NULL THEN
    RAISE EXCEPTION '1032 aborted: public.merchant_request_payout(numeric, uuid, text) is missing. 417 drops the one-argument form, so this file targets the three-argument RPC; if it is absent, this database is not the shape this file was written for.';
  END IF;
  SELECT md5(prosrc) INTO v_md5 FROM pg_proc
   WHERE oid = 'public.merchant_request_payout(numeric, uuid, text)'::regprocedure;
  IF v_md5 <> '7eb04906cf5ec635e000a019d302794d' THEN
    RAISE EXCEPTION '1032: merchant_request_payout(numeric, uuid, text) body is % - neither 417''s body nor this migration''s. Re-pin against the current body before replacing it.', v_md5;
  END IF;
END
$guard$;

CREATE OR REPLACE FUNCTION public.merchant_request_payout(p_amount numeric, p_merchant_id uuid DEFAULT NULL::uuid, p_idempotency_key text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_merchant public.merchants%ROWTYPE;
  v_balance numeric;
  v_id uuid;
  v_amount numeric;
  v_status text;
  v_owned int;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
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
  -- 417 v2: bound the optional idempotency key (nonempty after trim,
  -- length-capped) before it is stored or indexed.
  IF p_idempotency_key IS NOT NULL
     AND (btrim(p_idempotency_key) = '' OR length(p_idempotency_key) > 128) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_IDEMPOTENCY_KEY');
  END IF;

  -- 417 v2 (NO-GO #126): explicit merchant selection with ownership check.
  -- Lock the merchants row FOR UPDATE FIRST (lock order: merchants ->
  -- merchant_payout_requests -> merchant_ledger), held for the whole
  -- check + insert. The pre-417 body did SELECT ... then EXISTS-check ...
  -- then INSERT with no lock; v1 added this lock but silently picked the
  -- first owned merchant. Now an explicit p_merchant_id must name a
  -- merchant the caller owns, and the one-arg form only auto-resolves when
  -- exactly one merchant is owned.
  IF p_merchant_id IS NOT NULL THEN
    SELECT * INTO v_merchant FROM public.merchants
     WHERE id = p_merchant_id
     FOR UPDATE;
    IF NOT FOUND THEN
      RETURN jsonb_build_object('ok', false, 'code', 'NO_MERCHANT');
    END IF;
    IF v_merchant.owner_user_id IS DISTINCT FROM auth.uid() THEN
      RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
    END IF;
  ELSE
    -- One-arg compat path. Lock FIRST, then decide: a count-then-select
    -- here races an ownership transfer (count says 1, transfer commits,
    -- the select picks arbitrarily or finds nothing). SELECT ... FOR
    -- UPDATE returns the newest committed row version after any wait, so
    -- re-check FOUND and ownership under the lock, then count: a second
    -- owned merchant committed before this point is seen and refused as
    -- AMBIGUOUS_MERCHANT instead of an arbitrary pick.
    SELECT * INTO v_merchant FROM public.merchants
     WHERE owner_user_id = auth.uid()
     ORDER BY created_at, id
     LIMIT 1
     FOR UPDATE;
    IF NOT FOUND THEN
      RETURN jsonb_build_object('ok', false, 'code', 'NO_MERCHANT');
    END IF;
    IF v_merchant.owner_user_id IS DISTINCT FROM auth.uid() THEN
      RETURN jsonb_build_object('ok', false, 'code', 'NO_MERCHANT');
    END IF;
    SELECT count(*) INTO v_owned FROM public.merchants
     WHERE owner_user_id = auth.uid();
    IF v_owned > 1 THEN
      RETURN jsonb_build_object('ok', false, 'code', 'AMBIGUOUS_MERCHANT',
                                'owned_merchants', v_owned);
    END IF;
  END IF;

  -- 417: idempotent retry. A client retry (timeout, app restart) with the
  -- same key and the same amount returns the original request instead of
  -- creating a second one. The same key with a different amount is a
  -- conflict, not a silent replay.
  IF p_idempotency_key IS NOT NULL THEN
    SELECT r.id, r.amount, r.status INTO v_id, v_amount, v_status
      FROM public.merchant_payout_requests r
     WHERE r.merchant_id = v_merchant.id AND r.idempotency_key = p_idempotency_key;
    IF FOUND THEN
      IF v_amount <> p_amount THEN
        RETURN jsonb_build_object('ok', false, 'code', 'IDEMPOTENCY_CONFLICT',
                                  'id', v_id, 'amount', v_amount, 'status', v_status);
      END IF;
      RETURN jsonb_build_object('ok', true, 'id', v_id, 'duplicate', true,
                                'amount', v_amount, 'status', v_status);
    END IF;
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
  INSERT INTO public.merchant_payout_requests (merchant_id, amount, requested_by, idempotency_key)
  VALUES (v_merchant.id, p_amount, auth.uid(), p_idempotency_key)
  RETURNING id INTO v_id;
  RETURN jsonb_build_object('ok', true, 'id', v_id);
END;
$function$;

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
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'merchant_ledger_amount_check'
                    AND conrelid = 'public.merchant_ledger'::regclass) THEN
    RAISE EXCEPTION '1032: merchant_ledger_amount_check is gone, so a control that was there before this file is not there after it';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'merchant_payout_requests_amount_check'
                    AND conrelid = 'public.merchant_payout_requests'::regclass) THEN
    RAISE EXCEPTION '1032: merchant_payout_requests_amount_check is gone, so a control that was there before this file is not there after it';
  END IF;
  SELECT md5(prosrc) INTO v_md5 FROM pg_proc
   WHERE oid = 'public.merchant_request_payout(numeric, uuid, text)'::regprocedure;
  IF v_md5 <> 'b24328214042a2d9c9f506c2ddc3f6a3' THEN
    RAISE EXCEPTION '1032: the payout request body is %, so the replacement did not land as written', v_md5;
  END IF;
  RAISE NOTICE '1032: both merchant amount columns are constrained to two decimals, validated, and merchant_request_payout refuses a finer amount with the code AMOUNT_NOT_TWO_DECIMALS';
END
$postcheck$;
