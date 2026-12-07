-- 1023: merchant payout caps - 5,000 per request, 10,000 per Cairo day.
--
-- The owner decided on 2026-12-07 that merchant cash withdrawal approval is his
-- alone and that it is capped at 5000 per request and 10000 per day. Until now
-- merchant_request_payout checked only amount > 0 and the balance, and
-- admin_review_payout checked only the balance under lock, so a merchant could
-- request the whole balance and the owner had no ceiling to point at.
--
-- Enforced at BOTH ends:
--   * merchant_request_payout refuses the request, so a merchant never creates
--     one that cannot be approved.
--   * admin_review_payout refuses the approval, so a request created before this
--     migration, or by any path that bypasses the request RPC, is still capped.
--
-- The day is Cairo's, not the server's: _payout_day_start() is today's midnight
-- in Africa/Cairo as a timestamptz.
--
-- THE DAY THE CAP IS MEASURED. The cap is measured on the day the funds are
-- APPROVED, not the day the request was made. Approval is the day money leaves and
-- the day an admin's authority is exercised, and a request left pending overnight
-- must not escape the cap by being approved after midnight. So the day's usage is
-- every approval that happened today, read by its approval timestamp, plus every
-- request still pending that was made today. A pending request carried over from an
-- earlier day is in neither arm: it enters the sum on the day it is approved, in
-- full, whatever day it was created. The first version of this file summed
-- created_at only, so a request created yesterday and approved today entered no
-- comparison at all - the cap could be escaped by waiting until midnight, which is
-- not a cap.
--
-- WHY THERE IS NO SECOND, REQUEST-DAY CAP. A cap on the day a request is made would
-- bound something the server already refuses to let a merchant build: a new request is
-- refused with PENDING_EXISTS while any request for that merchant is pending
-- (merchant_id = v_merchant.id, not requested_by, so four owners of one shop still hold
-- one pending request between them), and the per-request cap holds that one at 5000. The
-- outstanding queue is therefore one request, and the approval-day cap is what bounds
-- the money. A second cap would be decoration in a money path, which reads as protection
-- and is not.
--
-- RECORDED, NOT FIXED: one pending request, however old, blocks every new request until
-- it is decided, and nothing ages it out. That is an ops question - whether a request may
-- sit pending indefinitely and who chases it - not a cap. Written here so it is a known
-- shape rather than a surprise.
--
-- ROLLBACK ORDER, AND THE ONE WAY THIS FILE'S HAZARD BITES. 1022 must not be rolled back
-- on a target where 1023 is installed unless that rollback carries the 1023 guard, and
-- the guard's presence is the thing to check rather than a version number. Without it the
-- 1022 rollback reverses the gate line and leaves these caps in the body, so all four
-- admin payout doors re-open for a delegated country admin with the caps still installed -
-- and nothing fails loudly, because every door still works. This file's preflight cannot
-- test that: the guard is a property of a repo file, not of the target. The enforcement
-- belongs in the rollback file itself or in the runner that executes it.
--
-- Requires 1022: the caps are inserted into whatever admin_review_payout body
-- is installed, and the patch refuses to finish unless that body still carries
-- 1022's owner-only gate. Must not merge before 1022.
--
-- A RULE FOR THE NEXT PERSON, because this is the third time today
-- Three migrations in this tree have now lost earlier work by writing a body
-- they did not own:
--   * 985 over _pos_void_core,
--   * 985/999/1001 over the stock-ledger ownership,
--   * this file over admin_review_payout, which dropped 971's authority columns
--     and its switch to _member_verified_region_id on a money path.
-- Every one of them was invisible in the diff and every one was found by a test
-- built from a real database. So: if you re-emit a body, read it back afterwards
-- and REFUSE TO FINISH unless the things the earlier migrations put there are
-- still there. Better, do not re-emit at all - insert at one anchor, count the
-- anchor, and read back. A re-emit that does not prove what it did not disturb
-- is the defect, not the fix.

-- Apply order: after 1022.
-- Rollback: supabase/rollback/1023_admin_payout_caps_rollback.sql

-- ─── the numbers, in one place ────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public._payout_request_limit()
RETURNS numeric LANGUAGE sql IMMUTABLE SET search_path TO 'public', 'pg_temp' AS $$
  SELECT 5000::numeric
$$;

CREATE OR REPLACE FUNCTION public._payout_daily_limit()
RETURNS numeric LANGUAGE sql IMMUTABLE SET search_path TO 'public', 'pg_temp' AS $$
  SELECT 10000::numeric
$$;

REVOKE ALL ON FUNCTION public._payout_request_limit() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._payout_daily_limit() FROM PUBLIC, anon, authenticated;

-- ─── today, in Cairo ──────────────────────────────────────────────────────
-- date_trunc on a timestamp without zone, then back to timestamptz, is the only
-- form that gives Cairo's midnight rather than the server's: the server runs in
-- UTC and a bare date_trunc('day', now()) would cut the day at 02:00 or 03:00
-- Cairo time depending on DST.
CREATE OR REPLACE FUNCTION public._payout_day_start()
RETURNS timestamptz LANGUAGE sql STABLE SET search_path TO 'public', 'pg_temp' AS $$
  SELECT date_trunc('day', now() AT TIME ZONE 'Africa/Cairo') AT TIME ZONE 'Africa/Cairo'
$$;

REVOKE ALL ON FUNCTION public._payout_day_start() FROM PUBLIC, anon, authenticated;

-- ─── what today has already committed ─────────────────────────────────────
-- Measured on the approval day (see the header), in two arms:
--   * approved rows, by reviewed_at - the approval timestamp, which
--     admin_review_payout writes in the same UPDATE that flips the status
--     (610:771-772), so a row that door approved cannot be missing it;
--   * pending rows, by created_at - a request made today is expected to be decided
--     today, and two requests made this morning must not each pass a check that
--     ignores the other.
-- A pending request from an earlier day is counted by neither arm: it enters the sum
-- on the day it is approved. p_exclude is the request being approved; the approval
-- check takes it out of the sum and adds its amount back, so a carried-over request
-- counts exactly once, on the day it is approved.
DROP FUNCTION IF EXISTS public._payout_daily_used(uuid);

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

-- ─── the caps the panel has to show before the owner presses approve ──────
CREATE OR REPLACE FUNCTION public.admin_payout_limits()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  RETURN jsonb_build_object('ok', true,
                            'per_request', public._payout_request_limit(),
                            'per_day', public._payout_daily_limit());
END $$;

REVOKE ALL ON FUNCTION public.admin_payout_limits() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_payout_limits() TO authenticated, postgres, service_role;

-- ─── a state that must not exist ──────────────────────────────────────────
-- admin_review_payout writes reviewed_at in the same UPDATE that flips the status
-- (610:771-772), and _payout_daily_used reads the approval day from it. A row in
-- 'approved' with no reviewed_at would be an approval that counts against no day at all.
-- The count of those on production today is zero, which protects today and not tomorrow;
-- the constraint makes the state impossible rather than merely absent.
DO $c1023_approved_reviewed$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conname = 'merchant_payout_requests_approved_reviewed'
                    AND conrelid = 'public.merchant_payout_requests'::regclass) THEN
    ALTER TABLE public.merchant_payout_requests
      ADD CONSTRAINT merchant_payout_requests_approved_reviewed
      CHECK (status <> 'approved' OR reviewed_at IS NOT NULL);
  END IF;
END
$c1023_approved_reviewed$;

-- ─── guards: never overwrite a body we were not written against ───────────
DO $g1023$
DECLARE
  v_req text;
  v_rev text;
BEGIN
  v_req := pg_get_functiondef('public.merchant_request_payout(numeric,uuid,text)'::regprocedure);
  v_rev := pg_get_functiondef('public.admin_review_payout(uuid,boolean,text)'::regprocedure);
  IF position('1023' in v_req) > 0 AND position('1023' in v_rev) > 0 THEN
    RAISE NOTICE '1023: already applied';
    RETURN;
  END IF;
  -- The markers below are copied from the bodies they name, not remembered.
  -- The first version of this guard looked for '417 v2: idempotent retry' and
  -- '1022 owner-only', and neither string exists in any applied body: the 417
  -- comment reads '417 v2: bound the optional idempotency key', and 1022
  -- installs '-- 1022: owner only'. A guard that names a string nobody wrote
  -- cannot pass, so this migration could not apply at all - the returns-chain
  -- job said so before the pgTAP test could.
  IF position('417 v2: bound the optional idempotency key' in v_req) = 0 THEN
    RAISE EXCEPTION '1023 aborted: merchant_request_payout is not the 417 body - re-pin before replacing it (looked for the 417 v2 idempotency-key bound comment)';
  END IF;
  IF position('-- 1022: owner only' in v_rev) = 0 THEN
    RAISE EXCEPTION '1023 aborted: admin_review_payout does not carry 1022 - apply 1022 first (looked for its owner-only predicate comment)';
  END IF;
END
$g1023$;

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

-- ─── the approve-side caps, patched in place ──────────────────────────────
-- admin_review_payout is NOT re-emitted here. The first version of this file did
-- re-emit it from a copy taken before 971, and dropped three things 971 had put
-- in the body: the region_authority_id and authority_level assignments (so 971's
-- approved-region check refused every approval), and the switch from
-- _member_region_id to _member_verified_region_id (so a money decision would
-- have read the member's discovery preference instead of their verified
-- region). A whole-body re-emit is how all three happened, so the caps go in as
-- one insertion at a single anchor, and the patch refuses to run unless the
-- anchor is there exactly once.
DO $c1023_approve$
DECLARE
  v_oid oid := to_regprocedure('public.admin_review_payout(uuid,boolean,text)');
  v_def text;
  v_cnt integer;
  v_anchor text := $a$  IF p_approve THEN
    -- Re-evaluate available funds at approve time, under the merchant lock.$a$;
  v_new text := $b$  IF p_approve THEN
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
    -- Re-evaluate available funds at approve time, under the merchant lock.$b$;
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '1023: admin_review_payout is missing; 610 must be applied first';
  END IF;
  v_def := pg_get_functiondef(v_oid);

  IF position('1023: the caps apply at approval' in v_def) > 0 THEN
    RAISE NOTICE '1023: admin_review_payout already carries the caps';
    RETURN;
  END IF;

  v_cnt := (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor);
  IF v_cnt <> 1 THEN
    RAISE EXCEPTION '1023: the approve branch in admin_review_payout matched % times, expected exactly 1 (md5=%); re-pin before inserting the caps',
      v_cnt, md5(v_def);
  END IF;

  EXECUTE replace(v_def, v_anchor, v_new);

  v_def := pg_get_functiondef(v_oid);
  IF position('1023: the caps apply at approval' in v_def) = 0 THEN
    RAISE EXCEPTION '1023: the caps did not land in admin_review_payout';
  END IF;
  -- The three things a re-emit lost. This is the check that turns that class of
  -- mistake into an apply-time failure instead of an approval-time outage.
  IF position('region_authority_id = CASE WHEN p_approve' in v_def) = 0
     OR position('authority_level = CASE WHEN p_approve' in v_def) = 0 THEN
    RAISE EXCEPTION '1023: admin_review_payout does not record the approval authority; 971''s approved-region check will refuse every approval';
  END IF;
  IF position('_member_verified_region_id' in v_def) = 0 THEN
    RAISE EXCEPTION '1023: admin_review_payout no longer reads the verified region; 971 requires _member_verified_region_id on this money path';
  END IF;
  IF position('-- 1022: owner only' in v_def) = 0 THEN
    RAISE EXCEPTION '1023: admin_review_payout lost the 1022 owner-only gate';
  END IF;
  RAISE NOTICE '1023: admin_review_payout carries the caps, and kept 971 and 1022';
END
$c1023_approve$;
