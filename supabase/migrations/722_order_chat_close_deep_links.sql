-- 722: close-chat and decline notifications link to the right place (R4-07).
-- Why: close-chat notifications linked every room — including order rooms —
-- to /support/room/<roomId>, and the merchant-decline notification had no
-- deep link at all, so tapping it went nowhere useful.
-- Fix, link only (notification copy is untouched):
--   (a) order_chat_close (521): the customer notification now links to
--       /orders/<orderId>/chat/<roomId>, the order chat route.
--   (b) close_support_chat (521): order rooms get the same order chat link;
--       support rooms keep /support/room/<roomId>.
--   (c) merchant_reject_order (613): the decline notification gains the
--       deep link /market/orders/<orderId>/tracking.
-- The Dart side (same PR) registers /orders/:orderId/chat/:roomId rendering
-- SupportChatRoomPage — the page already branches on roomType == 'order' —
-- and adds the route to the notification channels. CREATE OR REPLACE keeps
-- the existing grants. Re-runnable.
DO $a0$
BEGIN
  IF position('/support/room/' in (SELECT prosrc FROM pg_proc WHERE oid = 'public.order_chat_close(uuid)'::regprocedure)) = 0
     AND position('722:' in (SELECT prosrc FROM pg_proc WHERE oid = 'public.order_chat_close(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '722 A0: order_chat_close body drifted';
  END IF;
  IF position('/support/room/' in (SELECT prosrc FROM pg_proc WHERE oid = 'public.close_support_chat(uuid)'::regprocedure)) = 0
     AND position('722:' in (SELECT prosrc FROM pg_proc WHERE oid = 'public.close_support_chat(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '722 A0: close_support_chat body drifted';
  END IF;
  IF position('insert into public.notifications (user_id, title, body, type, data, send_push)' in (SELECT prosrc FROM pg_proc WHERE oid = 'public.merchant_reject_order(uuid,text)'::regprocedure)) = 0
     AND position('722:' in (SELECT prosrc FROM pg_proc WHERE oid = 'public.merchant_reject_order(uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '722 A0: merchant_reject_order body drifted';
  END IF;
END $a0$;

-- (a) merchant/driver close of an order chat: link the customer to the order chat.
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
  v_owner uuid;
  v_other uuid;
  v_who text;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHENTICATED' USING ERRCODE = '28000'; END IF;
  SELECT * INTO rm FROM public.chat_rooms WHERE id = p_room_id AND room_type = 'order';
  IF NOT FOUND THEN RAISE EXCEPTION 'Room not found'; END IF;
  SELECT o.user_id INTO v_customer FROM public.orders o WHERE o.id = rm.order_id;
  IF rm.order_chat_kind = 'merchant_driver' THEN
    -- 706: the price chat belongs to the merchant and the captain; either
    -- side may close it. The customer is not a participant at all.
    IF NOT (COALESCE(v_uid = ANY (rm.participant_ids), false)) THEN
      RAISE EXCEPTION 'Not authorized';
    END IF;
    SELECT m.owner_user_id INTO v_owner FROM public.orders o
      JOIN public.merchants m ON m.id = o.merchant_id WHERE o.id = rm.order_id;
    v_who := CASE WHEN v_uid = v_owner THEN 'merchant' ELSE 'driver' END;
  ELSE
    IF v_uid = v_customer
       OR NOT (COALESCE(v_uid = ANY (rm.participant_ids), false))
       OR v_uid IS DISTINCT FROM public._order_chat_counterpart(p_room_id) THEN
      RAISE EXCEPTION 'Not authorized';
    END IF;
    v_who := CASE WHEN rm.order_chat_kind = 'delivery' THEN 'driver' ELSE 'merchant' END;
  END IF;
  IF NOT public._order_chat_close_now(p_room_id, v_who, v_uid) THEN
    RAISE EXCEPTION 'ALREADY_CLOSED';
  END IF;
  PERFORM public.write_audit('ORDER_CHAT_CLOSED', 'chat_rooms', p_room_id::text,
                             jsonb_build_object('kind', rm.order_chat_kind, 'closed_by_role', v_who));
  IF rm.order_chat_kind = 'merchant_driver' THEN
    -- 706: no customer notification here: the customer is not a party to the
    -- price chat. Tell the other side instead.
    SELECT x INTO v_other FROM unnest(rm.participant_ids) x
     WHERE x IS NOT NULL AND x <> v_uid LIMIT 1;
    IF v_other IS NOT NULL THEN
      INSERT INTO public.notifications
        (user_id, title, body, type, data, deep_link, idempotency_key, sender_id, priority, send_push)
      VALUES
        (v_other, 'Chat Closed', 'The chat for your order has been closed.', 'chat_closed',
         jsonb_build_object('entity_type', 'chat_room', 'entity_id', p_room_id::text, 'action', 'closed'),
         -- 722: same order-chat route as the customer notice.
         '/orders/' || rm.order_id::text || '/chat/' || p_room_id::text,
         'chat-closed-' || p_room_id::text || '-' || v_other::text,
         v_uid, 'normal', true)
      ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
    END IF;
  ELSIF v_customer IS NOT NULL THEN
    INSERT INTO public.notifications
      (user_id, title, body, type, data, deep_link, idempotency_key, sender_id, priority, send_push)
    VALUES
      (v_customer, 'Chat Closed', 'The chat for your order has been closed.', 'chat_closed',
       jsonb_build_object('entity_type', 'chat_room', 'entity_id', p_room_id::text, 'action', 'closed'),
       -- 722: order rooms link to the order chat route, not the support room.
       '/orders/' || rm.order_id::text || '/chat/' || p_room_id::text,
       'chat-closed-' || p_room_id::text || '-' || v_customer::text,
       v_uid, 'normal', true)
    ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
  END IF;
END;
$function$;

-- (b) admin/participant close: order rooms link to the order chat, support rooms keep the support link.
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
       -- 722: order rooms link to the order chat route; support rooms keep the support link.
       CASE WHEN v_room.room_type = 'order' AND v_room.order_id IS NOT NULL
            THEN '/orders/' || v_room.order_id::text || '/chat/' || p_room_id::text
            ELSE '/support/room/' || p_room_id::text END,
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

-- (c) merchant decline: the notification links to the order tracking page.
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
  if v_order.status <> 'pending' then
    return jsonb_build_object('ok', false, 'code', 'NOT_PENDING', 'status', v_order.status);
  end if;

  perform public._finalize_order_cancel(
    p_order_id, 'merchant',
    coalesce(nullif(btrim(p_reason), ''), 'رفض المتجر الطلب'),
    true, true, true, 'system');

  v_short := right(p_order_id::text, 6);
  insert into public.notifications (user_id, title, body, type, data, deep_link, send_push)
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
          -- 722: the decline notification now opens the order it is about.
          '/market/orders/' || p_order_id::text || '/tracking',
          true);
  return jsonb_build_object('ok', true, 'code', 'OK', 'status', 'cancelled');
end;
$function$;
