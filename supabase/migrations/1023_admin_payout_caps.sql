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
-- in Africa/Cairo as a timestamptz. The sum counts every request that is not
-- rejected or cancelled, because a pending request that did not count would let
-- two requests each sit under the cap and both be approved, which is the exact
-- thing the cap exists to stop.
--
-- Stacks on 1022: the admin_review_payout body below is the 1022 body with the
-- caps added, so it carries the owner-only gate. Must not merge before 1022.
--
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
CREATE OR REPLACE FUNCTION public._payout_daily_used(p_merchant_id uuid)
RETURNS numeric LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
  SELECT COALESCE(sum(r.amount), 0)
    FROM public.merchant_payout_requests r
   WHERE r.merchant_id = p_merchant_id
     AND r.created_at >= public._payout_day_start()
     AND r.status NOT IN ('rejected', 'cancelled')
$$;

REVOKE ALL ON FUNCTION public._payout_daily_used(uuid) FROM PUBLIC, anon, authenticated;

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
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- 1022: owner only. Delegation cannot reach a payout.
  -- The owner's decision of 2026-12-07: approving, marking
  -- paid and reversing a merchant payout are owner only. FINANCIAL_SETTLEMENT_
  -- APPROVE stays a real code, but it is no longer sufficient: 554 lets the
  -- owner grant it, so the code alone let a delegated admin move merchant
  -- money through all four of these RPCs.
  IF NOT public._is_owner_uid(auth.uid()) THEN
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
  v_region := public._member_region_id(v_merchant.owner_user_id);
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
    -- _payout_daily_used counts this request already: it is pending, and only
    -- rejected or cancelled requests are excluded. So the comparison is against
    -- the day's total as it stands, not the total plus this amount.
    IF public._payout_daily_used(v_req.merchant_id) > public._payout_daily_limit() THEN
      RETURN jsonb_build_object('ok', false, 'code', 'OVER_DAILY_LIMIT',
                                'limit', public._payout_daily_limit(),
                                'used', public._payout_daily_used(v_req.merchant_id),
                                'remaining', 0);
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

  -- 971: who had authority, as well as where. This file's first version
  -- re-emitted this body without these two lines, and 971's
  -- merchant_payout_requests_approved_region_check (status 'approved' needs a
  -- region, or authority_level 'platform') then refused EVERY approval: the row
  -- went to 'approved' with region_authority_id NULL and authority_level's
  -- 'region' default. That is an outage of the approval path, not a cap, and it
  -- is why these two assignments are restored rather than left out.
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

-- ─── the two columns are back, and stay back ──────────────────────────────
-- A re-emit is how they were lost the first time, so this file reads its own
-- output instead of trusting that a reviewer noticed. Any future re-emit of
-- this body has to carry both assignments or fail here rather than in
-- production on the owner's first approval.
DO $c1023$
DECLARE
  v_def text := pg_get_functiondef('public.admin_review_payout(uuid,boolean,text)'::regprocedure);
BEGIN
  IF position('region_authority_id = CASE WHEN p_approve' in v_def) = 0 THEN
    RAISE EXCEPTION '1023: admin_review_payout does not write region_authority_id; 971''s approved-region check will refuse every approval';
  END IF;
  IF position('authority_level = CASE WHEN p_approve' in v_def) = 0 THEN
    RAISE EXCEPTION '1023: admin_review_payout does not write authority_level; 971''s approved-region check will refuse every approval';
  END IF;
  IF position('-- 1022: owner only' in v_def) = 0 THEN
    RAISE EXCEPTION '1023: admin_review_payout lost the 1022 owner-only gate';
  END IF;
END
$c1023$;
