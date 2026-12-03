-- Rollback for 619: restores the 501 body of notify_chat_message_reply and drops the helper and the collapse index. Unread collapsed rows stay as ordinary notifications.
-- Also restores mark_support_room_read to its 485 body (md5 49c345176419e5593917c38a7c6f7982), guarded the same way.
-- Guarded: the body is replaced only if the live one is still the 619 body (md5 of prosrc 990b36e7cccbcc01f791c99b4470aaf6).
-- No BEGIN/COMMIT: the applier owns the transaction.
DO $rb$
BEGIN
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.notify_chat_message_reply()'))) <> '990b36e7cccbcc01f791c99b4470aaf6' THEN
    RAISE EXCEPTION '619 rollback: notify_chat_message_reply is not the 619 body; review by hand';
  END IF;
  EXECUTE $rbbody$CREATE OR REPLACE FUNCTION public.notify_chat_message_reply()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_room public.chat_rooms%ROWTYPE;
  v_prev_sender uuid;
  v_uid uuid;
  v_cust uuid;
  v_owner uuid;
  v_drv uuid;
  v_sender_staff boolean;
BEGIN
  BEGIN
    IF NEW.sender_id IS NULL THEN RETURN NEW; END IF;
    -- Per-sender cap: a non-admin who already sent 120 messages in the last hour no longer triggers notices.
    IF NOT public._is_active_admin_uid(NEW.sender_id)
       AND (SELECT count(*) FROM public.chat_messages m
             WHERE m.sender_id = NEW.sender_id AND m.created_at > now() - interval '1 hour') > 120 THEN
      RETURN NEW;
    END IF;
    SELECT * INTO v_room FROM public.chat_rooms WHERE id = NEW.room_id;
    IF NOT FOUND OR COALESCE(v_room.is_active, true) = false OR v_room.status = 'closed' THEN
      RETURN NEW;
    END IF;

    -- Noise suppression: only the first message of a turn (author change).
    SELECT sender_id INTO v_prev_sender FROM public.chat_messages
     WHERE room_id = NEW.room_id AND id <> NEW.id
     ORDER BY created_at DESC, id DESC LIMIT 1;
    IF v_prev_sender IS NOT NULL AND v_prev_sender = NEW.sender_id THEN RETURN NEW; END IF;

    IF COALESCE(v_room.room_type, '') = 'support' THEN
      IF public._is_active_admin_uid(NEW.sender_id) THEN
        -- Admin replied -> the non-admin participants.
        FOR v_uid IN SELECT DISTINCT p FROM unnest(v_room.participant_ids) p
                      WHERE p IS NOT NULL AND NOT public._is_active_admin_uid(p) LOOP
          PERFORM public._notify_user(v_uid, U&'\0631\062F \062C\062F\064A\062F \0645\0646 \0627\0644\062F\0639\0645', U&'\0639\0646\062F\0643 \0631\062F \062C\062F\064A\062F \0641\064A \0645\062D\0627\062F\062B\0629 \0627\0644\062F\0639\0645',
            U&'New support reply', U&'You have a new reply in support chat',
            'message', 'room', NEW.room_id, 'reply', '/support/room/' || NEW.room_id::text,
            'chat-msg-' || NEW.id::text || '-' || v_uid::text);
        END LOOP;
      ELSE
        -- Customer replied -> owners, then the assigned admin, else in-scope admins.
        FOR v_uid IN SELECT u.id FROM public.users u
                      WHERE u.role = 'owner' AND u.account_status = 'active'
                        AND u.id IS DISTINCT FROM NEW.sender_id
                        AND u.id IS DISTINCT FROM v_room.assigned_admin_id LOOP
          PERFORM public._notify_user(v_uid, U&'\0631\0633\0627\0644\0629 \062C\062F\064A\062F\0629 \0645\0646 \0639\0645\064A\0644', U&'\0639\0645\064A\0644 \0631\062F \0641\064A \0645\062D\0627\062F\062B\0629 \0627\0644\062F\0639\0645',
            U&'New customer message', U&'A customer replied in support chat',
            'message', 'room', NEW.room_id, 'reply', '/admin/support-chat/room/' || NEW.room_id::text,
            'chat-msg-' || NEW.id::text || '-' || v_uid::text);
        END LOOP;
        IF v_room.assigned_admin_id IS NOT NULL THEN
          PERFORM public._notify_user(v_room.assigned_admin_id, U&'\0631\0633\0627\0644\0629 \062C\062F\064A\062F\0629 \0645\0646 \0639\0645\064A\0644', U&'\0639\0645\064A\0644 \0631\062F \0641\064A \0645\062D\0627\062F\062B\0629 \0627\0644\062F\0639\0645',
            U&'New customer message', U&'A customer replied in support chat',
            'message', 'room', NEW.room_id, 'reply', '/admin/support-chat/room/' || NEW.room_id::text,
            'chat-msg-' || NEW.id::text);
        ELSE
          FOR v_uid IN SELECT u.id FROM public.users u
                        WHERE public._is_active_admin_uid(u.id) AND u.role <> 'owner'
                          AND (v_room.region_id IS NULL OR public._region_in_scope(u.id, v_room.region_id)) LOOP
            PERFORM public._notify_user(v_uid, U&'\0631\0633\0627\0644\0629 \062C\062F\064A\062F\0629 \0645\0646 \0639\0645\064A\0644', U&'\0639\0645\064A\0644 \0631\062F \0641\064A \0645\062D\0627\062F\062B\0629 \0627\0644\062F\0639\0645',
            U&'New customer message', U&'A customer replied in support chat',
              'message', 'room', NEW.room_id, 'reply', '/admin/support-chat/room/' || NEW.room_id::text,
              'chat-msg-' || NEW.id::text || '-' || v_uid::text);
          END LOOP;
        END IF;
      END IF;
    ELSE
      -- Order, complaint and general rooms. participant_ids is client-supplied, so it is never
      -- trusted alone: a recipient must be a participant AND be tied to the room legitimately.
      --  * order room: the order's customer, the merchant owner or the assigned driver, and the
      --    sender must be one of them or an active admin;
      --  * complaint/general room: active admins (and non-admins only when an active admin wrote).
      -- No deep link (the notification opens the list), the room route differs per app.
      v_sender_staff := public._is_active_admin_uid(NEW.sender_id);
      IF v_room.room_type = 'order' AND v_room.order_id IS NOT NULL THEN
        SELECT o.user_id, m.owner_user_id, d.user_id INTO v_cust, v_owner, v_drv
          FROM public.orders o
          LEFT JOIN public.merchants m ON m.id = o.merchant_id
          LEFT JOIN public.drivers d ON d.id = o.driver_id
         WHERE o.id = v_room.order_id;
        IF NOT FOUND THEN RETURN NEW; END IF;
        IF NOT (v_sender_staff OR NEW.sender_id IN (v_cust, v_owner, v_drv)) THEN RETURN NEW; END IF;
        FOR v_uid IN SELECT DISTINCT p FROM unnest(v_room.participant_ids) p
                      WHERE p IS NOT NULL AND p <> NEW.sender_id
                        AND (p IN (v_cust, v_owner, v_drv) OR public._is_active_admin_uid(p)) LOOP
          PERFORM public._notify_user(v_uid, U&'\0631\0633\0627\0644\0629 \062C\062F\064A\062F\0629', U&'\0639\0646\062F\0643 \0631\0633\0627\0644\0629 \062C\062F\064A\062F\0629 \0641\064A \0627\0644\0645\062D\0627\062F\062B\0629',
            U&'New message', U&'You have a new message in your chat',
            'message', 'room', NEW.room_id, 'reply', NULL,
            'chat-msg-' || NEW.id::text || '-' || v_uid::text);
        END LOOP;
      ELSE
        FOR v_uid IN SELECT DISTINCT p FROM unnest(v_room.participant_ids) p
                      WHERE p IS NOT NULL AND p <> NEW.sender_id
                        AND (v_sender_staff OR public._is_active_admin_uid(p)) LOOP
          PERFORM public._notify_user(v_uid, U&'\0631\0633\0627\0644\0629 \062C\062F\064A\062F\0629', U&'\0639\0646\062F\0643 \0631\0633\0627\0644\0629 \062C\062F\064A\062F\0629 \0641\064A \0627\0644\0645\062D\0627\062F\062B\0629',
            U&'New message', U&'You have a new message in your chat',
            'message', 'room', NEW.room_id, 'reply', NULL,
            'chat-msg-' || NEW.id::text || '-' || v_uid::text);
        END LOOP;
      END IF;
    END IF;
  EXCEPTION WHEN OTHERS THEN
    NULL; -- a notification failure must never block a chat message
  END;
  RETURN NEW;
END $function$$rbbody$;
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.notify_chat_message_reply()'))) <> 'ff16196b53a155b4987353771e1c3749' THEN
    RAISE EXCEPTION '619 rollback: restored body does not match the 501 body';
  END IF;
END $rb$;
DROP FUNCTION IF EXISTS public._notify_chat_user(uuid,text,text,text,text,text,text,uuid,text,text,text);
DROP INDEX IF EXISTS public.notifications_chat_room_unread_uidx;

DO $rb2$
BEGIN
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.mark_support_room_read(uuid)'))) <> 'f751efc31e1a2ce157cdb3b1f04f19f3' THEN
    RAISE EXCEPTION '619 rollback: mark_support_room_read is not the 619 body; review by hand';
  END IF;
  EXECUTE $rbbody$CREATE OR REPLACE FUNCTION public.mark_support_room_read(p_room_id uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_n integer;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'not authenticated' USING ERRCODE = '28000';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.chat_rooms r
     WHERE r.id = p_room_id AND auth.uid() = ANY (r.participant_ids)
  ) THEN
    RETURN 0;
  END IF;
  UPDATE public.chat_messages
     SET is_read = true, read_at = now()
   WHERE room_id = p_room_id
     AND is_read = false
     AND sender_id IS DISTINCT FROM auth.uid();
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN v_n;
END;
$function$$rbbody$;
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = to_regprocedure('public.mark_support_room_read(uuid)'))) <> '49c345176419e5593917c38a7c6f7982' THEN
    RAISE EXCEPTION '619 rollback: restored mark_support_room_read does not match the 485 body';
  END IF;
END $rb2$;
