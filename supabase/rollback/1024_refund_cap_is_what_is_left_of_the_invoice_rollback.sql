-- 1024_refund_cap_is_what_is_left_of_the_invoice_rollback.sql
--
-- Undoes 1024. Restores the four bodies 1024 replaced (601's two, 749's settle, and 849's
-- captain_report_customer_refused), measured on PostgreSQL 16.2 at the pins 1024 records as its
-- pre-pins, and drops public.refundable_remaining.
--
-- Order matters: the writers are restored before the function is dropped, because they are
-- what calls it. The guard refuses to run on a database where the bodies are not the ones
-- 1024 installed, so a rollback cannot quietly undo a later file's work.
--
-- After this runs, supabase/tests/1024_refund_cap_is_what_is_left_of_the_invoice_test.sql is
-- red again: the 130.00 on a 100.00 invoice is back.
--
-- AND SO IS THE REFUSAL WRITER'S HOLE, WHICH IS WHY THIS FILE REFUSES ON SOME DATABASES. The
-- cancel body restored below credits orders.total_amount whenever the order is paid and open,
-- without asking what has already been returned. That is the pre-1024 behaviour this file is
-- for, and on an order that already carries a refund_payout - or a wallet credit for the same
-- order - it returns the invoice twice. Measured on PostgreSQL 16.2 at 7b2a9be9: settle 50.00 of
-- a 100.00 invoice, then cancel with the refund on, and the customer holds 150.00 against a
-- 100.00 invoice.
--
-- So the guard below counts those orders before anything is replaced. If any exist it refuses,
-- prints the query and the orders, and names the reconcile step: finish or close those orders
-- first (the refund they are owed is still payable through admin_review_refund while
-- refundable_remaining exists), then roll back. An operator who has to roll back during an
-- incident anyway can say so in the same session:
--     SET LOCAL delwaqty.rollback_1024_partly_refunded = 'acknowledged';
-- and the file proceeds with a WARNING that names the orders. The setting is transaction-local,
-- so it cannot outlive the session that used it.
SET lock_timeout = '5s';

DO $guard$
DECLARE
  v_review constant text := 'public.admin_review_refund(uuid,boolean,text,numeric)';
  v_cancel constant text := 'public._finalize_order_cancel(uuid,text,text,boolean,boolean,boolean,text)';
  v_settle constant text := 'public.admin_settle_customer_refund_from_merchant_insurance(uuid,numeric,text)';
  v_refuse constant text := 'public.captain_report_customer_refused(uuid,text)';
  v_src text;
  v_cfg text[];
BEGIN
  IF to_regprocedure('public.refundable_remaining(uuid)') IS NULL THEN
    RAISE EXCEPTION '1024 rollback aborted: public.refundable_remaining is not installed, so this database is not carrying 1024';
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure(v_review);
  IF md5(v_src) IS DISTINCT FROM '1949be255fdfbebf1f1bb16f3003f909' OR length(v_src) <> 4178 THEN
    RAISE EXCEPTION '1024 rollback aborted: admin_review_refund is not the body 1024 installed (live md5 %, length %). A later file has replaced it; rolling 1024 back over that would undo work this file never did', md5(v_src), length(v_src);
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure(v_cancel);
  IF md5(v_src) IS DISTINCT FROM '2e58e69b657b49c8c4a739e7b5ea2d62' OR length(v_src) <> 3796 THEN
    RAISE EXCEPTION '1024 rollback aborted: _finalize_order_cancel is not the body 1024 installed (live md5 %, length %)', md5(v_src), length(v_src);
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure(v_settle);
  IF md5(v_src) IS DISTINCT FROM '2c5fb0d4d39842d4d82f69a840048304' OR length(v_src) <> 6254 THEN
    RAISE EXCEPTION '1024 rollback aborted: admin_settle_customer_refund_from_merchant_insurance is not the body 1024 installed (live md5 %, length %)', md5(v_src), length(v_src);
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure(v_refuse);
  IF md5(v_src) IS DISTINCT FROM 'db62f097c8ba83faa5cfe2609bb4e1de' OR length(v_src) <> 7404 THEN
    RAISE EXCEPTION '1024 rollback aborted: captain_report_customer_refused is not the body 1024 installed (live md5 %, length %). A later file has replaced it; rolling 1024 back over that would restore a body that credits the invoice less the fee with no bound at all', md5(v_src), length(v_src);
  END IF;

  -- A body hash does not cover what a CREATE OR REPLACE resets: a later file can change the
  -- search path or the security-definer flag without touching a byte of the body, and restoring
  -- over it would silently undo that. 840 is exactly this shape (it hardened the search path),
  -- so the configuration is checked, not assumed from the source text.
  FOR v_src IN SELECT unnest(ARRAY[v_review, v_cancel, v_settle, v_refuse]) LOOP
    SELECT proconfig INTO v_cfg FROM pg_proc WHERE oid = to_regprocedure(v_src);
    IF v_cfg IS DISTINCT FROM ARRAY['search_path=public, pg_temp'] THEN
      RAISE EXCEPTION '1024 rollback aborted: % carries proconfig % , not the search path 1024 installed (public, pg_temp). A later file changed its configuration; re-measure and update this guard', v_src, coalesce(v_cfg::text, 'null');
    END IF;
  END LOOP;
END
$guard$;

-- The hazard this rollback would re-open, counted before anything is replaced. The restored
-- cancel body credits orders.total_amount whenever the order is paid and open, so an order that
-- has already had money returned against it gets the invoice a second time on its next cancel.
DO $hazard$
DECLARE
  v_n integer;
  v_examined integer;
  v_list text;
  v_ack text := current_setting('delwaqty.rollback_1024_partly_refunded', true);
BEGIN
  -- 1024 rollback: hold every table the scan reads for the rest of this transaction, so a
  -- refund write cannot commit between the count and the restores. SHARE ROW EXCLUSIVE
  -- conflicts with the ROW EXCLUSIVE an INSERT or UPDATE takes, so a writer waits here
  -- rather than landing behind the guard's back. The 5s lock_timeout set above turns a
  -- conflict into an abort before anything is replaced, which is the safe direction.
  LOCK TABLE public.orders, public.refund_requests, public.wallet_transactions,
             public.merchant_insurance_ledger IN SHARE ROW EXCLUSIVE MODE;

  -- Every paid order with money already returned is in scope, whatever its status. Both restored
  -- writers gate on payment_status, not on status: admin_review_refund approves a pending
  -- request on any paid order, and the settle writer pays out on any paid order. So a delivered
  -- order, and equally a cancelled one whose payment_status is still paid because only part of
  -- its invoice came back, can both be paid again after this rollback. Filtering on status here
  -- was the defect: it read a column that does not distinguish the case the guard cares about.
  SELECT count(*) FILTER (WHERE o.payment_status = 'paid' AND x.returned > 0),
         count(*),
         string_agg(format('order %s: total %s, already returned %s, status %s, payment %s',
                           o.id, o.total_amount, x.returned, o.status, o.payment_status),
                    ' | ' ORDER BY o.id)
           FILTER (WHERE o.payment_status = 'paid' AND x.returned > 0)
    INTO v_n, v_examined, v_list
    FROM public.orders o
    CROSS JOIN LATERAL (
      SELECT coalesce((SELECT sum(wt.amount)
                         FROM public.wallet_transactions wt
                         JOIN public.wallets w ON w.id = wt.wallet_id
                        WHERE w.user_id = o.user_id AND wt.type = 'credit'
                          AND ( (wt.reference_type = 'refund' AND wt.reference_id = o.id)
                             OR (wt.reference_type = 'refund_request'
                                 AND wt.reference_id IN (SELECT r.id FROM public.refund_requests r WHERE r.order_id = o.id)) )), 0)
           + coalesce((SELECT -sum(l.amount)
                         FROM public.merchant_insurance_ledger l
                        WHERE l.order_id = o.id AND l.kind = 'refund_payout'), 0) AS returned
    ) x
   WHERE true;

  -- examined is printed whether or not anything matched: a scan that only speaks when it
  -- finds something cannot be told apart from one that never looked.
  IF v_n > 0 AND coalesce(v_ack, '') IS DISTINCT FROM 'acknowledged' THEN
    RAISE EXCEPTION '1024 rollback aborted: % of % examined order(s) are paid and have already had money returned against them. The writers this rollback restores do not deduct what was already returned, so the next refund on any of them pays the invoice again - measured: 150.00 returned on a 100.00 invoice. Reconcile or close them first: their remaining refund is still payable through admin_review_refund while refundable_remaining exists. Orders: %. To roll back anyway, accepting that a later refund credits those orders twice, run SET LOCAL delwaqty.rollback_1024_partly_refunded = ''acknowledged'' in the same session.', v_n, v_examined, v_list;
  END IF;
  IF v_n > 0 THEN
    RAISE WARNING '1024 rollback: % of % examined order(s) already partly refunded; proceeding on the operator''s acknowledgement. A later refund on any of them credits the invoice total again: %', v_n, v_examined, v_list;
  ELSE
    RAISE NOTICE '1024 rollback: hazard scan examined % order(s) and matched none', v_examined;
  END IF;
END
$hazard$;

CREATE OR REPLACE FUNCTION public.admin_review_refund(
  p_request_id uuid, p_approve boolean, p_note text DEFAULT NULL, p_amount numeric DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_req public.refund_requests%rowtype;
  v_order public.orders%rowtype;
  v_amount numeric;
  v_remaining numeric;   -- 1024 rollback: what is left of the invoice, computed here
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
  -- 1024 rollback: what is left of the invoice, computed here rather than read from the
  -- refundable-remaining helper, because this file drops that function and a restored writer
  -- cannot depend on something the rollback itself removes. Same arithmetic, inline: the
  -- invoice, less every refund credited back to this customer for this order, less what the
  -- merchant insurance has already paid out on it. If someone wants to factor this into a
  -- helper, the helper would have to outlive the rollback. It does not.
  SELECT round(GREATEST(o.total_amount
                        - COALESCE((SELECT sum(wt.amount)
                                      FROM public.wallet_transactions wt
                                      JOIN public.wallets w ON w.id = wt.wallet_id
                                     WHERE w.user_id = o.user_id
                                       AND wt.type = 'credit'
                                       AND ( (wt.reference_type = 'refund' AND wt.reference_id = o.id)
                                          OR (wt.reference_type = 'refund_request'
                                              AND wt.reference_id IN (SELECT r.id FROM public.refund_requests r WHERE r.order_id = o.id)) )), 0)
                        - COALESCE((SELECT -sum(l.amount)
                                      FROM public.merchant_insurance_ledger l
                                     WHERE l.order_id = o.id AND l.kind = 'refund_payout'), 0), 0), 2)
    INTO v_remaining
    FROM public.orders o WHERE o.id = v_order.id;

  v_amount := round(coalesce(p_amount, v_req.amount), 2);
  IF v_amount <= 0 OR v_amount > v_remaining THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT', 'max', v_remaining);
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
  -- Flip the order only when nothing is left of the invoice. The pre-1024 rule compared the
  -- amount with the invoice total, which is the same thing only when nothing was returned
  -- before; on an order that had already returned part of its invoice it left the order paid
  -- after the final refund, inviting one more.
  IF v_amount >= v_remaining THEN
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

-- 849's body, back exactly as 849 wrote it: the credit is the invoice less the fee with no bound,
-- which is the state 1024 found.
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

-- The drop is last and it is not blind: PostgreSQL does not track a function body's dependencies,
-- so DROP FUNCTION succeeds while any body that still calls it starts failing at run time. Every
-- body is scanned for the name before it goes.
DO $scan$
DECLARE
  v_oid oid;
  v_hits text;
BEGIN
  SELECT string_agg(p.oid::regprocedure::text, ', ' ORDER BY p.oid::regprocedure::text) INTO v_hits
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname NOT IN ('pg_catalog', 'information_schema')
     -- position() on lower(prosrc), not ILIKE: in a LIKE pattern an underscore matches any single
     -- character, so '%refundable_remaining%' also matches the phrase "refundable-remaining" inside
     -- a comment and this scan refused a database whose bodies were clean. And position() alone is
     -- case-sensitive, so an upper-cased call would have slipped through; the name is normalised
     -- before it is searched for.
     AND position('refundable_remaining' in lower(p.prosrc)) > 0;
  IF v_hits IS NOT NULL THEN
    RAISE EXCEPTION '1024 rollback aborted: refundable_remaining is still referenced by %, so dropping it would leave a body that fails at run time. Restore or re-point that body first', v_hits;
  END IF;
END
$scan$;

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
  IF md5(v_src) IS DISTINCT FROM 'ff8e394a2619dc24e1fdff4ea7debf02' OR length(v_src) <> 5650 THEN
    RAISE EXCEPTION '1024 rollback: admin_review_refund did not come back to its pre-1024 body (live md5 %, length %)', md5(v_src), length(v_src);
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure('public.captain_report_customer_refused(uuid,text)');
  IF md5(v_src) IS DISTINCT FROM '39ef09af93cea223ebc1c79889483e7b' OR length(v_src) <> 6068 THEN
    RAISE EXCEPTION '1024 rollback: captain_report_customer_refused did not come back to 849''s body (live md5 %, length %)', md5(v_src), length(v_src);
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure(v_cancel);
  IF md5(v_src) IS DISTINCT FROM '7fdfe2949adbf9d94669acb21c274e71' OR length(v_src) <> 3151 THEN
    RAISE EXCEPTION '1024 rollback: _finalize_order_cancel did not come back to its pre-1024 body (live md5 %, length %)', md5(v_src), length(v_src);
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure(v_settle);
  IF md5(v_src) IS DISTINCT FROM '3d3461957e8a21343368b19b98d048fe' OR length(v_src) <> 4833 THEN
    RAISE EXCEPTION '1024 rollback: admin_settle_customer_refund_from_merchant_insurance did not come back to its pre-1024 body (live md5 %, length %)', md5(v_src), length(v_src);
  END IF;
  IF position('refundable_remaining' IN v_src) > 0 THEN
    RAISE EXCEPTION '1024 rollback: the restored insurance settle still calls refundable_remaining, which no longer exists';
  END IF;
END
$verify$;
