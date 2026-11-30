-- 520: fix three pre-existing chat RPC bugs and gate order rooms in close/assign/escalate/route. No BEGIN/COMMIT. Function bodies only; grants unchanged (CREATE OR REPLACE keeps them).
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

CREATE OR REPLACE FUNCTION public.admin_delete_chat(p_room_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  -- Order rooms are never deleted through this path (retention is the 30-day close).
  IF EXISTS (SELECT 1 FROM public.chat_rooms cr WHERE cr.id = p_room_id AND cr.room_type = 'order') THEN
    RAISE EXCEPTION 'forbidden';
  END IF;
  IF (SELECT role FROM public.users WHERE id = auth.uid()) = 'owner' OR EXISTS (SELECT 1 FROM public.chat_rooms cr WHERE cr.id = p_room_id AND auth.uid() = ANY(cr.participant_ids)) THEN
    DELETE FROM public.chat_messages WHERE room_id = p_room_id;
    -- Storage objects cannot be deleted from SQL (storage guard trigger); attachments are left to storage cleanup.
    DELETE FROM public.chat_rooms WHERE id = p_room_id;
  ELSE
    RAISE EXCEPTION 'forbidden';
  END IF;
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

CREATE OR REPLACE FUNCTION public.assign_support_chat(p_room_id uuid, p_admin_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_room public.chat_rooms%ROWTYPE;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  SELECT * INTO v_room FROM public.chat_rooms WHERE id = p_room_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Room not found';
  END IF;
  -- Order rooms: participants only (an admin joins through order_chat_join_admin).
  IF v_room.room_type = 'order' AND NOT (auth.uid() = ANY (v_room.participant_ids)) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF v_room.status = 'closed' THEN
    RAISE EXCEPTION 'Room is closed';
  END IF;
  IF NOT public._admin_write_scope(public._ops_scope_region(v_room.region_id)) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.users WHERE id = p_admin_id AND role IN ('admin','owner')
  ) THEN
    RAISE EXCEPTION 'Assignee must be an admin';
  END IF;

  PERFORM public._assign_chat_to_admin(p_room_id, p_admin_id, 'assigned');
  PERFORM public.write_audit(
    'SUPPORT_ASSIGNED', 'chat_rooms', p_room_id::text,
    jsonb_build_object(
      'admin_id', p_admin_id,
      'from_admin_id', auth.uid(),
      'manual', true,
      'priority', v_room.priority
    )
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.escalate_support_chat(p_room_id uuid, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_room public.chat_rooms%ROWTYPE;
  v_current uuid;
  v_next uuid;
  v_prev_scope text;
  v_new_scope text;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF p_reason IS NULL OR btrim(p_reason) = '' THEN
    RAISE EXCEPTION 'Escalation requires a reason';
  END IF;
  SELECT * INTO v_room FROM public.chat_rooms WHERE id = p_room_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Room not found';
  END IF;
  -- Order rooms: participants only (an admin joins through order_chat_join_admin).
  IF v_room.room_type = 'order' AND NOT (auth.uid() = ANY (v_room.participant_ids)) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF v_room.status = 'closed' THEN
    RAISE EXCEPTION 'Room is closed';
  END IF;
  IF NOT public._admin_write_scope(public._ops_scope_region(v_room.region_id)) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;

  v_current := v_room.assigned_admin_id;
  v_prev_scope := CASE
    WHEN v_current IS NULL THEN 'unassigned'
    WHEN EXISTS (SELECT 1 FROM public.users WHERE id = v_current AND role = 'owner') THEN 'owner'
    WHEN EXISTS (SELECT 1 FROM public.admin_region_assignments WHERE admin_id = v_current) THEN 'scoped'
    ELSE 'global'
  END;

  UPDATE public.chat_rooms
     SET escalated_at = now(),
         escalated_from_admin_id = auth.uid()
   WHERE id = p_room_id;

  -- Owner/escalator terminal -> owner queue.
  IF v_current IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.users WHERE id = v_current AND role = 'owner'
  ) THEN
    UPDATE public.chat_rooms
       SET status = 'escalated', assigned_admin_id = NULL
     WHERE id = p_room_id;
    INSERT INTO public.chat_escalations
      (room_id, previous_admin_id, new_admin_id, actor_id, reason,
       previous_scope, new_scope)
    VALUES (p_room_id, v_current, NULL, auth.uid(), p_reason,
            v_prev_scope, 'owner');
    PERFORM public.write_audit(
      'SUPPORT_ESCALATED', 'chat_rooms', p_room_id::text,
      jsonb_build_object('reason', p_reason, 'from_admin_id', auth.uid(),
                         'to_admin_id', NULL, 'terminal', true)
    );
    RETURN;
  END IF;

  v_next := public.resolve_support_admin(v_room.region_id, true, v_current);
  IF v_next IS NULL OR v_next = v_current THEN
    UPDATE public.chat_rooms
       SET status = 'escalated', assigned_admin_id = NULL
     WHERE id = p_room_id;
    v_new_scope := 'owner';
  ELSE
    PERFORM public._assign_chat_to_admin(p_room_id, v_next, 'assigned');
    v_new_scope := CASE
      WHEN EXISTS (SELECT 1 FROM public.users WHERE id = v_next AND role = 'owner') THEN 'owner'
      WHEN EXISTS (SELECT 1 FROM public.admin_region_assignments WHERE admin_id = v_next) THEN 'scoped'
      ELSE 'global'
    END;
  END IF;

  INSERT INTO public.chat_escalations
    (room_id, previous_admin_id, new_admin_id, actor_id, reason,
     previous_scope, new_scope)
  VALUES (p_room_id, v_current, v_next, auth.uid(), p_reason,
          v_prev_scope, v_new_scope);

  PERFORM public.write_audit(
    'SUPPORT_ESCALATED', 'chat_rooms', p_room_id::text,
    jsonb_build_object('reason', p_reason, 'from_admin_id', auth.uid(),
                       'to_admin_id', v_next, 'previous_scope', v_prev_scope,
                       'new_scope', v_new_scope)
  );

  INSERT INTO public.notifications
    (user_id, title, body, type, data, deep_link, idempotency_key)
  VALUES (
    (SELECT participant_ids[1] FROM public.chat_rooms WHERE id = p_room_id),
    'Support chat escalated',
    'Your chat has been escalated to the next support level.',
    'chat_escalated',
    jsonb_build_object('room_id', p_room_id::text),
    '/support/room/' || p_room_id::text,
    'chat-escalated-customer-' || p_room_id::text
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.route_support_chat(p_room_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_room public.chat_rooms%ROWTYPE;
  v_admin_id uuid;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  SELECT * INTO v_room FROM public.chat_rooms WHERE id = p_room_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Room not found';
  END IF;
  -- Order rooms: participants only (an admin joins through order_chat_join_admin).
  IF v_room.room_type = 'order' AND NOT (auth.uid() = ANY (v_room.participant_ids)) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF v_room.status = 'closed' THEN
    RAISE EXCEPTION 'Room is closed';
  END IF;
  IF NOT public._admin_write_scope(public._ops_scope_region(v_room.region_id)) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF v_room.assigned_admin_id IS NOT NULL THEN
    RETURN v_room.assigned_admin_id;
  END IF;

  v_admin_id := public.resolve_support_admin(v_room.region_id, true);
  IF v_admin_id IS NULL THEN
    RETURN NULL;
  END IF;

  PERFORM public._assign_chat_to_admin(p_room_id, v_admin_id, 'assigned');
  PERFORM public.write_audit(
    'SUPPORT_ASSIGNED', 'chat_rooms', p_room_id::text,
    jsonb_build_object('admin_id', v_admin_id, 'priority', v_room.priority)
  );
  RETURN v_admin_id;
END;
$function$;
