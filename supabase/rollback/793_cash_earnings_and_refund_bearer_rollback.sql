-- Rollback for 793: a refund stops naming who bears it.
--
-- What it removes is the behaviour:
--   * the bearer requirement, by restoring 601's 4-argument admin_review_refund
--     and dropping the "an approved refund needs a bearer" constraint;
--   * the 'cash_refund' obligation kind, and the refund_bearer_adjustments table
--     that recorded who bore what;
--   * the payout guard: the trigger and its function come off withdrawal_requests,
--     so an approval or a transfer stops re-reading the balance again;
--   * the trip-source check on driver_earnings, so a trip row with neither an
--     order nor a ride is accepted again.
--
-- What it deliberately keeps, and why:
--   * refund_requests.bearer and its value check. The column is additive, and
--     the bearer already recorded on every approved refund is the readable
--     record of who paid once the adjustments table is gone; the audit_log rows
--     (REFUND_APPROVED with bearer, borne_amount and ledger) stay as well.
--   * the rows this migration wrote into merchant_ledger, driver_earnings and
--     driver_obligations. A rollback must not rewrite money that already moved:
--     a reversal row and a cash_refund obligation are real entries, and deleting
--     them would hand the money back silently.
--
-- One precondition this rollback refuses on, on purpose: driver_obligations rows
-- with kind 'cash_refund' still exist. Narrowing the kind check would leave them
-- unreadable, so the ALTER fails loudly instead of half-rolling-back. Settle or
-- delete those obligations by hand first.
-- No top-level BEGIN/COMMIT.

-- ─── 1. the new surface first, so nothing writes to it mid-rollback ────────
DROP TRIGGER IF EXISTS trg_793_withdrawal_balance_guard ON public.withdrawal_requests;
DROP FUNCTION IF EXISTS public._793_withdrawal_balance_guard();

ALTER TABLE public.driver_earnings DROP CONSTRAINT IF EXISTS driver_earnings_trip_has_source;

DROP TABLE IF EXISTS public.refund_bearer_adjustments;

-- ─── 2. the guard goes, the recorded bearer stays ─────────────────────────
ALTER TABLE public.refund_requests DROP CONSTRAINT IF EXISTS refund_requests_approved_needs_bearer;

-- ─── 3. the obligation kind goes back to the three it had ─────────────────
DO $rb_kind$
DECLARE v_n integer;
BEGIN
  SELECT count(*) INTO v_n FROM public.driver_obligations WHERE kind = 'cash_refund';
  IF v_n > 0 THEN
    RAISE EXCEPTION '793 rollback: % cash_refund obligation(s) exist; settle or delete them before rolling this back', v_n;
  END IF;
  ALTER TABLE public.driver_obligations DROP CONSTRAINT IF EXISTS driver_obligations_kind_check;
  ALTER TABLE public.driver_obligations ADD CONSTRAINT driver_obligations_kind_check
    CHECK (kind = ANY (ARRAY['goods'::text, 'commission'::text, 'reversal'::text]));
END
$rb_kind$;

-- ─── 4. the 5-argument review goes, the 4-argument one comes back ─────────
DROP FUNCTION IF EXISTS public.admin_review_refund(uuid, boolean, text, numeric, text);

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

REVOKE ALL ON FUNCTION public.admin_review_refund(uuid, boolean, text, numeric) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_review_refund(uuid, boolean, text, numeric) TO authenticated;

-- ─── 5. final state ───────────────────────────────────────────────────────
DO $rb_final$
BEGIN
  IF to_regclass('public.refund_bearer_adjustments') IS NOT NULL THEN
    RAISE EXCEPTION '793 rollback postcheck: refund_bearer_adjustments still exists';
  END IF;
  IF to_regprocedure('public.admin_review_refund(uuid,boolean,text,numeric,text)') IS NOT NULL THEN
    RAISE EXCEPTION '793 rollback postcheck: the 5-argument admin_review_refund still exists';
  END IF;
  IF to_regprocedure('public.admin_review_refund(uuid,boolean,text,numeric)') IS NULL THEN
    RAISE EXCEPTION '793 rollback postcheck: the 4-argument admin_review_refund is gone';
  END IF;
  IF position('cash_refund' IN (SELECT pg_get_constraintdef(oid) FROM pg_constraint
                                 WHERE conname = 'driver_obligations_kind_check')) > 0 THEN
    RAISE EXCEPTION '793 rollback postcheck: driver_obligations still accepts cash_refund';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'trg_793_withdrawal_balance_guard'
              AND NOT tgisinternal) THEN
    RAISE EXCEPTION '793 rollback postcheck: the withdrawal balance guard is still on withdrawal_requests';
  END IF;
  IF to_regprocedure('public._793_withdrawal_balance_guard()') IS NOT NULL THEN
    RAISE EXCEPTION '793 rollback postcheck: _793_withdrawal_balance_guard still exists';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'driver_earnings_trip_has_source') THEN
    RAISE EXCEPTION '793 rollback postcheck: the trip-source check is still on driver_earnings';
  END IF;
END
$rb_final$;
