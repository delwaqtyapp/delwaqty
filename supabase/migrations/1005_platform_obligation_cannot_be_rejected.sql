-- 1005: a platform-filed refund obligation cannot be rejected, and withdrawing one
--       takes two people.
--
-- Gap (7 Dec review, on #999's admin surface). 977 and 978 file a pending
-- refund_requests row when the platform owes a customer money: a cancelled paid
-- order whose refund credit was refused, or an insurance payout that covered only
-- part of what is owed. Those rows land in the same admin queue as a customer's own
-- request, with the same two buttons.
--
-- Approve is harmless: 978 leaves the row pending and names SETTLE_IN_CASH, because
-- the wallet that would have paid it is retired. Reject is not. It sets
-- status = 'rejected', which takes the row out of refund_requests_one_live_per_order
-- and out of the set a cash handover can close, and it notifies the customer that
-- his refund request was rejected - for a request he never made. One click erases
-- the record of a debt the platform still owes, and the money stays where it is.
--
-- Rules this migration puts in the database:
--   * A platform-filed obligation is never rejected. admin_review_refund refuses it
--     by name, before it looks at the note.
--   * It is withdrawn, not deleted. Cancel keeps the row, the amount, the order and
--     the reason, and the row is readable in the cancelled list. It leaves the live
--     set, so it can never be settled afterwards by mistake. That is what makes it
--     different from reject, and it is why the row survives.
--   * Cancel takes two people. One admin asks with a reason; a different admin
--     confirms, and the confirmer must hold FINANCIAL_SETTLEMENT_APPROVE in the
--     order's merchant region - the same authority the settlement path requires
--     before money leaves. A reason is not a control: an admin who wants a debt gone
--     can type one.
--   * The customer is told the obligation was withdrawn, and why. Never "rejected":
--     the whole point is that he never asked.
--
-- How a row is known to be platform-filed: three durable facts, never free text the
-- customer can write. obligation_kind is set by 978's helper; a cancelled order
-- cannot carry a customer request, because request_refund needs a delivered order
-- and the finalizer returns early on a delivered one; and 749 writes a
-- 'refund_payout' insurance ledger row only from the payout RPC. One helper answers
-- the question, and admin_list_refund_requests returns it as platform_filed so the
-- admin screen never has to guess.
--
-- DEPENDS ON: 457 (refund_requests, admin_review_refund, admin_list_refund_requests),
--   749 (merchant_insurance_ledger, _749_order_merchant_region, has_permission),
--   978 (refund_requests.obligation_kind, and the two function bodies this replaces).
-- ROLLBACK: supabase/rollback/1005_platform_obligation_no_reject_rollback.sql
--   Restores 978's admin_review_refund and admin_list_refund_requests bodies, drops
--   the two cancel RPCs and the four columns this adds, and narrows the status CHECK
--   back to four values when no row uses 'cancelled'. Written for a database at 1005
--   with 978 applied; on a database without 978 the guard below stops it rather than
--   leaving a half-undone state.
-- Re-runnable.

-- ─────────────────────────── A0: what must already be here ───────────────────────────
DO $a0$
BEGIN
  IF to_regclass('public.refund_requests') IS NULL THEN
    RAISE EXCEPTION '1005 A0: refund_requests is missing; 457 must land first';
  END IF;
  IF to_regclass('public.orders') IS NULL THEN
    RAISE EXCEPTION '1005 A0: orders is missing; the schema is not the one this was written for';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'refund_requests'
                    AND column_name = 'obligation_kind') THEN
    RAISE EXCEPTION '1005 A0: refund_requests.obligation_kind is missing; 978 must land first';
  END IF;
  IF to_regprocedure('public.admin_review_refund(uuid,boolean,text,numeric)') IS NULL THEN
    RAISE EXCEPTION '1005 A0: admin_review_refund is missing; 457 must land first';
  END IF;
  IF to_regprocedure('public.admin_list_refund_requests(text,integer)') IS NULL THEN
    RAISE EXCEPTION '1005 A0: admin_list_refund_requests is missing; 457 must land first';
  END IF;
  IF to_regprocedure('public._749_order_merchant_region(uuid)') IS NULL THEN
    RAISE EXCEPTION '1005 A0: _749_order_merchant_region is missing; 749 must land first';
  END IF;
  IF to_regprocedure('public.has_permission(text,uuid)') IS NULL THEN
    RAISE EXCEPTION '1005 A0: has_permission(text,uuid) is missing; the permission model is not the one this was written for';
  END IF;
END
$a0$;

-- ─────────────────── the status a withdrawn obligation ends in ───────────────────
-- 'cancelled' is not 'rejected'. Rejected is the answer to a request somebody made;
-- cancelled is the withdrawal of a debt the platform filed itself.
DO $status$
DECLARE v_name text;
BEGIN
  FOR v_name IN
    SELECT c.conname FROM pg_constraint c JOIN pg_class r ON r.oid = c.conrelid
     WHERE r.relname = 'refund_requests' AND c.contype = 'c'
       AND c.conname IN ('refund_requests_status_check', 'refund_requests_status_chk')
  LOOP
    EXECUTE format('ALTER TABLE public.refund_requests DROP CONSTRAINT %I', v_name);
  END LOOP;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint c JOIN pg_class r ON r.oid = c.conrelid
                  WHERE r.relname = 'refund_requests' AND c.conname = 'refund_requests_status_chk') THEN
    ALTER TABLE public.refund_requests
      ADD CONSTRAINT refund_requests_status_chk
      CHECK (status = ANY (ARRAY['pending','approved','rejected','cancelled']));
  END IF;
END
$status$;

-- The first person to ask for the withdrawal, the reason, and who confirmed it.
ALTER TABLE public.refund_requests ADD COLUMN IF NOT EXISTS cancel_requested_by uuid;
ALTER TABLE public.refund_requests ADD COLUMN IF NOT EXISTS cancel_requested_at timestamptz;
ALTER TABLE public.refund_requests ADD COLUMN IF NOT EXISTS cancel_reason text;
ALTER TABLE public.refund_requests ADD COLUMN IF NOT EXISTS cancelled_by uuid;

DO $checks$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint c JOIN pg_class r ON r.oid = c.conrelid
                  WHERE r.relname = 'refund_requests' AND c.conname = 'refund_requests_cancel_reason_chk') THEN
    ALTER TABLE public.refund_requests
      ADD CONSTRAINT refund_requests_cancel_reason_chk
      CHECK (cancel_reason IS NULL OR char_length(cancel_reason) BETWEEN 3 AND 500);
  END IF;
END
$checks$;

COMMENT ON COLUMN public.refund_requests.cancel_reason IS
  '1005: why the platform withdrew its own obligation. Required before a second person can confirm the withdrawal, and kept on the row afterwards.';
COMMENT ON COLUMN public.refund_requests.cancelled_by IS
  '1005: the second person. Never the admin who asked for the withdrawal.';

-- ────────────────── is this row the platform''s, or the customer''s? ──────────────────
CREATE OR REPLACE FUNCTION public._refund_platform_filed(p_order_id uuid, p_obligation_kind text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- Three durable facts, in the order that answers cheapest:
  --   1. 978 marks the row it filed.
  --   2. A cancelled order cannot carry a customer request: request_refund (457)
  --      needs a delivered order, and _finalize_order_cancel returns early on a
  --      delivered one, so a pending row on a cancelled order was filed here.
  --   3. 749 writes 'refund_payout' only from the insurance payout RPC.
  SELECT p_obligation_kind IS NOT NULL
      OR EXISTS (SELECT 1 FROM public.orders o
                  WHERE o.id = p_order_id AND o.status = 'cancelled')
      OR (to_regclass('public.merchant_insurance_ledger') IS NOT NULL AND EXISTS (
            SELECT 1 FROM public.merchant_insurance_ledger l
             WHERE l.order_id = p_order_id AND l.kind = 'refund_payout'));
$function$;
REVOKE ALL ON FUNCTION public._refund_platform_filed(uuid, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._refund_platform_filed(uuid, text) TO service_role;

-- ─────────── the review door: reject refuses a row the platform filed ───────────
CREATE OR REPLACE FUNCTION public.admin_review_refund(
  p_request_id uuid, p_approve boolean, p_note text DEFAULT NULL, p_amount numeric DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_req public.refund_requests%rowtype;
  v_order public.orders%rowtype;
  v_amount numeric;
  v_credit jsonb;
  v_already numeric := 0;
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
    -- 1005: the door that must not open. A debt the platform created is not a
    -- request somebody made, so there is nothing here to reject. Refused before the
    -- note is even looked at, and refused by name, so the screen can say which door
    -- to use instead of showing a generic failure.
    IF public._refund_platform_filed(v_req.order_id, v_req.obligation_kind) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'PLATFORM_OBLIGATION_NOT_REJECTABLE',
        'message', 'The platform filed this obligation, not the customer. Settle it in cash, or withdraw it with a reason and a second approver.');
    END IF;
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

  -- 978: one double-payment guard for both kinds of request, then the credit under
  -- the right reference. A platform obligation uses the order's own refund
  -- reference - the key the cancellation used - so the two doors cannot pay one
  -- order twice. A customer request keeps its own reference, so partial refunds
  -- keep working.
  SELECT coalesce(sum(t.amount), 0) INTO v_already
    FROM public.wallet_transactions t
    JOIN public.wallets w ON w.id = t.wallet_id
   WHERE w.user_id = v_req.user_id AND t.type = 'credit'
     AND t.reference_type = 'refund' AND t.reference_id = v_req.order_id;
  -- 978 review, the cross-door invariant, written down because nothing enforces it
  -- with a guard: a customer-initiated request needs a DELIVERED order
  -- (request_refund, 457), and _finalize_order_cancel returns early on a delivered
  -- order, so a cancel obligation and a customer request can never both exist for
  -- one order. That invariant - not this check - is what stops the two doors from
  -- paying the same order twice. The check below catches the case the invariant
  -- cannot: one order, one obligation, two attempts to pay it.
  IF v_already > 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'SETTLE_IN_CASH',
      'already_credited', v_already, 'amount', v_amount,
      'message', 'This order already has a refund credited. Approving would pay it twice; pay the difference in cash, then withdraw this obligation with the cash reference.');
  END IF;
  PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);
  IF v_req.obligation_kind IS NOT NULL THEN
    v_credit := public._wallet_credit(v_req.user_id, v_amount,
      'Refund for order ' || v_req.order_id::text, 'refund', v_req.order_id);
  ELSE
    v_credit := public._wallet_credit(v_req.user_id, v_amount,
      'Refund for order ' || v_req.order_id::text, 'refund_request', p_request_id);
  END IF;
  IF coalesce((v_credit ->> 'ok')::boolean, false) IS NOT TRUE THEN
    -- 978: no raise, for either kind. Under 968 every customer credit is refused, so
    -- an exception here is a review screen nobody can use and a request nobody can
    -- close. The request stays pending, the code is named, and the way out is cash.
    RETURN jsonb_build_object('ok', false,
      'code', coalesce(v_credit ->> 'code', 'REFUND_CREDIT_REFUSED'),
      'amount', v_amount, 'credit', v_credit,
      'message', 'The wallet credit was refused. Settle this one in cash, then withdraw the obligation with the cash reference.');
  END IF;

  UPDATE public.refund_requests
     SET status = 'approved', approved_amount = v_amount, review_note = nullif(btrim(p_note), ''),
         reviewed_by = v_uid, reviewed_at = now()
   WHERE id = p_request_id;
  -- 978: for a platform obligation, the order is whole when what was already
  -- credited plus this credit covers the total, not only when this one credit
  -- equals it on its own.
  IF v_amount + v_already >= v_order.total_amount THEN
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

-- ───────────────── the queue: it says which rows are the platform's ─────────────────
CREATE OR REPLACE FUNCTION public.admin_list_refund_requests(
  p_status text DEFAULT 'pending', p_limit integer DEFAULT 50)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER STABLE SET search_path TO 'public', 'pg_temp' AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT public.has_financial_permission(auth.uid(), 'review_refund') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  RETURN jsonb_build_object('ok', true, 'code', 'OK',
    'obligation_audit_count', (
      SELECT count(*) FROM public.activity_logs a
       WHERE a.action IN ('REFUND_OBLIGATION_AUDIT_ONLY','REFUND_OBLIGATION_UNRECORDED_SHORTFALL')),
    'requests', coalesce((
    SELECT jsonb_agg(to_jsonb(x) ORDER BY x.created_at) FROM (
      SELECT r.id, r.order_id, r.user_id, r.amount, r.reason_code, r.details, r.status,
             r.approved_amount, r.review_note, r.reviewed_at, r.created_at,
             r.obligation_kind,
             -- 1005: the screen needs to know which rows offer settle and withdraw
             -- instead of approve and reject, and it must not have to infer that
             -- from a detail string the customer can write.
             public._refund_platform_filed(r.order_id, r.obligation_kind) AS platform_filed,
             r.cancel_requested_by, r.cancel_requested_at, r.cancel_reason, r.cancelled_by,
             o.merchant_name, o.total_amount AS order_total, o.payment_method
        FROM public.refund_requests r JOIN public.orders o ON o.id = r.order_id
       WHERE (p_status IS NULL OR p_status = 'all' OR r.status = p_status)
       ORDER BY r.created_at
       LIMIT least(greatest(coalesce(p_limit, 50), 1), 200)) x), '[]'::jsonb));
END $$;
REVOKE ALL ON FUNCTION public.admin_list_refund_requests(text, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_refund_requests(text, integer) TO authenticated, service_role;

-- ─────────────── withdrawing an obligation: one asks, a different one confirms ───────────────
CREATE OR REPLACE FUNCTION public.admin_request_refund_obligation_cancel(
  p_request_id uuid, p_reason text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_req public.refund_requests%rowtype;
BEGIN
  IF v_uid IS NULL OR NOT public.has_financial_permission(v_uid, 'review_refund') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF p_reason IS NULL OR char_length(btrim(p_reason)) < 3 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED');
  END IF;
  IF char_length(btrim(p_reason)) > 500 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REASON_TOO_LONG');
  END IF;

  SELECT * INTO v_req FROM public.refund_requests WHERE id = p_request_id FOR UPDATE;
  IF v_req.id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF v_req.status <> 'pending' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATUS', 'current_status', v_req.status);
  END IF;
  -- A customer's own request is answered, not withdrawn. Reject is the right verb
  -- there and it stays exactly as 457 wrote it.
  IF NOT public._refund_platform_filed(v_req.order_id, v_req.obligation_kind) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_AN_OBLIGATION',
      'message', 'This is the customer''s own request. Review it: approve or reject.');
  END IF;

  UPDATE public.refund_requests
     SET cancel_requested_by = v_uid, cancel_requested_at = now(), cancel_reason = btrim(p_reason)
   WHERE id = p_request_id;

  PERFORM public.write_audit('REFUND_OBLIGATION_CANCEL_REQUESTED', 'refund_requests', p_request_id::text,
    jsonb_build_object('order_id', v_req.order_id, 'amount', v_req.amount,
                       'reason', btrim(p_reason), 'requested_by', v_uid));

  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'status', 'pending',
                            'cancel_requested_by', v_uid,
                            'message', 'Waiting for a second approver.');
END $$;
REVOKE ALL ON FUNCTION public.admin_request_refund_obligation_cancel(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_request_refund_obligation_cancel(uuid, text) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_confirm_refund_obligation_cancel(
  p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_req public.refund_requests%rowtype;
  v_order public.orders%rowtype;
  v_region uuid;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN'); END IF;

  SELECT * INTO v_req FROM public.refund_requests WHERE id = p_request_id FOR UPDATE;
  IF v_req.id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF v_req.status <> 'pending' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATUS', 'current_status', v_req.status);
  END IF;
  IF NOT public._refund_platform_filed(v_req.order_id, v_req.obligation_kind) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_AN_OBLIGATION');
  END IF;
  IF v_req.cancel_requested_by IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'CANCEL_NOT_REQUESTED');
  END IF;
  -- The second person, and not the first one. Same rule the settlement path uses:
  -- the reviewer is never the person who asked.
  IF v_req.cancel_requested_by = v_uid THEN
    RETURN jsonb_build_object('ok', false, 'code', 'SECOND_APPROVER_REQUIRED',
      'message', 'The admin who asked for the withdrawal cannot confirm it.');
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = v_req.order_id;
  IF v_order.id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'ORDER_MISSING'); END IF;
  -- Money leaving the platform needs the settlement authority, in the region the
  -- money would have left from - the same two checks 749 puts on a payout.
  v_region := public._749_order_merchant_region(v_req.order_id);
  IF v_region IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REGION_UNRESOLVED');
  END IF;
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE', v_region) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;

  UPDATE public.refund_requests
     SET status = 'cancelled',
         cancelled_by = v_uid,
         reviewed_by = v_uid,
         reviewed_at = now(),
         review_note = cancel_reason
   WHERE id = p_request_id;

  PERFORM public.write_audit('REFUND_OBLIGATION_CANCELLED', 'refund_requests', p_request_id::text,
    jsonb_build_object('order_id', v_req.order_id, 'amount', v_req.amount,
                       'reason', v_req.cancel_reason,
                       'requested_by', v_req.cancel_requested_by,
                       'cancelled_by', v_uid, 'region', v_region));

  -- Withdrawn, and why. Never "rejected": he never asked for anything.
  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (v_req.user_id, 'اتلغى مبلغ كان مستحق ليك',
          'المبلغ المستحق على الطلب ده اتلغى. السبب: ' || coalesce(v_req.cancel_reason, ''),
          'order',
          jsonb_build_object('order_id', v_req.order_id, 'refund_request_id', p_request_id,
                             'status', 'cancelled'), true);

  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'status', 'cancelled');
END $$;
REVOKE ALL ON FUNCTION public.admin_confirm_refund_obligation_cancel(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_confirm_refund_obligation_cancel(uuid) TO authenticated;

-- ─────────────────────────────── postcheck ───────────────────────────────
DO $post$
DECLARE v_count integer;
BEGIN
  IF to_regprocedure('public.admin_request_refund_obligation_cancel(uuid,text)') IS NULL
     OR to_regprocedure('public.admin_confirm_refund_obligation_cancel(uuid)') IS NULL THEN
    RAISE EXCEPTION '1005 postcheck: a cancel RPC was not created';
  END IF;
  IF has_function_privilege('anon', 'public.admin_request_refund_obligation_cancel(uuid,text)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.admin_confirm_refund_obligation_cancel(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION '1005 postcheck: anon can withdraw an obligation';
  END IF;
  IF has_function_privilege('authenticated', 'public._refund_platform_filed(uuid,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '1005 postcheck: an API role can call the platform-filed helper directly';
  END IF;
  -- The status CHECK must permit 'cancelled' and must be the only status check left.
  SELECT count(*) INTO v_count FROM pg_constraint c JOIN pg_class r ON r.oid = c.conrelid
   WHERE r.relname = 'refund_requests' AND c.contype = 'c'
     AND c.conname IN ('refund_requests_status_check', 'refund_requests_status_chk');
  IF v_count <> 1 THEN
    RAISE EXCEPTION '1005 postcheck: expected exactly one status check on refund_requests, found %', v_count;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint c JOIN pg_class r ON r.oid = c.conrelid
                  WHERE r.relname = 'refund_requests' AND c.conname = 'refund_requests_status_chk'
                    AND pg_get_constraintdef(c.oid) LIKE '%cancelled%') THEN
    RAISE EXCEPTION '1005 postcheck: the status check does not allow cancelled';
  END IF;
  RAISE NOTICE '1005 postcheck: a debt the platform filed can be settled or withdrawn, never rejected';
END
$post$;
