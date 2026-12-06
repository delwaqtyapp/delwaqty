-- 1005 rollback: put the reject door back the way 978 left it, and remove the
-- two-person withdrawal.
--
-- Written for a database at 1005 with 978 applied. On a database without 978 the
-- guard stops it: the bodies it restores reference refund_requests.obligation_kind,
-- and a rollback that restores a function whose column is missing is worse than one
-- that refuses to run.
--
-- What it does, in order:
--   1. Restores admin_review_refund and admin_list_refund_requests byte for byte from
--      978_cancel_refund_obligation.sql, which is the body on the database this was
--      written against. A platform obligation can be rejected again afterwards: that
--      is what rolling this back means, and it is why 978's own rollback should run
--      instead when the intent is to leave no obligation machinery at all.
--   2. Drops the two cancel RPCs and the helper they share.
--   3. Drops the four columns and the reason CHECK this migration added.
--   4. Narrows the status CHECK back to pending/approved/rejected when no row uses
--      'cancelled'. When one does, it leaves the wider CHECK in place and says so: a
--      constraint that cannot be re-added over existing rows is not an undo, and
--      rewriting a row to make the undo tidy would destroy the record of a withdrawn
--      debt.
-- Re-runnable.

DO $guard$
BEGIN
  IF to_regclass('public.refund_requests') IS NULL THEN
    RAISE EXCEPTION '1005 rollback: refund_requests is missing; there is nothing here to undo';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'refund_requests'
                    AND column_name = 'obligation_kind') THEN
    RAISE EXCEPTION '1005 rollback: 978 is not applied (no obligation_kind), so these bodies are not the ones on this database';
  END IF;
END
$guard$;

-- ── 1. the two bodies, exactly as 978 writes them ──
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

  -- 978: one double-payment guard for both kinds of request, then the credit
  -- under the right reference. A platform obligation uses the order's own refund
  -- reference - the key the cancellation used - so the two doors cannot pay one
  -- order twice. A customer request keeps its own reference, so partial refunds
  -- keep working.
  SELECT coalesce(sum(t.amount), 0) INTO v_already
    FROM public.wallet_transactions t
    JOIN public.wallets w ON w.id = t.wallet_id
   WHERE w.user_id = v_req.user_id AND t.type = 'credit'
     AND t.reference_type = 'refund' AND t.reference_id = v_req.order_id;
  -- 978 review, the cross-door invariant, written down because nothing enforces
  -- it with a guard: a customer-initiated request needs a DELIVERED order
  -- (request_refund, 457), and _finalize_order_cancel returns early on a delivered
  -- order, so a cancel obligation and a customer request can never both exist for
  -- one order. That invariant - not this check - is what stops the two doors from
  -- paying the same order twice. The check below catches the case the invariant
  -- cannot: one order, one obligation, two attempts to pay it.
  IF v_already > 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'SETTLE_IN_CASH',
      'already_credited', v_already, 'amount', v_amount,
      'message', 'This order already has a refund credited. Approving would pay it twice; pay the difference in cash, then reject this request with the cash reference.');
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
    -- 978: no raise, for either kind. Under 968 every customer credit is
    -- refused, so an exception here is a review screen nobody can use and a
    -- request nobody can close. The request stays pending, the code is named,
    -- and the way out is cash.
    RETURN jsonb_build_object('ok', false,
      'code', coalesce(v_credit ->> 'code', 'REFUND_CREDIT_REFUSED'),
      'amount', v_amount, 'credit', v_credit,
      'message', 'The wallet credit was refused. Settle this one in cash, then reject the request with the cash reference.');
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
             o.merchant_name, o.total_amount AS order_total, o.payment_method
        FROM public.refund_requests r JOIN public.orders o ON o.id = r.order_id
       WHERE (p_status IS NULL OR p_status = 'all' OR r.status = p_status)
       ORDER BY r.created_at
       LIMIT least(greatest(coalesce(p_limit, 50), 1), 200)) x), '[]'::jsonb));
END $$;
REVOKE ALL ON FUNCTION public.admin_list_refund_requests(text, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_refund_requests(text, integer) TO authenticated, service_role;

-- ── 2. the withdrawal RPCs and their helper ──
DROP FUNCTION IF EXISTS public.admin_confirm_refund_obligation_cancel(uuid);
DROP FUNCTION IF EXISTS public.admin_request_refund_obligation_cancel(uuid, text);
DROP FUNCTION IF EXISTS public._refund_platform_filed(uuid, text);

-- ── 3. the columns ──
ALTER TABLE public.refund_requests DROP CONSTRAINT IF EXISTS refund_requests_cancel_reason_chk;
ALTER TABLE public.refund_requests DROP COLUMN IF EXISTS cancel_requested_by;
ALTER TABLE public.refund_requests DROP COLUMN IF EXISTS cancel_requested_at;
ALTER TABLE public.refund_requests DROP COLUMN IF EXISTS cancel_reason;
ALTER TABLE public.refund_requests DROP COLUMN IF EXISTS cancelled_by;

-- ── 4. the status CHECK ──
DO $status$
DECLARE v_used integer;
BEGIN
  SELECT count(*) INTO v_used FROM public.refund_requests WHERE status = 'cancelled';
  IF v_used > 0 THEN
    RAISE NOTICE '1005 rollback: % row(s) are cancelled, so the status CHECK stays wide. Undo them deliberately, then narrow it by hand.', v_used;
    RETURN;
  END IF;
  ALTER TABLE public.refund_requests DROP CONSTRAINT IF EXISTS refund_requests_status_chk;
  ALTER TABLE public.refund_requests DROP CONSTRAINT IF EXISTS refund_requests_status_check;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint c JOIN pg_class r ON r.oid = c.conrelid
                  WHERE r.relname = 'refund_requests' AND c.conname = 'refund_requests_status_check') THEN
    ALTER TABLE public.refund_requests
      ADD CONSTRAINT refund_requests_status_check
      CHECK (status = ANY (ARRAY['pending','approved','rejected']));
  END IF;
END
$status$;
