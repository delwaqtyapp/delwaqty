-- 1055 rollback: the payout debit goes back to approval, and the cash door reopens.
--
-- -----------------------------------------------------------------------------
-- WHAT THIS FILE RESTORES, AND WHERE IT CAME FROM.
--
-- The bodies below are the ones live immediately before 1055: 417's
-- merchant_request_payout with 1023's caps, 749's cash door, and 610's four admin
-- doors with 971's authority recording and 1022's owner-only gate. They were not
-- written by editing an older body: they were captured with pg_get_functiondef
-- from a database built by the chain through the 1023 mark (417, 458, 557, 601,
-- 610 and 749, then 1022's patch and 1023, applied in numeric order), which is
-- the only place that state exists. 1055 then applied on top of that database
-- without a single error, which is the check that the capture is the state 1055
-- itself expects to start from.
--
-- One step of that build was not a whole file running, and it is named here so a
-- reviewer does not have to discover it. 971 could not be applied whole at that
-- mark: its preflight checks four targets and not all of them exist there, so it
-- aborts before its payout edit. Its admin_review_payout patch was therefore
-- replayed rather than applied whole: 971's own arrays, copied verbatim, run
-- against the same body in the same order with the same match-exactly-once check.
-- The restored bodies carry its work - four of them carry 971b markers - so the
-- replay is what produced them, not an assumption about it.
--
-- THE PINS ARE THE POINT. Each body carries md5(prosrc) and length(prosrc) beside
-- it, and the block after the restores compares both against what the database
-- now holds. A body edited here without its pin updated fails the rollback
-- instead of installing a definition nobody captured, and a pin that stops
-- matching tells the next person the chain moved rather than that the rollback
-- broke. md5 is over prosrc, the text between the dollar quotes, because that is
-- what CREATE OR REPLACE stores and what a later capture returns.
--
-- A DATABASE AT 1055 ALWAYS HAD 1023. 1055's own preflight refuses to apply unless
-- the live bodies carry 1022's owner-only gate and 1023's caps, so the state these
-- bodies restore the caps to is the state that database came from. If 1023 never
-- merges, 1055 never applies, and this file never runs.
--
-- Do not replace a body here with one built by transformation. If the chain below
-- 1055 changes, re-capture at the new mark and update the body and its pin
-- together; a body that was never executed is exactly how this file came to carry
-- pre-971 bodies in the first place.
-- -----------------------------------------------------------------------------
--
-- Written for a database at 1055. Restores, exactly as their own migrations write
-- them: 417's merchant_request_payout, 749's merchant_request_cash_payout, 610's
-- admin_review_payout, admin_mark_payout_paid, admin_reverse_payout and
-- admin_list_payout_requests, and 1023's two-arm _payout_daily_used. Drops the objects
-- 1055 created: the three columns, the three checks, the one-live index,
-- _merchant_payout_cap and the three-argument admin_mark_payout_paid.
--
-- Rolling this back reopens the second door to the same compensations balance and
-- puts the ledger debit back on the approve click. Both are known defects 1055
-- exists to close; roll back only to a database that is being rebuilt forward.
-- Re-runnable.
--
-- WHAT IT RESTORES, AND WHAT IT DOES NOT RECONCILE. 1055 moved the debit from
-- approval to payment, so a request approved while 1055 was live holds no ledger
-- row at all: 1055's own test asserts exactly that, at
-- 1055_payout_debit_on_paid_test.sql:125-127, where approval leaves the merchant
-- balance at 100 and the assertion reads "approval writes no ledger row - the
-- balance is untouched". The admin_review_payout restored below reads every
-- approved request as already debited, because on the code it was written for,
-- approval is what debited. Rolling back over such a row therefore overstates that
-- merchant's balance by the request's amount, and the restored request door, the
-- restored cap and the restored admin list all read that overstated figure: money
-- already committed becomes withdrawable a second time. The guard below refuses
-- instead of writing the missing debits, because a rollback that inserts money rows
-- is a data migration nobody reviews, and if its arithmetic is wrong nothing
-- afterwards can tell. This paragraph and the guard are the whole of the
-- reconciliation: nothing else in this file reads a row.
--
-- THE SECOND REFUSAL, AND WHY IT IS THE ONE THAT CANNOT BE UNDONE LATER. A row paid
-- while 1055 was live can have been paid from both ledgers: paid_earnings_part from
-- merchant_ledger and paid_cash_part from merchant_cash_ledger kind 'payout'. This
-- file drops both columns, and they are the only record of that split. The
-- admin_reverse_payout restored below credits the WHOLE amount back to
-- merchant_ledger, which was right when one request paid from one ledger and is
-- wrong for a split row: reversing one after this rollback creates earnings money
-- out of a payout that came out of compensations, and the compensations part never
-- returns to merchant_cash_balances. Nothing afterwards can tell how the row was
-- split, so the mistake is not repairable once this file has run. The guard
-- therefore refuses while any such row is still paid. Reversing them to clear the
-- count is NOT an exit: admin_reverse_payout credits the amount back to the
-- merchant's balance, so when the bank has already paid them the money comes back
-- twice, and a rollback is not a reason to hand a merchant their payout again. The
-- only exit is a genuine one - the transfer failed and the money is coming back -
-- and until then this rollback stays refused.
--
-- THE APP GOES BACK WITH THE DATABASE. 1055 ships a three-argument
-- admin_mark_payout_paid and the client calls it with the transfer reference
-- (lib/features/provider/merchant/data/merchant_payouts_api.dart:177). This file
-- drops that signature and restores the two-argument one, exactly as 610 wrote it,
-- because a rollback that returns a differently shaped function is not a rollback.
-- So from the moment this runs, "mark paid" from the deployed app fails with
-- function-not-found until the app is rolled back too, and the restored
-- admin_list_payout_requests returns none of reference, paid_at, paid_earnings_part
-- or paid_cash_part. Roll the app back with the database; there is no compatibility
-- wrapper here on purpose.

DO $guard$
BEGIN
  IF to_regprocedure('public._merchant_payout_cap(uuid)') IS NULL THEN
    RAISE EXCEPTION '1055 rollback: _merchant_payout_cap is missing; this database is not at 1055';
  END IF;
END
$guard$;

-- The refusal itself lives in public._payout_rollback_refusal(), which 1055
-- creates and this file drops below, so that the pgTAP test can read the message
-- and assert it. No job applies a rollback: a refusal that only exists inside one is
-- a refusal nobody has ever seen fire, and for a paid row the message is the whole
-- of what an operator gets.
--
-- It runs before anything is dropped, so merchant_ledger.payout_request_id still
-- exists when the repair statement in its message would be used, and the file
-- applies as one transaction: a refusal leaves every row exactly as it was.
DO $reconcile$
DECLARE
  v_message text;
BEGIN
  -- The count is read, then acted on. An approval committing between the two would
  -- land an approved row with no debit after this file has decided there are none -
  -- exactly the row the refusal exists for. Take the lock the approvals take before
  -- reading, so nothing can slip in behind the answer; it is held to the end of the
  -- transaction, which is when the rest of this file has finished.
  LOCK TABLE public.merchant_payout_requests IN SHARE ROW EXCLUSIVE MODE;
  v_message := public._payout_rollback_refusal();
  IF v_message <> '' THEN
    RAISE EXCEPTION '%', v_message;
  END IF;
END
$reconcile$;

DROP FUNCTION IF EXISTS public.admin_mark_payout_paid(uuid, text, text);
DROP FUNCTION IF EXISTS public._payout_rollback_refusal();
DROP FUNCTION IF EXISTS public._merchant_payout_cap(uuid);
DROP INDEX IF EXISTS public.merchant_payout_requests_one_live_uidx;
ALTER TABLE public.merchant_payout_requests
  DROP CONSTRAINT IF EXISTS merchant_payout_requests_paid_reference_check,
  DROP CONSTRAINT IF EXISTS merchant_payout_requests_paid_split_check,
  DROP CONSTRAINT IF EXISTS merchant_payout_requests_paid_split_complete_check;
ALTER TABLE public.merchant_payout_requests
  DROP COLUMN IF EXISTS reference,
  DROP COLUMN IF EXISTS paid_earnings_part,
  DROP COLUMN IF EXISTS paid_cash_part;
DROP INDEX IF EXISTS public.merchant_ledger_payout_request_idx;
ALTER TABLE public.merchant_ledger
  DROP COLUMN IF EXISTS payout_request_id;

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
  v_used numeric; -- 1023: today's committed total, Cairo day
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT');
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

  -- 1023: the owner's caps, refused here so the merchant never creates a
  -- request that cannot be approved. Both refusals carry the number, because
  -- the merchant reads the limit, not "not allowed". Placed after the
  -- idempotent-retry branch on purpose: a retry of an already-created request
  -- must still come back as the duplicate it is, not as a cap refusal caused by
  -- its own row.
  IF p_amount > public._payout_request_limit() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'OVER_REQUEST_LIMIT',
                              'limit', public._payout_request_limit());
  END IF;
  v_used := public._payout_daily_used(v_merchant.id);
  IF v_used + p_amount > public._payout_daily_limit() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'OVER_DAILY_LIMIT',
                              'limit', public._payout_daily_limit(),
                              'used', v_used,
                              'remaining', GREATEST(public._payout_daily_limit() - v_used, 0));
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
CREATE OR REPLACE FUNCTION public.merchant_request_cash_payout(p_amount numeric, p_account text, p_merchant_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_m uuid; v_bal numeric; v_id uuid; v_acc text; v_n integer;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  IF p_merchant_id IS NULL THEN
    SELECT count(*) INTO v_n FROM public.merchants WHERE owner_user_id = auth.uid();
    IF v_n = 0 THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_MERCHANT'); END IF;
    IF v_n > 1 THEN RETURN jsonb_build_object('ok', false, 'code', 'AMBIGUOUS_MERCHANT', 'merchant_count', v_n); END IF;
    SELECT id INTO v_m FROM public.merchants WHERE owner_user_id = auth.uid();
  ELSE
    SELECT id INTO v_m FROM public.merchants WHERE id = p_merchant_id AND owner_user_id = auth.uid();
    IF v_m IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_MERCHANT'); END IF;
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT'); END IF;
  v_acc := public._749_clean_text(p_account);
  IF length(v_acc) < 4 THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_ACCOUNT'); END IF;
  SELECT COALESCE(balance, 0) INTO v_bal FROM public.merchant_cash_balances WHERE merchant_id = v_m;
  IF COALESCE(v_bal, 0) < round(p_amount, 2) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INSUFFICIENT_BALANCE', 'balance', COALESCE(v_bal, 0));
  END IF;
  IF EXISTS (SELECT 1 FROM public.merchant_cash_payout_requests WHERE merchant_id = v_m AND status = 'pending') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REQUEST_PENDING');
  END IF;
  INSERT INTO public.merchant_cash_payout_requests (merchant_id, amount, account, requested_by)
  VALUES (v_m, round(p_amount, 2), v_acc, auth.uid()) RETURNING id INTO v_id;
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT u.id, 'طلب صرف كاش من تاجر',
         'التاجر طلب صرف ' || round(p_amount, 2)::text || ' جنيه من رصيد الكاش.',
         'merchant_cash_payout_request',
         jsonb_build_object('request_id', v_id, 'merchant_id', v_m, 'amount', round(p_amount, 2)), 'high', true
    FROM public.users u WHERE u.role = 'owner';
  RETURN jsonb_build_object('ok', true, 'request_id', v_id, 'amount', round(p_amount, 2), 'status', 'pending');
END;
$function$;
CREATE OR REPLACE FUNCTION public.admin_review_payout(p_request_id uuid, p_approve boolean, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_req public.merchant_payout_requests%ROWTYPE;
  v_merchant_id uuid;
  v_merchant public.merchants%ROWTYPE;
  v_balance numeric;
  v_region uuid; -- 610 M2
BEGIN
  -- 1022: owner only. Delegation cannot reach a payout.
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- 557: approving or rejecting a payout moves merchant money, so it needs
  -- the financial-settlement approve permission (has_permission lets the
  -- owner through; any other admin needs an explicit grant).
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- A NULL decision must not silently act as a rejection.
  IF p_approve IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_DECISION');
  END IF;
  -- 601: a rejection without a reason leaves the audit row unexplained.
  -- (The admin UI already requires a reason on reject; this makes the
  -- server enforce it for direct RPC callers too, like admin_review_refund.)
  IF NOT p_approve AND (p_reason IS NULL OR btrim(p_reason) = '') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOTE_REQUIRED');
  END IF;

  -- Resolve the merchant without a lock, then lock in the shared order:
  -- merchants row FIRST, request row second.
  SELECT r.merchant_id INTO v_merchant_id
    FROM public.merchant_payout_requests r WHERE r.id = p_request_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  SELECT * INTO v_merchant FROM public.merchants WHERE id = v_merchant_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;

  SELECT * INTO v_req FROM public.merchant_payout_requests
   WHERE id = p_request_id FOR UPDATE;
  -- Re-checked under both locks: a privileged delete between the unlocked
  -- lookup and the lock, or a review that landed in between, lands here.
  IF NOT FOUND OR v_req.status <> 'pending' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  -- A privileged retarget between lookup and lock must not debit the
  -- merchant we locked for a request that now belongs to another.
  IF v_req.merchant_id IS DISTINCT FROM v_merchant_id THEN
    RETURN jsonb_build_object('ok', false, 'code', 'MERCHANT_RETARGETED');
  END IF;
  -- 610 M2: region scope. Owner bypasses; everyone else must be in scope
  -- for the merchant's region, and an unresolvable region fails closed.
  v_region := public._member_verified_region_id(v_merchant.owner_user_id);
  -- 971b: the resolution above now asks the AUTHORITY helper, so an owner's
  -- approval records the region that decides it when there is one. The guard
  -- keeps its original shape on purpose: the platform owner bypasses the region
  -- check because they have no region, and their approval is recorded as
  -- platform authority by the update below. A regional admin is unchanged -
  -- without a verified region the answer is REGION_UNKNOWN, and outside their
  -- region it is REGION_FORBIDDEN.
  IF NOT public._is_owner_uid(auth.uid()) THEN
    IF v_region IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'code', 'REGION_UNKNOWN');
    END IF;
    IF NOT public._region_in_scope(auth.uid(), v_region) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'REGION_FORBIDDEN');
    END IF;
  END IF;
  -- 601 (M1): a merchant owner (or the requester) must never approve their
  -- own payout, even when they also hold FINANCIAL_SETTLEMENT_APPROVE.
  -- Refunds, top-ups and commission top-ups already block exactly this.
  IF v_merchant.owner_user_id = auth.uid() OR v_req.requested_by = auth.uid() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'SELF_REVIEW_NOT_ALLOWED');
  END IF;

  IF p_approve THEN
    -- 1023: the caps apply at approval too. A request created before this
    -- migration, or by any path that bypasses merchant_request_payout, must not
    -- be approvable over the limit.
    IF v_req.amount > public._payout_request_limit() THEN
      RETURN jsonb_build_object('ok', false, 'code', 'OVER_REQUEST_LIMIT',
                                'limit', public._payout_request_limit());
    END IF;
    -- Measured on the day of approval, not the day of the request. The request
    -- being approved is taken out of the sum and its amount added back, so a request
    -- carried over from an earlier day is counted in full today rather than counted
    -- twice or not at all.
    IF public._payout_daily_used(v_req.merchant_id, v_req.id) + v_req.amount
         > public._payout_daily_limit() THEN
      RETURN jsonb_build_object('ok', false, 'code', 'OVER_DAILY_LIMIT',
                                'limit', public._payout_daily_limit(),
                                'used', public._payout_daily_used(v_req.merchant_id, v_req.id) + v_req.amount,
                                'remaining', GREATEST(public._payout_daily_limit() - public._payout_daily_used(v_req.merchant_id, v_req.id), 0));
    END IF;
    -- Re-evaluate available funds at approve time, under the merchant lock.
    -- Balance = credits - debits; pending requests hold no ledger rows, so
    -- this reflects only committed entries.
    SELECT COALESCE(sum(CASE WHEN entry_type = 'credit' THEN amount ELSE -amount END), 0)
      INTO v_balance
      FROM public.merchant_ledger WHERE merchant_id = v_req.merchant_id;
    IF v_req.amount > v_balance THEN
      RETURN jsonb_build_object('ok', false, 'code', 'INSUFFICIENT_BALANCE',
                                'balance', v_balance);
    END IF;
  END IF;

  UPDATE public.merchant_payout_requests
     SET status = CASE WHEN p_approve THEN 'approved' ELSE 'rejected' END,
         reviewed_by = auth.uid(), reviewed_at = now(), rejection_reason = p_reason,
         region_authority_id = CASE WHEN p_approve THEN v_region ELSE NULL END,
         authority_level = CASE WHEN p_approve AND v_region IS NULL THEN 'platform' ELSE 'region' END
   WHERE id = p_request_id;
  IF p_approve THEN
    INSERT INTO public.merchant_ledger
      (merchant_id, entry_type, amount, currency, description, created_by)
    VALUES
      (v_req.merchant_id, 'debit', v_req.amount, v_req.currency,
       'Payout request ' || p_request_id::text, auth.uid());
  END IF;
  PERFORM public.log_admin_action(
    CASE WHEN p_approve THEN 'PAYOUT_APPROVED' ELSE 'PAYOUT_REJECTED' END,
    'merchant_payout_request', p_request_id::text, NULL,
    jsonb_build_object('amount', v_req.amount, 'reason', p_reason), p_reason,
    COALESCE(v_region::text, 'NONE'));
  RETURN jsonb_build_object('ok', true);
END;
$function$;
CREATE OR REPLACE FUNCTION public.admin_mark_payout_paid(p_request_id uuid, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_req public.merchant_payout_requests%ROWTYPE;
  v_merchant_id uuid;
  v_merchant public.merchants%ROWTYPE;
  v_region uuid; -- 610 M2
BEGIN
  -- 1022: owner only. Delegation cannot reach a payout.
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;

  -- Lock order (417): merchants row FIRST, request row second.
  SELECT r.merchant_id INTO v_merchant_id
    FROM public.merchant_payout_requests r WHERE r.id = p_request_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  SELECT * INTO v_merchant FROM public.merchants WHERE id = v_merchant_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  SELECT * INTO v_req FROM public.merchant_payout_requests
   WHERE id = p_request_id FOR UPDATE;
  IF NOT FOUND OR v_req.status <> 'approved' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  IF v_req.merchant_id IS DISTINCT FROM v_merchant_id THEN
    RETURN jsonb_build_object('ok', false, 'code', 'MERCHANT_RETARGETED');
  END IF;
  -- 610 M2: same region gate as the review (marking paid is the same money).
  -- 971b: the region recorded at approval, not the member's rows now. A write
  -- between approval and payment must not move who may finish the payment.
  v_region := v_req.region_authority_id;
  IF NOT public._is_owner_uid(auth.uid()) THEN
    IF v_region IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'code', 'REGION_UNKNOWN');
    END IF;
    IF NOT public._region_in_scope(auth.uid(), v_region) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'REGION_FORBIDDEN');
    END IF;
  END IF;

  -- 971b: the approve-time debit must exist before a row is called paid. A paid
  -- row whose debit was never written is a bank transfer the ledger does not
  -- know about, and no later step would find it.
  IF NOT EXISTS (
    SELECT 1 FROM public.merchant_ledger l
     WHERE l.merchant_id = v_req.merchant_id
       AND l.entry_type = 'debit'
       AND l.amount = v_req.amount
       AND l.currency = v_req.currency
       AND l.description = 'Payout request ' || p_request_id::text
  ) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'LEDGER_NOT_RECONCILED');
  END IF;
  -- The ledger debit was already inserted at approve time (557); marking
  -- paid only records that the bank transfer left the platform.
  UPDATE public.merchant_payout_requests
     SET status = 'paid', reviewed_at = now(), paid_by = auth.uid(), paid_at = now()
   WHERE id = p_request_id;
  PERFORM public.log_admin_action(
    'PAYOUT_MARKED_PAID', 'merchant_payout_request', p_request_id::text, NULL,
    jsonb_build_object('amount', v_req.amount, 'merchant_id', v_req.merchant_id, 'note', p_note),
    p_note, COALESCE(v_region::text, 'NONE'));
  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (v_merchant.owner_user_id, 'Payout paid',
    'Your payout was paid.', 'payout',
    jsonb_build_object('payout_request_id', p_request_id, 'amount', v_req.amount, 'status', 'paid'), true);
  RETURN jsonb_build_object('ok', true);
END;
$function$;
CREATE OR REPLACE FUNCTION public.admin_reverse_payout(p_request_id uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_req public.merchant_payout_requests%ROWTYPE;
  v_merchant_id uuid;
  v_merchant public.merchants%ROWTYPE;
  v_region uuid; -- 610 M2
BEGIN
  -- 1022: owner only. Delegation cannot reach a payout.
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- A reversal without a reason is unauditable money movement.
  IF p_reason IS NULL OR btrim(p_reason) = '' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOTE_REQUIRED');
  END IF;

  -- Lock order (417): merchants row FIRST, request row second.
  SELECT r.merchant_id INTO v_merchant_id
    FROM public.merchant_payout_requests r WHERE r.id = p_request_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  SELECT * INTO v_merchant FROM public.merchants WHERE id = v_merchant_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  SELECT * INTO v_req FROM public.merchant_payout_requests
   WHERE id = p_request_id FOR UPDATE;
  IF NOT FOUND OR v_req.status NOT IN ('approved', 'paid') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  IF v_req.merchant_id IS DISTINCT FROM v_merchant_id THEN
    RETURN jsonb_build_object('ok', false, 'code', 'MERCHANT_RETARGETED');
  END IF;
  -- 610 M2: same region gate as the review (a reversal moves money back).
  -- 971b: the region recorded at approval, not the member's rows now.
  v_region := v_req.region_authority_id;
  IF NOT public._is_owner_uid(auth.uid()) THEN
    IF v_region IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'code', 'REGION_UNKNOWN');
    END IF;
    IF NOT public._region_in_scope(auth.uid(), v_region) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'REGION_FORBIDDEN');
    END IF;
  END IF;

  -- 971b: a reversal credits money back, so the debit it undoes must exist. A
  -- credit against a debit that was never written creates money.
  IF NOT EXISTS (
    SELECT 1 FROM public.merchant_ledger l
     WHERE l.merchant_id = v_req.merchant_id
       AND l.entry_type = 'debit'
       AND l.amount = v_req.amount
       AND l.currency = v_req.currency
       AND l.description = 'Payout request ' || p_request_id::text
  ) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'LEDGER_NOT_RECONCILED');
  END IF;
  -- 601 (M3): the approve-time debit is undone here. The compensating row
  -- is entry_type 'credit', NOT 'reversal': every balance consumer in the
  -- repo computes credits - debits with CASE WHEN entry_type = 'credit'
  -- THEN amount ELSE -amount END, so a 'reversal' row would debit the
  -- merchant a second time. 'reversal' stays unused until its sign
  -- convention is defined in one place and every consumer updated.
  INSERT INTO public.merchant_ledger
    (merchant_id, entry_type, amount, currency, description, created_by)
  VALUES
    (v_req.merchant_id, 'credit', v_req.amount, v_req.currency,
     'Payout reversal ' || p_request_id::text || ': ' || btrim(p_reason), auth.uid());
  UPDATE public.merchant_payout_requests
     SET status = 'reversed', reviewed_at = now(), reviewed_by = auth.uid(),
         rejection_reason = 'REVERSAL: ' || btrim(p_reason)
   WHERE id = p_request_id;
  PERFORM public.log_admin_action(
    'PAYOUT_REVERSED', 'merchant_payout_request', p_request_id::text, NULL,
    jsonb_build_object('amount', v_req.amount, 'merchant_id', v_req.merchant_id,
      'previous_status', v_req.status),
    p_reason, COALESCE(v_region::text, 'NONE'));
  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (v_merchant.owner_user_id, 'Payout reversed',
    btrim(p_reason), 'payout',
    jsonb_build_object('payout_request_id', p_request_id, 'amount', v_req.amount, 'status', 'reversed'), true);
  RETURN jsonb_build_object('ok', true);
END;
$function$;
CREATE OR REPLACE FUNCTION public.admin_list_payout_requests(p_status text DEFAULT 'pending'::text, p_limit integer DEFAULT 50)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  -- 1022: owner only. Delegation cannot reach a payout.
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- 557: same permission as admin_review_payout, so the list and the action agree.
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF p_status IS NOT NULL AND p_status NOT IN ('all','pending','approved','rejected','paid','reversed') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATUS');
  END IF;
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'requests', coalesce((
    SELECT jsonb_agg(to_jsonb(x) ORDER BY x.created_at) FROM (
      SELECT r.id, r.merchant_id, m.name AS merchant_name, r.amount, r.currency, r.status,
             r.created_at, r.reviewed_at, r.rejection_reason,
             (SELECT COALESCE(sum(CASE WHEN l.entry_type = 'credit' THEN l.amount ELSE -l.amount END), 0)
                FROM public.merchant_ledger l WHERE l.merchant_id = r.merchant_id) AS merchant_balance
        FROM public.merchant_payout_requests r
        JOIN public.merchants m ON m.id = r.merchant_id
       WHERE (p_status IS NULL OR p_status = 'all' OR r.status = p_status)
         -- 610 M2: the list shows only requests the caller can review.
         -- The owner sees everything; anyone else sees only merchants in
         -- their region scope (an unresolvable merchant region is hidden
         -- from non-owners, matching the REGION_UNKNOWN review gate).
         AND (public._is_owner_uid(auth.uid())
              OR (public._member_region_id(m.owner_user_id) IS NOT NULL
                  AND public._region_in_scope(auth.uid(), public._member_region_id(m.owner_user_id))))
       ORDER BY r.created_at
       LIMIT least(greatest(coalesce(p_limit, 50), 1), 200)) x), '[]'::jsonb));
END $function$;

-- -----------------------------------------------------------------------------
-- _payout_daily_used: 1055 replaced 1023's two-arm body with a three-arm one and the
-- rollback has to put 1023's back. The restored code debits at approval again, so a
-- three-arm sum would count paid rows by paid_at alongside approved rows by
-- reviewed_at; each row contributes once, so nothing double-counts, but the cap would
-- be stricter than the code this file restores - a state no migration ever installs.
-- 1023's body verbatim, revoked the way 1023 revokes it.
CREATE OR REPLACE FUNCTION public._payout_daily_used(p_merchant_id uuid, p_exclude uuid DEFAULT NULL)
 RETURNS numeric LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
  SELECT COALESCE(sum(r.amount), 0)
    FROM public.merchant_payout_requests r
   WHERE r.merchant_id = p_merchant_id
     AND (p_exclude IS NULL OR r.id <> p_exclude)
     AND (
          (r.status = 'approved' AND r.reviewed_at >= public._payout_day_start())
       OR (r.status = 'pending'  AND r.created_at  >= public._payout_day_start())
     )
$$;
REVOKE ALL ON FUNCTION public._payout_daily_used(uuid, uuid) FROM PUBLIC, anon, authenticated;

-- -- The pre-image, checked rather than asserted -----------------------------
-- One row per restored body: signature, md5(prosrc), length(prosrc). Both are
-- compared. The length is redundant against md5 on purpose: it names a truncated
-- or padded body in the message instead of only saying the hash is wrong.
DO $pins$
DECLARE
  v_want record;
  v_bad text := '';
  v_oid regprocedure;
  v_md5 text;
  v_len integer;
BEGIN
  FOR v_want IN SELECT * FROM (VALUES
    ('merchant_request_payout(numeric,uuid,text)', 'e44df181161e975b6ad6fdfc6feb37b1', 5550),
    ('merchant_request_cash_payout(numeric,text,uuid)', '1b0c200366c1ed6584079bc346e14a38', 2244),
    ('admin_review_payout(uuid,boolean,text)', 'e7941202a1d7b325dbc8ed681f4d783d', 6721),
    ('admin_mark_payout_paid(uuid,text)', 'b9bb404227f3c3a2abd701de6aedf778', 3384),
    ('admin_reverse_payout(uuid,text)', '009c77d70c2eb168366855c8f02d7db9', 4076),
    ('admin_list_payout_requests(text,integer)', '5fc5d69718c1d91767eea91819dbe4dc', 1930),
    ('_payout_daily_used(uuid,uuid)', 'd82dce6f878f8deeeabc915f822cf67f', 351)
  ) AS t(sig, want_md5, want_len) LOOP
    v_oid := ('public.' || v_want.sig)::regprocedure;
    SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len FROM pg_proc WHERE oid = v_oid;
    IF v_md5 IS DISTINCT FROM v_want.want_md5 OR v_len IS DISTINCT FROM v_want.want_len THEN
      v_bad := v_bad || v_want.sig || ' (want ' || v_want.want_md5 || '/' || v_want.want_len
               || ', have ' || COALESCE(v_md5, 'absent') || '/' || COALESCE(v_len::text, 'absent') || '); ';
    END IF;
  END LOOP;
  IF v_bad <> '' THEN
    RAISE EXCEPTION '1055 rollback: the restored bodies are not the captured pre-image: %', v_bad;
  END IF;
END
$pins$;

GRANT EXECUTE ON FUNCTION public.admin_mark_payout_paid(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_mark_payout_paid(uuid, text) TO postgres;
GRANT EXECUTE ON FUNCTION public.admin_mark_payout_paid(uuid, text) TO service_role;
REVOKE ALL ON FUNCTION public.admin_mark_payout_paid(uuid, text) FROM PUBLIC;
