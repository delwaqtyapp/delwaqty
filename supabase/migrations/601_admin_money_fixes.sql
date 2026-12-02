-- 601: admin money fixes (H1, H2, H3, H4, H7, M1, M3) — owner-authorized fix work.
--
-- Source: Delwaqty admin-app money sweep at HEAD f4a54a97 (2026-12-01).
-- Base: this migration applies on top of 594. Renumbered to 601 before
-- the PR (its original number was claimed upstream, 600 by an in-flight
-- branch); the pre-image guards below pin the bodies as they were at
-- f4a54a97 either way.
--
-- H1  No coded withdrawal review path; a rejected withdrawal never reversed
--     its hold. Adds admin_review_withdrawal (approve/reject with a
--     compensating ledger row + balance recompute on reject) and
--     admin_mark_withdrawal_paid (approved -> paid). Both are gated like
--     admin_review_payout (country admin + FINANCIAL_SETTLEMENT_APPROVE)
--     and block self-review.
-- H2  Active platform receiving-account details readable by ANY authenticated
--     user. Drops the broad receiving_accounts_select_active policy and
--     gates get_active_receiving_accounts: full rows only to
--     manage_receiving_accounts holders and to merchants (they pay the
--     platform through these accounts); everyone else gets method /
--     display_name only. Customer top-ups are unaffected: they use
--     resolve_topup_receivers, not this RPC.
-- H3  approve_wallet_funding_request had no self-approval check AND never
--     worked at all: its ledger INSERT named created_by, a column
--     wallet_transactions never had, and its status UPDATE named
--     approved_by / approved_at, columns wallet_funding_requests never
--     had, so every approval raised 42703 and rolled back. Fixed to the
--     real columns (processed_by / processed_at), plus the self-approval
--     block, an amount re-check after the lock, and RETURNING for the
--     ledger id. (No Flutter code calls this RPC; the admin top-up flow
--     uses approve_topup_request.)
-- H4  wallet_refund was fail-open (anon skipped its caller check) and
--     _wallet_credit had no caller check at all; grants were the only
--     defense. wallet_refund is DROPPED (no live caller in the repo or the
--     apps; 218 had already revoked it from API roles). _wallet_credit is
--     now internal-only behind a transaction-local flag set by its three
--     trusted callers (cancel / refund review / delay apology, redefined
--     here with one added line each, 410 pattern), with a reference-based
--     dedupe check under the wallet lock and a partial unique index as
--     backstop. NOTE: a current_user gate would be a no-op here because
--     this function is SECURITY DEFINER (current_user is always the owner).
--     _wallet_credit still does not write user_id (M4/M7): writing it
--     would make a cancel refund and a delay apology for the same order
--     collide on the 558 (user_id, type, reference_id) index, since both
--     write type 'credit' for the same reference_id. That needs the shared
--     index to change and is left for security review, not this migration.
-- H7  wallet_topup / wallet_pay wrote different ledger types per overload
--     for the same money movement ('topup' vs 'credit', 'payment' vs
--     'debit'), so the (user_id, type, reference_id) unique index never
--     caught a cross-overload double credit/debit. Both overloads now
--     write the canonical direction type ('credit' / 'debit'); the
--     in-function duplicate checks accept both the old and the new type so
--     retries of pre-601 rows still dedupe. Existing rows are untouched.
--     (A payment and its refund on one reference stay legal: they are
--     opposite directions, hence different types.)
-- M1  admin_review_payout had no self-approval check. Added, mirroring
--     admin_review_refund. Rejecting now also requires a reason
--     server-side (the admin UI already required one).
-- M3  Payouts had no 'paid' state and no reversal path: the ledger debit
--     was inserted at approve time, before any bank transfer. Adds the
--     'paid' and 'reversed' statuses, admin_mark_payout_paid
--     (approved -> paid, no ledger change) and admin_reverse_payout
--     (approved/paid -> reversed, compensating 'credit' row; see the
--     function comment for why the row is 'credit' and not 'reversal').
--
-- Pre-deploy data checks (enforced by the DO blocks below; the apply
-- aborts instead of partially applying):
--   * no duplicate (wallet_id, type, reference_type, reference_id) rows
--     for the new _wallet_credit backstop index;
--   * withdrawal_requests / merchant_payout_requests pre-images as pinned.
-- Rollback: rollback/601_admin_money_fixes_rollback.sql
-- Tests: supabase/tests/601_admin_money_fixes_test.sql (add to the pgTAP
-- list in .github/workflows/ci.yml).

BEGIN;

-- Pre-image guards: every redefined function must still be the body this
-- migration was written against. A drift aborts the apply loudly instead
-- of silently redefining a different function.
DO $a0$
BEGIN
  IF (SELECT md5(prosrc) FROM pg_proc
       WHERE oid = 'public.admin_review_payout(uuid,boolean,text)'::regprocedure)
     <> '3aabc54f048ea9cd8350080dd017974f' THEN
    RAISE EXCEPTION '601 aborted: admin_review_payout pre-image md5 mismatch - re-pin from prod';
  END IF;
  IF (SELECT md5(prosrc) FROM pg_proc
       WHERE oid = 'public.admin_list_payout_requests(text,integer)'::regprocedure)
     <> '0534a6d781146776d0f019d58446165d' THEN
    RAISE EXCEPTION '601 aborted: admin_list_payout_requests pre-image md5 mismatch - re-pin from prod';
  END IF;
  IF (SELECT md5(prosrc) FROM pg_proc
       WHERE oid = 'public.wallet_refund(uuid,numeric,text,text,uuid)'::regprocedure)
     <> '0921c41f21599498f30036367ea2a573' THEN
    RAISE EXCEPTION '601 aborted: wallet_refund pre-image md5 mismatch - re-pin from prod';
  END IF;
  IF (SELECT md5(prosrc) FROM pg_proc
       WHERE oid = 'public._wallet_credit(uuid,numeric,text,text,uuid)'::regprocedure)
     <> 'bfbb0970ee0f44d0de230a235b7b1007' THEN
    RAISE EXCEPTION '601 aborted: _wallet_credit pre-image md5 mismatch - re-pin from prod';
  END IF;
  IF (SELECT md5(prosrc) FROM pg_proc
       WHERE oid = 'public.get_active_receiving_accounts()'::regprocedure)
     <> '9be976b2eaad8a78e7a9dfe02a8989a2' THEN
    RAISE EXCEPTION '601 aborted: get_active_receiving_accounts pre-image md5 mismatch - re-pin from prod';
  END IF;
  IF (SELECT md5(prosrc) FROM pg_proc
       WHERE oid = 'public.approve_wallet_funding_request(uuid)'::regprocedure)
     <> 'c8fe145e11b1c4ae2c917b1654dccd34' THEN
    RAISE EXCEPTION '601 aborted: approve_wallet_funding_request pre-image md5 mismatch - re-pin from prod';
  END IF;
  IF (SELECT md5(prosrc) FROM pg_proc
       WHERE oid = 'public.wallet_topup(numeric,text,text,text)'::regprocedure)
     <> 'b92629c9cd32d880dc1635fc65a27b6a' THEN
    RAISE EXCEPTION '601 aborted: wallet_topup(numeric,...) pre-image md5 mismatch - re-pin from prod';
  END IF;
  IF (SELECT md5(prosrc) FROM pg_proc
       WHERE oid = 'public.wallet_topup(uuid,numeric,text,text,uuid)'::regprocedure)
     <> 'fe0a64896a207517d01f062196efd431' THEN
    RAISE EXCEPTION '601 aborted: wallet_topup(uuid,...) pre-image md5 mismatch - re-pin from prod';
  END IF;
  IF (SELECT md5(prosrc) FROM pg_proc
       WHERE oid = 'public.wallet_pay(numeric,text,text,text)'::regprocedure)
     <> 'a0211931648ff7d2b7c0d59b9a739a13' THEN
    RAISE EXCEPTION '601 aborted: wallet_pay(numeric,...) pre-image md5 mismatch - re-pin from prod';
  END IF;
  IF (SELECT md5(prosrc) FROM pg_proc
       WHERE oid = 'public.wallet_pay(uuid,numeric,text,text,uuid)'::regprocedure)
     <> '8097b3c87024846dc8f1a81a1229f33a' THEN
    RAISE EXCEPTION '601 aborted: wallet_pay(uuid,...) pre-image md5 mismatch - re-pin from prod';
  END IF;
  IF (SELECT md5(prosrc) FROM pg_proc
       WHERE oid = 'public._driver_delay_redispatch(uuid,text,text)'::regprocedure)
     <> '8291c0ada175c0a33bc3a509223a6bc0' THEN
    RAISE EXCEPTION '601 aborted: _driver_delay_redispatch pre-image md5 mismatch - re-pin from prod';
  END IF;
  IF (SELECT md5(prosrc) FROM pg_proc
       WHERE oid = 'public._finalize_order_cancel(uuid,text,text,boolean,boolean,boolean,text)'::regprocedure)
     <> '3e9d11eea75c0a57201ec6fb222b4f4e' THEN
    RAISE EXCEPTION '601 aborted: _finalize_order_cancel pre-image md5 mismatch - re-pin from prod';
  END IF;
  IF (SELECT md5(prosrc) FROM pg_proc
       WHERE oid = 'public.admin_review_refund(uuid,boolean,text,numeric)'::regprocedure)
     <> '895550bfb032ccb51bcd62099ebef4e5' THEN
    RAISE EXCEPTION '601 aborted: admin_review_refund pre-image md5 mismatch - re-pin from prod';
  END IF;
END
$a0$;

-- H4/M4 backstop index: refuse to apply over duplicate credit references.
DO $a1$
BEGIN
  IF EXISTS (SELECT 1 FROM public.wallet_transactions
              WHERE reference_id IS NOT NULL
              GROUP BY wallet_id, type, reference_type, reference_id
              HAVING count(*) > 1) THEN
    RAISE EXCEPTION '601 aborted: duplicate (wallet_id, type, reference_type, reference_id) rows exist in wallet_transactions - clean up before applying';
  END IF;
END
$a1$;

CREATE UNIQUE INDEX IF NOT EXISTS wallet_transactions_credit_ref_uniq
  ON public.wallet_transactions (wallet_id, type, reference_type, reference_id)
  WHERE reference_id IS NOT NULL;

-- H1: columns the withdrawal review needs (withdrawal_requests has only
-- processed_at today; the reviewer and the rejection reason had nowhere
-- to be recorded, and paid_by records who confirmed the bank transfer).
ALTER TABLE public.withdrawal_requests
  ADD COLUMN IF NOT EXISTS reviewed_by uuid,
  ADD COLUMN IF NOT EXISTS rejection_reason text,
  ADD COLUMN IF NOT EXISTS paid_by uuid;

-- M3: payout lifecycle columns + the 'paid' / 'reversed' statuses.
ALTER TABLE public.merchant_payout_requests
  ADD COLUMN IF NOT EXISTS paid_by uuid,
  ADD COLUMN IF NOT EXISTS paid_at timestamptz;
ALTER TABLE public.merchant_payout_requests
  DROP CONSTRAINT IF EXISTS merchant_payout_requests_status_check;
ALTER TABLE public.merchant_payout_requests
  ADD CONSTRAINT merchant_payout_requests_status_check
  CHECK (status = ANY (ARRAY['pending'::text, 'approved'::text, 'rejected'::text, 'paid'::text, 'reversed'::text]));

-- ============ H1: withdrawal review (new functions) ============

CREATE OR REPLACE FUNCTION public.admin_review_withdrawal(p_request_id uuid, p_approve boolean, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_req public.withdrawal_requests%ROWTYPE;
  v_driver_id uuid;
  v_driver public.drivers%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- 601 (H1): approving or rejecting a withdrawal moves driver money, so it
  -- needs the financial-settlement approve permission (has_permission lets
  -- the owner through; any other admin needs an explicit grant), exactly
  -- like admin_review_payout (557).
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF p_approve IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_DECISION');
  END IF;
  -- A rejection without a reason leaves the driver (and the audit row)
  -- with no explanation for why their held money was returned.
  IF NOT p_approve AND (p_reason IS NULL OR btrim(p_reason) = '') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOTE_REQUIRED');
  END IF;

  -- Lock order (423): drivers row FIRST, request row second, so a review
  -- and a concurrent new request serialize instead of deadlocking.
  SELECT r.driver_id INTO v_driver_id
    FROM public.withdrawal_requests r WHERE r.id = p_request_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  SELECT * INTO v_driver FROM public.drivers WHERE id = v_driver_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;

  SELECT * INTO v_req FROM public.withdrawal_requests
   WHERE id = p_request_id FOR UPDATE;
  IF NOT FOUND OR v_req.status <> 'pending' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  IF v_req.driver_id IS DISTINCT FROM v_driver_id THEN
    RETURN jsonb_build_object('ok', false, 'code', 'DRIVER_RETARGETED');
  END IF;
  -- 601 (H1): the driver must never review their own withdrawal, even when
  -- they also hold the settlement-approve permission.
  IF v_driver.user_id = auth.uid() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'SELF_REVIEW_NOT_ALLOWED');
  END IF;

  IF p_approve THEN
    UPDATE public.withdrawal_requests
       SET status = 'approved', processed_at = now(),
           reviewed_by = auth.uid(), rejection_reason = NULL
     WHERE id = p_request_id;
    PERFORM public.log_admin_action(
      'WITHDRAWAL_APPROVED', 'withdrawal_request', p_request_id::text, NULL,
      jsonb_build_object('amount', v_req.amount, 'driver_id', v_req.driver_id),
      p_reason, 'GLOBAL');
    INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
    VALUES (v_driver.user_id, 'Withdrawal approved',
      'Your withdrawal request was approved.', 'withdrawal',
      jsonb_build_object('withdrawal_request_id', p_request_id, 'amount', v_req.amount, 'status', 'approved'), true);
  ELSE
    -- 601 (H1): the request-time hold is reversed here. request_withdrawal
    -- (423) deducted the amount up front (negative driver_earnings row +
    -- drivers.earnings_balance); until this migration a rejection left the
    -- money deducted with no coded path to return it. The compensating
    -- row restores the ledger, and the cached balance is recomputed from
    -- the ledger (the same SUM definition 423 uses for its balance check).
    INSERT INTO public.driver_earnings (driver_id, type, amount, description)
    VALUES (v_req.driver_id, 'withdrawal', v_req.amount,
            'Withdrawal request rejected: hold released (' || p_request_id::text || ')');
    UPDATE public.drivers
       SET earnings_balance = (SELECT COALESCE(SUM(amount), 0)
                                 FROM public.driver_earnings
                                WHERE driver_id = v_req.driver_id)
     WHERE id = v_req.driver_id;
    UPDATE public.withdrawal_requests
       SET status = 'rejected', processed_at = now(),
           reviewed_by = auth.uid(), rejection_reason = btrim(p_reason)
     WHERE id = p_request_id;
    PERFORM public.log_admin_action(
      'WITHDRAWAL_REJECTED', 'withdrawal_request', p_request_id::text, NULL,
      jsonb_build_object('amount', v_req.amount, 'driver_id', v_req.driver_id),
      p_reason, 'GLOBAL');
    INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
    VALUES (v_driver.user_id, 'Withdrawal rejected',
      btrim(p_reason), 'withdrawal',
      jsonb_build_object('withdrawal_request_id', p_request_id, 'amount', v_req.amount, 'status', 'rejected'), true);
  END IF;
  RETURN jsonb_build_object('ok', true);
END;
$function$;

GRANT EXECUTE ON FUNCTION public.admin_review_withdrawal(uuid, boolean, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_review_withdrawal(uuid, boolean, text) TO postgres;
GRANT EXECUTE ON FUNCTION public.admin_review_withdrawal(uuid, boolean, text) TO service_role;
REVOKE ALL ON FUNCTION public.admin_review_withdrawal(uuid, boolean, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION public.admin_mark_withdrawal_paid(p_request_id uuid, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_req public.withdrawal_requests%ROWTYPE;
  v_driver_id uuid;
  v_driver public.drivers%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;

  SELECT r.driver_id INTO v_driver_id
    FROM public.withdrawal_requests r WHERE r.id = p_request_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  SELECT * INTO v_driver FROM public.drivers WHERE id = v_driver_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  SELECT * INTO v_req FROM public.withdrawal_requests
   WHERE id = p_request_id FOR UPDATE;
  IF NOT FOUND OR v_req.status <> 'approved' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  IF v_req.driver_id IS DISTINCT FROM v_driver_id THEN
    RETURN jsonb_build_object('ok', false, 'code', 'DRIVER_RETARGETED');
  END IF;

  -- The money was already deducted at request time (423) and the debit
  -- stands; marking paid only records that the bank transfer left the
  -- platform. No ledger row is written here.
  UPDATE public.withdrawal_requests
     SET status = 'paid', processed_at = now(), paid_by = auth.uid()
   WHERE id = p_request_id;
  PERFORM public.log_admin_action(
    'WITHDRAWAL_MARKED_PAID', 'withdrawal_request', p_request_id::text, NULL,
    jsonb_build_object('amount', v_req.amount, 'driver_id', v_req.driver_id, 'note', p_note),
    p_note, 'GLOBAL');
  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (v_driver.user_id, 'Withdrawal paid',
    'Your withdrawal was paid.', 'withdrawal',
    jsonb_build_object('withdrawal_request_id', p_request_id, 'amount', v_req.amount, 'status', 'paid'), true);
  RETURN jsonb_build_object('ok', true);
END;
$function$;

GRANT EXECUTE ON FUNCTION public.admin_mark_withdrawal_paid(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_mark_withdrawal_paid(uuid, text) TO postgres;
GRANT EXECUTE ON FUNCTION public.admin_mark_withdrawal_paid(uuid, text) TO service_role;
REVOKE ALL ON FUNCTION public.admin_mark_withdrawal_paid(uuid, text) FROM PUBLIC;

-- ============ H2: receiving accounts ============
-- Drop the broad SELECT policy: after this, a plain authenticated user
-- reads nothing from the table directly; the admin policy below still
-- covers manage_receiving_accounts holders, and the RPC (redefined
-- just below) is the only path to the identifiers for merchants.
DROP POLICY IF EXISTS receiving_accounts_select_active ON public.financial_receiving_accounts;

CREATE OR REPLACE FUNCTION public.get_active_receiving_accounts()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_result JSONB;
  v_full boolean;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  -- 601 (H2): full receiving-account details go only to the people who move
  -- platform money: holders of manage_receiving_accounts, and merchants
  -- (they pay the platform through these accounts, and the merchant app
  -- reads them via this RPC). Everyone else gets method/display_name only:
  -- enough to know a method exists, not enough to harvest payment
  -- identifiers. Direct table SELECT for plain authenticated users is
  -- removed with the policy below, so this RPC is the only path left to
  -- the identifiers. (Customer top-ups use resolve_topup_receivers, not
  -- this RPC, so masking here breaks no customer flow.)
  v_full := public.has_financial_permission(auth.uid(), 'manage_receiving_accounts')
         OR EXISTS (SELECT 1 FROM public.merchants WHERE owner_user_id = auth.uid());
  IF v_full THEN
    SELECT jsonb_agg(jsonb_build_object(
      'method', method,
      'display_name', display_name,
      'account_identifier', account_identifier,
      'instructions', instructions,
      'display_order', display_order
    ) ORDER BY display_order) INTO v_result
    FROM public.financial_receiving_accounts
    WHERE is_active = true;
  ELSE
    SELECT jsonb_agg(jsonb_build_object(
      'method', method,
      'display_name', display_name,
      'display_order', display_order
    ) ORDER BY display_order) INTO v_result
    FROM public.financial_receiving_accounts
    WHERE is_active = true;
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'accounts', COALESCE(v_result, '[]'::jsonb)
  );
END;
$function$;

-- ============ H3: approve_wallet_funding_request ============

CREATE OR REPLACE FUNCTION public.approve_wallet_funding_request(p_funding_request_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_request RECORD;
  v_wallet_id UUID;
  v_new_balance NUMERIC;
  v_approved_by UUID := auth.uid();
  v_txn_id UUID;
BEGIN
  PERFORM set_config('delwaqty.ledger_write', 'on', true);
  -- Authorization: only financial admins/Owner can approve
  IF NOT public.has_financial_permission(v_approved_by, 'approve_wallet_funding') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF p_funding_request_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_REQUEST_ID');
  END IF;
  IF v_approved_by IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_APPROVER');
  END IF;

  -- Lock the funding request row
  SELECT * INTO STRICT v_request
  FROM public.wallet_funding_requests
  WHERE id = p_funding_request_id
  FOR UPDATE;

  IF v_request.status <> 'pending' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATUS', 'current_status', v_request.status);
  END IF;
  -- 601 (H3): the requester must never approve their own funding request.
  -- (Siblings already block this: approve_topup_request returns
  -- SELF_APPROVAL, admin_review_refund returns SELF_REVIEW_NOT_ALLOWED.)
  IF v_request.user_id = v_approved_by THEN
    RETURN jsonb_build_object('ok', false, 'code', 'SELF_APPROVAL');
  END IF;
  -- 601: re-validate the amount after the lock; the creation-time check is
  -- not a substitute once the row can be edited by privileged SQL.
  IF v_request.amount IS NULL OR v_request.amount <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT');
  END IF;

  -- Ensure wallet exists
  v_wallet_id := public._ensure_wallet(v_request.user_id);

  -- Credit the wallet atomically
  UPDATE public.wallets
  SET balance = balance + v_request.amount,
      updated_at = now()
  WHERE id = v_wallet_id
  RETURNING balance INTO v_new_balance;

  -- Record the wallet transaction
  -- 601 (H3, was broken): the old INSERT named created_by, a column
  -- wallet_transactions never had, so every approval raised 42703 and the
  -- whole approval rolled back. Write user_id (so the owner can see their
  -- own credit through the wallet_transactions_select_own RLS policy and
  -- the 558/559 index covers the row) and balance_after instead, and
  -- capture the ledger id with RETURNING instead of re-querying for it.
  INSERT INTO public.wallet_transactions (
    wallet_id,
    user_id,
    type,
    amount,
    description,
    reference_type,
    reference_id,
    balance_after
  ) VALUES (
    v_wallet_id,
    v_request.user_id,
    'credit',
    v_request.amount,
    'Funding request approved: ' || v_request.reference,
    'funding_approval',
    v_request.id,
    v_new_balance
  ) RETURNING id INTO v_txn_id;

  -- Update funding request status
  UPDATE public.wallet_funding_requests
  SET status = 'approved',
      processed_by = v_approved_by,
      processed_at = now(),
      updated_at = now()
  WHERE id = p_funding_request_id;

  RETURN jsonb_build_object(
    'ok', true,
    'transaction_id', v_txn_id,
    'new_balance', v_new_balance,
    'amount', v_request.amount
  );
END;
$function$
;

-- ============ H4: drop wallet_refund, gate _wallet_credit ============
-- wallet_refund is deleted, not redefined: it had no live caller in the
-- repo or the apps, 218 had already revoked it from API roles, and its
-- fail-open caller check cannot be repaired into something trustworthy
-- (its only job was to forward to _wallet_credit). Refunds go through
-- admin_review_refund (457) instead.
DROP FUNCTION IF EXISTS public.wallet_refund(uuid, numeric, text, text, uuid);

CREATE OR REPLACE FUNCTION public._wallet_credit(p_user_id uuid, p_amount numeric, p_description text DEFAULT 'Credit'::text, p_reference_type text DEFAULT 'credit'::text, p_reference_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_wallet_id uuid;
  v_balance numeric;
  v_after numeric;
  v_tx_id uuid;
  v_existing_id uuid;
  v_existing_amount numeric;
begin
  PERFORM set_config('delwaqty.ledger_write', 'on', true);
  -- 601 (H4): _wallet_credit is internal-only. It runs only inside a trusted
  -- caller (cancel / refund review / delay apology) that sets the
  -- delwaqty.wallet_credit_internal flag for its own transaction. A direct
  -- RPC call cannot set that flag (PostgREST runs one statement per
  -- transaction), so a future grant regression can no longer mint money.
  -- NOTE: current_user cannot be used as the gate: this function is
  -- SECURITY DEFINER, so current_user is always the function owner.
  IF current_setting('delwaqty.wallet_credit_internal', true) IS DISTINCT FROM 'on' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN_INTERNAL_ONLY');
  END IF;
  if p_user_id is null then return jsonb_build_object('ok', false, 'code', 'INVALID_USER'); end if;
  if p_amount is null or p_amount <= 0 then return jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT'); end if;
  v_wallet_id := public._ensure_wallet(p_user_id);
  select balance into v_balance from public.wallets where id = v_wallet_id for update;
  v_balance := coalesce(v_balance, 0);
  -- 601 (H4/M4): the same (wallet, reference) must never credit twice. The
  -- reference_type is part of the key: a cancel refund ('refund') and a
  -- delay apology ('delay_apology') for the same order are different money
  -- and must both be able to credit. Checked under the wallet row lock,
  -- like 558/559 do; the partial unique index below is the DB backstop.
  IF p_reference_id IS NOT NULL THEN
    SELECT id, amount INTO v_existing_id, v_existing_amount
      FROM public.wallet_transactions
     WHERE wallet_id = v_wallet_id AND type = 'credit'
       AND reference_type IS NOT DISTINCT FROM p_reference_type
       AND reference_id = p_reference_id
     LIMIT 1;
    IF v_existing_id IS NOT NULL THEN
      IF v_existing_amount IS DISTINCT FROM p_amount THEN
        RETURN jsonb_build_object('ok', false, 'code', 'IDEMPOTENCY_CONFLICT');
      END IF;
      RETURN jsonb_build_object('ok', true, 'code', 'OK', 'duplicate', true,
        'wallet_id', v_wallet_id, 'new_balance', v_balance, 'transaction_id', v_existing_id);
    END IF;
  END IF;
  v_after := v_balance + p_amount;
  update public.wallets set balance = v_after, updated_at = now() where id = v_wallet_id;
  insert into public.wallet_transactions (wallet_id, type, amount, reference_type, reference_id, description, balance_after)
  values (v_wallet_id, 'credit', p_amount, p_reference_type, p_reference_id, p_description, v_after)
  returning id into v_tx_id;
  return jsonb_build_object('ok', true, 'code', 'OK', 'wallet_id', v_wallet_id, 'new_balance', v_after, 'transaction_id', v_tx_id);
end;
$function$
;

-- 601 (H4): the three trusted _wallet_credit callers set the internal
-- flag for their own transaction (one added line each, 410 pattern).
-- Bodies are otherwise byte-identical to the pinned pre-images.
CREATE OR REPLACE FUNCTION public._driver_delay_redispatch(p_ride_id uuid, p_reason text, p_reported_by text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_ride public.rides%rowtype;
  v_driver_id uuid;
  v_driver_uid uuid;
  v_count int;
  v_within boolean;
  v_cfg public.platform_settings%rowtype;
  v_allowance int;
  v_apology numeric;
  v_dispatch jsonb;
  v_offered boolean;
  v_customer uuid;
  v_merchant_uid uuid;
  v_short text;
  v_prior_apologies int;
  v_reason text;
begin
  select * into v_ride from public.rides where id = p_ride_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'code', 'RIDE_NOT_FOUND');
  end if;
  -- Goods already picked up: custody path (report_delivery_incident), not delay.
  if v_ride.status not in ('matched', 'arrived') then
    return jsonb_build_object('ok', false, 'code', 'INVALID_STATE', 'status', v_ride.status);
  end if;
  if v_ride.driver_id is null then
    return jsonb_build_object('ok', false, 'code', 'NO_DRIVER');
  end if;
  v_driver_id := v_ride.driver_id;
  select user_id into v_driver_uid from public.drivers where id = v_driver_id;
  v_reason := coalesce(nullif(trim(p_reason), ''), 'عطل فني');
  v_short := right(coalesce(v_ride.order_id::text, p_ride_id::text), 6);

  select * into v_cfg from public._settlement_settings();
  v_allowance := greatest(coalesce(v_cfg.driver_delay_monthly_allowance, 3), 0);
  -- 188: the compensation is a GIFT of 7% of the order value (owner spec
  -- 2026-11-21), platform-funded, replacing the flat-EGP credit; the old
  -- delay_apology_discount_egp setting is deprecated and ignored.
  v_apology := round(coalesce((select o.total_amount from public.orders o
                                where o.id = v_ride.order_id), 0)
                     * greatest(coalesce(v_cfg.delay_apology_percent, 7), 0) / 100.0, 2);

  -- Monthly allowance (calendar month, UTC).
  select count(*) + 1 into v_count
    from public.driver_delay_events
   where driver_id = v_driver_id
     and created_at >= date_trunc('month', now() at time zone 'Africa/Cairo') at time zone 'Africa/Cairo';
  v_within := v_count <= v_allowance;

  -- Release the driver and re-offer (mirrors the 146 driver-cancel redispatch).
  update public.ride_requests set status = 'cancelled', responded_at = now()
   where ride_id = p_ride_id and driver_id = v_driver_id and status = 'accepted';
  update public.ride_requests set status = 'expired', responded_at = now()
   where ride_id = p_ride_id and status = 'offered';
  update public.driver_locations set ride_id = null where ride_id = p_ride_id;
  update public.rides
     set status = 'searching', driver_id = null,
         cancellation_reason = 'driver_delay: ' || v_reason,
         cancelled_by = 'driver'
   where id = p_ride_id;
  insert into public.trip_events (ride_id, event_type, actor)
  values (p_ride_id, 'driver_delay_redispatch', 'driver');

  v_dispatch := public._dispatch_delivery_internal(p_ride_id, 25.0, 15);
  v_offered := coalesce((v_dispatch->>'success')::boolean, false);

  update public.orders
     set driver_id = null,
         dispatch_status = case when v_offered then 'OFFERED' else 'PENDING_DISPATCH' end,
         updated_at = now()
   where id = v_ride.order_id
     and status not in ('cancelled', 'delivered');

  -- One apology credit per order, even across repeated delay events.
  select count(*) into v_prior_apologies
    from public.driver_delay_events
   where order_id is not null
     and order_id = v_ride.order_id
     and apology_amount > 0;

  insert into public.driver_delay_events
    (ride_id, order_id, driver_id, reported_by, reason,
     within_allowance, monthly_count, apology_amount)
  values
    (p_ride_id, v_ride.order_id, v_driver_id, p_reported_by, v_reason,
     v_within, v_count,
     case when v_prior_apologies = 0 then v_apology else 0 end);

  -- Customer apology: wallet credit funded from the platform ops share of
  -- the order (see header) + Egyptian-Arabic apology naming the breakdown.
  if v_ride.order_id is not null and v_prior_apologies = 0 then
    select user_id into v_customer from public.orders where id = v_ride.order_id;
    if v_customer is not null then
      if v_apology > 0 then
        PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);
        perform public._wallet_credit(
          p_user_id := v_customer,
          p_amount := v_apology,
          p_description := 'Delay apology credit for order ' || v_ride.order_id::text,
          p_reference_type := 'delay_apology',
          p_reference_id := v_ride.order_id
        );
      end if;
      insert into public.notifications (user_id, title, body, type, data, send_push)
      values (v_customer,
              'نعتذر عن التأخير 🙏',
              'طلبك رقم ' || v_short || ' اتأخر بسبب عطل فني عند الكابتن السابق. المطعم ملوش أي ذنب، والموضوع مش مقصود مننا. كابتن تاني في الطريق لطلبك دلوقتي' ||
                case when v_apology > 0
                     then '، وأضفنا ' || trim(to_char(v_apology, 'FM999990.##')) || ' جنيه (٧٪ من قيمة طلبك) هدية مننا في محفظتك تقديرًا لصبرك وصبر المطعم 🎁'
                     else '.' end,
              'order',
              jsonb_build_object('order_id', v_ride.order_id, 'event', 'driver_delay_apology',
                                 'apology_amount', v_apology),
              true);
    end if;
  end if;

  -- The late driver is excused: no deduction either way. Beyond the monthly
  -- allowance the event is flagged for ops (no automatic penalty - owner to
  -- decide the consequence).
  if v_driver_uid is not null then
    insert into public.notifications (user_id, title, body, type, data, send_push)
    values (v_driver_uid,
            'تم إعفاؤك من الطلب',
            'سجلنا تأخيرك عن استلام الطلب رقم ' || v_short || ' (' || v_reason || '). تم إعفاؤك من الطلب بدون أي خصم' ||
              case when v_within
                   then ' - سماحية رقم ' || v_count || ' من ' || v_allowance || ' هذا الشهر.'
                   else '، لكن ده تأخيرك رقم ' || v_count || ' هذا الشهر وفوق السماحية (' || v_allowance || ')، وهيتراجع من فريق العمليات.' end,
            'order',
            jsonb_build_object('ride_id', p_ride_id, 'event', 'driver_delay_excused',
                               'within_allowance', v_within, 'monthly_count', v_count),
            true);
  end if;

  if not v_within then
    insert into public.complaints
      (order_id, ride_id, complainant_id, respondent_id, reporter_id,
       complaint_type, category, subject, description, status, priority)
    values
      (v_ride.order_id, p_ride_id, v_driver_uid, v_driver_uid, v_driver_uid,
       'driver', 'delay_allowance_exceeded',
       'تجاوز سماحية التأخير الشهرية',
       'الكابتن تجاوز سماحية التأخير الشهرية (' || v_count || ' من ' || v_allowance ||
         ') على الطلب رقم ' || v_short || '. السبب المسجل: ' || v_reason || '.',
       'pending', 'high');
  end if;

  -- Merchant heads-up: the order is moving to another captain.
  if v_ride.merchant_id is not null then
    select owner_user_id into v_merchant_uid from public.merchants where id = v_ride.merchant_id;
    if v_merchant_uid is not null then
      insert into public.notifications (user_id, title, body, type, data, send_push)
      values (v_merchant_uid,
              'إعادة توزيع الطلب على كابتن آخر',
              'الكابتن السابق اتأخر عن استلام الطلب رقم ' || v_short || ' (' || v_reason || ') وتم إعفاؤه. الطلب معروض دلوقتي على كباتن آخرين.',
              'order',
              jsonb_build_object('order_id', v_ride.order_id, 'event', 'driver_delay_redispatch'),
              true);
    end if;
  end if;

  return jsonb_build_object(
    'ok', true,
    'status', 'redispatching',
    'offered', v_offered,
    'within_allowance', v_within,
    'monthly_count', v_count,
    'apology_amount', case when v_prior_apologies = 0 then v_apology else 0 end);
end;
$function$
;

CREATE OR REPLACE FUNCTION public._finalize_order_cancel(p_order_id uuid, p_actor text, p_reason text, p_restock boolean DEFAULT true, p_refund boolean DEFAULT true, p_release_coupon boolean DEFAULT true, p_ride_cancelled_by text DEFAULT 'system'::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_order public.orders%rowtype;
begin
  select * into v_order from public.orders where id = p_order_id for update;
  if not found then
    raise exception 'ORDER_NOT_FOUND';
  end if;
  if v_order.status in ('delivered','cancelled') then
    return; -- already closed: nothing to finalize
  end if;

  if p_restock and v_order.stock_decremented then
    update public.products p
       set stock_quantity = p.stock_quantity + s.qty
      from (select oi.product_id, sum(oi.quantity) as qty
              from public.order_items oi
             where oi.order_id = p_order_id
             group by oi.product_id) s
     where p.id = s.product_id
       and p.stock_quantity is not null;
  end if;

  if p_release_coupon and v_order.coupon_id is not null then
    delete from public.coupon_redemptions
     where coupon_id = v_order.coupon_id
       and user_id = v_order.user_id;
    if found then
      update public.coupons
         set used_count = greatest(used_count - 1, 0)
       where id = v_order.coupon_id;
    end if;
  end if;

  -- 395: an order cancelled or rejected before delivery returns the
  -- platform credit it consumed, so the gift survives the failed order.
  -- The terminal-state early return above plus the order row lock make
  -- this fire once; the ledger partial-unique index backstops it.
  if coalesce(v_order.platform_credit_applied, 0) > 0 then
    perform public._platform_credit_restore(
      v_order.user_id, v_order.platform_credit_applied, p_order_id);
  end if;

  if p_refund and v_order.payment_status = 'paid' then
    PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);
    perform public._wallet_credit(
      p_user_id := v_order.user_id,
      p_amount := v_order.total_amount,
      p_description := 'Refund for cancelled order ' || p_order_id::text,
      p_reference_type := 'refund',
      p_reference_id := p_order_id
    );
  end if;

  update public.orders
     set status = 'cancelled',
         cancelled_reason = p_reason,
         cancelled_by = p_actor,
         cancelled_at = now(),
         payment_status = case when p_refund and payment_status = 'paid' then 'refunded' else payment_status end,
         stock_decremented = false,
         driver_id = null,
         updated_at = now()
   where id = p_order_id;

  -- 196: release the driver and close open offers on every ride of the order.
  update public.driver_locations
     set ride_id = null
   where ride_id in (select id from public.rides where order_id = p_order_id);
  update public.ride_requests
     set status = 'expired', responded_at = now()
   where ride_id in (select id from public.rides where order_id = p_order_id)
     and status = 'offered';
  update public.ride_requests
     set status = 'cancelled', responded_at = now()
   where ride_id in (select id from public.rides where order_id = p_order_id)
     and status = 'accepted';

  update public.rides
     set status = 'cancelled',
         cancelled_at = now(),
         cancelled_by = p_ride_cancelled_by,
         cancellation_reason = p_reason
   where order_id = p_order_id
     and status not in ('completed', 'cancelled');
end;
$function$
;

CREATE OR REPLACE FUNCTION public.admin_review_refund(
  p_request_id uuid, p_approve boolean, p_note text DEFAULT NULL, p_amount numeric DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_req public.refund_requests%rowtype;
  v_order public.orders%rowtype;
  v_amount numeric;
  v_credit jsonb;
BEGIN
  IF v_uid IS NULL OR NOT public.has_financial_permission(v_uid, 'review_refund') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF p_approve IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_REQUEST'); END IF;
  IF p_note IS NOT NULL AND char_length(p_note) > 500 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOTE_TOO_LONG');
  END IF;

  SELECT * INTO v_req FROM public.refund_requests WHERE id = p_request_id FOR UPDATE;
  IF v_req.id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF v_req.user_id = v_uid THEN RETURN jsonb_build_object('ok', false, 'code', 'SELF_REVIEW_NOT_ALLOWED'); END IF;
  IF v_req.status <> 'pending' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATUS', 'current_status', v_req.status);
  END IF;

  IF NOT p_approve THEN
    IF p_note IS NULL OR btrim(p_note) = '' THEN
      RETURN jsonb_build_object('ok', false, 'code', 'NOTE_REQUIRED');
    END IF;
    UPDATE public.refund_requests
       SET status = 'rejected', review_note = btrim(p_note), reviewed_by = v_uid, reviewed_at = now()
     WHERE id = p_request_id;
    PERFORM public.write_audit('REFUND_REJECTED', 'refund_requests', p_request_id::text,
      jsonb_build_object('order_id', v_req.order_id, 'note', btrim(p_note)));
    INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
    VALUES (v_req.user_id, 'تم رفض طلب الاسترداد', btrim(p_note), 'order',
            jsonb_build_object('order_id', v_req.order_id, 'refund_request_id', p_request_id, 'status', 'rejected'), true);
    RETURN jsonb_build_object('ok', true, 'code', 'OK', 'status', 'rejected');
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = v_req.order_id FOR UPDATE;
  IF v_order.id IS NULL OR v_order.payment_status <> 'paid' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_REFUNDABLE');
  END IF;
  v_amount := round(coalesce(p_amount, v_req.amount), 2);
  IF v_amount <= 0 OR v_amount > v_order.total_amount THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT', 'max', v_order.total_amount);
  END IF;

  PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);
  v_credit := public._wallet_credit(v_req.user_id, v_amount,
    'Refund for order ' || v_req.order_id::text, 'refund_request', p_request_id);
  IF coalesce((v_credit ->> 'ok')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION 'REFUND_CREDIT_FAILED: %', v_credit;
  END IF;

  UPDATE public.refund_requests
     SET status = 'approved', approved_amount = v_amount, review_note = nullif(btrim(p_note), ''),
         reviewed_by = v_uid, reviewed_at = now()
   WHERE id = p_request_id;
  IF v_amount = v_order.total_amount THEN
    UPDATE public.orders SET payment_status = 'refunded', updated_at = now() WHERE id = v_order.id;
  END IF;

  PERFORM public.write_audit('REFUND_APPROVED', 'refund_requests', p_request_id::text,
    jsonb_build_object('order_id', v_req.order_id, 'amount', v_amount, 'requested', v_req.amount));
  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (v_req.user_id, 'تم قبول طلب الاسترداد',
          'تمت إضافة ' || v_amount::text || ' ج.م إلى محفظتك.', 'order',
          jsonb_build_object('order_id', v_req.order_id, 'refund_request_id', p_request_id, 'status', 'approved'), true);
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'status', 'approved',
                            'amount', v_amount, 'new_balance', v_credit -> 'new_balance');
END $$;

-- ============ H7: wallet_topup / wallet_pay type normalization ============

CREATE OR REPLACE FUNCTION public.wallet_topup(p_amount numeric, p_method text DEFAULT 'manual'::text, p_reference text DEFAULT NULL::text, p_idempotency_key text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_wallet public.wallets%ROWTYPE;
  v_new_balance numeric;
  v_tx_id uuid;
  v_tx_amount numeric;
  v_ref uuid;
BEGIN
  PERFORM set_config('delwaqty.ledger_write', 'on', true);
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  IF p_amount IS NULL OR p_amount <= 0 THEN
    RAISE EXCEPTION 'Amount must be positive';
  END IF;

  -- 558: the idempotency key becomes a deterministic uuid, because
  -- wallet_transactions.reference_id is a uuid column (the old 'topup:'
  -- text value cannot be stored in it). No key means no idempotency, as before.
  IF p_idempotency_key IS NOT NULL THEN
    v_ref := md5('topup:' || v_uid::text || ':' || p_idempotency_key)::uuid;
  END IF;

  -- Make sure the wallet row exists, then take the row lock. The duplicate
  -- check below runs under this lock, so two retries of the same request
  -- are serialised: the second sees the first one's transaction.
  INSERT INTO public.wallets (user_id, balance, currency)
       VALUES (v_uid, 0, 'EGP')
  ON CONFLICT (user_id) DO NOTHING;

  SELECT * INTO v_wallet
    FROM public.wallets
   WHERE user_id = v_uid
   FOR UPDATE;

  IF v_ref IS NOT NULL THEN
    SELECT id, amount INTO v_tx_id, v_tx_amount
      FROM public.wallet_transactions
     WHERE user_id = v_uid AND type IN ('topup', 'credit') AND reference_id = v_ref
     LIMIT 1;
    IF v_tx_id IS NOT NULL THEN
      -- same key, different amount: a client bug or a reused key. Never
      -- answer ok for money that was not moved.
      IF v_tx_amount IS DISTINCT FROM p_amount THEN
        RETURN jsonb_build_object('ok', false, 'code', 'IDEMPOTENCY_CONFLICT');
      END IF;
      RETURN jsonb_build_object(
        'ok', true, 'duplicate', true, 'balance', v_wallet.balance,
        'transaction_id', v_tx_id
      );
    END IF;
  END IF;

  v_new_balance := COALESCE(v_wallet.balance, 0) + p_amount;

  UPDATE public.wallets
     SET balance = v_new_balance,
         updated_at = now()
   WHERE id = v_wallet.id;

  -- 601 (H7): the credit direction is 'credit' in every overload now, so
  -- the (user_id, type, reference_id) unique index covers a top-up no
  -- matter which overload wrote it. (The 4-arg overload used to write
  -- 'topup', the 5-arg 'credit', for the same money movement.)
  INSERT INTO public.wallet_transactions
    (wallet_id, user_id, type, amount, balance_after, description, reference_type, reference_id)
  VALUES
    (v_wallet.id, v_uid, 'credit', p_amount, v_new_balance,
     'Top up via ' || COALESCE(p_method, 'manual'), 'topup', v_ref)
  RETURNING id INTO v_tx_id;

  RETURN jsonb_build_object(
    'ok', true, 'balance', v_new_balance, 'transaction_id', v_tx_id
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.wallet_topup(p_user_id uuid, p_amount numeric, p_description text DEFAULT 'Top-up'::text, p_reference_type text DEFAULT 'topup'::text, p_reference_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$

DECLARE v_wallet_id uuid; v_balance numeric; v_after numeric; v_tx_id uuid; v_tx_amount numeric;
BEGIN
  PERFORM set_config('delwaqty.ledger_write', 'on', true);
  IF auth.uid() IS NULL OR p_user_id IS DISTINCT FROM auth.uid() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF p_user_id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_USER'); END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT'); END IF;
  v_wallet_id := public._ensure_wallet(p_user_id);
  SELECT balance INTO v_balance FROM public.wallets WHERE id = v_wallet_id FOR UPDATE;
  v_balance := COALESCE(v_balance, 0);
  -- 558: a retry with the same reference returns the first result, checked
  -- under the wallet row lock.
  IF p_reference_id IS NOT NULL THEN
    SELECT id, amount INTO v_tx_id, v_tx_amount FROM public.wallet_transactions
     WHERE user_id = p_user_id AND type IN ('topup', 'credit') AND reference_id = p_reference_id LIMIT 1;
    IF v_tx_id IS NOT NULL THEN
      IF v_tx_amount IS DISTINCT FROM p_amount THEN
        RETURN jsonb_build_object('ok', false, 'code', 'IDEMPOTENCY_CONFLICT');
      END IF;
      RETURN jsonb_build_object('ok', true, 'code', 'OK', 'duplicate', true, 'wallet_id', v_wallet_id, 'new_balance', v_balance, 'transaction_id', v_tx_id);
    END IF;
  END IF;
  v_after := v_balance + p_amount;
  UPDATE public.wallets SET balance = v_after, updated_at = now() WHERE id = v_wallet_id;
  INSERT INTO public.wallet_transactions (wallet_id, user_id, type, amount, reference_type, reference_id, description, balance_after) VALUES (v_wallet_id, p_user_id, 'credit', p_amount, p_reference_type, p_reference_id, p_description, v_after) RETURNING id INTO v_tx_id;
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'wallet_id', v_wallet_id, 'new_balance', v_after, 'transaction_id', v_tx_id);
END;
$function$;

CREATE OR REPLACE FUNCTION public.wallet_pay(p_amount numeric, p_description text DEFAULT NULL::text, p_reference_type text DEFAULT NULL::text, p_reference_id text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_wallet public.wallets%ROWTYPE;
  v_new_balance numeric;
  v_tx_id uuid;
  v_tx_amount numeric;
  v_ref uuid;
BEGIN
  PERFORM set_config('delwaqty.ledger_write', 'on', true);
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  IF p_amount IS NULL OR p_amount <= 0 THEN
    RAISE EXCEPTION 'Amount must be positive';
  END IF;

  v_ref := p_reference_id::uuid;

  SELECT * INTO v_wallet
    FROM public.wallets
   WHERE user_id = v_uid
   FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'No wallet';
  END IF;

  -- 559: a retry with the same reference returns the first result, checked
  -- under the wallet row lock and before the balance test (a retry of a paid
  -- request must not turn into INSUFFICIENT_BALANCE).
  IF v_ref IS NOT NULL THEN
    SELECT id, amount INTO v_tx_id, v_tx_amount FROM public.wallet_transactions
     WHERE user_id = v_uid AND type IN ('payment', 'debit') AND reference_id = v_ref LIMIT 1;
    IF v_tx_id IS NOT NULL THEN
      IF v_tx_amount IS DISTINCT FROM p_amount THEN
        RETURN jsonb_build_object('ok', false, 'code', 'IDEMPOTENCY_CONFLICT');
      END IF;
      RETURN jsonb_build_object(
        'ok', true, 'duplicate', true, 'balance', v_wallet.balance,
        'transaction_id', v_tx_id
      );
    END IF;
  END IF;

  IF COALESCE(v_wallet.balance, 0) < p_amount THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INSUFFICIENT_BALANCE');
  END IF;

  v_new_balance := v_wallet.balance - p_amount;

  UPDATE public.wallets
     SET balance = v_new_balance,
         updated_at = now()
   WHERE id = v_wallet.id;

  INSERT INTO public.wallet_transactions
    (wallet_id, user_id, type, amount, balance_after, description,
     reference_type, reference_id)
  VALUES
    -- 601 (H7): the debit direction is 'debit' in every overload now, so
    -- the (user_id, type, reference_id) unique index covers a payment no
    -- matter which overload wrote it. (The 4-arg overload used to write
    -- 'payment', the 5-arg 'debit', for the same money movement.)
    (v_wallet.id, v_uid, 'debit', p_amount, v_new_balance,
     COALESCE(p_description, 'Wallet payment'),
     p_reference_type, v_ref)
  RETURNING id INTO v_tx_id;

  RETURN jsonb_build_object(
    'ok', true, 'balance', v_new_balance, 'transaction_id', v_tx_id
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.wallet_pay(p_user_id uuid, p_amount numeric, p_description text DEFAULT 'Payment'::text, p_reference_type text DEFAULT 'payment'::text, p_reference_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$

DECLARE v_wallet_id uuid; v_balance numeric; v_after numeric; v_tx_id uuid; v_tx_amount numeric;
BEGIN
  PERFORM set_config('delwaqty.ledger_write', 'on', true);
  IF auth.uid() IS NULL OR p_user_id IS DISTINCT FROM auth.uid() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF p_user_id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_USER'); END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT'); END IF;
  v_wallet_id := public._ensure_wallet(p_user_id);
  SELECT balance INTO v_balance FROM public.wallets WHERE id = v_wallet_id FOR UPDATE;
  v_balance := COALESCE(v_balance, 0);
  -- 559: a retry with the same reference returns the first result, checked
  -- under the wallet row lock and before the balance test.
  IF p_reference_id IS NOT NULL THEN
    SELECT id, amount INTO v_tx_id, v_tx_amount FROM public.wallet_transactions
     WHERE user_id = p_user_id AND type IN ('payment', 'debit') AND reference_id = p_reference_id LIMIT 1;
    IF v_tx_id IS NOT NULL THEN
      IF v_tx_amount IS DISTINCT FROM p_amount THEN
        RETURN jsonb_build_object('ok', false, 'code', 'IDEMPOTENCY_CONFLICT');
      END IF;
      RETURN jsonb_build_object('ok', true, 'code', 'OK', 'duplicate', true, 'wallet_id', v_wallet_id, 'new_balance', v_balance, 'transaction_id', v_tx_id);
    END IF;
  END IF;
  IF v_balance < p_amount THEN RETURN jsonb_build_object('ok', false, 'code', 'INSUFFICIENT_BALANCE', 'current_balance', v_balance, 'required', p_amount); END IF;
  v_after := v_balance - p_amount;
  UPDATE public.wallets SET balance = v_after, updated_at = now() WHERE id = v_wallet_id;
  INSERT INTO public.wallet_transactions (wallet_id, user_id, type, amount, reference_type, reference_id, description, balance_after) VALUES (v_wallet_id, p_user_id, 'debit', p_amount, p_reference_type, p_reference_id, p_description, v_after) RETURNING id INTO v_tx_id;
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'wallet_id', v_wallet_id, 'new_balance', v_after, 'transaction_id', v_tx_id);
END;
$function$;

-- ============ M1: admin_review_payout self-approval block ============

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
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN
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
  -- 601 (M1): a merchant owner (or the requester) must never approve their
  -- own payout, even when they also hold FINANCIAL_SETTLEMENT_APPROVE.
  -- Refunds, top-ups and commission top-ups already block exactly this.
  IF v_merchant.owner_user_id = auth.uid() OR v_req.requested_by = auth.uid() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'SELF_REVIEW_NOT_ALLOWED');
  END IF;

  IF p_approve THEN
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
         reviewed_by = auth.uid(), reviewed_at = now(), rejection_reason = p_reason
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
    jsonb_build_object('amount', v_req.amount, 'reason', p_reason), p_reason, 'GLOBAL');
  RETURN jsonb_build_object('ok', true);
END;
$function$;

-- ============ M3: payout paid state + reversal ============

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
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN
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

  -- The ledger debit was already inserted at approve time (557); marking
  -- paid only records that the bank transfer left the platform.
  UPDATE public.merchant_payout_requests
     SET status = 'paid', reviewed_at = now(), paid_by = auth.uid(), paid_at = now()
   WHERE id = p_request_id;
  PERFORM public.log_admin_action(
    'PAYOUT_MARKED_PAID', 'merchant_payout_request', p_request_id::text, NULL,
    jsonb_build_object('amount', v_req.amount, 'merchant_id', v_req.merchant_id, 'note', p_note),
    p_note, 'GLOBAL');
  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (v_merchant.owner_user_id, 'Payout paid',
    'Your payout was paid.', 'payout',
    jsonb_build_object('payout_request_id', p_request_id, 'amount', v_req.amount, 'status', 'paid'), true);
  RETURN jsonb_build_object('ok', true);
END;
$function$;

GRANT EXECUTE ON FUNCTION public.admin_mark_payout_paid(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_mark_payout_paid(uuid, text) TO postgres;
GRANT EXECUTE ON FUNCTION public.admin_mark_payout_paid(uuid, text) TO service_role;
REVOKE ALL ON FUNCTION public.admin_mark_payout_paid(uuid, text) FROM PUBLIC;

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
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN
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
    p_reason, 'GLOBAL');
  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (v_merchant.owner_user_id, 'Payout reversed',
    btrim(p_reason), 'payout',
    jsonb_build_object('payout_request_id', p_request_id, 'amount', v_req.amount, 'status', 'reversed'), true);
  RETURN jsonb_build_object('ok', true);
END;
$function$;

GRANT EXECUTE ON FUNCTION public.admin_reverse_payout(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_reverse_payout(uuid, text) TO postgres;
GRANT EXECUTE ON FUNCTION public.admin_reverse_payout(uuid, text) TO service_role;
REVOKE ALL ON FUNCTION public.admin_reverse_payout(uuid, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION public.admin_list_payout_requests(
  p_status text DEFAULT 'pending', p_limit integer DEFAULT 50)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER STABLE SET search_path TO 'public', 'pg_temp' AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN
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
       ORDER BY r.created_at
       LIMIT least(greatest(coalesce(p_limit, 50), 1), 200)) x), '[]'::jsonb));
END $$;

-- Postchecks: the migration must leave the money surface in the intended
-- state, or the whole apply rolls back.
DO $zz$
BEGIN
  -- H4: wallet_refund is gone and _wallet_credit is not executable by API roles.
  IF EXISTS (SELECT 1 FROM pg_proc WHERE proname = 'wallet_refund' AND pronamespace = 'public'::regnamespace) THEN
    RAISE EXCEPTION '601: wallet_refund still exists';
  END IF;
  IF has_function_privilege('anon', 'public._wallet_credit(uuid,numeric,text,text,uuid)', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public._wallet_credit(uuid,numeric,text,text,uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION '601: _wallet_credit still executable by anon/authenticated';
  END IF;
  -- H4: the internal flag gate is in the body, and the three callers set it.
  IF position('delwaqty.wallet_credit_internal' in (SELECT prosrc FROM pg_proc WHERE oid = 'public._wallet_credit(uuid,numeric,text,text,uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '601: _wallet_credit has no internal flag gate';
  END IF;
  IF position('delwaqty.wallet_credit_internal' in (SELECT prosrc FROM pg_proc WHERE oid = 'public._driver_delay_redispatch(uuid,text,text)'::regprocedure)) = 0
     OR position('delwaqty.wallet_credit_internal' in (SELECT prosrc FROM pg_proc WHERE oid = 'public._finalize_order_cancel(uuid,text,text,boolean,boolean,boolean,text)'::regprocedure)) = 0
     OR position('delwaqty.wallet_credit_internal' in (SELECT prosrc FROM pg_proc WHERE oid = 'public.admin_review_refund(uuid,boolean,text,numeric)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '601: a trusted _wallet_credit caller does not set the internal flag';
  END IF;
  -- H2: the broad policy is gone; exactly the four 562 policies minus the
  -- dropped one remain (select_admin, insert, update, delete).
  IF EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'public' AND tablename = 'financial_receiving_accounts'
              AND policyname = 'receiving_accounts_select_active') THEN
    RAISE EXCEPTION '601: receiving_accounts_select_active still exists';
  END IF;
  IF (SELECT count(*) FROM pg_policies WHERE schemaname = 'public' AND tablename = 'financial_receiving_accounts') <> 4 THEN
    RAISE EXCEPTION '601: expected exactly 4 policies on financial_receiving_accounts';
  END IF;
  -- M3: the new statuses and functions exist.
  IF NOT EXISTS (SELECT 1 FROM pg_proc WHERE proname = 'admin_review_withdrawal' AND pronamespace = 'public'::regnamespace)
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE proname = 'admin_mark_withdrawal_paid' AND pronamespace = 'public'::regnamespace)
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE proname = 'admin_mark_payout_paid' AND pronamespace = 'public'::regnamespace)
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE proname = 'admin_reverse_payout' AND pronamespace = 'public'::regnamespace) THEN
    RAISE EXCEPTION '601: a new review function is missing';
  END IF;
  -- H4 backstop index exists.
  IF NOT EXISTS (SELECT 1 FROM pg_indexes WHERE schemaname = 'public' AND indexname = 'wallet_transactions_credit_ref_uniq') THEN
    RAISE EXCEPTION '601: wallet_transactions_credit_ref_uniq index missing';
  END IF;
END
$zz$;

COMMIT;

NOTIFY pgrst, 'reload schema';
