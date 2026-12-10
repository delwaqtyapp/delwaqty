-- 1003: paying a customer in cash is a record, not a note.
--
-- WHY. Two flows tell an admin to pay a customer in cash and then close the row
-- without saying that money moved:
--   * a refund obligation (refund_requests): SETTLE_IN_CASH says pay cash and
--     reject; a rejection erases the obligation from every list and records
--     nothing about the payment.
--   * a customer top-up request (topup_requests): 988's hint says pay in cash and
--     reject; the only trace is a free-text rejection_reason.
-- A free-text note is not a record of money. Nothing says how much was paid, when,
-- by whom, or against which receipt, so the cutover gate can pass with customers
-- already paid and nothing saying so. That is the same class of hole as a
-- cancelled order marked refunded with nothing owed written down.
--
-- WHAT THIS ADDS. A settled-in-cash status on both tables, the columns that make
-- it a record, and one admin RPC per table that performs the transition and writes
-- an audit row.
--
-- IT IS ALSO WHERE THE ORDER FINALLY SAYS 'refunded'. A cancelled paid order keeps
-- payment_status 'paid' while the money is only owed (978) or has left the
-- merchant's insurance balance (977). The cash handover is the moment it went back
-- to the customer, so this RPC flips the order then.
--
-- THE LIVE-PER-ORDER INDEX STAYS CORRECT. refund_requests_one_live_per_order is
-- partial on status IN ('pending','approved'). A settled row leaves that set, so
-- the order is free for a new obligation and no two live rows can exist. Do not
-- "fix" the index to include settled_cash: that would block a second, genuinely
-- new obligation for the same order.
--
-- IDEMPOTENT BY STATUS, NOT BY AMOUNT. A second settle of the same request is
-- refused by name (ALREADY_SETTLED_IN_CASH) before any amount is compared, because
-- the amount is not what stops a double payment - the status is. Amount comparison
-- would refuse a corrected amount on a request that was never settled.
--
-- NUMBER. 1003, allocated by the DB keeper. It applies after 989
-- (pos_stock_drop_product_inventory) and 998, and it names no table that series
-- touches: only refund_requests, topup_requests and activity_logs. It does not
-- reference product_inventory or any stock writer, so the drop in 989 cannot
-- break it.
--
-- DEPENDS ON: 457 (refund_requests), 000 baseline (topup_requests, activity_logs).
--   It reads refund_requests.status and .amount only, so it does not require 978;
--   when 978 is present the obligation rows it settles carry obligation_kind, and
--   this migration neither reads nor writes that column.
-- ROLLBACK: supabase/rollback/1003_cash_settlement_rollback.sql drops the two RPCs
--   and the columns it adds and restores both status CHECKs. It refuses to run
--   while a settled row exists, because dropping the columns would erase the only
--   record that money was handed over.
--
-- NEVER EXECUTED: 1003_cash_settlement_test.sql has not run anywhere. There is no
-- PostgreSQL server on the machine it was written on, only the client; it is
-- checked by parsing and by the repo's linters. CI is its first run.

-- ─────────── refund_requests: settled in cash is a state with a record ──────
ALTER TABLE public.refund_requests ADD COLUMN IF NOT EXISTS settled_in_cash_at timestamptz;
ALTER TABLE public.refund_requests ADD COLUMN IF NOT EXISTS settled_in_cash_by uuid;
ALTER TABLE public.refund_requests ADD COLUMN IF NOT EXISTS cash_reference text;

ALTER TABLE public.refund_requests DROP CONSTRAINT IF EXISTS refund_requests_status_check;
ALTER TABLE public.refund_requests ADD CONSTRAINT refund_requests_status_check
  CHECK (status IN ('pending','approved','rejected','settled_cash'));

DO $rq_chk$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint c JOIN pg_class r ON r.oid = c.conrelid
                  WHERE r.relname = 'refund_requests'
                    AND c.conname = 'refund_requests_cash_settled_chk') THEN
    ALTER TABLE public.refund_requests
      ADD CONSTRAINT refund_requests_cash_settled_chk
      CHECK (status <> 'settled_cash'
             OR (cash_reference IS NOT NULL AND settled_in_cash_at IS NOT NULL));
  END IF;
END
$rq_chk$;

COMMENT ON COLUMN public.refund_requests.cash_reference IS
  '1003: the receipt or handover reference for a refund paid in cash. Required when status = settled_cash, because a cash payment with no reference is a claim, not a record.';
COMMENT ON COLUMN public.refund_requests.settled_in_cash_at IS
  '1003: when the cash was handed over. Set with cash_reference and settled_in_cash_by in one statement.';

-- ─────────── topup_requests: the same, for a customer top-up paid back ──────
ALTER TABLE public.topup_requests ADD COLUMN IF NOT EXISTS settled_in_cash_at timestamptz;
ALTER TABLE public.topup_requests ADD COLUMN IF NOT EXISTS settled_in_cash_by uuid;
ALTER TABLE public.topup_requests ADD COLUMN IF NOT EXISTS cash_reference text;
ALTER TABLE public.topup_requests ADD COLUMN IF NOT EXISTS settlement_note text;

ALTER TABLE public.topup_requests DROP CONSTRAINT IF EXISTS topup_requests_status_check;
ALTER TABLE public.topup_requests ADD CONSTRAINT topup_requests_status_check
  CHECK (status = ANY (ARRAY['pending','under_review','approved','rejected','cancelled','settled_cash']));

DO $tq_chk$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint c JOIN pg_class r ON r.oid = c.conrelid
                  WHERE r.relname = 'topup_requests'
                    AND c.conname = 'topup_requests_cash_settled_chk') THEN
    ALTER TABLE public.topup_requests
      ADD CONSTRAINT topup_requests_cash_settled_chk
      CHECK (status <> 'settled_cash'
             OR (cash_reference IS NOT NULL AND settled_in_cash_at IS NOT NULL));
  END IF;
END
$tq_chk$;

-- ─────────── the refund door ───────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_settle_refund_in_cash(
  p_request_id uuid, p_reference text, p_amount numeric DEFAULT NULL, p_note text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp' AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_req public.refund_requests%ROWTYPE;
  v_amount numeric;
  v_ref text := btrim(COALESCE(p_reference, ''));
BEGIN
  IF v_uid IS NULL OR NOT public.has_financial_permission(v_uid, 'review_refund')
     OR NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- A cash payment with no reference is a claim, not a record.
  IF char_length(v_ref) < 3 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REFERENCE_REQUIRED');
  END IF;
  IF p_note IS NOT NULL AND char_length(p_note) > 500 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOTE_TOO_LONG');
  END IF;
  SELECT * INTO v_req FROM public.refund_requests WHERE id = p_request_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  -- the status is what stops a second payment, not the amount
  IF v_req.status = 'settled_cash' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_SETTLED_IN_CASH',
      'cash_reference', v_req.cash_reference,
      'settled_at', v_req.settled_in_cash_at);
  END IF;
  IF v_req.status = 'rejected' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_REJECTED');
  END IF;
  v_amount := COALESCE(p_amount, v_req.amount);
  IF v_amount IS NULL OR v_amount <= 0 OR v_amount > v_req.amount THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT',
      'amount', v_amount, 'owed', v_req.amount);
  END IF;
  UPDATE public.refund_requests
     SET status = 'settled_cash',
         approved_amount = v_amount,
         settled_in_cash_at = now(),
         settled_in_cash_by = v_uid,
         cash_reference = v_ref,
         review_note = left(COALESCE(p_note, 'Paid in cash'), 500),
         reviewed_by = COALESCE(reviewed_by, v_uid),
         reviewed_at = COALESCE(reviewed_at, now())
   WHERE id = p_request_id;
  -- 1003: the handover is the moment the customer's money went back, so the order
  -- says 'refunded' now - not when the obligation was filed, and not when the
  -- payout left the merchant's insurance balance.
  UPDATE public.orders
     SET payment_status = 'refunded', updated_at = now()
   WHERE id = v_req.order_id AND payment_status = 'paid';

  INSERT INTO public.activity_logs (user_id, action, resource, resource_id, details)
  VALUES (v_uid::text, 'REFUND_SETTLED_IN_CASH', 'refund_requests', p_request_id::text,
          jsonb_build_object('order_id', v_req.order_id, 'user_id', v_req.user_id,
                             'amount', v_amount, 'owed', v_req.amount,
                             'cash_reference', v_ref));
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'amount', v_amount,
                            'owed', v_req.amount, 'cash_reference', v_ref);
END
$function$;

-- ─────────── the top-up door ───────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_settle_topup_in_cash(
  p_request_id uuid, p_reference text, p_amount numeric DEFAULT NULL, p_note text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp' AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_req public.topup_requests%ROWTYPE;
  v_amount numeric;
  v_ref text := btrim(COALESCE(p_reference, ''));
BEGIN
  IF v_uid IS NULL OR NOT public.has_financial_permission(v_uid, 'review_refund')
     OR NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF char_length(v_ref) < 3 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REFERENCE_REQUIRED');
  END IF;
  IF p_note IS NOT NULL AND char_length(p_note) > 500 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOTE_TOO_LONG');
  END IF;
  SELECT * INTO v_req FROM public.topup_requests WHERE id = p_request_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF v_req.status = 'settled_cash' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_SETTLED_IN_CASH',
      'cash_reference', v_req.cash_reference,
      'settled_at', v_req.settled_in_cash_at);
  END IF;
  IF v_req.status = 'cancelled' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_CANCELLED');
  END IF;
  IF v_req.status = 'rejected' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_REJECTED');
  END IF;
  v_amount := COALESCE(p_amount, v_req.amount);
  IF v_amount IS NULL OR v_amount <= 0 OR v_amount > v_req.amount THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT',
      'amount', v_amount, 'requested', v_req.amount);
  END IF;
  UPDATE public.topup_requests
     SET status = 'settled_cash',
         settled_in_cash_at = now(),
         settled_in_cash_by = v_uid,
         cash_reference = v_ref,
         settlement_note = left(COALESCE(p_note, 'Paid in cash'), 500),
         reviewed_by = COALESCE(reviewed_by, v_uid),
         reviewed_at = COALESCE(reviewed_at, now())
   WHERE id = p_request_id;
  INSERT INTO public.activity_logs (user_id, action, resource, resource_id, details)
  VALUES (v_uid::text, 'TOPUP_SETTLED_IN_CASH', 'topup_requests', p_request_id::text,
          jsonb_build_object('account_id', v_req.account_id, 'amount', v_amount,
                             'requested', v_req.amount, 'cash_reference', v_ref));
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'amount', v_amount,
                            'requested', v_req.amount, 'cash_reference', v_ref);
END
$function$;

REVOKE ALL ON FUNCTION public.admin_settle_refund_in_cash(uuid, text, numeric, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_settle_topup_in_cash(uuid, text, numeric, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_settle_refund_in_cash(uuid, text, numeric, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_settle_topup_in_cash(uuid, text, numeric, text) TO authenticated, service_role;

-- ─────────── postcheck ─────────────────────────────────────────────────────
DO $post$
BEGIN
  IF to_regprocedure('public.admin_settle_refund_in_cash(uuid,text,numeric,text)') IS NULL
     OR to_regprocedure('public.admin_settle_topup_in_cash(uuid,text,numeric,text)') IS NULL THEN
    RAISE EXCEPTION '1003 postcheck: one of the cash settlement RPCs is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'refund_requests'
                    AND column_name = 'cash_reference')
     OR NOT EXISTS (SELECT 1 FROM information_schema.columns
                     WHERE table_schema = 'public' AND table_name = 'topup_requests'
                       AND column_name = 'cash_reference') THEN
    RAISE EXCEPTION '1003 postcheck: a cash_reference column was not added';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint c JOIN pg_class r ON r.oid = c.conrelid
                  WHERE r.relname = 'refund_requests'
                    AND c.conname = 'refund_requests_cash_settled_chk')
     OR NOT EXISTS (SELECT 1 FROM pg_constraint c JOIN pg_class r ON r.oid = c.conrelid
                     WHERE r.relname = 'topup_requests'
                       AND c.conname = 'topup_requests_cash_settled_chk') THEN
    RAISE EXCEPTION '1003 postcheck: a settled-in-cash CHECK is missing';
  END IF;
END
$post$;
