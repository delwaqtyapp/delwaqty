-- 501: follow-ups to 494/499.
--  * #583 account_type commission notice skips users that have an active per-account override rule;
--  * #585 the start date is shown as DD/MM/YYYY (Arabic-Indic digits for Arabic users);
--  * the account_type 'driver' rate also applies to role 'delivery' couriers (get_commission_rate is called with
--    'driver' for every delivery driver), so they get the notice too;
--  * #572 per-sender cap in chat: more than 120 messages in the last hour by a non-admin sender stop notifying.
--  * #590 index chat_messages(sender_id, created_at DESC) for that count (plain CREATE INDEX: the migration runs in a
--    transaction, so no CONCURRENTLY; the table is tiny).
-- Function bodies are the live ones with only those changes; ACL and config stay (CREATE OR REPLACE).
CREATE OR REPLACE FUNCTION public.notify_commission_rule()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_pct text := trim_scale(NEW.rate)::text || '%';
  v_future boolean := NEW.effective_from > CURRENT_DATE;
  v_uid uuid;
BEGIN
  BEGIN
    IF NEW.entity_type = 'account' THEN
      BEGIN
        v_uid := NEW.entity_key::uuid;
      EXCEPTION WHEN OTHERS THEN
        RETURN NEW;
      END;
      PERFORM public._notify_user(v_uid, U&'\062A\0645 \062A\062D\062F\064A\062B \0646\0633\0628\0629 \0627\0644\0639\0645\0648\0644\0629',
        U&'\0646\0633\0628\0629 \0627\0644\0639\0645\0648\0644\0629 \0639\0644\0649 \062D\0633\0627\0628\0643 \0627\0644\0622\0646 ' || v_pct || CASE WHEN v_future THEN U&' \0627\0628\062A\062F\0627\0621\064B \0645\0646 ' || translate(to_char(NEW.effective_from, 'DD/MM/YYYY'), '0123456789', U&'\0660\0661\0662\0663\0664\0665\0666\0667\0668\0669') ELSE '' END || U&'.',
        U&'Your commission rate was updated',
        'Your commission rate is now ' || v_pct || CASE WHEN v_future THEN ' starting ' || to_char(NEW.effective_from, 'DD/MM/YYYY') ELSE '' END || '.',
        'system', 'commission_rule', NEW.id, 'updated', NULL, 'commission-' || NEW.id::text || '-' || v_uid::text);
    ELSIF NEW.entity_type = 'account_type' AND NEW.entity_key IN ('merchant','driver','provider') THEN
      INSERT INTO public.notifications(user_id, title, body, type, data, deep_link, idempotency_key, priority, send_push, audience)
      SELECT u.id,
             CASE WHEN COALESCE(u.language, 'ar') = 'en' THEN 'Commission rate updated' ELSE U&'\062A\0645 \062A\062D\062F\064A\062B \0646\0633\0628\0629 \0627\0644\0639\0645\0648\0644\0629' END,
             CASE WHEN COALESCE(u.language, 'ar') = 'en'
                  THEN 'The commission rate for your account type is now ' || v_pct || CASE WHEN v_future THEN ' starting ' || to_char(NEW.effective_from, 'DD/MM/YYYY') ELSE '' END || '.'
                  ELSE U&'\0646\0633\0628\0629 \0627\0644\0639\0645\0648\0644\0629 \0639\0644\0649 \0646\0648\0639 \062D\0633\0627\0628\0643 \0627\0644\0622\0646 ' || v_pct || CASE WHEN v_future THEN U&' \0627\0628\062A\062F\0627\0621\064B \0645\0646 ' || translate(to_char(NEW.effective_from, 'DD/MM/YYYY'), '0123456789', U&'\0660\0661\0662\0663\0664\0665\0666\0667\0668\0669') ELSE '' END || U&'.' END,
             'system', jsonb_build_object('entity_type', 'commission_rule', 'entity_id', NEW.id, 'action', 'updated'), NULL,
             'commission-' || NEW.id::text || '-' || u.id::text, 'normal', true, 'all'
        FROM public.users u
       WHERE (u.role = NEW.entity_key OR (NEW.entity_key = 'driver' AND u.role = 'delivery'))
         AND u.account_status = 'active' AND u.anonymized_at IS NULL
         AND NOT EXISTS (SELECT 1 FROM public.commission_rules o
                          WHERE o.entity_type = 'account' AND o.entity_key = u.id::text AND o.is_active)
      ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
    END IF;
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;
  RETURN NEW;
END $function$;

CREATE OR REPLACE FUNCTION public.notify_chat_message_reply()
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
END $function$;

CREATE INDEX IF NOT EXISTS idx_chat_messages_sender_created ON public.chat_messages USING btree (sender_id, created_at DESC);
