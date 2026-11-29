-- 503: admin order hardening.
--  A) update_order_status: forward steps (confirmed..delivering) need ORDER_MANAGE, cancelling needs ORDER_CANCEL, each with the
--     regional write scope; the merchant owner path is unchanged. cancel_order: the admin branch needs ORDER_CANCEL.
--     (Same permission check the orders UPDATE policy uses: admin_has_permission, owner passes.)
--  B) orders_guard_sensitive: an admin (who is not this order's actual merchant owner) may bare-UPDATE only notes, special_instructions
--     and updated_at (allow-list by jsonb diff; new columns are blocked by default). Previously every active admin bypassed the
--     guard for all columns. The early return for non-authenticated/anon roles (postgres, service role, DEFINER RPCs) is kept.
--  C) cancel_order notifications to the driver and merchant: wording says who cancelled (customer or platform), AR/EN by the
--     recipient's language via _notify_user, idempotency keys, no cancel reason in any body.
--  Function bodies are the live prod definitions with only these changes. Signatures, SECURITY DEFINER, search_path and existing
--  grants are unchanged (CREATE OR REPLACE keeps the ACL).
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
  v_driver_uid uuid;
  v_merchant_uid uuid;
  v_short text;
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

  -- Notify the assigned driver: stop heading to pickup. Wording depends on who
  -- cancelled; AR/EN by the recipient's language; no cancel reason in the body.
  if v_order.driver_id is not null then
    select user_id into v_driver_uid from public.drivers where id = v_order.driver_id;
    if v_driver_uid is not null then
      perform public._notify_user(
        v_driver_uid,
        U&'\062A\0645 \0625\0644\063A\0627\0621 \0627\0644\0637\0644\0628',
        case when v_uid = v_order.user_id
             then U&'\0623\0644\063A\0649 \0627\0644\0639\0645\064A\0644 \0627\0644\0637\0644\0628. \0644\0627 \062A\062A\0648\062C\0647 \0644\0644\0627\0633\062A\0644\0627\0645.'
             else U&'\0623\0644\063A\062A \0627\0644\0625\062F\0627\0631\0629 \0627\0644\0637\0644\0628. \0644\0627 \062A\062A\0648\062C\0647 \0644\0644\0627\0633\062A\0644\0627\0645.' end,
        'Order cancelled',
        case when v_uid = v_order.user_id
             then 'The customer cancelled the order. Do not head to pickup.'
             else 'The order was cancelled by the platform. Do not head to pickup.' end,
        'order', 'order', v_order.id, 'cancelled', null,
        'order-cancel-driver:' || v_order.id::text);
    end if;
  end if;

  -- Notify the merchant owner.
  if v_order.merchant_id is not null then
    select owner_user_id into v_merchant_uid from public.merchants where id = v_order.merchant_id;
    if v_merchant_uid is not null then
      v_short := right(v_order.id::text, 6);
      perform public._notify_user(
        v_merchant_uid,
        U&'\062A\0645 \0625\0644\063A\0627\0621 \0637\0644\0628',
        case when v_uid = v_order.user_id
             then U&'\0623\0644\063A\0649 \0627\0644\0639\0645\064A\0644 \0627\0644\0637\0644\0628 \0631\0642\0645 ' || v_short || '.'
             else U&'\0623\0644\063A\062A \0627\0644\0625\062F\0627\0631\0629 \0627\0644\0637\0644\0628 \0631\0642\0645 ' || v_short || '.' end,
        'Order cancelled',
        case when v_uid = v_order.user_id
             then 'The customer cancelled order ' || v_short || '.'
             else 'The platform cancelled order ' || v_short || '.' end,
        'order', 'order', v_order.id, 'cancelled', null,
        'order-cancel-merchant:' || v_order.id::text);
    end if;
  end if;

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

CREATE OR REPLACE FUNCTION public.orders_guard_sensitive()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
declare
  v_merchant_owner boolean;
  v_real_owner boolean;
begin
  -- DEFINER RPCs and backend run as the table owner.
  if current_user not in ('authenticated', 'anon') then
    return new;
  end if;
  v_merchant_owner := public.is_merchant_owner(old.merchant_id);
  -- is_merchant_owner() is also true for any admin in write scope of the merchant's
  -- region, so the admin rule below uses the actual owner row instead.
  v_real_owner := exists (
    select 1 from public.merchants m
     where m.id = old.merchant_id
       and (m.owner_user_id = auth.uid() or m.id = auth.uid()));

  -- 503: an admin acting as admin may bare-UPDATE only free-text notes. Status,
  -- payment, money, driver and address columns change through the order RPCs
  -- only. An admin who is also the merchant owner of this order keeps the
  -- merchant rules below.
  if public._is_active_admin_uid(auth.uid()) and not v_real_owner then
    if (to_jsonb(new) - 'notes' - 'special_instructions' - 'updated_at') is distinct from
       (to_jsonb(old) - 'notes' - 'special_instructions' - 'updated_at') then
      raise exception 'order fields are managed by the order RPCs';
    end if;
    return new;
  end if;

  -- Freeze everything except status + updated_at for ALL other direct client writes.
  if (to_jsonb(new) - 'status' - 'updated_at') is distinct from
     (to_jsonb(old) - 'status' - 'updated_at') then
    raise exception 'order fields are managed by the order RPCs';
  end if;

  if new.status is distinct from old.status then
    if not v_merchant_owner then
      raise exception 'order status is managed by the order RPCs';
    end if;
    if new.status='delivering' then
      if old.driver_id is null then raise exception 'DRIVER_REQUIRED'; end if;
      if public.order_has_linked_delivery(old.id) then
        raise exception 'USE_ASSIGNED_DELIVERY_FLOW';
      end if;
    end if;
    -- Forward-only kitchen pairs; delivered/cancelled are terminal here;
    -- completion via merchant_complete_order, cancellation via RPCs.
    if not (
      (old.status = 'pending'   and new.status = 'confirmed') or
      (old.status = 'confirmed' and new.status = 'preparing') or
      (old.status = 'preparing' and new.status = 'ready') or
      (old.status = 'ready'     and new.status = 'delivering')
    ) then
      raise exception 'unsupported order status transition: % -> %', old.status, new.status;
    end if;
  end if;

  return new;
end;
$function$;
