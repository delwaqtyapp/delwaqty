-- 750: ready-order close fix (Round 5 critical finding R5-OF-02, ADR-175).
--
-- ROOT CAUSE (verified on live master 45c8c582, 2026-12-05):
-- A `ready` order could be closed by nobody except the customer or an admin
-- using the generic update_order_status path, and the admin path recorded the
-- cancel as the CUSTOMER's. Three defects:
--
-- (1) MERCHANT HAS NO CANCEL PATH AFTER CONFIRMATION. merchant_reject_order
--     (live body: migration 613) is pending-only: any other status returns
--     NOT_PENDING. A direct PATCH status=cancelled is refused by the
--     orders_guard_sensitive trigger (live body: migration 503), which allows
--     only the forward kitchen pairs pending->confirmed->preparing->ready->
--     delivering and raises 'unsupported order status transition:
--     ready -> cancelled'. The trigger is BY DESIGN (order fields are managed
--     by the order RPCs), so the fix is RPC-level, not opening PATCH.
--     A merchant who confirmed and then cannot fulfil had NO way to close
--     the order. Only the customer (cancel_order) or an admin
--     (update_order_status -> cancel_order) could.
-- (2) ADMIN CANCEL MISATTRIBUTES THE ACTOR (R5-N02). update_order_status
--     (503) routes admin cancels to cancel_order(p_order_id,
--     'Cancelled by admin'). cancel_order (503) decides the actor by uid
--     comparison: `case when v_uid = v_order.user_id then 'customer' else
--     'admin' end`. When the admin IS the same account as the customer —
--     exactly the sim-customer test admin (country_admin AND the test
--     customer) — the row records cancelled_by='customer' with
--     cancelled_reason='Cancelled by admin'. The merchant is then told
--     "The customer cancelled order ..." (notify_order_events, 503), and the
--     customer's monthly self-cancel allowance (2; 3rd suspends 5 days,
--     mig 185/188/393) counts rows with cancelled_by='customer' — so the 3
--     admin cancels on 2026-12-04 polluted the test customer's counter.
--     There is no dedicated admin_cancel_order RPC (404 PGRST202 live).
-- (3) NO REASON PARAMETER ON THE ADMIN PATH. update_order_status has no
--     reason argument; it hardcodes 'Cancelled by admin'.
--
-- FIX (this migration):
-- (a) merchant_reject_order: allow cancelling from pending / confirmed /
--     preparing / ready. `delivering` stays NOT_CANCELLABLE (goods in transit
--     — the merchant goes through support/admin, mirroring the customer
--     policy in cancel_order which blocks self-cancel once out for
--     delivery). `delivered`/`cancelled` stay NOT_CANCELLABLE. The old
--     NOT_PENDING code is retired for these states (the merchant app surfaces
--     the code generically; no caller branches on NOT_PENDING).
-- (b) NEW admin_cancel_order(p_order_id, p_reason): admin-only
--     (regional write scope + ORDER_CANCEL, the same gate as the admin branch
--     of cancel_order). It ALWAYS records cancelled_by='admin' via the shared
--     finalizer, so an admin cancel never touches the customer's self-cancel
--     counter and never suspends the customer. It accepts a reason, stored
--     as cancelled_reason and delivered to the customer by the existing
--     notify_order_events trigger. It may cancel from ANY non-terminal status
--     including `delivering` (admin override).
-- (c) update_order_status: the cancel branch now calls admin_cancel_order
--     instead of cancel_order, so the admin-panel path is correctly
--     attributed even when the admin is also the order's customer.
-- (d) cancel_order: the customer policy (no cancel once out for delivery,
--     monthly allowance + suspension) now applies whenever the caller IS the
--     customer, even if that customer also holds admin permission. The admin
--     path for an admin's own order is admin_cancel_order. Previously an
--     admin-customer bypassed the policy entirely via the `not (admin...)`
--     clause. Semantics from here: cancel_order = the CUSTOMER path
--     (records 'customer' when the caller is the order's customer);
--     admin_cancel_order = the ADMIN path (always 'admin').
--
-- NOT changed: the orders_guard_sensitive PATCH trigger (forward-only pairs
-- stay; merchant PATCH ready->cancelled stays 400 by design); the
-- notify_order_events trigger (already renders 'admin' vs 'customer' text
-- correctly once cancelled_by is right); the refund/stock/coupon behaviour
-- of the shared finalizer _finalize_order_cancel (194); the customer
-- self-cancel allowance itself (185/188/393).
--
-- Numbers: migration 750 (next free per NUMBER_REGISTRY.md, PMO correction
-- 2026-12-05 ~09:05 EET; Gate 1 re-verifies live — NOTE: PMO-06, the 749
-- dispute #580 vs #611, is still pending and #580 may renumber to 750; if
-- PMO-06 assigns 750 to #580, this package renumbers at Gate 1).
-- ADR-175 (renamed from 174 at upload: both 750-packages claimed 174; 173 was stamped to #612 by Gate 1 PASS 2026-12-05 09:14 EET;
-- Gate 1 re-verifies live).
-- Anchors: prosrc md5 of the three live bodies, computed from the master
-- files (merchant_reject_order 613, cancel_order 503, update_order_status
-- 503). No later migration redefines any of the three (verified by code
-- search on live master). Gate 1 / the DB holder must re-verify the md5s
-- against live prod prosrc before applying; a drifted anchor aborts the
-- migration with a clear error (fail-safe, nothing is half-applied).
-- No top-level BEGIN/COMMIT (CI runs the file inside its own transaction).

DO $a0$
BEGIN
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.merchant_reject_order(uuid,text)'::regprocedure))
       <> '382544e258d5d492707e5f60d4c42cb8'
     AND position('750:' in (SELECT prosrc FROM pg_proc WHERE oid = 'public.merchant_reject_order(uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '750 A0: merchant_reject_order changed since review';
  END IF;
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.cancel_order(uuid,text)'::regprocedure))
       <> '7b4b03cd39a7ec1858c3211c01b6beb6'
     AND position('750:' in (SELECT prosrc FROM pg_proc WHERE oid = 'public.cancel_order(uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '750 A0: cancel_order changed since review';
  END IF;
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.update_order_status(uuid,text)'::regprocedure))
       <> 'a7456aff0b84326f1129eea2acc2c0ad'
     AND position('750:' in (SELECT prosrc FROM pg_proc WHERE oid = 'public.update_order_status(uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '750 A0: update_order_status changed since review';
  END IF;
END $a0$;

-- (a) merchant_reject_order: 613 body with the status gate widened (750:).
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
              and public.admin_has_row_permission('ORDER_CANCEL', public._ops_scope_region(public._merchant_region_id(v_order.merchant_id))) /* 652 */) then
    return jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  end if;
  -- 750: a merchant who confirmed and then cannot fulfil must be able to
  -- close the order. Terminal and out-for-delivery states stay refused.
  if v_order.status in ('delivered','cancelled','delivering') then
    return jsonb_build_object('ok', false, 'code', 'NOT_CANCELLABLE', 'status', v_order.status);
  end if;

  -- 750: the actor is the merchant only when the caller owns the merchant.
  -- An admin who holds ORDER_CANCEL is recorded as 'admin': the order
  -- notification trigger keys the merchant's own notice on this value, and a
  -- merchant's cancel count must not absorb admin cancellations.
  perform public._finalize_order_cancel(
    p_order_id, case when v_owner then 'merchant' else 'admin' end,
    coalesce(nullif(btrim(p_reason), ''),
             case when v_owner then 'رفض المتجر الطلب' else 'تم إلغاء الطلب بواسطة الإدارة' end),
    true, true, true, 'system');

  v_short := right(p_order_id::text, 6);
  -- 750: the customer hears the shop apologised only when the shop did it;
  -- an admin cancel gets neutral wording, so a merchant who did nothing does
  -- not carry the reputation cost.
  insert into public.notifications (user_id, title, body, type, data, send_push)
  values (v_order.user_id,
          case when v_owner then 'المتجر اعتذر عن طلبك' else 'تم إلغاء طلبك' end,
          case when v_owner
               then 'المتجر اعتذر عن تنفيذ الطلب رقم '
               else 'تم إلغاء الطلب رقم ' end || v_short || '.' ||
            case when v_order.payment_status = 'paid'
                 then ' رجّعنا فلوسك كاملة في محفظتك.' else '' end ||
            case when v_order.coupon_id is not null
                 then ' والكوبون اللي استخدمته رجعلك تاني.' else '' end,
          'order',
          jsonb_build_object('order_id', p_order_id, 'status', 'cancelled',
                             'reason', case when v_owner then 'merchant_rejected' else 'admin_cancelled' end),
          true);
  return jsonb_build_object('ok', true, 'code', 'OK', 'status', 'cancelled');
end;
$function$;

-- (b) NEW: admin_cancel_order — the admin path (750:). Always 'admin'.
CREATE OR REPLACE FUNCTION public.admin_cancel_order(p_order_id uuid, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_uid uuid := auth.uid();
  v_order public.orders%rowtype;
  v_refunded boolean := false;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  end if;
  select * into v_order from public.orders where id = p_order_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  end if;
  -- 750: admin-only. Same gate as the admin branch of cancel_order (503):
  -- regional write scope + ORDER_CANCEL. There is no customer/merchant path
  -- here — customers use cancel_order, merchants use merchant_reject_order.
  if not (public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(v_order.merchant_id)))
          and public.admin_has_row_permission('ORDER_CANCEL', public._ops_scope_region(public._merchant_region_id(v_order.merchant_id)))) then
    return jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  end if;
  if v_order.status in ('delivered','cancelled') then
    return jsonb_build_object('ok', false, 'code', 'NOT_CANCELLABLE', 'status', v_order.status);
  end if;
  -- 750: the actor is ALWAYS 'admin', even when the admin is also the
  -- order's customer (R5-N02: cancel_order recorded such cancels as
  -- 'customer' by uid comparison, polluting the customer's monthly
  -- self-cancel allowance). The allowance counts only
  -- cancelled_by='customer' rows, so an admin cancel never touches it and
  -- never suspends the customer. An admin may cancel from ANY non-terminal
  -- status, including `delivering` (admin override; the customer policy
  -- block does not apply to admins).
  v_refunded := v_order.payment_status = 'paid';
  perform public._finalize_order_cancel(
    p_order_id, 'admin',
    coalesce(nullif(btrim(p_reason), ''), 'Cancelled by admin'),
    true, true, true, 'system');
  -- 750: the customer is told, in neutral wording, that the platform
  -- cancelled the order. The status trigger sends no customer notice for
  -- 'cancelled', so without this the order vanishes from their list in
  -- silence. Keyed per order, so a retried cancel cannot send twice.
  insert into public.notifications (user_id, title, body, type, data, deep_link, idempotency_key, send_push)
  values (v_order.user_id,
          'تم إلغاء طلبك',
          'تم إلغاء الطلب رقم ' || right(p_order_id::text, 6) || '.' ||
            case when v_order.payment_status = 'paid'
                 then ' رجّعنا فلوسك كاملة في محفظتك.' else '' end ||
            case when v_order.coupon_id is not null
                 then ' والكوبون اللي استخدمته رجعلك تاني.' else '' end,
          'order',
          jsonb_build_object('order_id', p_order_id, 'status', 'cancelled',
                             'reason', 'admin_cancelled'),
          '/orders/' || p_order_id::text || '/tracking',
          'order-' || p_order_id::text || '-cancelled-c',
          true)
  on conflict (idempotency_key) where idempotency_key is not null do nothing;

  return jsonb_build_object('ok', true, 'code', 'OK', 'status', 'cancelled', 'refunded', v_refunded);
end;
$function$;
REVOKE ALL ON FUNCTION public.admin_cancel_order(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_cancel_order(uuid, text) TO authenticated;

-- (d) cancel_order: 503 body with the customer-policy gate tightened (750:).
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

  if v_order.user_id is distinct from v_uid and not (public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(v_order.merchant_id))) AND public.admin_has_row_permission('ORDER_CANCEL', public._ops_scope_region(public._merchant_region_id(v_order.merchant_id))) /* 652 */) then
    return jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  end if;

  if v_order.status in ('delivered', 'cancelled') then
    return jsonb_build_object('ok', false, 'code', 'NOT_CANCELLABLE', 'status', v_order.status);
  end if;

  -- Customer self-cancel policy (owner-confirmed 2026-11-21, mig 185):
  -- no solo-cancel once the order is out for delivery, and a MONTHLY
  -- allowance of 2 customer cancels (Cairo calendar month; further cancels
  -- go through merchant/support).
  -- 750: an admin who is also the order's customer takes the admin path
  -- through admin_cancel_order; cancel_order is always the customer path.
  if v_uid = v_order.user_id then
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
  v_refunded := v_order.payment_status = 'paid';
  perform public._finalize_order_cancel(
    p_order_id,
    case when v_uid = v_order.user_id then 'customer' else 'admin' end,
    coalesce(p_reason, v_order.cancelled_reason, 'Order cancelled'),
    true, true, true,
    case when v_uid is distinct from v_order.user_id then 'system' else 'rider' end);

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
                              'refunded', v_refunded, 'suspended', true,
                              'suspension_days', v_suspension_days);
  end if;

  return jsonb_build_object('ok', true, 'code', 'OK', 'status', 'cancelled', 'refunded', v_refunded);
end;
$function$;

-- (c) update_order_status: 503 body with the cancel branch re-routed (750:).
CREATE OR REPLACE FUNCTION public.update_order_status(p_order_id uuid, p_status text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid      uuid := auth.uid();
  v_order    public.orders;
  v_manage   boolean;
  v_cancel   boolean;
  v_owner    boolean;
  v_res      jsonb;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF v_order.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;

  -- Authorize: merchant owner of the order, OR an admin in regional write scope.
  -- 503: forward steps need ORDER_MANAGE, cancelling needs ORDER_CANCEL.
  v_owner := EXISTS (
    SELECT 1 FROM public.merchants m
     WHERE m.id = v_order.merchant_id AND m.owner_user_id = v_uid);
  v_manage := public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(v_order.merchant_id))) AND public.admin_has_row_permission('ORDER_MANAGE', public._ops_scope_region(public._merchant_region_id(v_order.merchant_id))) /* 652 */;
  v_cancel := public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(v_order.merchant_id))) AND public.admin_has_row_permission('ORDER_CANCEL', public._ops_scope_region(public._merchant_region_id(v_order.merchant_id)));
  IF NOT (v_manage OR v_cancel OR v_owner) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;

  IF p_status NOT IN ('confirmed','preparing','ready','delivering','delivered','cancelled') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATUS');
  END IF;

  IF v_order.status IN ('delivered','cancelled') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'TERMINAL_STATE', 'status', v_order.status);
  END IF;
  IF p_status=v_order.status THEN
    RETURN jsonb_build_object('ok',true,'code','OK','status',p_status);
  END IF;
  -- Use the reviewed finalizers, not a bare status write that skips refunds,
  -- stock/coupon release or recipient handoff checks.
  IF p_status='cancelled' THEN
    -- 750: the merchant owner is recorded as the merchant for their own
    -- order, even when they also hold ORDER_CANCEL; admin cancels go through
    -- admin_cancel_order (always 'admin'), never cancel_order (which records
    -- the actor by uid comparison). The admin override stays reachable for an
    -- owner-admin only where the merchant path refuses (out for delivery),
    -- and that fallback is recorded 'admin' because the override is what ran.
    IF v_owner THEN
      v_res := public.merchant_reject_order(p_order_id, NULL);
      IF (v_res->>'code') = 'NOT_CANCELLABLE' AND v_cancel THEN
        RETURN public.admin_cancel_order(p_order_id,'Cancelled by admin');
      END IF;
      RETURN v_res;
    ELSIF v_cancel THEN RETURN public.admin_cancel_order(p_order_id,'Cancelled by admin');
    ELSE RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN'); END IF;
  END IF;
  IF NOT (v_manage OR v_owner) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF p_status='delivered' THEN
    RETURN jsonb_build_object('ok',false,'code','USE_COMPLETION_FLOW');
  END IF;
  IF NOT (
    (v_order.status='pending' AND p_status='confirmed') OR
    (v_order.status='confirmed' AND p_status='preparing') OR
    (v_order.status='preparing' AND p_status='ready') OR
    (v_order.status='ready' AND p_status='delivering')
  ) THEN
    RETURN jsonb_build_object('ok',false,'code','INVALID_TRANSITION');
  END IF;
  IF p_status='delivering' THEN
    IF v_order.driver_id IS NULL THEN
      RETURN jsonb_build_object('ok',false,'code','DRIVER_REQUIRED');
    END IF;
    IF EXISTS(SELECT 1 FROM public.rides r WHERE r.order_id=p_order_id) THEN
      RETURN jsonb_build_object('ok',false,'code','USE_ASSIGNED_DELIVERY_FLOW');
    END IF;
  END IF;

  UPDATE public.orders
     SET status = p_status, updated_at = now()
   WHERE id = p_order_id;

  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'status', p_status);
END;
$function$;

-- Post-conditions: overloads, grants, and the 750 markers.
DO $pc$
DECLARE n integer;
BEGIN
  IF to_regprocedure('public.admin_cancel_order(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '750 postcheck: admin_cancel_order missing';
  END IF;
  SELECT count(*) INTO n FROM pg_proc p JOIN pg_namespace ns ON ns.oid = p.pronamespace
   WHERE ns.nspname = 'public' AND p.proname = 'admin_cancel_order';
  IF n <> 1 THEN RAISE EXCEPTION '750 postcheck: % overloads of admin_cancel_order', n; END IF;
  IF has_function_privilege('anon', 'public.admin_cancel_order(uuid,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '750 postcheck: anon can admin-cancel';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.admin_cancel_order(uuid,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '750 postcheck: authenticated cannot admin-cancel';
  END IF;
  IF position('750:' in (SELECT prosrc FROM pg_proc WHERE oid = 'public.merchant_reject_order(uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '750 postcheck: merchant_reject_order has no 750 marker';
  END IF;
  IF position('750:' in (SELECT prosrc FROM pg_proc WHERE oid = 'public.cancel_order(uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '750 postcheck: cancel_order has no 750 marker';
  END IF;
  IF position('750:' in (SELECT prosrc FROM pg_proc WHERE oid = 'public.update_order_status(uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '750 postcheck: update_order_status has no 750 marker';
  END IF;
  IF position('admin_cancel_order' in (SELECT prosrc FROM pg_proc WHERE oid = 'public.update_order_status(uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '750 postcheck: update_order_status does not route to admin_cancel_order';
  END IF;
END
$pc$;
