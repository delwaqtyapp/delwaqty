-- 783 — one bank transfer can only fund one top-up.
--
-- create_topup_request dedupes on idempotency_key only, and only while the
-- request is still pending. A customer whose first attempt looked stuck
-- submits the same transfer again (a second tap, a second device, a retried
-- screen): two pending requests, two different idempotency keys, one
-- transfer_reference. The Owner approves from a bank statement, sees one
-- deposit line, approves both, and the wallet is credited twice for one
-- deposit. Nothing in approve_topup_request looked at the reference at all.
--
-- Fixed in two places, because the second one is what protects a request that
-- was already pending when this migration lands:
--   * at submit, a reference that any pending or approved request already
--     carries is refused with DUPLICATE_TRANSFER_REFERENCE;
--   * at approve, the same check runs again under the request row lock
--     (already taken FOR UPDATE), so the money cannot move twice even if the
--     row was created before the index existed.
-- The partial unique index covers the pending case and is the race backstop
-- between the check and the insert; a reference may legitimately be reused
-- after its request was rejected (the customer mistyped and retried).
--
-- Same PR, two ledger defects on this path: the wallet_transactions rows these
-- functions write carried no user_id, so a top-up was invisible to anything
-- that reads the ledger by user rather than by wallet (admin views, analytics,
-- reconciliation). Both now stamp it. No top-level BEGIN/COMMIT.

-- The comparison is on the NORMALISED reference, upper(btrim(...)), everywhere:
-- the index, the submit check and the approval check. ' R ' and 'R' are one
-- deposit, and a raw-text index would let both through.
DROP INDEX IF EXISTS public.topup_requests_pending_reference_uidx;

-- Resolve pending duplicates that already exist BEFORE the index is created.
-- Without this the CREATE UNIQUE INDEX fails on any database that already
-- carries two pending rows for one transfer, and the migration stops before it
-- installs a single check. Keep the OLDEST pending row for each (payment method,
-- normalised reference) - it is the one the customer submitted first and the one
-- a bank statement line matches - and reject the rest with the reason recorded.
-- Rejecting a request moves no money; nothing here credits or debits a wallet.
UPDATE public.topup_requests t
   SET status = 'rejected',
       reviewed_at = now(),
       rejection_reason = COALESCE(NULLIF(btrim(t.rejection_reason), '') || ' | ', '') ||
         '783: duplicate pending reference, superseded by an earlier pending request'
  FROM (
    SELECT id, row_number() OVER (
             PARTITION BY payment_method, upper(btrim(transfer_reference))
             ORDER BY created_at, id) AS rn
      FROM public.topup_requests
     WHERE status = 'pending'
       AND transfer_reference IS NOT NULL
       AND btrim(transfer_reference) <> ''
  ) d
 WHERE t.id = d.id AND d.rn > 1;

CREATE UNIQUE INDEX IF NOT EXISTS topup_requests_pending_reference_uidx
  ON public.topup_requests (payment_method, upper(btrim(transfer_reference)))
  WHERE status = 'pending'
    AND transfer_reference IS NOT NULL
    AND btrim(transfer_reference) <> '';

-- ─── at submit ───────────────────────────────────────────────────────────
DO $submit$
DECLARE
  v_def text;
  v_a constant text := $q$  SELECT region_id INTO v_region FROM public.user_region_preferences
   WHERE user_id = v_uid LIMIT 1;$q$;
  v_r constant text := $q$  -- 783: one transfer reference is one deposit. Refused while any
  -- pending or approved request already carries it, so a retried submission
  -- cannot become a second approval. The partial unique index above is the
  -- race backstop; this check is what gives the caller a code instead of a
  -- raw 23505, and what catches an approved request too.
  IF p_transfer_reference IS NOT NULL AND btrim(p_transfer_reference) <> '' THEN
    -- Serialise submissions that share a reference, so two of them cannot both
    -- pass the lookup below and make the unique index raise a raw 23505 instead
    -- of the code the app knows. Same key as the approval path.
    PERFORM pg_advisory_xact_lock(hashtextextended(upper(btrim(p_transfer_reference)), 783));
    IF EXISTS (SELECT 1 FROM public.topup_requests tr
                WHERE tr.payment_method = p_payment_method
                  AND upper(btrim(tr.transfer_reference)) = upper(btrim(p_transfer_reference))
                  AND tr.status IN ('pending','approved')) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'DUPLICATE_TRANSFER_REFERENCE');
    END IF;
  END IF;

  SELECT region_id INTO v_region FROM public.user_region_preferences
   WHERE user_id = v_uid LIMIT 1;$q$;
BEGIN
  v_def := pg_get_functiondef('public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure);
  IF position('DUPLICATE_TRANSFER_REFERENCE' in v_def) > 0 THEN
    RAISE NOTICE '783: create_topup_request already refuses a duplicate reference';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a) <> 1 THEN
    RAISE EXCEPTION '783: create_topup_request anchor not found exactly once (body drifted)';
  END IF;
  v_def := replace(v_def, v_a, v_r);
  EXECUTE v_def;
END
$submit$;

-- ─── at approve ──────────────────────────────────────────────────────────
DO $approve$
DECLARE
  v_def text;
  v_a constant text := $q$  -- Atomic credit: lock the wallet row, compute, write, ledger.$q$;
  v_r constant text := $q$  -- 783: the same transfer cannot fund a second request. r is locked
  -- FOR UPDATE above, so two approvals of two requests carrying one reference
  -- serialise here and the second one stops before any money moves.
  IF r.transfer_reference IS NOT NULL AND btrim(r.transfer_reference) <> '' THEN
    -- Two approvals of two DIFFERENT requests carrying one reference lock two
    -- different request rows, so locking r alone does not serialise them: both
    -- can pass the check below and credit the wallet twice. A transaction-scoped
    -- advisory lock on the normalised reference does serialise them, and the
    -- second one then sees the first one's committed 'approved' row.
    PERFORM pg_advisory_xact_lock(hashtextextended(upper(btrim(r.transfer_reference)), 783));
    IF EXISTS (SELECT 1 FROM public.topup_requests o
                WHERE o.id <> r.id
                  AND o.payment_method = r.payment_method
                  AND upper(btrim(o.transfer_reference)) = upper(btrim(r.transfer_reference))
                  AND o.status = 'approved') THEN
      RETURN jsonb_build_object('ok', false, 'code', 'DUPLICATE_TRANSFER_REFERENCE');
    END IF;
  END IF;

  -- Atomic credit: lock the wallet row, compute, write, ledger.$q$;
BEGIN
  v_def := pg_get_functiondef('public.approve_topup_request(uuid)'::regprocedure);
  IF position('DUPLICATE_TRANSFER_REFERENCE' in v_def) > 0 THEN
    RAISE NOTICE '783: approve_topup_request already refuses a duplicate reference';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a) <> 1 THEN
    RAISE EXCEPTION '783: approve_topup_request anchor not found exactly once (body drifted)';
  END IF;
  v_def := replace(v_def, v_a, v_r);
  EXECUTE v_def;
END
$approve$;

-- ─── the ledger rows carry the account ───────────────────────────────────
DO $ledger$
DECLARE
  v_def text;
  v_a1 constant text := $q$  INSERT INTO public.wallet_transactions
    (wallet_id, type, amount, reference_type, reference_id, description, balance_after)
  VALUES
    (v_wallet_id, 'credit', r.amount, 'topup', r.id,
     'Wallet top-up approved (request ' || r.id::text || ')', v_after);$q$;
  v_r1 constant text := $q$  INSERT INTO public.wallet_transactions
    (wallet_id, user_id, type, amount, reference_type, reference_id, description, balance_after)
  VALUES
    (v_wallet_id, r.account_id, 'credit', r.amount, 'topup', r.id,
     'Wallet top-up approved (request ' || r.id::text || ')', v_after);$q$;
  v_a2 constant text := $q$  insert into public.wallet_transactions (wallet_id, type, amount, reference_type, reference_id, description, balance_after)
  values (v_wallet_id, 'credit', p_amount, p_reference_type, p_reference_id, p_description, v_after);$q$;
  v_r2 constant text := $q$  insert into public.wallet_transactions (wallet_id, user_id, type, amount, reference_type, reference_id, description, balance_after)
  values (v_wallet_id, p_user_id, 'credit', p_amount, p_reference_type, p_reference_id, p_description, v_after);$q$;
BEGIN
  v_def := pg_get_functiondef('public.approve_topup_request(uuid)'::regprocedure);
  IF position('(wallet_id, user_id, type' in v_def) = 0 THEN
    IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1 THEN
      RAISE EXCEPTION '783: approve_topup_request ledger anchor not found exactly once';
    END IF;
    EXECUTE replace(v_def, v_a1, v_r1);
  END IF;

  v_def := pg_get_functiondef('public._wallet_credit(uuid,numeric,text,text,uuid)'::regprocedure);
  IF position('(wallet_id, user_id, type' in v_def) = 0 THEN
    IF (length(v_def) - length(replace(v_def, v_a2, ''))) / length(v_a2) <> 1 THEN
      RAISE EXCEPTION '783: _wallet_credit ledger anchor not found exactly once';
    END IF;
    EXECUTE replace(v_def, v_a2, v_r2);
  END IF;
END
$ledger$;

-- ─── postchecks ──────────────────────────────────────────────────────────
DO $post$
BEGIN
  IF to_regclass('public.topup_requests_pending_reference_uidx') IS NULL THEN
    RAISE EXCEPTION '783 postcheck: the pending-reference unique index is missing';
  END IF;
  IF position('DUPLICATE_TRANSFER_REFERENCE' in
              pg_get_functiondef('public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '783 postcheck: create_topup_request still accepts a duplicate reference';
  END IF;
  IF position('DUPLICATE_TRANSFER_REFERENCE' in
              pg_get_functiondef('public.approve_topup_request(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '783 postcheck: approve_topup_request still credits a duplicate reference';
  END IF;
  IF position('(wallet_id, user_id, type' in
              pg_get_functiondef('public.approve_topup_request(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '783 postcheck: the approved top-up ledger row still has no user_id';
  END IF;
  IF position('(wallet_id, user_id, type' in
              pg_get_functiondef('public._wallet_credit(uuid,numeric,text,text,uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '783 postcheck: _wallet_credit still writes a ledger row with no user_id';
  END IF;
END
$post$;

-- ─── the wallet debit reports a code instead of raising ──────────────────
-- A wallet checkout short by one pound reached the app as SQLSTATE P0001 with
-- the message INSUFFICIENT_WALLET_BALANCE (623 raises it when wallet_pay says
-- no), so the client had to catch an error for a case every other wallet
-- function answers with {ok:false, code}. create_order keeps its atomicity: the
-- body becomes _create_order_impl and the RPC is a wrapper whose exception
-- handler rolls the whole order back - no order row, no stock decrement, no
-- coupon redemption, no platform-credit spend - and returns the code. Every
-- other error is re-raised unchanged, so callers that expect a raise still get
-- one.
DO $ord$
BEGIN
  IF to_regprocedure('public._create_order_impl(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)') IS NOT NULL THEN
    RAISE NOTICE '783: create_order is already split from its implementation';
    RETURN;
  END IF;
  IF to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)') IS NULL THEN
    RAISE EXCEPTION '783: the 10-argument create_order is missing (apply 673 first)';
  END IF;
  ALTER FUNCTION public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)
    RENAME TO _create_order_impl;
  -- The rename carries the old grants: the implementation must not be callable
  -- from the API, or the wrapper could be bypassed.
  REVOKE ALL ON FUNCTION public._create_order_impl(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)
    FROM PUBLIC, anon, authenticated;
END
$ord$;

CREATE OR REPLACE FUNCTION public.create_order(
  p_merchant_id uuid, p_items jsonb, p_delivery_address text DEFAULT NULL::text,
  p_delivery_latitude numeric DEFAULT NULL::numeric, p_delivery_longitude numeric DEFAULT NULL::numeric,
  p_payment_method text DEFAULT 'cash'::text, p_coupon_code text DEFAULT NULL::text,
  p_special_instructions text DEFAULT NULL::text, p_idempotency_key text DEFAULT NULL::text,
  p_checkout_group_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  RETURN public._create_order_impl(p_merchant_id, p_items, p_delivery_address, p_delivery_latitude,
                                   p_delivery_longitude, p_payment_method, p_coupon_code,
                                   p_special_instructions, p_idempotency_key, p_checkout_group_id);
EXCEPTION
  WHEN raise_exception THEN
    -- The handler's subtransaction covers the whole block, so everything the
    -- implementation wrote is rolled back before this returns.
    IF SQLERRM = 'INSUFFICIENT_WALLET_BALANCE' THEN
      RETURN jsonb_build_object('ok', false, 'code', 'INSUFFICIENT_WALLET_BALANCE');
    END IF;
    RAISE;
END;
$function$;
REVOKE ALL ON FUNCTION public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid) TO authenticated;

DO $post_order$
BEGIN
  IF to_regprocedure('public._create_order_impl(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)') IS NULL THEN
    RAISE EXCEPTION '783 postcheck: _create_order_impl is missing';
  END IF;
  IF has_function_privilege('authenticated',
       'public._create_order_impl(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION '783 postcheck: the API can call _create_order_impl and bypass the wrapper';
  END IF;
  IF position('INSUFFICIENT_WALLET_BALANCE' in
              pg_get_functiondef('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '783 postcheck: create_order does not return the short-balance code';
  END IF;
END
$post_order$;
