-- 768: a complaint can be closed, the reviewer can read the delivery room, and
-- a disputed room shows as taken.
--
-- Three findings, one item:
--   1. There was no way to close a complaint. It could only move pending ->
--      escalated and never end. resolve_complaint() now stamps the outcome,
--      the note and resolved_at, refuses a second close, and tells the
--      complainant.
--   2. order_chat_join_admin() gave the admin the merchant room and nothing
--      from the delivery room: order-room messages are gated by the
--      RESTRICTIVE policy chat_messages_order_participants (519) through
--      _chat_order_room_ok(), which admits participants only, and the join
--      skipped rooms that were no longer active - which is exactly the
--      delivery room of a completed delivery. The join now takes every room
--      of the order, and a complaint reviewer in write scope can read an
--      order's rooms while a complaint on that order is open, even if it
--      never called the join.
--   3. chat_rooms.assigned_admin_id was never stamped, so a disputed chat
--      never showed as taken. Both the join and assign_complaint stamp it now.
--
-- Not touched: complaint creation, the escalation RPCs, chat message content,
-- and the 471-pinned tables (this migration touches complaints, chat_rooms and
-- functions only).
--
-- No top-level BEGIN/COMMIT (the applier wraps the batch).

-- ------------------------------------------------------------------ preflight --
DO $g768$
DECLARE
  v_def text;
BEGIN
  IF to_regprocedure('public.assign_complaint(uuid,uuid)') IS NULL
     OR to_regprocedure('public.order_chat_join_admin(uuid)') IS NULL
     OR to_regprocedure('public._chat_order_room_ok(uuid)') IS NULL THEN
    RAISE EXCEPTION '768 aborted: a function this migration replaces is missing';
  END IF;

  v_def := pg_get_functiondef(to_regprocedure('public.assign_complaint(uuid,uuid)'));
  IF position('complaint-assigned-' in v_def) = 0
     OR position('Complaint is already closed' in v_def) = 0 THEN
    RAISE EXCEPTION '768 aborted: assign_complaint is not the 361 body - reconcile drift before replacing it';
  END IF;

  v_def := pg_get_functiondef(to_regprocedure('public.order_chat_join_admin(uuid)'));
  IF position('NO_OPEN_DISPUTE' in v_def) = 0 OR position('ORDER_CHAT_ADMIN_JOIN' in v_def) = 0 THEN
    RAISE EXCEPTION '768 aborted: order_chat_join_admin is not the 521 body - reconcile drift before replacing it';
  END IF;

  v_def := pg_get_functiondef(to_regprocedure('public._chat_order_room_ok(uuid)'));
  IF position('participant_ids' in v_def) = 0 THEN
    RAISE EXCEPTION '768 aborted: _chat_order_room_ok is not the 519 body - reconcile drift before replacing it';
  END IF;
  IF EXISTS (
    SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public' AND p.proname = 'resolve_complaint'
  ) THEN
    RAISE EXCEPTION '768 aborted: resolve_complaint already exists - someone else built it, reconcile first';
  END IF;
END
$g768$;

-- ------------------------------------------------- 1. closing a complaint --
CREATE OR REPLACE FUNCTION public.resolve_complaint(
  p_complaint_id uuid,
  p_outcome text,
  p_note text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_complaint public.complaints%ROWTYPE;
  v_region uuid;
  v_note text := btrim(COALESCE(p_note, ''));
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF p_outcome NOT IN ('resolved', 'rejected') THEN
    RAISE EXCEPTION 'Invalid outcome: %', p_outcome USING ERRCODE = '22023';
  END IF;
  -- The complainant is told how it ended; a close with no words is not a
  -- resolution, so the note is required.
  IF v_note = '' THEN
    RAISE EXCEPTION 'A resolution note is required' USING ERRCODE = '22023';
  END IF;

  -- Server-origin proof for complaints_fixup_update (same marker the
  -- escalation RPCs set).
  PERFORM set_config('app.escalation_rpc', 'true', true);

  SELECT * INTO v_complaint
    FROM public.complaints WHERE id = p_complaint_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Complaint not found';
  END IF;
  IF v_complaint.status IN ('resolved', 'rejected', 'dismissed') THEN
    RAISE EXCEPTION 'Complaint is already closed';
  END IF;

  v_region := public._member_region_id(v_complaint.complainant_id);
  IF NOT public.has_permission('MEMBER_VIEW_COMPLAINTS', public._ops_scope_region(v_region)) THEN
    RAISE EXCEPTION 'Not authorized for this complaint region';
  END IF;

  UPDATE public.complaints
     SET status = p_outcome,
         resolution_note = v_note,
         resolved_at = now(),
         updated_at = now()
   WHERE id = p_complaint_id;

  INSERT INTO public.member_events (user_id, event_type, payload)
  VALUES (v_complaint.complainant_id, 'complaint_resolved',
          jsonb_build_object('complaint_id', p_complaint_id::text,
                             'outcome', p_outcome,
                             'resolved_by', auth.uid()::text))
  ON CONFLICT DO NOTHING;

  IF v_complaint.complainant_id IS NOT NULL THEN
    INSERT INTO public.notifications
      (user_id, title, body, type, data, deep_link, idempotency_key,
       sender_id, priority, send_push)
    VALUES (
      v_complaint.complainant_id,
      CASE WHEN p_outcome = 'resolved' THEN 'Your complaint was resolved'
           ELSE 'Your complaint was reviewed and closed' END,
      v_note,
      'complaint_resolved',
      jsonb_build_object('entity_type', 'complaint',
                         'entity_id', p_complaint_id::text,
                         'action', p_outcome),
      '/support/complaints/' || p_complaint_id::text,
      'complaint-resolved-' || p_complaint_id::text,
      auth.uid(), 'high', true
    )
    ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
  END IF;

  PERFORM public.write_audit(
    'COMPLAINT_RESOLVED', 'complaints', p_complaint_id::text,
    jsonb_build_object('outcome', p_outcome,
                       'from_status', v_complaint.status,
                       'assigned_admin_id', v_complaint.assigned_admin_id));

  RETURN jsonb_build_object(
    'ok', true,
    'complaint_id', p_complaint_id,
    'status', p_outcome,
    'resolution_note', v_note);
END;
$function$;
REVOKE ALL ON FUNCTION public.resolve_complaint(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.resolve_complaint(uuid, text, text) TO authenticated, service_role;

-- ------------------------------------- 2. an open dispute admits its reviewer --
CREATE OR REPLACE FUNCTION public._chat_order_room_ok(p_room uuid)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT NOT EXISTS (SELECT 1 FROM public.chat_rooms r WHERE r.id = p_room AND r.room_type = 'order')
      OR EXISTS (SELECT 1 FROM public.chat_rooms r
                  WHERE r.id = p_room AND r.room_type = 'order' AND auth.uid() = ANY (r.participant_ids))
      -- 768: a dispute reviewer reads every room of the order while a
      -- complaint on it is open, whether or not the join ran.
      OR EXISTS (SELECT 1
                   FROM public.chat_rooms r
                   JOIN public.orders o ON o.id = r.order_id
                  WHERE r.id = p_room
                    AND r.room_type = 'order'
                    AND EXISTS (SELECT 1 FROM public.complaints c
                                 WHERE c.order_id = r.order_id
                                   AND c.status IN ('pending', 'investigating', 'escalated', 'open'))
                    AND public.has_permission(
                          'MEMBER_VIEW_COMPLAINTS',
                          public._ops_scope_region(public._merchant_region_id(o.merchant_id))));
$function$;
-- Same posture as 519: the policy expression is evaluated as the caller, so
-- authenticated must keep EXECUTE or the order-room gate breaks for everyone.
REVOKE ALL ON FUNCTION public._chat_order_room_ok(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._chat_order_room_ok(uuid) TO authenticated, service_role;

-- ------------------------- 3. the join takes every room and stamps the taker --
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
  SELECT id INTO v_room FROM public.chat_rooms
   WHERE room_type = 'order' AND order_id = p_order_id AND order_chat_kind = 'merchant';
  IF NOT FOUND THEN RAISE EXCEPTION 'ORDER_CHAT_NOT_FOUND'; END IF;
  IF public._order_chat_close_reason(v_room) IS NOT NULL THEN RAISE EXCEPTION 'ORDER_CHAT_CLOSED'; END IF;
  -- 768: every room of the order, active or not. A completed delivery's room
  -- is the one a dispute about the captain needs, and it is closed by then.
  -- The admin also becomes the assigned admin of each room it joins.
  UPDATE public.chat_rooms
     SET participant_ids = CASE WHEN COALESCE(v_uid = ANY (participant_ids), false)
                                THEN participant_ids
                                ELSE array_append(participant_ids, v_uid) END,
         assigned_admin_id = COALESCE(assigned_admin_id, v_uid),
         assigned_at = CASE WHEN assigned_admin_id IS NULL THEN now() ELSE assigned_at END,
         updated_at = now()
   WHERE room_type = 'order' AND order_id = p_order_id;
  PERFORM public.write_audit('ORDER_CHAT_ADMIN_JOIN', 'order_chat', p_order_id::text,
                             jsonb_build_object('room_id', v_room));
  RETURN v_room;
END;
$function$;

-- --------------------------------- 4. assigning a complaint stamps the rooms --
CREATE OR REPLACE FUNCTION public.assign_complaint(p_complaint_id uuid, p_admin_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_complaint public.complaints%ROWTYPE;
  v_region uuid;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;

  -- Prove server-origin to complaints_fixup_update (RPC path marker).
  PERFORM set_config('app.escalation_rpc', 'true', true);

  SELECT * INTO v_complaint
    FROM public.complaints WHERE id = p_complaint_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Complaint not found';
  END IF;
  IF v_complaint.status IN ('resolved','rejected','dismissed') THEN
    RAISE EXCEPTION 'Complaint is already closed';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.users
    WHERE id = p_admin_id AND role IN ('admin','owner')
  ) THEN
    RAISE EXCEPTION 'Assignee must be an admin';
  END IF;

  v_region := public._member_region_id(v_complaint.complainant_id);
  IF NOT public.has_permission('MEMBER_VIEW_COMPLAINTS', public._ops_scope_region(v_region)) THEN
    RAISE EXCEPTION 'Not authorized for this complaint region';
  END IF;
  IF p_admin_id <> auth.uid()
     AND NOT public.is_admin_for_region(v_region) THEN
    RAISE EXCEPTION 'Assignee must be in scope for the complaint region';
  END IF;

  UPDATE public.complaints
     SET status = 'escalated',
         assigned_admin_id = p_admin_id,
         escalated_at = now(),
         escalated_from_admin_id = auth.uid(),
         updated_at = now()
   WHERE id = p_complaint_id;

  -- 768: the disputed rooms show as taken by the assignee.
  UPDATE public.chat_rooms
     SET assigned_admin_id = p_admin_id,
         assigned_at = now(),
         updated_at = now()
   WHERE complaint_id = p_complaint_id
      OR (v_complaint.order_id IS NOT NULL AND room_type = 'order' AND order_id = v_complaint.order_id);

  INSERT INTO public.escalation_events
    (entity_type, entity_id, from_admin_id, to_admin_id, actor_id, reason,
     previous_scope, new_scope)
  VALUES ('complaint', p_complaint_id,
          v_complaint.assigned_admin_id, p_admin_id, auth.uid(),
          'Assigned to admin',
          CASE WHEN v_complaint.assigned_admin_id IS NULL THEN 'unassigned'
               ELSE 'assigned' END,
          CASE WHEN EXISTS (SELECT 1 FROM public.users
                            WHERE id = p_admin_id AND role = 'owner')
               THEN 'owner' ELSE 'scoped' END);

  INSERT INTO public.member_events (user_id, event_type, payload)
  VALUES (v_complaint.complainant_id, 'complaint_assigned',
          jsonb_build_object('complaint_id', p_complaint_id::text,
                             'assigned_to', p_admin_id::text))
  ON CONFLICT DO NOTHING;

  INSERT INTO public.notifications
    (user_id, title, body, type, data, deep_link, idempotency_key,
     sender_id, priority, send_push)
  VALUES (
    p_admin_id,
    'Complaint assigned to you',
    'A complaint has been assigned to you for review.',
    'complaint_assigned',
    jsonb_build_object('entity_type', 'complaint',
                       'entity_id', p_complaint_id::text,
                       'action', 'assigned'),
    '/admin/complaints',
    'complaint-assigned-' || p_complaint_id::text || '-' || p_admin_id::text,
    auth.uid(), 'high', true
  )
  ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;

  PERFORM public.write_audit(
    'COMPLAINT_ASSIGNED', 'complaints', p_complaint_id::text,
    jsonb_build_object('from_admin_id', auth.uid(),
                       'to_admin_id', p_admin_id)
  );
END;
$function$;
