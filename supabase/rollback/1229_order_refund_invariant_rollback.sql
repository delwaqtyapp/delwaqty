-- 1229_order_refund_invariant_rollback.sql
--
-- Puts back the five bodies exactly as they were before 1229 - the settle as
-- 1228 wrote it, admin_review_refund and _finalize_order_cancel as 601 wrote
-- them, request_refund as 457 wrote it, captain_report_customer_refused as 849
-- wrote it - and drops _order_refund_credited. Refuses if an installed body is
-- not the one 1229 wrote, so it cannot overwrite a body this file did not
-- install.
-- Agent: money-chain

DO $drift$
DECLARE v_md5 text; v_len integer;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.admin_settle_customer_refund_from_merchant_insurance(uuid,numeric,text)'::regprocedure;
  IF v_md5 IS NULL THEN RAISE EXCEPTION '1229 rollback: admin_settle_customer_refund_from_merchant_insurance is absent'; END IF;
  -- Pinned to the body 1229 installs, not to a token it contains: a later
  -- migration that re-emitted this body and kept the helper call would otherwise
  -- be overwritten with the pre-1229 text, and this file would report a restore
  -- it did not restore.
  IF v_md5 IS DISTINCT FROM '5c2bf74950c9dc59283b616c4feff986' OR v_len IS DISTINCT FROM 9975 THEN
    RAISE EXCEPTION '1229 rollback: the installed admin_settle_customer_refund_from_merchant_insurance body is md5 % length %, not the md5 5c2bf74950c9dc59283b616c4feff986 length 9975 that 1229 wrote; refusing to overwrite a body this file did not install', v_md5, v_len;
  END IF;
END $drift$;

CREATE OR REPLACE FUNCTION public.admin_settle_customer_refund_from_merchant_insurance(p_order_id uuid, p_amount numeric, p_reason text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE o public.orders%ROWTYPE; a public.merchant_insurance_accounts%ROWTYPE; v_prev numeric; v_credit jsonb; v_closed integer; v_closed_row integer; v_balance_after numeric; v_ledger_row integer; v_flipped_row integer;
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
  IF NOT public._merchant_insurance_enabled() THEN RETURN jsonb_build_object('ok', true, 'insurance_disabled', true); END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT'); END IF;
  IF char_length(btrim(COALESCE(p_reason, ''))) < 3 THEN RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED'); END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR o.merchant_id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  -- 1228: there is nobody to credit without a customer, and a debit with no
  -- credit is the quiet loss this migration exists to stop.
  IF o.user_id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'ORDER_HAS_NO_CUSTOMER'); END IF;
  -- F2 FIX (trio security review, #611): idempotency guard - a second call for
  -- the same order must NOT deduct again. 'refund_payout' is written only by
  -- this RPC, so its presence means this order was already refunded.
  SELECT amount INTO v_prev FROM public.merchant_insurance_ledger
   WHERE order_id = p_order_id AND kind = 'refund_payout' ORDER BY created_at DESC LIMIT 1;
  IF v_prev IS NOT NULL THEN
    RETURN jsonb_build_object('ok', true, 'already', true, 'refunded', -v_prev);
  END IF;
  -- 749 review fix (security): the refund is capped at the ORDER TOTAL.
  IF round(p_amount, 2) > o.total_amount THEN
    RETURN jsonb_build_object('ok', false, 'code', 'AMOUNT_EXCEEDS_ORDER_TOTAL',
      'amount', round(p_amount, 2), 'order_total', o.total_amount);
  END IF;

  -- 749 review fix (second pass): only a PAID order can be refunded.
  IF o.payment_status IS DISTINCT FROM 'paid' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ORDER_NOT_PAID', 'payment_status', o.payment_status);
  END IF;
  SELECT * INTO a FROM public.merchant_insurance_accounts WHERE merchant_id = o.merchant_id FOR UPDATE;
  IF COALESCE(a.balance, 0) < round(p_amount, 2) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INSUFFICIENT_INSURANCE',
      'balance', COALESCE(a.balance, 0), 'shortfall', round(p_amount, 2) - COALESCE(a.balance, 0));
  END IF;
  -- 1228 review fix (blocking): a credit for ('refund', order_id) may already
  -- exist, written by the cancellation path, which uses the same reference key.
  -- _wallet_credit answers that with ok:true AND duplicate:true and credits
  -- nothing, so a guard that reads only ok passes and this function would then
  -- debit the merchant, write the ledger row, flip the order and report a
  -- credit it never made. The refund_payout guard above does not cover it: it
  -- looks for a ledger row this path writes, not for a wallet credit another
  -- path already wrote. Checked BEFORE the debit, and the call below is fatal
  -- if it still reports a duplicate.
  -- The type='credit' filter is deliberate and it is _wallet_credit's own
  -- predicate (wallet, type='credit', reference_type, reference_id), so this
  -- refuses exactly the cases where the credit below would be skipped. A wider
  -- filter would refuse a settle whose credit would actually be made, which
  -- blocks a real refund to prevent nothing. Nothing in the tree writes a
  -- refund credit under another label: every refund reference is
  -- ('refund', order_id) written as type 'credit' (000:1997, 395:592, 403:414,
  -- 601:632, 849:215), and 601:164's wallet_transactions_credit_ref_uniq is a
  -- unique index over that key, so a second credit row cannot be written at all.
  -- A row under some other label would not be caught by the backstop either,
  -- because _wallet_credit would not report it as a duplicate; that would be a
  -- _wallet_credit question for every caller, not a settle question.
  IF EXISTS (SELECT 1 FROM public.wallet_transactions wt
              WHERE wt.reference_type = 'refund' AND wt.reference_id = p_order_id
                AND wt.type = 'credit') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REFUND_ALREADY_CREDITED',
      'order_id', p_order_id, 'amount', round(p_amount, 2));
  END IF;
  -- money_rowcount: the debit proves itself with RETURNING, not with a ROW_COUNT
  -- counter. NULL here means no insurance row was touched, so no money moved.
  UPDATE public.merchant_insurance_accounts SET balance = balance - round(p_amount, 2), updated_at = now()
   WHERE merchant_id = o.merchant_id
   RETURNING balance INTO v_balance_after;
  IF v_balance_after IS NULL THEN
    RAISE EXCEPTION 'MERCHANT_INSURANCE_NOT_DEBITED: no merchant_insurance_accounts row for merchant %; refusing to credit a customer from a debit that did not happen', o.merchant_id;
  END IF;
  INSERT INTO public.merchant_insurance_ledger (merchant_id, kind, order_id, amount, balance_after, reason, actor_id)
  VALUES (o.merchant_id, 'refund_payout', p_order_id, -round(p_amount, 2), a.balance - round(p_amount, 2),
          'customer refund - ' || public._749_clean_text(p_reason), auth.uid())
  ON CONFLICT (order_id, kind) WHERE order_id IS NOT NULL DO NOTHING
  RETURNING 1 INTO v_ledger_row;
  IF v_ledger_row IS NULL THEN
    RAISE EXCEPTION 'REFUND_LEDGER_ROW_MISSING: the refund_payout ledger insert for order % wrote nothing, so the debit has no row; refusing the whole refund', p_order_id;
  END IF;
  -- 1228: the customer is credited in the SAME transaction as the debit, under
  -- the reference ('refund', order_id) - the same key the cancellation path
  -- uses, so the order is the single idempotency key for the money and a later
  -- cancel cannot credit twice. _wallet_credit refuses unless the internal flag
  -- is on in this transaction (1166), set here the way 601's
  -- admin_review_refund sets it.
  PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);
  v_credit := public._wallet_credit(o.user_id, round(p_amount, 2),
    'Refund for order ' || p_order_id::text, 'refund', p_order_id);
  IF COALESCE((v_credit ->> 'ok')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION 'REFUND_CREDIT_FAILED: %', v_credit;
  END IF;
  -- ok:true with duplicate:true means nothing was credited. Raising rolls the
  -- debit back with it; returning would commit a debit for a credit that was
  -- never made.
  IF COALESCE((v_credit ->> 'duplicate')::boolean, false) THEN
    RAISE EXCEPTION 'REFUND_ALREADY_CREDITED: a wallet credit for (refund, %) already exists and this call credited nothing; refusing to debit the merchant for it. %', p_order_id, v_credit;
  END IF;
  -- 1228: a live request for this order is closed here, in the same transaction
  -- and after the credit, so the settle never leaves a request pending behind it
  -- and never needs the review door to finish its own work.
  UPDATE public.refund_requests
     SET status = 'approved', approved_amount = round(p_amount, 2),
         reviewed_by = auth.uid(), reviewed_at = now(),
         review_note = COALESCE(review_note, 'closed by merchant-insurance settle')
   WHERE order_id = p_order_id AND status = 'pending'
   RETURNING 1 INTO v_closed_row;
  v_closed := CASE WHEN v_closed_row IS NULL THEN 0 ELSE 1 END;
  -- 1228: the flip is the statement that the customer got their money back, so
  -- it happens only when the refunds for this order reach the total. A partial
  -- leaves the order paid. The WHERE clause stays as belt and braces (749
  -- review fix): only an order that is PAID becomes 'refunded'.
  IF round(p_amount, 2) >= o.total_amount THEN
    UPDATE public.orders SET payment_status = 'refunded' WHERE id = p_order_id AND payment_status = 'paid'
     RETURNING 1 INTO v_flipped_row;
  ELSE
    v_flipped_row := NULL;
  END IF;
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT m.owner_user_id, 'تم خصم استرداد من فلوس التأمين',
         'اتخصم ' || round(p_amount, 2)::text || ' جنيه من فلوس تأمين المحل — استرداد عميل.',
         'insurance_refund', jsonb_build_object('order_id', p_order_id, 'amount', p_amount), 'normal', true
    FROM public.merchants m WHERE m.id = o.merchant_id;
  RETURN jsonb_build_object('ok', true, 'refunded', round(p_amount, 2), 'credited', true,
    'closed_requests', v_closed, 'order_refunded', v_flipped_row IS NOT NULL);
END;
$function$;

DO $drift$
DECLARE v_md5 text; v_len integer;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.admin_review_refund(uuid,boolean,text,numeric)'::regprocedure;
  IF v_md5 IS NULL THEN RAISE EXCEPTION '1229 rollback: admin_review_refund is absent'; END IF;
  -- Pinned to the body 1229 installs, not to a token it contains: a later
  -- migration that re-emitted this body and kept the helper call would otherwise
  -- be overwritten with the pre-1229 text, and this file would report a restore
  -- it did not restore.
  IF v_md5 IS DISTINCT FROM 'efd5fbcb825d520438cc1616daa5f597' OR v_len IS DISTINCT FROM 5055 THEN
    RAISE EXCEPTION '1229 rollback: the installed admin_review_refund body is md5 % length %, not the md5 efd5fbcb825d520438cc1616daa5f597 length 5055 that 1229 wrote; refusing to overwrite a body this file did not install', v_md5, v_len;
  END IF;
END $drift$;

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

DO $drift$
DECLARE v_md5 text; v_len integer;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.request_refund(uuid,text,text,numeric)'::regprocedure;
  IF v_md5 IS NULL THEN RAISE EXCEPTION '1229 rollback: request_refund is absent'; END IF;
  -- Pinned to the body 1229 installs, not to a token it contains: a later
  -- migration that re-emitted this body and kept the helper call would otherwise
  -- be overwritten with the pre-1229 text, and this file would report a restore
  -- it did not restore.
  IF v_md5 IS DISTINCT FROM '783a6778cbdb1df0546b21cdf1b03e7d' OR v_len IS DISTINCT FROM 2900 THEN
    RAISE EXCEPTION '1229 rollback: the installed request_refund body is md5 % length %, not the md5 783a6778cbdb1df0546b21cdf1b03e7d length 2900 that 1229 wrote; refusing to overwrite a body this file did not install', v_md5, v_len;
  END IF;
END $drift$;

CREATE OR REPLACE FUNCTION public.request_refund(
  p_order_id uuid, p_reason_code text, p_details text DEFAULT NULL, p_amount numeric DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_order public.orders%rowtype;
  v_amount numeric;
  v_id uuid;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  IF p_reason_code IS NULL OR p_reason_code NOT IN
     ('missing_item','wrong_item','quality','late','damaged','other') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_REASON');
  END IF;
  IF p_details IS NOT NULL AND char_length(p_details) > 500 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'DETAILS_TOO_LONG');
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF v_order.id IS NULL OR v_order.user_id IS DISTINCT FROM v_uid THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF v_order.status <> 'delivered' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_DELIVERED', 'status', v_order.status);
  END IF;
  IF v_order.payment_status <> 'paid' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_REFUNDABLE', 'payment_status', v_order.payment_status);
  END IF;
  IF v_order.created_at < now() - interval '14 days' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'WINDOW_EXPIRED');
  END IF;
  IF (SELECT count(*) FROM public.refund_requests WHERE order_id = p_order_id) >= 3 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'TOO_MANY_REQUESTS');
  END IF;
  IF EXISTS (SELECT 1 FROM public.refund_requests
              WHERE order_id = p_order_id AND status IN ('pending','approved')) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_REQUESTED');
  END IF;

  v_amount := round(coalesce(p_amount, v_order.total_amount), 2);
  IF v_amount IS NULL OR v_amount <= 0 OR v_amount > v_order.total_amount THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT', 'max', v_order.total_amount);
  END IF;

  INSERT INTO public.refund_requests (order_id, user_id, amount, reason_code, details)
  VALUES (p_order_id, v_uid, v_amount, p_reason_code, nullif(btrim(p_details), ''))
  RETURNING id INTO v_id;

  PERFORM public.write_audit('REFUND_REQUESTED', 'refund_requests', v_id::text,
    jsonb_build_object('order_id', p_order_id, 'amount', v_amount, 'reason_code', p_reason_code));

  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'request_id', v_id, 'amount', v_amount);
END $$;

DO $drift$
DECLARE v_md5 text; v_len integer;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public._finalize_order_cancel(uuid,text,text,boolean,boolean,boolean,text)'::regprocedure;
  IF v_md5 IS NULL THEN RAISE EXCEPTION '1229 rollback: _finalize_order_cancel is absent'; END IF;
  -- Pinned to the body 1229 installs, not to a token it contains: a later
  -- migration that re-emitted this body and kept the helper call would otherwise
  -- be overwritten with the pre-1229 text, and this file would report a restore
  -- it did not restore.
  IF v_md5 IS DISTINCT FROM 'effd5e520b85f038453fc4478fb0382f' OR v_len IS DISTINCT FROM 4752 THEN
    RAISE EXCEPTION '1229 rollback: the installed _finalize_order_cancel body is md5 % length %, not the md5 effd5e520b85f038453fc4478fb0382f length 4752 that 1229 wrote; refusing to overwrite a body this file did not install', v_md5, v_len;
  END IF;
END $drift$;

CREATE OR REPLACE FUNCTION public._finalize_order_cancel(p_order_id uuid, p_actor text, p_reason text, p_restock boolean DEFAULT true, p_refund boolean DEFAULT true, p_release_coupon boolean DEFAULT true, p_ride_cancelled_by text DEFAULT 'system'::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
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

DO $drift$
DECLARE v_md5 text; v_len integer;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.captain_report_customer_refused(uuid,text)'::regprocedure;
  IF v_md5 IS NULL THEN RAISE EXCEPTION '1229 rollback: captain_report_customer_refused is absent'; END IF;
  -- Pinned to the body 1229 installs, not to a token it contains: a later
  -- migration that re-emitted this body and kept the helper call would otherwise
  -- be overwritten with the pre-1229 text, and this file would report a restore
  -- it did not restore.
  IF v_md5 IS DISTINCT FROM '90cc1164047e2f321ac60b215d8ccacc' OR v_len IS DISTINCT FROM 7134 THEN
    RAISE EXCEPTION '1229 rollback: the installed captain_report_customer_refused body is md5 % length %, not the md5 90cc1164047e2f321ac60b215d8ccacc length 7134 that 1229 wrote; refusing to overwrite a body this file did not install', v_md5, v_len;
  END IF;
END $drift$;

CREATE OR REPLACE FUNCTION public.captain_report_customer_refused(
  p_order_id uuid,
  p_note text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_order public.orders%rowtype;
  v_ride uuid;
  v_driver uuid;
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
  v_fee numeric := 0;
  v_refund numeric := 0;
  v_paid boolean := false;
  v_incident uuid;
  v_credit jsonb;
  v_existing uuid;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  IF p_order_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_REQUEST');
  END IF;
  IF v_note IS NOT NULL AND char_length(v_note) > 300 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOTE_TOO_LONG', 'max', 300);
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;

  -- Only the captain carrying this order may report it. The shared finalizer
  -- clears orders.driver_id when it closes the order, so a second tap from the
  -- same captain arrives with no driver left on the order: the incident's own
  -- reporter is what authorizes that repeat, and nobody else gets it.
  v_driver := v_order.driver_id;
  IF v_driver IS NULL OR NOT EXISTS (
       SELECT 1 FROM public.drivers d
        WHERE d.user_id = v_uid AND d.id = v_driver) THEN
    SELECT i.id INTO v_existing
      FROM public.delivery_incidents i
     WHERE i.order_id = p_order_id AND i.kind = 'customer_refused'
       AND i.reporter_user_id = v_uid
     LIMIT 1;
    IF v_existing IS NOT NULL THEN
      RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_REPORTED',
                                'duplicate', true, 'incident_id', v_existing,
                                'status', v_order.status);
    END IF;
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;

  SELECT r.id INTO v_ride
    FROM public.rides r
   WHERE r.order_id = p_order_id
   ORDER BY r.created_at DESC
   LIMIT 1;
  IF v_ride IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_RIDE');
  END IF;

  -- Idempotent: a second tap answers the first report instead of paying twice.
  SELECT i.id INTO v_existing
    FROM public.delivery_incidents i
   WHERE i.order_id = p_order_id AND i.kind = 'customer_refused'
   LIMIT 1;
  IF v_existing IS NOT NULL THEN
    RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_REPORTED',
                              'duplicate', true, 'incident_id', v_existing,
                              'status', v_order.status);
  END IF;

  IF v_order.status IN ('delivered', 'cancelled') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_REFUSABLE', 'status', v_order.status);
  END IF;
  IF v_order.status <> 'delivering' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE', 'status', v_order.status);
  END IF;

  -- The customer's scan is the only proof of delivery. If it already happened,
  -- the delivery happened: this path must not close the order as a refusal.
  IF EXISTS (SELECT 1 FROM public.delivery_handoff_challenges c
              WHERE c.ride_id = v_ride AND c.stage = 'dropoff'
                AND c.verified_at IS NOT NULL) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'DELIVERY_PROVEN',
                              'status', v_order.status);
  END IF;

  v_fee := greatest(coalesce(v_order.delivery_fee, 0), 0);
  v_refund := greatest(coalesce(v_order.total_amount, 0) - v_fee, 0);
  v_paid := v_order.payment_status = 'paid';

  INSERT INTO public.delivery_incidents
    (ride_id, order_id, reporter_user_id, reporter_role, kind, note, status)
  VALUES (v_ride, p_order_id, v_uid, 'driver', 'customer_refused',
          coalesce(v_note, 'Customer did not take the delivery'), 'open')
  RETURNING id INTO v_incident;

  -- The goods do not come back to the shop's shelf: they left with the captain.
  -- So no restock, and no automatic refund: the delivery fee stays behind.
  -- The return of the goods to the shop is not modelled yet (no return trip, no
  -- restock, no shop credit): that absence is a known gap, not an oversight.
  --
  -- Both sides record the cause as the customer, the ride included: a report
  -- that counts a captain's cancellation rate must not charge him for a
  -- customer's refusal, and he is the one person in this flow who did nothing
  -- wrong.
  PERFORM public._finalize_order_cancel(
    p_order_id, 'customer',
    coalesce(v_note, 'Customer did not take the delivery'),
    false, false, true, 'customer');

  IF v_paid AND v_refund > 0 THEN
    PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);
    v_credit := public._wallet_credit(
      p_user_id := v_order.user_id,
      p_amount := v_refund,
      p_description := 'Refund for order ' || p_order_id::text
                       || ' not taken (delivery fee ' || v_fee::text || ' kept)',
      p_reference_type := 'refund',
      p_reference_id := p_order_id
    );
    IF coalesce((v_credit ->> 'ok')::boolean, false) IS NOT TRUE THEN
      RAISE EXCEPTION 'REFUND_CREDIT_FAILED: %', v_credit;
    END IF;
    UPDATE public.orders
       SET payment_status = 'refunded', updated_at = now()
     WHERE id = p_order_id;
  END IF;

  -- The captain is paid the fee by the platform, and it is a ledger row so the
  -- cost can be totalled: SUM(amount) over this type is what the platform bore.
  IF v_fee > 0 THEN
    INSERT INTO public.driver_earnings
      (driver_id, ride_id, order_id, type, amount, currency, description)
    VALUES (v_driver, v_ride, p_order_id, 'cancellation_compensation', v_fee, 'EGP',
            'Platform-borne trip compensation: the customer did not take the delivery (order '
            || left(p_order_id::text, 8) || ')');
  END IF;

  RETURN jsonb_build_object(
    'ok', true, 'code', 'OK', 'status', 'cancelled',
    'incident_id', v_incident,
    'fee_collected', v_paid,
    'refunded', case when v_paid then v_refund else 0 end,
    'delivery_fee_kept', case when v_paid then v_fee else 0 end,
    'captain_compensation', v_fee,
    'driver_id', v_driver);
END;
$function$;

-- The five bodies above no longer reference the helper, so it can go.
DROP FUNCTION IF EXISTS public._order_refund_credited(uuid);
