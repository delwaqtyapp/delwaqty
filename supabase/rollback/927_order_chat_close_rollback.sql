-- Rollback for 927: order_chat_close goes back to the pinned live
-- pre-image (521 body) and chat_rooms_closed_reason_check loses
-- 'customer' / 'participant' again.
--
-- WARNING: after this rollback the delivery chat cannot be closed by
-- anyone again (R4-CAP-11 returns): the customer and the merchant get
-- 'Not authorized' and the chat stays open until the 24h auto-close.
-- That is the pre-927 behaviour, restored deliberately. (Any room
-- already closed with reason 'customer'/'participant' keeps that value;
-- the restored CHECK only constrains NEW writes, so the rollback itself
-- does not fail on existing rows.)
--
-- Both directions are pinned: the body being replaced must be the 927
-- body, and the restored body must hash back to the live pre-image md5
-- 5a3b171920a5a53d6490d3236c576f8f (length 1651). Run as the migration
-- owner (postgres). No top-level BEGIN/COMMIT.

DO $rollback$
DECLARE
  v_oid oid := 'public.order_chat_close(uuid)'::regprocedure;
  v_src text;
  c_684_md5 constant text := 'a72460a4e7d77bbc1aca88e5b012a84a';
  c_pre_md5 constant text := '5a3b171920a5a53d6490d3236c576f8f';
  v_old text := $fn$CREATE OR REPLACE FUNCTION public.order_chat_close(p_room_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $body$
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
$body$;
$fn$;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = v_oid;
  IF md5(v_src) <> c_684_md5 THEN
    RAISE EXCEPTION '927 rollback aborted: live body is not the 927 body';
  END IF;
  EXECUTE v_old;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = v_oid;
  IF md5(v_src) <> c_pre_md5 THEN
    RAISE EXCEPTION '927 rollback aborted: restored body does not match the pre-image';
  END IF;
  ALTER TABLE public.chat_rooms DROP CONSTRAINT IF EXISTS chat_rooms_closed_reason_check;
  ALTER TABLE public.chat_rooms ADD CONSTRAINT chat_rooms_closed_reason_check
    CHECK (closed_reason IS NULL OR closed_reason IN
           ('merchant', 'driver', 'admin', 'delivered_and_rated', 'auto_no_rating', 'order_cancelled'));
END
$rollback$;
