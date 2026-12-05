-- Rollback for 768: resolve_complaint is dropped, and the three replaced
-- functions go back to their 519/521/361 bodies.
--
-- Not reversible: complaints closed through resolve_complaint keep their
-- status, resolution_note and resolved_at, the notifications it sent stay, and
-- chat_rooms.assigned_admin_id keeps whatever the join or the assignment
-- stamped. Rolling back does not reopen a closed complaint.
--
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $r768$
BEGIN
  IF to_regprocedure('public._chat_order_room_ok(uuid)') IS NULL
     OR to_regprocedure('public.order_chat_join_admin(uuid)') IS NULL
     OR to_regprocedure('public.assign_complaint(uuid,uuid)') IS NULL THEN
    RAISE EXCEPTION '768 rollback aborted: a function to restore is missing';
  END IF;
END
$r768$;

DROP FUNCTION IF EXISTS public.resolve_complaint(uuid, text, text);

CREATE OR REPLACE FUNCTION public._chat_order_room_ok(p_room uuid)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT NOT EXISTS (SELECT 1 FROM public.chat_rooms r WHERE r.id = p_room AND r.room_type = 'order')
      OR EXISTS (SELECT 1 FROM public.chat_rooms r
                  WHERE r.id = p_room AND r.room_type = 'order' AND auth.uid() = ANY (r.participant_ids));
$function$;
REVOKE ALL ON FUNCTION public._chat_order_room_ok(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._chat_order_room_ok(uuid) TO authenticated, service_role;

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
  UPDATE public.chat_rooms
     SET participant_ids = array_append(participant_ids, v_uid), updated_at = now()
   WHERE room_type = 'order' AND order_id = p_order_id AND is_active
     AND NOT (COALESCE(v_uid = ANY (participant_ids), false));
  PERFORM public.write_audit('ORDER_CHAT_ADMIN_JOIN', 'order_chat', p_order_id::text,
                             jsonb_build_object('room_id', v_room));
  RETURN v_room;
END;
$function$;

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
  PERFORM set_config('app.escalation_rpc', 'true', true);
  SELECT * INTO v_complaint FROM public.complaints WHERE id = p_complaint_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Complaint not found';
  END IF;
  IF v_complaint.status IN ('resolved','rejected','dismissed') THEN
    RAISE EXCEPTION 'Complaint is already closed';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.users WHERE id = p_admin_id AND role IN ('admin','owner')
  ) THEN
    RAISE EXCEPTION 'Assignee must be an admin';
  END IF;
  v_region := public._member_region_id(v_complaint.complainant_id);
  IF NOT public.has_permission('MEMBER_VIEW_COMPLAINTS', public._ops_scope_region(v_region)) THEN
    RAISE EXCEPTION 'Not authorized for this complaint region';
  END IF;
  IF p_admin_id <> auth.uid() AND NOT public.is_admin_for_region(v_region) THEN
    RAISE EXCEPTION 'Assignee must be in scope for the complaint region';
  END IF;
  UPDATE public.complaints
     SET status = 'escalated', assigned_admin_id = p_admin_id, escalated_at = now(),
         escalated_from_admin_id = auth.uid(), updated_at = now()
   WHERE id = p_complaint_id;
  INSERT INTO public.escalation_events
    (entity_type, entity_id, from_admin_id, to_admin_id, actor_id, reason,
     previous_scope, new_scope)
  VALUES ('complaint', p_complaint_id,
          v_complaint.assigned_admin_id, p_admin_id, auth.uid(), 'Assigned to admin',
          CASE WHEN v_complaint.assigned_admin_id IS NULL THEN 'unassigned' ELSE 'assigned' END,
          CASE WHEN EXISTS (SELECT 1 FROM public.users WHERE id = p_admin_id AND role = 'owner')
               THEN 'owner' ELSE 'scoped' END);
  INSERT INTO public.member_events (user_id, event_type, payload)
  VALUES (v_complaint.complainant_id, 'complaint_assigned',
          jsonb_build_object('complaint_id', p_complaint_id::text,
                             'assigned_to', p_admin_id::text))
  ON CONFLICT DO NOTHING;
  INSERT INTO public.notifications
    (user_id, title, body, type, data, deep_link, idempotency_key, sender_id, priority, send_push)
  VALUES (
    p_admin_id, 'Complaint assigned to you', 'A complaint has been assigned to you for review.',
    'complaint_assigned',
    jsonb_build_object('entity_type', 'complaint', 'entity_id', p_complaint_id::text, 'action', 'assigned'),
    '/admin/complaints', 'complaint-assigned-' || p_complaint_id::text || '-' || p_admin_id::text,
    auth.uid(), 'high', true)
  ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
  PERFORM public.write_audit('COMPLAINT_ASSIGNED', 'complaints', p_complaint_id::text,
                             jsonb_build_object('from_admin_id', auth.uid(), 'to_admin_id', p_admin_id));
END;
$function$;
