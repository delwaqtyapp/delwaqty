-- Rollback 521. Refuses to run while any delivery chat exists (that data would be lost).
DO $guard$
BEGIN
  IF EXISTS (SELECT 1 FROM public.chat_rooms WHERE order_chat_kind = 'delivery') THEN
    RAISE EXCEPTION '521 rollback blocked: delivery chats exist';
  END IF;
END
$guard$;
DO $cron$
BEGIN
  PERFORM cron.unschedule(jobid) FROM cron.job WHERE jobname = 'order-chats-close-due';
END
$cron$;
DROP FUNCTION IF EXISTS public.order_chat_complain(uuid, text, text);
DROP FUNCTION IF EXISTS public.order_chat_rate(uuid, integer, text);
DROP FUNCTION IF EXISTS public.order_chat_close(uuid);
DROP FUNCTION IF EXISTS public.order_chat_open_delivery(uuid);
DROP FUNCTION IF EXISTS public.order_chats_close_due();
DROP TABLE IF EXISTS public.chat_complaint_links;
GRANT EXECUTE ON FUNCTION public._order_chat_expired(uuid) TO authenticated;
ALTER TABLE public.chat_rooms DROP CONSTRAINT IF EXISTS chat_rooms_order_no_null_participant;
DROP TRIGGER IF EXISTS rides_sync_order_chat_driver ON public.rides;
DROP FUNCTION IF EXISTS public._order_chat_sync_driver();
DROP TABLE IF EXISTS public.chat_ratings;
DROP TRIGGER IF EXISTS chat_rooms_guard_order_cols ON public.chat_rooms;
DROP FUNCTION IF EXISTS public._chat_rooms_guard_order_cols();

CREATE OR REPLACE FUNCTION public.chat_ensure_room_active()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_active boolean;
  v_type text;
  v_order uuid;
BEGIN
  SELECT is_active, room_type, order_id INTO v_active, v_type, v_order
    FROM public.chat_rooms
   WHERE id = NEW.room_id;
  IF v_active IS FALSE THEN
    RAISE EXCEPTION 'chat room is closed';
  END IF;
  IF v_type = 'order' AND public._order_chat_expired(v_order) THEN
    RAISE EXCEPTION 'chat room is closed';
  END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.order_chat_open(p_order_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  o public.orders%ROWTYPE;
  v_owner uuid;
  v_room uuid;
  v_parts uuid[];
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHENTICATED' USING ERRCODE = '28000'; END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'ORDER_NOT_FOUND'; END IF;
  IF o.user_id IS NULL THEN RAISE EXCEPTION 'ORDER_CUSTOMER_MISSING'; END IF;
  SELECT m.owner_user_id INTO v_owner FROM public.merchants m WHERE m.id = o.merchant_id;
  IF v_owner IS NULL THEN RAISE EXCEPTION 'MERCHANT_OWNER_MISSING'; END IF;
  IF NOT (v_uid = o.user_id OR v_uid = v_owner) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;

  SELECT id, participant_ids INTO v_room, v_parts
    FROM public.chat_rooms WHERE room_type = 'order' AND order_id = p_order_id;
  IF FOUND THEN
    IF NOT (v_uid = ANY (v_parts)) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
    IF public._order_chat_expired(p_order_id) THEN
      UPDATE public.chat_rooms SET is_active = false, status = 'closed', closed_at = COALESCE(closed_at, now())
       WHERE id = v_room AND is_active;
      RETURN NULL;  -- closed
    END IF;
    RETURN v_room;
  END IF;

  IF o.status = 'pending' THEN RAISE EXCEPTION 'ORDER_NOT_ACTIVE'; END IF;
  IF public._order_chat_expired(p_order_id) THEN RAISE EXCEPTION 'ORDER_CHAT_CLOSED'; END IF;

  BEGIN
    INSERT INTO public.chat_rooms (room_type, participant_ids, order_id, is_active, priority, status, region_id, reference_number)
    VALUES ('order', ARRAY[o.user_id, v_owner], p_order_id, true, 'low', 'open',
            public._merchant_region_id(o.merchant_id), 'ORD-' || nextval('public.chat_reference_seq')::text)
    RETURNING id INTO v_room;
  EXCEPTION WHEN unique_violation THEN
    SELECT id INTO v_room FROM public.chat_rooms WHERE room_type = 'order' AND order_id = p_order_id;
  END;
  RETURN v_room;
END;
$function$;

CREATE OR REPLACE FUNCTION public.order_chat_join_admin(p_order_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  o public.orders%ROWTYPE;
  v_room uuid;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHENTICATED' USING ERRCODE = '28000'; END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'ORDER_NOT_FOUND'; END IF;
  IF NOT (public.admin_has_permission('ORDER_MANAGE')
          AND public._admin_write_scope(public._merchant_region_id(o.merchant_id))) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  IF NOT (EXISTS (SELECT 1 FROM public.complaints c
                   WHERE c.order_id = p_order_id AND c.status IN ('pending', 'investigating', 'escalated', 'open'))
          OR EXISTS (SELECT 1 FROM public.refund_requests f
                      WHERE f.order_id = p_order_id AND f.status = 'pending')) THEN
    RAISE EXCEPTION 'NO_OPEN_DISPUTE';
  END IF;
  SELECT id INTO v_room FROM public.chat_rooms WHERE room_type = 'order' AND order_id = p_order_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'ORDER_CHAT_NOT_FOUND'; END IF;
  IF public._order_chat_expired(p_order_id) THEN RAISE EXCEPTION 'ORDER_CHAT_CLOSED'; END IF;
  UPDATE public.chat_rooms
     SET participant_ids = array_append(participant_ids, v_uid), updated_at = now()
   WHERE id = v_room AND NOT (v_uid = ANY (participant_ids));
  PERFORM public.write_audit('ORDER_CHAT_ADMIN_JOIN', 'order_chat', p_order_id::text,
                             jsonb_build_object('room_id', v_room));
  RETURN v_room;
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
    IF NOT (v_admin = ANY (v_room.participant_ids)) THEN
      RAISE EXCEPTION 'Not authorized';
    END IF;
  ELSIF NOT (public._admin_write_scope(public._ops_scope_region(v_room.region_id))
          OR v_admin = ANY (v_room.participant_ids)) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;

  SELECT u.id INTO v_customer
    FROM unnest(v_room.participant_ids) AS pid
    JOIN public.users u ON u.id = pid
   WHERE pid <> v_admin
     AND u.role = 'customer'
   LIMIT 1;

  UPDATE public.chat_rooms
     SET status = 'closed', closed_at = now(), is_active = false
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

CREATE OR REPLACE FUNCTION public.get_support_room_contact(p_room_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_room public.chat_rooms%ROWTYPE;
  v_other_id uuid;
  v_name text;
  v_phone text;
  v_role text;
  v_support_phone text;
BEGIN
  IF v_uid IS NULL THEN
    RETURN NULL;
  END IF;

  SELECT * INTO v_room FROM public.chat_rooms WHERE id = p_room_id;
  IF NOT FOUND THEN
    RETURN NULL;
  END IF;

  -- Order rooms: only participants (an admin becomes one through order_chat_join_admin).
  IF v_room.room_type = 'order' THEN
    IF NOT (v_uid = ANY(v_room.participant_ids)) THEN
      RETURN NULL;
    END IF;
  ELSIF NOT (v_uid = ANY(v_room.participant_ids)
      OR public._admin_write_scope(public._ops_scope_region(v_room.region_id))) THEN
    RETURN NULL;
  END IF;

  -- Pick counterparty (non-self participant, or assigned admin if user is caller)
  SELECT pid INTO v_other_id
    FROM unnest(v_room.participant_ids) AS pid
   WHERE pid <> v_uid
   LIMIT 1;

  IF v_other_id IS NULL AND v_room.assigned_admin_id IS NOT NULL AND v_room.assigned_admin_id <> v_uid THEN
    v_other_id := v_room.assigned_admin_id;
  END IF;

  IF v_other_id IS NOT NULL THEN
    SELECT full_name, phone, role INTO v_name, v_phone, v_role
      FROM public.users
     WHERE id = v_other_id;
  END IF;

  SELECT support_phone INTO v_support_phone
    FROM public.platform_settings
   WHERE id = 'default';

  RETURN jsonb_build_object(
    'reference_number', v_room.reference_number,
    'other_user_id', v_other_id,
    'other_name', v_name,
    'other_phone', COALESCE(NULLIF(btrim(v_phone), ''), v_support_phone),
    'other_role', v_role,
    'support_phone', v_support_phone
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.chat_rooms_fixup_update()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF current_user IS DISTINCT FROM session_user THEN
    RETURN NEW;
  END IF;
  IF NOT public.is_admin() THEN
    NEW.priority := OLD.priority;
    NEW.status := OLD.status;
    NEW.assigned_admin_id := OLD.assigned_admin_id;
    NEW.assigned_at := OLD.assigned_at;
    NEW.escalated_at := OLD.escalated_at;
    NEW.escalated_from_admin_id := OLD.escalated_from_admin_id;
    NEW.closed_at := OLD.closed_at;
  END IF;
  RETURN NEW;
END;
$function$;

DROP FUNCTION IF EXISTS public._order_chat_counterpart(uuid);
DROP FUNCTION IF EXISTS public._order_chat_close_now(uuid, text, uuid);
DROP FUNCTION IF EXISTS public._order_chat_close_reason(uuid);
DROP FUNCTION IF EXISTS public._order_chat_rated(uuid, text);
DROP INDEX IF EXISTS public.chat_rooms_one_order_room_per_kind;
CREATE UNIQUE INDEX IF NOT EXISTS chat_rooms_one_order_room ON public.chat_rooms (order_id) WHERE room_type = 'order';
ALTER TABLE public.chat_rooms DROP CONSTRAINT IF EXISTS chat_rooms_order_kind_required;
ALTER TABLE public.chat_rooms DROP CONSTRAINT IF EXISTS chat_rooms_closed_reason_check;
ALTER TABLE public.chat_rooms DROP CONSTRAINT IF EXISTS chat_rooms_order_chat_kind_check;
ALTER TABLE public.chat_rooms DROP COLUMN IF EXISTS closed_reason;
ALTER TABLE public.chat_rooms DROP COLUMN IF EXISTS closed_by;
ALTER TABLE public.chat_rooms DROP COLUMN IF EXISTS order_chat_kind;
