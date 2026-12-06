-- 927 (R4-CAP-11): a delivery chat can be closed by anyone in it.
--
-- Live hole, proven on prod 2026-12-04 (Round 4, captain team): the
-- delivery chat cannot be closed by anyone — the merchant gets 400, the
-- customer gets 400, and the chat stays open until the 24h auto-close.
-- Root cause in order_chat_close (521): the customer was explicitly
-- barred AND the closer had to BE the counterpart (merchant owner for a
-- merchant chat, driver for a delivery chat). A merchant on a
-- delivery-kind chat is neither, so nobody could close it.
--
-- Fix:
--   * any participant may close (v_uid = ANY (participant_ids)); the
--     closer's role is derived — 'customer' for the customer,
--     'driver'/'merchant' for the counterpart, 'participant' otherwise —
--     and recorded as closed_reason + in the audit log;
--   * chat_rooms_closed_reason_check gains 'customer' and 'participant'
--     (it previously allowed only merchant/driver/admin/...);
--   * the hardcoded-English 'Chat Closed' notification becomes
--     _notify_user AR/EN, sent to the OTHER party (or parties) — the
--     closer is not notified about their own close. The old row's
--     sender_id is not carried over (_notify_user has no sender field);
--     the closer stays in the audit log.
--
-- Pre-image, pinned: the live 521 body was reproduced byte-for-byte
-- from supabase/migrations/521_order_chats.sql — prosrc md5
-- 5a3b171920a5a53d6490d3236c576f8f, length 1651. The gate below aborts on
-- any drift, so this file can never patch a body it was not written
-- against. Security reviewer to confirm the pin against live prod before
-- apply. CREATE OR REPLACE keeps the existing grants (521 set none of
-- its own for this function).
--
-- No top-level BEGIN/COMMIT: the applier owns the transaction.
-- Apply order: after 683. Rollback:
-- supabase/rollback/684_order_chat_close_rollback.sql.

DO $pre684$
BEGIN
  IF md5((SELECT prosrc FROM pg_proc
          WHERE oid = 'public.order_chat_close(uuid)'::regprocedure))
     <> '5a3b171920a5a53d6490d3236c576f8f' THEN
    RAISE EXCEPTION '927 aborted: order_chat_close pre-image md5 mismatch - re-pin from prod';
  END IF;
END
$pre684$;

ALTER TABLE public.chat_rooms DROP CONSTRAINT IF EXISTS chat_rooms_closed_reason_check;
ALTER TABLE public.chat_rooms ADD CONSTRAINT chat_rooms_closed_reason_check
  CHECK (closed_reason IS NULL OR closed_reason IN
         ('merchant', 'driver', 'customer', 'participant', 'admin',
          'delivered_and_rated', 'auto_no_rating', 'order_cancelled'));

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
  v_counterpart uuid;
  v_who text;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHENTICATED' USING ERRCODE = '28000'; END IF;
  SELECT * INTO rm FROM public.chat_rooms WHERE id = p_room_id AND room_type = 'order';
  IF NOT FOUND THEN RAISE EXCEPTION 'Room not found'; END IF;
  SELECT o.user_id INTO v_customer FROM public.orders o WHERE o.id = rm.order_id;
  -- 927: any participant may close the chat. Before this, the customer
  -- was explicitly barred and the closer had to BE the counterpart, so
  -- the customer (400 in the app) — and a merchant on a delivery-kind
  -- chat, where the counterpart is the driver — could never close it
  -- and the chat stayed open until the 24h auto-close.
  IF NOT (COALESCE(v_uid = ANY (rm.participant_ids), false)) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  v_counterpart := public._order_chat_counterpart(p_room_id);
  v_who := CASE
    WHEN v_uid = v_customer THEN 'customer'
    WHEN v_uid = v_counterpart THEN
      CASE WHEN rm.order_chat_kind = 'delivery' THEN 'driver' ELSE 'merchant' END
    ELSE 'participant'
  END;
  IF NOT public._order_chat_close_now(p_room_id, v_who, v_uid) THEN
    RAISE EXCEPTION 'ALREADY_CLOSED';
  END IF;
  PERFORM public.write_audit('ORDER_CHAT_CLOSED', 'chat_rooms', p_room_id::text,
                             jsonb_build_object('kind', rm.order_chat_kind, 'closed_by_role', v_who));
  -- 927: the old code wrote a hardcoded-English 'Chat Closed' row for
  -- the customer only. Notify the OTHER party (or parties) in their own
  -- language instead; the closer is not notified about their own close.
  IF v_customer IS NOT NULL AND v_customer IS DISTINCT FROM v_uid THEN
    PERFORM public._notify_user(v_customer,
      'تم إغلاق المحادثة',
      'تم إغلاق محادثة طلبك.',
      'Chat closed',
      'The chat for your order has been closed.',
      'chat_closed', 'chat_room', p_room_id, 'closed',
      '/support/room/' || p_room_id::text,
      'chat-closed-' || p_room_id::text || '-' || v_customer::text);
  END IF;
  IF v_counterpart IS NOT NULL
     AND v_counterpart IS DISTINCT FROM v_uid
     AND v_counterpart IS DISTINCT FROM v_customer THEN
    PERFORM public._notify_user(v_counterpart,
      'تم إغلاق المحادثة',
      'تم إغلاق محادثة طلبك.',
      'Chat closed',
      'The chat for your order has been closed.',
      'chat_closed', 'chat_room', p_room_id, 'closed',
      '/support/room/' || p_room_id::text,
      'chat-closed-' || p_room_id::text || '-' || v_counterpart::text);
  END IF;
END;
$function$;
