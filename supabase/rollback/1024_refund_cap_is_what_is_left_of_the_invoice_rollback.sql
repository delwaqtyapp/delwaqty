-- 1024_refund_cap_is_what_is_left_of_the_invoice_rollback.sql
--
-- Undoes 1024. Restores the three bodies 1024 replaced, measured on PostgreSQL 16.2 at the
-- pins 1024 records as its pre-pins, and drops public.refundable_remaining.
--
-- Order matters: the writers are restored before the function is dropped, because they are
-- what calls it. The guard refuses to run on a database where the bodies are not the ones
-- 1024 installed, so a rollback cannot quietly undo a later file's work.
--
-- After this runs, supabase/tests/1024_refund_cap_is_what_is_left_of_the_invoice_test.sql is
-- red again: the 130.00 on a 100.00 invoice is back.
SET lock_timeout = '5s';

DO $guard$
DECLARE
  v_review constant text := 'public.admin_review_refund(uuid,boolean,text,numeric)';
  v_cancel constant text := 'public._finalize_order_cancel(uuid,text,text,boolean,boolean,boolean,text)';
  v_settle constant text := 'public.admin_settle_customer_refund_from_merchant_insurance(uuid,numeric,text)';
  v_src text;
BEGIN
  IF to_regprocedure('public.refundable_remaining(uuid)') IS NULL THEN
    RAISE EXCEPTION '1024 rollback aborted: public.refundable_remaining is not installed, so this database is not carrying 1024';
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure(v_review);
  IF md5(v_src) IS DISTINCT FROM '1949be255fdfbebf1f1bb16f3003f909' OR length(v_src) <> 4232 THEN
    RAISE EXCEPTION '1024 rollback aborted: admin_review_refund is not the body 1024 installed (live md5 %, length %). A later file has replaced it; rolling 1024 back over that would undo work this file never did', md5(v_src), length(v_src);
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure(v_cancel);
  IF md5(v_src) IS DISTINCT FROM 'dfab2209579aceb62b7c650b5ad55fbb' OR length(v_src) <> 3455 THEN
    RAISE EXCEPTION '1024 rollback aborted: _finalize_order_cancel is not the body 1024 installed (live md5 %, length %)', md5(v_src), length(v_src);
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure(v_settle);
  IF md5(v_src) IS DISTINCT FROM '2c5fb0d4d39842d4d82f69a840048304' OR length(v_src) <> 6321 THEN
    RAISE EXCEPTION '1024 rollback aborted: admin_settle_customer_refund_from_merchant_insurance is not the body 1024 installed (live md5 %, length %)', md5(v_src), length(v_src);
  END IF;
END
$guard$;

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
$function$;

CREATE OR REPLACE FUNCTION public.admin_settle_customer_refund_from_merchant_insurance(p_order_id uuid, p_amount numeric, p_reason text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE o public.orders%ROWTYPE; a public.merchant_insurance_accounts%ROWTYPE; v_prev numeric;
BEGIN
  -- 557/601 rule: a money decision needs the financial-settlement approve
  -- permission, inside the admin's own region. The owner passes both checks:
  -- _is_country_admin_uid includes him and has_permission returns true for him.
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  -- 749 review fix (security): region-scoped grant, from the merchant account
  -- the money leaves.
  IF public._749_order_merchant_region(p_order_id) IS NULL THEN
    RAISE EXCEPTION 'REGION_UNRESOLVED: the order''s merchant region cannot be resolved and there is no root region to fall back to';
  END IF;
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE', public._749_order_merchant_region(p_order_id)) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF NOT public._insurance_enabled() THEN RETURN jsonb_build_object('ok', true, 'insurance_disabled', true); END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT'); END IF;
  IF char_length(btrim(COALESCE(p_reason, ''))) < 3 THEN RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED'); END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR o.merchant_id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  -- F2 FIX (trio security review, #611): idempotency guard — a second call
  -- for the same order must NOT deduct again. The ledger insert below is
  -- swallowed by ON CONFLICT DO NOTHING, so without this guard the balance
  -- drops twice with no second ledger row. 'refund_payout' is written only
  -- by this RPC, so its presence means this order was already refunded.
  SELECT amount INTO v_prev FROM public.merchant_insurance_ledger
   WHERE order_id = p_order_id AND kind = 'refund_payout' ORDER BY created_at DESC LIMIT 1;
  IF v_prev IS NOT NULL THEN
    RETURN jsonb_build_object('ok', true, 'already', true, 'refunded', -v_prev);
  END IF;
  -- 749 review fix (security): the refund is capped at the ORDER TOTAL. It was
  -- bounded only by the merchant's insurance balance, so an admin could refund
  -- far more than the customer ever paid. orders.total_amount is the order's
  -- own total (subtotal + delivery_fee + tax - discount, NOT NULL).
  IF round(p_amount, 2) > o.total_amount THEN
    RETURN jsonb_build_object('ok', false, 'code', 'AMOUNT_EXCEEDS_ORDER_TOTAL',
      'amount', round(p_amount, 2), 'order_total', o.total_amount);
  END IF;
  -- 749 review fix (second pass): only a PAID order can be refunded. Debiting
  -- the merchant's insurance for a refund that never happened is a quiet loss
  -- with no row the merchant can see, so this refuses outright rather than
  -- debiting and merely skipping the status flip.
  IF o.payment_status IS DISTINCT FROM 'paid' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ORDER_NOT_PAID', 'payment_status', o.payment_status);
  END IF;
  SELECT * INTO a FROM public.merchant_insurance_accounts WHERE merchant_id = o.merchant_id FOR UPDATE;
  IF COALESCE(a.balance, 0) < round(p_amount, 2) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INSUFFICIENT_INSURANCE',
      'balance', COALESCE(a.balance, 0), 'shortfall', round(p_amount, 2) - COALESCE(a.balance, 0));
  END IF;
  UPDATE public.merchant_insurance_accounts SET balance = balance - round(p_amount, 2), updated_at = now()
   WHERE merchant_id = o.merchant_id;
  INSERT INTO public.merchant_insurance_ledger (merchant_id, kind, order_id, amount, balance_after, reason, actor_id)
  VALUES (o.merchant_id, 'refund_payout', p_order_id, -round(p_amount, 2), a.balance - round(p_amount, 2),
          'customer refund — ' || public._749_clean_text(p_reason), auth.uid())
  ON CONFLICT (order_id, kind) WHERE order_id IS NOT NULL DO NOTHING;
  -- The status flip stays conditional as belt and braces (749 review fix): only
  -- an order that is PAID and not already refunded becomes 'refunded'. The
  -- ORDER_NOT_PAID guard above is what actually stops an unpaid refund; this
  -- clause keeps the write itself from ever claiming one.
  UPDATE public.orders SET payment_status = 'refunded' WHERE id = p_order_id AND payment_status = 'paid';
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT m.owner_user_id, 'تم خصم استرداد من فلوس التأمين',
         'اتخصم ' || round(p_amount, 2)::text || ' جنيه من فلوس تأمين المحل — استرداد عميل.',
         'insurance_refund', jsonb_build_object('order_id', p_order_id, 'amount', p_amount), 'normal', true
    FROM public.merchants m WHERE m.id = o.merchant_id;
  RETURN jsonb_build_object('ok', true, 'refunded', round(p_amount, 2));
END;
$function$;

DROP FUNCTION public.refundable_remaining(uuid);

DO $verify$
DECLARE
  v_review constant text := 'public.admin_review_refund(uuid,boolean,text,numeric)';
  v_cancel constant text := 'public._finalize_order_cancel(uuid,text,text,boolean,boolean,boolean,text)';
  v_settle constant text := 'public.admin_settle_customer_refund_from_merchant_insurance(uuid,numeric,text)';
  v_src text;
BEGIN
  IF to_regprocedure('public.refundable_remaining(uuid)') IS NOT NULL THEN
    RAISE EXCEPTION '1024 rollback: public.refundable_remaining still exists';
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure(v_review);
  IF md5(v_src) IS DISTINCT FROM '4dda54780a7db30eed119e24b20e900e' OR length(v_src) <> 3766 THEN
    RAISE EXCEPTION '1024 rollback: admin_review_refund did not come back to its pre-1024 body (live md5 %, length %)', md5(v_src), length(v_src);
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure(v_cancel);
  IF md5(v_src) IS DISTINCT FROM '7fdfe2949adbf9d94669acb21c274e71' OR length(v_src) <> 3151 THEN
    RAISE EXCEPTION '1024 rollback: _finalize_order_cancel did not come back to its pre-1024 body (live md5 %, length %)', md5(v_src), length(v_src);
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure(v_settle);
  IF md5(v_src) IS DISTINCT FROM '3d3461957e8a21343368b19b98d048fe' OR length(v_src) <> 4900 THEN
    RAISE EXCEPTION '1024 rollback: admin_settle_customer_refund_from_merchant_insurance did not come back to its pre-1024 body (live md5 %, length %)', md5(v_src), length(v_src);
  END IF;
  IF position('refundable_remaining' IN v_src) > 0 THEN
    RAISE EXCEPTION '1024 rollback: the restored insurance settle still calls refundable_remaining, which no longer exists';
  END IF;
END
$verify$;
