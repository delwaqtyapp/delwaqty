-- 750 rollback: restores the pre-750 bodies of merchant_reject_order (613),
-- cancel_order (503) and update_order_status (503) byte-for-byte, and drops
-- the new admin_cancel_order RPC. Anchor-verbatim: the three CREATE OR REPLACE
-- statements below are copied unchanged from the live master files
-- (supabase/migrations/613_merchant_order_permission_gates.sql and
-- supabase/migrations/503_admin_order_hardening.sql, master 45c8c582).
-- The DB holder must confirm no later change to these bodies exists before
-- running this rollback (the 750 A0 pins abort the migration itself on drift,
-- but a rollback run after a LATER change to the same bodies would clobber it).
-- No top-level BEGIN/COMMIT.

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
  return jsonb_build_object('ok', true, 'code', 'OK', 'status', 'cancelled');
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
  v_manage := public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(v_order.merchant_id))) AND public.admin_has_permission('ORDER_MANAGE');
  v_cancel := public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(v_order.merchant_id))) AND public.admin_has_permission('ORDER_CANCEL');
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
    IF v_cancel THEN RETURN public.cancel_order(p_order_id,'Cancelled by admin');
    ELSIF v_owner THEN RETURN public.merchant_reject_order(p_order_id,NULL);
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

DROP FUNCTION IF EXISTS public.admin_cancel_order(uuid, text);

-- Post-conditions: the 750 markers must be gone and admin_cancel_order dropped.
DO $pc$
BEGIN
  IF to_regprocedure('public.admin_cancel_order(uuid,text)') IS NOT NULL THEN
    RAISE EXCEPTION '750 rollback postcheck: admin_cancel_order still exists';
  END IF;
  IF position('750:' in (SELECT prosrc FROM pg_proc WHERE oid = 'public.merchant_reject_order(uuid,text)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '750 rollback postcheck: merchant_reject_order still has the 750 marker';
  END IF;
  IF position('750:' in (SELECT prosrc FROM pg_proc WHERE oid = 'public.cancel_order(uuid,text)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '750 rollback postcheck: cancel_order still has the 750 marker';
  END IF;
  IF position('750:' in (SELECT prosrc FROM pg_proc WHERE oid = 'public.update_order_status(uuid,text)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '750 rollback postcheck: update_order_status still has the 750 marker';
  END IF;
END
$pc$;
