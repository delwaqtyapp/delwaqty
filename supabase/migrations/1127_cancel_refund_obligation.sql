-- 1127: cancelling a paid order records the money it owes, instead of losing it.
--
-- WHAT WAS WRONG
--   _finalize_order_cancel credited the refund with PERFORM, so the answer from
--   _wallet_credit was thrown away. When that answer was ok=false - which it
--   already is today for FORBIDDEN_INTERNAL_ONLY, INVALID_AMOUNT, INVALID_USER
--   and IDEMPOTENCY_CONFLICT, and becomes true for every customer account once
--   968 refuses the customer wallet - nothing was credited, nothing was raised,
--   and the order still flipped to payment_status 'refunded'. The platform kept
--   the money, the customer was never told, and no row anywhere said it was
--   owed. cancel_order made it worse: it answered refunded: true because it read
--   the order's status before the attempt.
--
-- WHAT THIS DOES, AND WHY THIS SHAPE
--   Not raise: raising would make cancelling a paid order fail for every
--   customer until a cash path exists, which turns a money hole into an outage.
--   Not stay silent: silence is how the refund disappeared.
--   So the obligation becomes a row. When the credit returns ok=false, this
--   writes a pending refund_requests row for the order - the table the admin
--   refund review already reads - with the failing code in details. It is
--   written only when the credit did NOT land, so a refund that reached the
--   customer can never also look payable in cash.
--
--   payment_status now tells the truth: it flips to 'refunded' only when the
--   credit landed. When it did not, the order stays 'paid', which is what makes
--   the existing review path still reach the row - admin_review_refund refuses
--   unless orders.payment_status = 'paid' (457), so flipping it would have made
--   the recorded obligation unapprovable. That refusal is not loosened here.
--   (admin_review_refund's own body is replaced further down, for the customer
--   path only; the paid check it starts with is untouched.)
--
--   No new table, no loosened CHECK. refund_requests fits as it stands: the
--   order row exists (it is locked two statements up), status defaults to
--   pending, amount > 0 and user_id NOT NULL are guarded by the insert's own
--   exception block, and reason_code 'other' with the cause in details is the
--   honest code for a platform-side obligation - the four codes are all
--   customer complaints.
--
--   The insert cannot take the cancellation down with it. It is wrapped, and if
--   it fails the audit row REFUND_OBLIGATION_AUDIT_ONLY carries the order, the
--   amount, the customer and the failing credit code, so the obligation is still
--   written down in the same transaction. A cancelled paid order always leaves
--   either a reviewable row or an audit row, never nothing.
--
--   cancel_order and merchant_reject_order now answer with what happened:
--   'refund' is 'refunded', 'pending' or 'none', and 'refunded' is recomputed
--   after the finalizer instead of before it.
--
-- COPY: merchant_reject_order's customer wording is NOT changed here. It still
--   says "رجّعنا فلوسك كاملة في محفظتك" whenever the order had been paid, which is
--   wrong once the wallet is retired, but the words are the Owner's to approve and
--   they are parked in their own change until he has seen them. This file keeps
--   613's sentence exactly as 613 writes it, so nothing customer-facing moves with
--   a money fix.
--
-- REVIEW ROUND (the owner's questions, answered in code):
--   * IDEMPOTENCY_CONFLICT is not "nothing was credited". It means a credit for
--     this order already exists under the same reference, at a different amount.
--     Filing the whole total again would pay the order twice, so on that code the
--     obligation is the SHORTFALL (order total minus what the customer has already
--     been credited), and nothing is filed when the shortfall is zero.
--   * One helper, _refund_obligation_record, does credit-or-record for every
--     caller. The finalizer uses it, and so does captain_report_customer_refused
--     (849), which used to call _wallet_credit itself and RAISE
--     REFUND_CREDIT_FAILED when it was refused - under 968 that made a captain's
--     "customer refused" report fail outright on any paid order. It records the
--     obligation instead, and the guard keeps no per-caller exception.
--   * The admin refund review credits a platform obligation under the ORDER's own
--     refund reference, the same key the cancellation used, so the two doors
--     cannot pay one order twice. It refuses with SETTLE_IN_CASH when that order
--     already has a refund credited, and it returns the credit's refusal code
--     instead of raising when the credit is refused (968 refuses every customer,
--     so for a customer that is the expected answer, not a bug).
--   * refund_requests gains obligation_kind. A row with a kind was filed by the
--     platform, not by the customer; request_refund never sets it, so a customer
--     cannot reach the obligation branch by wording a details field.
--   * admin_review_refund no longer raises when a credit is refused, for either
--     kind of request: under 968 that raise is every customer refund. The
--     request stays pending, the refusal is named, and cash is the way out.
--   * the audit-only fallback is readable (admin_list_refund_obligation_audits)
--     and counted on the refunds list, because an audit row nobody reads is not
--     an obligation.
--   * A pgTAP test fails if a caller of _finalize_order_cancel passes
--     p_refund => false without also recording the obligation itself. That is the
--     invariant, not the current set of callers.

-- DEPENDS ON: 457 (refund_requests, admin_review_refund,
--   admin_list_refund_requests), 601 (_wallet_credit, _finalize_order_cancel),
--   503 (cancel_order), 613 (merchant_reject_order), 840, 849
--   (captain_report_customer_refused).
--   Nothing here rewrites what 968 does; it branches on ok=false, so it does not
--   care which refusal code 968 ends up returning.
-- ROLLBACK: supabase/rollback/1127_cancel_refund_obligation_rollback.sql restores
--   the six bodies this file replaces, exactly as the migrations that own them
--   write them (601 _finalize_order_cancel - 840 only ALTERs its search_path and
--   carries no body - 503 cancel_order, 613
--   merchant_reject_order, 601 admin_review_refund, 457
--   admin_list_refund_requests, 849 captain_report_customer_refused), and drops
--   what this file added. All six source migrations are at or below 877, so that
--   rollback is a faithful restore on production at 877 as well as on master.
--   Running it REOPENS THE HOLE this file closes - a cancelled paid order marked
--   refunded with nothing owed written down - so it is a bad-deploy escape, not
--   a state to stay in.
-- SEE ALSO: 977 (the insurance payout, admin_settle_customer_refund_from_
--   merchant_insurance) is its own change. It shares refund_requests with this
--   one and needs nothing from it, so either order works.
-- NEVER EXECUTED: 1127_cancel_refund_obligation_test.sql has not run anywhere.
--   There is no PostgreSQL server on the machine it was written on, only the
--   client; it is checked by parsing and by the repo's linters. CI is its first
--   real run, and the fixture is the first thing to look at if it fails.

DO $a0$
BEGIN
  IF to_regclass('public.refund_requests') IS NULL THEN
    RAISE EXCEPTION '1127 A0: refund_requests is missing; 457 must land first';
  END IF;
  IF to_regprocedure('public._wallet_credit(uuid,numeric,text,text,uuid)') IS NULL THEN
    RAISE EXCEPTION '1127 A0: _wallet_credit is missing; 601 must land first';
  END IF;
  IF to_regprocedure('public._finalize_order_cancel(uuid,text,text,boolean,boolean,boolean,text)') IS NULL
     OR to_regprocedure('public.cancel_order(uuid,text)') IS NULL
     OR to_regprocedure('public.merchant_reject_order(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '1127 A0: a function this migration replaces is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'refund_requests'
                    AND column_name = 'reason_code') THEN
    RAISE EXCEPTION '1127 A0: refund_requests.reason_code is missing; 457 must land first';
  END IF;
END
$a0$;

-- ─────────── the obligation row, and the one helper that writes it ────────
-- A platform obligation is a refund_requests row the platform filed, not the
-- customer. The column is how the admin door tells the two apart without
-- matching on free text the customer can write.
ALTER TABLE public.refund_requests ADD COLUMN IF NOT EXISTS obligation_kind text;
DO $kind$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint c JOIN pg_class r ON r.oid = c.conrelid
                  WHERE r.relname = 'refund_requests'
                    AND c.conname = 'refund_requests_obligation_kind_chk') THEN
    ALTER TABLE public.refund_requests
      ADD CONSTRAINT refund_requests_obligation_kind_chk
      CHECK (obligation_kind IS NULL OR obligation_kind = 'cancel_refund');
  END IF;
END
$kind$;
COMMENT ON COLUMN public.refund_requests.obligation_kind IS
  '1127: non-null only when the platform owes this money. The only value today is cancel_refund: a cancelled paid order whose refund credit was refused. Such a row credits under the order''s own refund reference, so the cancellation and the admin approval can never pay the same order twice. NULL for a customer-initiated request, which keeps its own reference and its own behaviour.';

CREATE OR REPLACE FUNCTION public._refund_obligation_record(
  p_order_id uuid, p_user_id uuid, p_amount numeric, p_context text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_credit jsonb;
  v_code text;
  v_already numeric := 0;
  v_owed numeric;
  v_rows integer := 0;
  v_recorded boolean := false;
  v_live_status text;
  v_live_id uuid;
  v_error text;
begin
  if p_order_id is null or p_user_id is null then
    return jsonb_build_object('refunded', false, 'recorded', false, 'code', 'INVALID_ARGUMENT');
  end if;
  if p_amount is null or round(p_amount, 2) <= 0 then
    return jsonb_build_object('refunded', false, 'recorded', false, 'code', 'INVALID_AMOUNT');
  end if;

  PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);
  v_credit := public._wallet_credit(
    p_user_id := p_user_id,
    p_amount := round(p_amount, 2),
    p_description := 'Refund for cancelled order ' || p_order_id::text,
    p_reference_type := 'refund',
    p_reference_id := p_order_id);

  if coalesce((v_credit ->> 'ok')::boolean, false) then
    return jsonb_build_object('refunded', true, 'recorded', false, 'code', 'OK',
                              'amount', round(p_amount, 2), 'already_credited', 0, 'owed', 0);
  end if;

  v_code := coalesce(v_credit ->> 'code', 'NO_ANSWER');

  -- 1127: IDEMPOTENCY_CONFLICT means money already moved for this order under
  -- this reference, at a different amount. What is still owed is the shortfall,
  -- never the whole total again.
  if v_code = 'IDEMPOTENCY_CONFLICT' then
    select coalesce(sum(t.amount), 0) into v_already
      from public.wallet_transactions t
      join public.wallets w on w.id = t.wallet_id
     where w.user_id = p_user_id
       and t.type = 'credit'
       and t.reference_type = 'refund'
       and t.reference_id = p_order_id;
    v_owed := greatest(round(p_amount - v_already, 2), 0);
  else
    v_owed := round(p_amount, 2);
  end if;

  if v_owed > 0 then
    begin
      insert into public.refund_requests
        (order_id, user_id, amount, reason_code, details, obligation_kind)
      values (p_order_id, p_user_id, v_owed, 'other',
              left(coalesce(nullif(btrim(p_context), ''), 'Order cancelled')
                   || ': refund not credited (' || v_code || ').', 500),
              'cancel_refund')
      on conflict do nothing;
      get diagnostics v_rows = row_count;
    exception when others then
      v_rows := 0;
      v_error := SQLERRM;
    end;
  end if;

  -- 1127 review: what makes the obligation "on the queue" is a PENDING row, not
  -- any live row. An APPROVED row means the customer was already paid, so
  -- counting it as queued would report work that is not there - and an audit line
  -- saying REFUND_OBLIGATION_RECORDED when nothing was written is the exact
  -- failure this migration exists to end. When an approved row is what is in the
  -- way, the shortfall that could not be filed is named in its own audit action so
  -- the gap stays visible instead of disappearing into a conflict clause.
  select r.status, r.id into v_live_status, v_live_id
    from public.refund_requests r
   where r.order_id = p_order_id and r.status in ('pending', 'approved')
   order by (r.status = 'pending') desc, r.created_at
   limit 1;

  v_recorded := v_rows > 0 or v_live_status = 'pending';

  perform public.write_audit(
    case when v_recorded then 'REFUND_OBLIGATION_RECORDED'
         when v_live_status = 'approved' and v_owed > 0
              then 'REFUND_OBLIGATION_UNRECORDED_SHORTFALL'
         else 'REFUND_OBLIGATION_AUDIT_ONLY' end,
    'orders', p_order_id::text,
    jsonb_build_object('amount', round(p_amount, 2), 'already_credited', v_already,
                       'owed', v_owed, 'user_id', p_user_id, 'credit_code', v_code,
                       'recorded', v_recorded, 'insert_error', v_error,
                       'live_request_id', v_live_id, 'live_request_status', v_live_status,
                       'unrecorded_owed',
                       case when v_live_status = 'approved' and v_owed > 0
                            then v_owed else 0 end,
                       'context', p_context));

  return jsonb_build_object('refunded', false, 'recorded', v_recorded, 'code', v_code,
                            'amount', round(p_amount, 2), 'already_credited', v_already,
                            'owed', v_owed);
end;
$function$;
REVOKE ALL ON FUNCTION public._refund_obligation_record(uuid, uuid, numeric, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._refund_obligation_record(uuid, uuid, numeric, text) TO service_role;

-- ─────────── the finalizer: keep the answer, record the obligation ────────
CREATE OR REPLACE FUNCTION public._finalize_order_cancel(p_order_id uuid, p_actor text, p_reason text, p_restock boolean DEFAULT true, p_refund boolean DEFAULT true, p_release_coupon boolean DEFAULT true, p_ride_cancelled_by text DEFAULT 'system'::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_order public.orders%rowtype;
  v_res jsonb;
  v_refunded boolean := false;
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
    -- 1127: one helper credits, or records what is owed, and returns what
    -- happened. The answer is never thrown away again, and it is the same
    -- helper 849 uses, so a second caller cannot grow a second behaviour.
    v_res := public._refund_obligation_record(
      p_order_id, v_order.user_id, v_order.total_amount, 'Order cancelled');
    v_refunded := coalesce((v_res ->> 'refunded')::boolean, false);
  end if;

  update public.orders
     set status = 'cancelled',
         cancelled_reason = p_reason,
         cancelled_by = p_actor,
         cancelled_at = now(),
         payment_status = case when v_refunded then 'refunded' else payment_status end,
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

CREATE OR REPLACE FUNCTION public.cancel_order(p_order_id uuid, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_order public.orders%rowtype;
  v_uid uuid := auth.uid();
  v_suspend_after boolean := false;
  v_refunded boolean := false;
  v_actor uuid;
  v_suspension_days integer;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  end if;

  select * into v_order from public.orders where id = p_order_id for update;
  if v_order.id is null then
    return jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  end if;

  if v_order.user_id is distinct from v_uid and not (public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(v_order.merchant_id))) AND public.admin_has_permission('ORDER_CANCEL')) then
    return jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  end if;

  if v_order.status in ('delivered', 'cancelled') then
    return jsonb_build_object('ok', false, 'code', 'NOT_CANCELLABLE', 'status', v_order.status);
  end if;

  -- Customer self-cancel policy (owner-confirmed 2026-11-21, mig 185):
  -- no solo-cancel once the order is out for delivery, and a MONTHLY
  -- allowance of 2 customer cancels (Cairo calendar month; further cancels
  -- go through merchant/support).
  if v_uid = v_order.user_id and not (public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(v_order.merchant_id))) AND public.admin_has_permission('ORDER_CANCEL')) then
    if v_order.status = 'delivering' then
      return jsonb_build_object('ok', false, 'code', 'OUT_FOR_DELIVERY', 'status', v_order.status);
    end if;
    -- 188: the 3rd monthly cancel EXECUTES and triggers a suspension
    -- (length configurable by the owner since 393); it is not blocked.
    if (select count(*) from public.orders
         where user_id = v_uid and cancelled_by = 'customer'
           and cancelled_at >= date_trunc('month', now() at time zone 'Africa/Cairo') at time zone 'Africa/Cairo') >= 2 then
      v_suspend_after := true;
    end if;
  end if;

  -- 194: shared finalizer owns stock/coupon/refund/order+ride cancellation.
  perform public._finalize_order_cancel(
    p_order_id,
    case when v_uid = v_order.user_id then 'customer' else 'admin' end,
    coalesce(p_reason, v_order.cancelled_reason, 'Order cancelled'),
    true, true, true,
    case when v_uid is distinct from v_order.user_id then 'system' else 'rider' end);

  -- 1127: report what actually happened to the money. Until now 'refunded' was
  -- the order's status before the attempt, so a refused credit still answered
  -- refunded: true and the client told the customer the money was back.
  select (o.payment_status = 'refunded') into v_refunded
    from public.orders o where o.id = p_order_id;

  -- Driver and merchant cancel notices come from the notify_order_events trigger (status -> cancelled), not from here:
  -- sending them here as well produced two pushes per cancel.

  -- 188/393: suspension after the 3rd monthly cancel. The duration comes
  -- from platform_settings.cancel_suspension_days (owner-only, default 5);
  -- the moderation engine owns account_status. The message routes the
  -- customer to in-app support to understand the repeated cancellations.
  if v_suspend_after then
    v_actor := coalesce(
      (select id from public.users where role = 'owner' order by created_at limit 1),
      v_order.user_id);
    v_suspension_days := coalesce(
      (select ps.cancel_suspension_days
         from public.platform_settings ps
        where ps.id = 'default'),
      5);
    perform public._member_exec_sanction(
      v_actor, v_order.user_id, 'suspension',
      'تجاوز سماحية الإلغاء الشهرية (إلغاء ثالث خلال شهر واحد)', v_suspension_days);
    insert into public.notifications (user_id, title, body, type, data, deep_link, send_push)
    values (v_order.user_id,
            'تم إيقاف حسابك ' || v_suspension_days || ' يوم',
            'تم تنفيذ إلغاء الطلب، لكن ده ثالث إلغاء ليك هذا الشهر (السماحية: 2). اتوقف حسابك ' || v_suspension_days || ' يوم. تواصل مع الدعم من التطبيق عشان تفهم سبب تكرار الإلغاء وإزاي تتجنب الإيقاف مرة تانية.',
            'account',
            jsonb_build_object('event', 'cancel_suspension', 'order_id', v_order.id,
                               'duration_days', v_suspension_days),
            '/support',
            true);
    return jsonb_build_object('ok', true, 'code', 'OK', 'status', 'cancelled',
                              'refunded', v_refunded, 'refund',
                              case when v_refunded then 'refunded'
                                   when v_order.payment_status = 'paid' then 'pending'
                                   else 'none' end,
                              'suspended', true,
                              'suspension_days', v_suspension_days);
  end if;

  return jsonb_build_object('ok', true, 'code', 'OK', 'status', 'cancelled',
                            'refunded', v_refunded, 'refund',
                            case when v_refunded then 'refunded'
                                 when v_order.payment_status = 'paid' then 'pending'
                                 else 'none' end);
end;
$function$;

CREATE OR REPLACE FUNCTION public.merchant_reject_order(p_order_id uuid, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_uid uuid := auth.uid();
  v_order public.orders%rowtype;
  v_short text;
  v_owner boolean;
  v_refunded boolean := false;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  end if;
  select * into v_order from public.orders where id = p_order_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  end if;
  -- 613: the admin path inside is_merchant_owner() (regional write scope)
  -- now also needs ORDER_CANCEL, matching cancel_order (503). The real
  -- merchant owner path is unchanged.
  v_owner := EXISTS (
    SELECT 1 FROM public.merchants m
     WHERE m.id = v_order.merchant_id AND m.owner_user_id = v_uid);
  if not v_owner
     and not (public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(v_order.merchant_id)))
              and public.admin_has_permission('ORDER_CANCEL')) then
    return jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  end if;
  if v_order.status <> 'pending' then
    return jsonb_build_object('ok', false, 'code', 'NOT_PENDING', 'status', v_order.status);
  end if;

  perform public._finalize_order_cancel(
    p_order_id, 'merchant',
    coalesce(nullif(btrim(p_reason), ''), 'رفض المتجر الطلب'),
    true, true, true, 'system');

  -- 1127: whether the money actually went back, not whether the order had been
  -- paid before the attempt.
  select (o.payment_status = 'refunded') into v_refunded
    from public.orders o where o.id = p_order_id;

  v_short := right(p_order_id::text, 6);
  insert into public.notifications (user_id, title, body, type, data, send_push)
  values (v_order.user_id,
          'المتجر اعتذر عن طلبك',
          'المتجر اعتذر عن تنفيذ الطلب رقم ' || v_short || '.' ||
            case when v_order.payment_status = 'paid'
                 then ' رجّعنا فلوسك كاملة في محفظتك.' else '' end ||
            case when v_order.coupon_id is not null
                 then ' والكوبون اللي استخدمته رجعلك تاني.' else '' end,
          'order',
          jsonb_build_object('order_id', p_order_id, 'status', 'cancelled',
                             'reason', 'merchant_rejected'),
          true);
  return jsonb_build_object('ok', true, 'code', 'OK', 'status', 'cancelled', 'refund',
                            case when v_refunded then 'refunded'
                                 when v_order.payment_status = 'paid' then 'pending'
                                 else 'none' end);
end;
$function$;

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

  -- 1127: one double-payment guard for both kinds of request, then the credit
  -- under the right reference. A platform obligation uses the order's own refund
  -- reference - the key the cancellation used - so the two doors cannot pay one
  -- order twice. A customer request keeps its own reference, so partial refunds
  -- keep working.
  SELECT coalesce(sum(t.amount), 0) INTO v_already
    FROM public.wallet_transactions t
    JOIN public.wallets w ON w.id = t.wallet_id
   WHERE w.user_id = v_req.user_id AND t.type = 'credit'
     AND t.reference_type = 'refund' AND t.reference_id = v_req.order_id;
  -- 1127 review, the cross-door invariant, written down because nothing enforces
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
    -- 1127: no raise, for either kind. Under 968 every customer credit is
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
  -- 1127: for a platform obligation, the order is whole when what was already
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
  v_res jsonb;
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

  -- 1127: the refund goes through the same helper the cancellation uses, so a
  -- refused credit becomes a recorded obligation instead of an exception. Until
  -- now this RAISEd REFUND_CREDIT_FAILED, which under 968 rolled the whole
  -- report back: a captain could not report "customer refused" on a paid order
  -- at all, and the incident row, the cancellation and his compensation all
  -- disappeared with it.
  IF v_paid AND v_refund > 0 THEN
    v_res := public._refund_obligation_record(
      p_order_id, v_order.user_id, v_refund, 'Customer did not take the delivery');
    IF coalesce((v_res ->> 'refunded')::boolean, false) THEN
      UPDATE public.orders
         SET payment_status = 'refunded', updated_at = now()
       WHERE id = p_order_id;
    END IF;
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
    'refunded', case when v_paid and coalesce((v_res ->> 'refunded')::boolean, false)
                     then v_refund else 0 end,
    'refund', case when not v_paid or v_refund <= 0 then 'none'
                  when coalesce((v_res ->> 'refunded')::boolean, false) then 'refunded'
                  else 'pending' end,
    'delivery_fee_kept', case when v_paid then v_fee else 0 end,
    'captain_compensation', v_fee,
    'driver_id', v_driver);
END;
$function$;
REVOKE ALL ON FUNCTION public.captain_report_customer_refused(uuid, text) FROM PUBLIC, anon;

-- ─────────── the audit-only rows: readable, and counted where they matter ───
-- _refund_obligation_record can only fall back to an audit row when the
-- refund_requests insert itself fails. That row is the durable trace, but an
-- audit row nobody reads is not an obligation, so it gets a door: one read RPC
-- for the reviewer who already holds review_refund, and a count on the list he
-- already opens.
CREATE OR REPLACE FUNCTION public.admin_list_refund_obligation_audits(p_limit integer DEFAULT 50)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER STABLE
SET search_path TO 'public', 'pg_temp' AS $$
DECLARE v_count integer;
BEGIN
  IF auth.uid() IS NULL OR NOT public.has_financial_permission(auth.uid(), 'review_refund') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  SELECT count(*) INTO v_count FROM public.activity_logs a
   WHERE a.action IN ('REFUND_OBLIGATION_AUDIT_ONLY','REFUND_OBLIGATION_UNRECORDED_SHORTFALL');
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'count', v_count, 'rows', coalesce((
    SELECT jsonb_agg(to_jsonb(x) ORDER BY x.at DESC) FROM (
      SELECT a.id, a.resource_id AS order_id, a."timestamp" AS at, a.details,
             a.details ->> 'credit_code' AS credit_code,
             a.details ->> 'owed' AS owed,
             a.details ->> 'user_id' AS user_id,
             a.details ->> 'insert_error' AS insert_error,
             a.action,
             a.details ->> 'live_request_id' AS live_request_id,
             a.details ->> 'unrecorded_owed' AS unrecorded_owed
        FROM public.activity_logs a
       WHERE a.action IN ('REFUND_OBLIGATION_AUDIT_ONLY','REFUND_OBLIGATION_UNRECORDED_SHORTFALL')
       ORDER BY a."timestamp" DESC
       LIMIT least(greatest(coalesce(p_limit, 50), 1), 200)) x), '[]'::jsonb));
END $$;
REVOKE ALL ON FUNCTION public.admin_list_refund_obligation_audits(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_refund_obligation_audits(integer) TO authenticated, service_role;

-- The list the reviewer already opens now carries the count, so the fallback is
-- seen next to the rows it belongs with instead of in a place nobody visits.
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

DO $post$
BEGIN
  IF to_regprocedure('public._finalize_order_cancel(uuid,text,text,boolean,boolean,boolean,text)') IS NULL
     OR to_regprocedure('public.cancel_order(uuid,text)') IS NULL
     OR to_regprocedure('public.merchant_reject_order(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '1127 postcheck: a function was not replaced';
  END IF;
  IF has_function_privilege('anon', 'public.cancel_order(uuid,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '1127 postcheck: anon can cancel an order';
  END IF;
  IF to_regprocedure('public._refund_obligation_record(uuid,uuid,numeric,text)') IS NULL THEN
    RAISE EXCEPTION '1127 postcheck: the obligation helper is missing';
  END IF;
  IF has_function_privilege('anon', 'public._refund_obligation_record(uuid,uuid,numeric,text)', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public._refund_obligation_record(uuid,uuid,numeric,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '1127 postcheck: an API role can write an obligation directly';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'refund_requests'
                    AND column_name = 'obligation_kind') THEN
    RAISE EXCEPTION '1127 postcheck: refund_requests.obligation_kind was not added';
  END IF;
  IF to_regprocedure('public.captain_report_customer_refused(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '1127 postcheck: the captain report was not replaced';
  END IF;
  RAISE NOTICE '1127 postcheck: a refused refund leaves a reviewable row, and payment_status stops lying';
END
$post$;
