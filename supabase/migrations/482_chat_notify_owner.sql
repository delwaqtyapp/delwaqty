-- Owner-role users are notified of customer support messages.
CREATE OR REPLACE FUNCTION public.notify_chat_message_reply()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_room public.chat_rooms%ROWTYPE;
  v_prev_sender uuid;
  v_customer uuid;
  v_admin_id uuid;
  v_owner uuid;
BEGIN
  IF NEW.sender_id IS NULL THEN
    RETURN NEW;
  END IF;

  SELECT * INTO v_room FROM public.chat_rooms WHERE id = NEW.room_id;
  IF NOT FOUND OR COALESCE(v_room.room_type, '') <> 'support'
     OR COALESCE(v_room.is_active, true) = false
     OR v_room.status = 'closed' THEN
    RETURN NEW;
  END IF;

  -- Noise suppression: only the FIRST message of a turn (author change).
  SELECT sender_id INTO v_prev_sender
    FROM public.chat_messages
   WHERE room_id = NEW.room_id AND id <> NEW.id
   ORDER BY created_at DESC, id DESC
   LIMIT 1;
  IF v_prev_sender IS NOT NULL AND v_prev_sender = NEW.sender_id THEN
    RETURN NEW;
  END IF;

  IF public._is_active_admin_uid(NEW.sender_id) THEN
    -- Admin replied -> notify the customer participant(s).
    FOREACH v_customer IN ARRAY v_room.participant_ids LOOP
      IF v_customer IS NULL OR public._is_active_admin_uid(v_customer) THEN
        CONTINUE;
      END IF;
      INSERT INTO public.notifications
        (user_id, title, body, type, data, deep_link, idempotency_key,
         sender_id, priority, send_push)
      VALUES
        (v_customer, 'New support message', 'You have a new reply in support chat', 'message',
         jsonb_build_object('entity_type','room','entity_id', NEW.room_id::text,'action','reply'),
         '/support/room/' || NEW.room_id::text,
         'chat-msg-' || NEW.id::text,
         NEW.sender_id, 'normal', true)
      ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
    END LOOP;
  ELSE
    -- Customer replied -> notify assigned admin; unassigned -> in-scope admins.
    v_admin_id := v_room.assigned_admin_id;
    -- 482: owner-role users always get customer messages too.
    FOR v_owner IN
      SELECT u.id FROM public.users u
       WHERE u.role = 'owner' AND u.account_status = 'active'
         AND u.id IS DISTINCT FROM NEW.sender_id
         AND u.id IS DISTINCT FROM v_room.assigned_admin_id
    LOOP
      INSERT INTO public.notifications
        (user_id, title, body, type, data, deep_link, idempotency_key,
         sender_id, priority, send_push)
      VALUES
        (v_owner, 'New customer message', 'A customer replied in support chat', 'message',
         jsonb_build_object('entity_type','room','entity_id', NEW.room_id::text,'action','reply'),
         '/admin/support-chat/room/' || NEW.room_id::text,
         'chat-msg-' || NEW.id::text || '-' || v_owner::text,
         NEW.sender_id, 'normal', true)
      ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
    END LOOP;
    IF v_admin_id IS NOT NULL THEN
      INSERT INTO public.notifications
        (user_id, title, body, type, data, deep_link, idempotency_key,
         sender_id, priority, send_push)
      VALUES
        (v_admin_id, 'New customer message', 'A customer replied in support chat', 'message',
         jsonb_build_object('entity_type','room','entity_id', NEW.room_id::text,'action','reply'),
         '/admin/support-chat/room/' || NEW.room_id::text,
         'chat-msg-' || NEW.id::text,
         NEW.sender_id, 'normal', true)
      ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
    ELSE
      FOR v_admin_id IN
        SELECT u.id FROM public.users u
         WHERE public._is_active_admin_uid(u.id) AND u.role <> 'owner'
           AND (v_room.region_id IS NULL OR public._region_in_scope(u.id, v_room.region_id))
      LOOP
        INSERT INTO public.notifications
          (user_id, title, body, type, data, deep_link, idempotency_key,
           sender_id, priority, send_push)
        VALUES
          (v_admin_id, 'New customer message', 'A customer replied in support chat', 'message',
           jsonb_build_object('entity_type','room','entity_id', NEW.room_id::text,'action','reply'),
           '/admin/support-chat/room/' || NEW.room_id::text,
           'chat-msg-' || NEW.id::text || '-' || v_admin_id::text,
           NEW.sender_id, 'normal', true)
        ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
      END LOOP;
    END IF;
  END IF;

  RETURN NEW;
END;
$function$;
