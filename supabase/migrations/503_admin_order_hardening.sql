-- 503: admin order hardening.
--  A) update_order_status: forward steps (confirmed..delivering) need ORDER_MANAGE, cancelling needs ORDER_CANCEL, each with the
--     regional write scope; the merchant owner path is unchanged. cancel_order: the admin branch needs ORDER_CANCEL.
--     (Same permission check the orders UPDATE policy uses: admin_has_permission, owner passes.)
--  B) orders_guard_sensitive: an admin (who is not this order's actual merchant owner) may bare-UPDATE only notes, special_instructions
--     and updated_at (allow-list by jsonb diff; new columns are blocked by default). Previously every active admin bypassed the
--     guard for all columns. The early return for non-authenticated/anon roles (postgres, service role, DEFINER RPCs) is kept.
--  C) Cancel notifications: notify_order_events (trigger on status -> cancelled, already notifies customer, merchant and driver) now
--     says who cancelled (customer or platform, from orders.cancelled_by), AR/EN by recipient language via _notify_user, no cancel
--     reason in the merchant/driver bodies; for admin cancels the customer gets the generic text, not the English system reason.
--     cancel_order no longer sends its own driver/merchant notices (they duplicated the trigger: two pushes per cancel).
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
$function$;;

CREATE OR REPLACE FUNCTION public.notify_order_events()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_owner uuid;
  v_driver_uid uuid;
  v_lang text;
  v_ta text; v_ba text; v_te text; v_be text;
  v_cancel_ar text; v_cancel_en text;
BEGIN
  BEGIN
    IF TG_OP = 'INSERT' THEN
      SELECT m.owner_user_id INTO v_owner FROM public.merchants m WHERE m.id = NEW.merchant_id;
      IF v_owner IS NOT NULL THEN
        SELECT COALESCE(language, 'ar') INTO v_lang FROM public.users WHERE id = v_owner;
        INSERT INTO public.notifications
          (user_id, title, body, type, data, deep_link, idempotency_key, sender_id, priority, send_push)
        VALUES
          (v_owner,
           CASE WHEN v_lang = 'en' THEN U&'New order \+01F6CE\FE0F' ELSE U&'\0637\0644\0628 \062C\062F\064A\062F \+01F6CE\FE0F' END,
           CASE WHEN v_lang = 'en' THEN U&'You have a new order worth ' || COALESCE(NEW.total_amount::text, '?') || U&' EGP'
                ELSE U&'\0639\0646\062F\0643 \0637\0644\0628 \062C\062F\064A\062F \0628\0642\064A\0645\0629 ' || COALESCE(NEW.total_amount::text, '?') || U&' \062C\0646\064A\0647' END,
           'order',
           jsonb_build_object('entity_type', 'order', 'entity_id', NEW.id::text, 'action', 'new'),
           '/merchant-dashboard/orders', 'order-new-' || NEW.id::text, NEW.user_id, 'high', true)
        ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
      END IF;
      RETURN NULL;
    END IF;

    IF TG_OP = 'UPDATE' AND NEW.status IS DISTINCT FROM OLD.status THEN
      IF NEW.status = 'cancelled' THEN
        v_ta := U&'\062A\0645 \0625\0644\063A\0627\0621 \0627\0644\0637\0644\0628 \274C';
        v_te := U&'Your order was cancelled \274C';
        -- 503: an admin cancel stores a system reason string; show the generic text instead of it.
        v_ba := CASE WHEN NEW.cancelled_by = 'admin' THEN U&'\0627\062A\0623\0633\0641\0646\0627\060C \0627\0644\0637\0644\0628 \0627\062A\0644\063A\0649'
                     ELSE COALESCE(NULLIF(NEW.cancelled_reason, ''), U&'\0627\062A\0623\0633\0641\0646\0627\060C \0627\0644\0637\0644\0628 \0627\062A\0644\063A\0649') END;
        v_be := CASE WHEN NEW.cancelled_by = 'admin' THEN U&'Sorry, the order was cancelled'
                     ELSE COALESCE(NULLIF(NEW.cancelled_reason, ''), U&'Sorry, the order was cancelled') END;
      ELSE
        v_ta := CASE NEW.status
      WHEN 'confirmed' THEN U&'\062A\0645 \062A\0623\0643\064A\062F \0637\0644\0628\0643 \2705'
      WHEN 'preparing' THEN U&'\0637\0644\0628\0643 \0628\064A\062A\062D\0636\0631 \+01F468\200D\+01F373'
      WHEN 'ready' THEN U&'\0637\0644\0628\0643 \062C\0627\0647\0632 \+01F4E6'
      WHEN 'delivering' THEN U&'\0637\0644\0628\0643 \0641\064A \0627\0644\0637\0631\064A\0642 \+01F6F5'
      WHEN 'delivered' THEN U&'\062A\0645 \062A\0648\0635\064A\0644 \0637\0644\0628\0643 \+01F389'
      ELSE NULL
    END;
        v_ba := CASE NEW.status
      WHEN 'confirmed' THEN U&'\0627\0644\0645\062A\062C\0631 \0623\0643\062F \0637\0644\0628\0643 \0648\0647\064A\0628\062F\0623 \064A\062C\0647\0632\0647'
      WHEN 'preparing' THEN U&'\0627\0644\0645\062A\062C\0631 \0628\064A\062D\0636\0631 \0637\0644\0628\0643 \062F\0644\0648\0642\062A\064A'
      WHEN 'ready' THEN U&'\0637\0644\0628\0643 \062C\0627\0647\0632 \0648\0645\0633\062A\0646\064A \0627\0644\062A\0648\0635\064A\0644'
      WHEN 'delivering' THEN U&'\0627\0644\0637\064A\0627\0631 \0641\064A \0627\0644\0637\0631\064A\0642 \0625\0644\064A\0643 \0628\0637\0644\0628\0643'
      WHEN 'delivered' THEN U&'\0637\0644\0628\0643 \0648\0635\0644\060C \0628\0627\0644\0647\0646\0627 \0648\0627\0644\0634\0641\0627 \+01F339'
      ELSE NULL
    END;
        v_te := CASE NEW.status
      WHEN 'confirmed' THEN U&'Your order is confirmed \2705'
      WHEN 'preparing' THEN U&'Your order is being prepared \+01F468\200D\+01F373'
      WHEN 'ready' THEN U&'Your order is ready \+01F4E6'
      WHEN 'delivering' THEN U&'Your order is on the way \+01F6F5'
      WHEN 'delivered' THEN U&'Your order was delivered \+01F389'
      ELSE NULL
    END;
        v_be := CASE NEW.status
      WHEN 'confirmed' THEN U&'The store confirmed your order and will start preparing it'
      WHEN 'preparing' THEN U&'The store is preparing your order now'
      WHEN 'ready' THEN U&'Your order is ready and waiting for delivery'
      WHEN 'delivering' THEN U&'The courier is on the way to you with your order'
      WHEN 'delivered' THEN U&'Your order has arrived. Enjoy!'
      ELSE NULL
    END;
      END IF;

      IF v_ta IS NOT NULL THEN
        PERFORM public._notify_user(NEW.user_id, v_ta, v_ba, v_te, v_be,
          'order', 'order', NEW.id, NEW.status, '/orders/' || NEW.id::text || '/tracking',
          'order-' || NEW.id::text || '-' || NEW.status);
      END IF;

      IF NEW.status = 'cancelled' THEN
        -- The merchant, unless the merchant cancelled it. No reason text (it can hold customer details).
        IF NEW.cancelled_by IS DISTINCT FROM 'merchant' THEN
          SELECT m.owner_user_id INTO v_owner FROM public.merchants m WHERE m.id = NEW.merchant_id;
          PERFORM public._notify_user(v_owner, U&'\062A\0645 \0625\0644\063A\0627\0621 \0637\0644\0628', CASE NEW.cancelled_by WHEN 'customer' THEN U&'\0623\0644\063A\0649 \0627\0644\0639\0645\064A\0644 \0627\0644\0637\0644\0628 \0631\0642\0645 ' || right(NEW.id::text, 6) || '.' WHEN 'admin' THEN U&'\0623\0644\063A\062A \0627\0644\0625\062F\0627\0631\0629 \0627\0644\0637\0644\0628 \0631\0642\0645 ' || right(NEW.id::text, 6) || '.' ELSE U&'\062A\0645 \0625\0644\063A\0627\0621 \0623\062D\062F \0637\0644\0628\0627\062A\0643. \0631\0627\062C\0639 \0642\0627\0626\0645\0629 \0627\0644\0637\0644\0628\0627\062A.' END,
            'An order was cancelled', CASE NEW.cancelled_by WHEN 'customer' THEN 'The customer cancelled order ' || right(NEW.id::text, 6) || '.' WHEN 'admin' THEN 'The platform cancelled order ' || right(NEW.id::text, 6) || '.' ELSE 'One of your orders was cancelled. Check your orders list.' END,
            'order', 'order', NEW.id, 'cancelled', '/merchant-dashboard/orders',
            'order-' || NEW.id::text || '-cancelled-m');
        END IF;
        -- The assigned driver, if any.
        IF OLD.driver_id IS NOT NULL AND NEW.cancelled_by IS DISTINCT FROM 'driver' THEN
          SELECT d.user_id INTO v_driver_uid FROM public.drivers d WHERE d.id = OLD.driver_id;
          PERFORM public._notify_user(v_driver_uid, U&'\062A\0645 \0625\0644\063A\0627\0621 \0627\0644\0637\0644\0628', CASE NEW.cancelled_by WHEN 'customer' THEN U&'\0623\0644\063A\0649 \0627\0644\0639\0645\064A\0644 \0627\0644\0637\0644\0628. \0644\0627 \062A\062A\0648\062C\0647 \0644\0644\0627\0633\062A\0644\0627\0645.' WHEN 'admin' THEN U&'\0623\0644\063A\062A \0627\0644\0625\062F\0627\0631\0629 \0627\0644\0637\0644\0628. \0644\0627 \062A\062A\0648\062C\0647 \0644\0644\0627\0633\062A\0644\0627\0645.' ELSE U&'\0627\0644\0637\0644\0628 \0627\0644\0644\064A \0643\0627\0646 \0645\0639\0627\0643 \0627\062A\0644\063A\0649. \0645\0641\064A\0634 \062D\0627\062C\0629 \0645\0637\0644\0648\0628\0629 \0645\0646\0643.' END,
            'Order cancelled', CASE NEW.cancelled_by WHEN 'customer' THEN 'The customer cancelled the order. Do not head to pickup.' WHEN 'admin' THEN 'The platform cancelled the order. Do not head to pickup.' ELSE 'The order assigned to you was cancelled. Nothing is needed from you.' END,
            'delivery', 'order', NEW.id, 'cancelled', '/driver/hub',
            'order-' || NEW.id::text || '-cancelled-d');
        END IF;
      END IF;
    END IF;
  EXCEPTION WHEN OTHERS THEN
    NULL; -- a notification failure must never block an order update
  END;
  RETURN NULL;
END $function$;
