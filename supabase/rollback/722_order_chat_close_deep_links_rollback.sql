-- Rollback for 722_order_chat_close_deep_links.sql (R4-07).
-- Restores the 521 order_chat_close / close_support_chat bodies and the 613
-- merchant_reject_order body verbatim (support-room close links and
-- link-less decline notifications). CREATE OR REPLACE keeps the grants.
-- Re-runnable. Notifications already sent keep the links they were sent with.
CREATE OR REPLACE FUNCTION public.order_chat_close(p_room_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  rm public.chat_rooms%ROWTYPE;
  v_customer uuid;
  v_who text;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHENTICATED' USING ERRCODE = '28000'; END IF;
  SELECT * INTO rm FROM public.chat_rooms WHERE id = p_room_id AND room_type = 'order';
  IF NOT FOUND THEN RAISE EXCEPTION 'Room not found'; END IF;
  SELECT o.user_id INTO v_customer FROM public.orders o WHERE o.id = rm.order_id;
  IF v_uid = v_customer
     OR NOT (COALESCE(v_uid = ANY (rm.participant_ids), false))
     OR v_uid IS DISTINCT FROM public._order_chat_counterpart(p_room_id) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  v_who := CASE WHEN rm.order_chat_kind = 'delivery' THEN 'driver' ELSE 'merchant' END;
  IF NOT public._order_chat_close_now(p_room_id, v_who, v_uid) THEN
    RAISE EXCEPTION 'ALREADY_CLOSED';
  END IF;
  PERFORM public.write_audit('ORDER_CHAT_CLOSED', 'chat_rooms', p_room_id::text,
                             jsonb_build_object('kind', rm.order_chat_kind, 'closed_by_role', v_who));
  IF v_customer IS NOT NULL THEN
    INSERT INTO public.notifications
      (user_id, title, body, type, data, deep_link, idempotency_key, sender_id, priority, send_push)
    VALUES
      (v_customer, 'Chat Closed', 'The chat for your order has been closed.', 'chat_closed',
       jsonb_build_object('entity_type', 'chat_room', 'entity_id', p_room_id::text, 'action', 'closed'),
       '/support/room/' || p_room_id::text,
       'chat-closed-' || p_room_id::text || '-' || v_customer::text,
       v_uid, 'normal', true)
    ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
  END IF;
END;
$function$;

CREATE OR REPLACE FUNCTION public.close_support_chat(p_room_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_admin    uuid := auth.uid();
  v_customer uuid;
  v_room     public.chat_rooms%ROWTYPE;
BEGIN
  SELECT * INTO v_room FROM public.chat_rooms WHERE id = p_room_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Room not found';
  END IF;

  IF v_room.room_type = 'order' THEN
    -- Order chats are closed by the merchant / the driver (order_chat_close) or by an admin in scope.
    IF NOT public._admin_write_scope(public._ops_scope_region(v_room.region_id)) THEN
      RAISE EXCEPTION 'Not authorized';
    END IF;
  ELSIF NOT (public._admin_write_scope(public._ops_scope_region(v_room.region_id))
          OR COALESCE(v_admin = ANY (v_room.participant_ids), false)) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;

  SELECT u.id INTO v_customer
    FROM unnest(v_room.participant_ids) AS pid
    JOIN public.users u ON u.id = pid
   WHERE pid <> v_admin
     AND u.role = 'customer'
   LIMIT 1;

  UPDATE public.chat_rooms
     SET status = 'closed', closed_at = now(), is_active = false,
         closed_by = CASE WHEN v_room.room_type = 'order' THEN v_admin ELSE closed_by END,
         closed_reason = CASE WHEN v_room.room_type = 'order' THEN 'admin' ELSE closed_reason END
   WHERE id = p_room_id;

  PERFORM public.write_audit(
    'SUPPORT_CLOSED', 'chat_rooms', p_room_id::text,
    jsonb_build_object('priority', v_room.priority, 'assigned_admin_id', v_room.assigned_admin_id)
  );

  IF v_customer IS NOT NULL THEN
    INSERT INTO public.notifications
      (user_id, title, body, type, data, deep_link, idempotency_key,
       sender_id, priority, send_push)
    VALUES
      (v_customer,
       'Chat Closed',
       'Your support chat has been closed. If you need further help, open a new chat.',
       'chat_closed',
       jsonb_build_object('entity_type', 'chat_room', 'entity_id', p_room_id::text, 'action', 'closed'),
       '/support/room/' || p_room_id::text,
       'chat-closed-' || p_room_id::text || '-' || v_customer::text,
       v_admin, 'normal', true)
    ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;

    INSERT INTO public.member_events (user_id, event_type, payload)
    VALUES (v_customer, 'support_resolved',
            jsonb_build_object('room_id', p_room_id::text, 'closed_by', 'admin'))
    ON CONFLICT DO NOTHING;
  END IF;

  INSERT INTO public.member_events (user_id, event_type, payload)
  VALUES (v_admin, 'support_resolved',
          jsonb_build_object('room_id', p_room_id::text, 'customer_id', v_customer::text))
  ON CONFLICT DO NOTHING;
END;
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
