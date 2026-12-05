-- 681: a closed support room can no longer be reopened silently by any participant.
--
-- R4-03 (HIGH, live 2026-12-04): a merchant closed his support room with a direct
-- UPDATE (is_active=false), then reopened it the same way (is_active=true, 204),
-- and messages flowed again with no audit row, no notification, and the old
-- auto_delete_at still ticking. Root cause: chat_rooms_fixup_update (521) freezes
-- status / closed_at / assignment for non-admins but never mentions is_active,
-- so the flag was open to every participant. Order rooms were already safe
-- (_chat_rooms_guard_order_cols freezes is_active for them); support rooms were not.
--
-- Fix, two halves:
--   1. The fixup trigger now freezes a reopen (false -> true) by direct UPDATE
--      for EVERY caller, admin included. No shipped flow reopens by direct
--      update (checked: no reopen UI or code path exists; closes go through
--      close_support_chat / order_chat_close / closeRoom, which set
--      is_active=false, never true). All server paths that legitimately write
--      the flag run inside SECURITY DEFINER functions or with no JWT user, and
--      the trigger already passes those through unchanged.
--   2. The official reopen path is the new reopen_support_chat RPC: only an
--      admin in scope may call it, it reassigns the room to the reopening admin,
--      clears the close evidence AND the stale auto_delete_at (a reopened room
--      starts a fresh lifecycle; the old purge deadline must not silently kill
--      it), writes a SUPPORT_REOPENED audit row, and notifies every other
--      participant (AR/EN via _notify_user, deep link to the room).
-- Order rooms never reopen through this RPC: their close is terminal by rule
-- (delivered+rated / cancelled / 1-day), so it raises ORDER_CHAT_CLOSED.
--
-- Pre-image pinned: the live 521 body of chat_rooms_fixup_update, md5
-- ced7f493387fc49529a33a1d4ede33f5, length 596, computed from the 521 file text.
-- It was NOT read back from live prod by this author (no DB access on this
-- track); the gate below aborts on any drift and the security reviewer must
-- confirm the pin against prod before applying, as with 674/675.
-- Re-runnable. No top-level BEGIN/COMMIT.

DO $a0$
BEGIN
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.chat_rooms_fixup_update()'::regprocedure))
       <> 'ced7f493387fc49529a33a1d4ede33f5'
     AND position('681:' in (SELECT prosrc FROM pg_proc WHERE oid = 'public.chat_rooms_fixup_update()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '681 A0: chat_rooms_fixup_update changed since review (md5 %)',
      md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.chat_rooms_fixup_update()'::regprocedure));
  END IF;
END
$a0$;

CREATE OR REPLACE FUNCTION public.chat_rooms_fixup_update()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF current_user IS DISTINCT FROM session_user THEN
    RETURN NEW;
  END IF;
  -- Server-origin (cron / service role, no JWT user) is trusted, like complaints_fixup_insert.
  IF auth.uid() IS NULL THEN
    RETURN NEW;
  END IF;
  -- 681 FIX: the sanctioned reopen path is reopen_support_chat, whose UPDATE
  -- runs inside a SECURITY DEFINER function. Behind PostgREST the definer
  -- bypass passes through (current_user = owner != session_user), but when
  -- the RPC is called from a session whose session_user IS the owner
  -- (psql as postgres, pg_cron) the freeze below would neuter the RPC's
  -- own UPDATE. The RPC sets this transaction-local flag around its UPDATE
  -- (same pattern as storage.allow_delete_query); a PostgREST client cannot
  -- set app.* settings, so only the RPC can raise it.
  IF current_setting('chat.reopen_via_rpc', true) = 'true' THEN
    RETURN NEW;
  END IF;
  -- 681: a closed room never reopens by direct update, for any caller.
  -- Reopening goes through reopen_support_chat (admin in scope, audited,
  -- participants notified). The freeze covers admins too: no shipped admin
  -- flow reopens by direct update, and an admin silent reopen is exactly
  -- the hole R4-03 found.
  IF NOT OLD.is_active AND NEW.is_active THEN
    NEW.is_active := OLD.is_active;
    NEW.status := OLD.status;
    NEW.closed_at := OLD.closed_at;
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

CREATE OR REPLACE FUNCTION public.reopen_support_chat(p_room_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  -- 681: only an admin in scope may reopen a closed support room, and the
  -- reopen is audited and notified. Order rooms never reopen.
  v_admin uuid := auth.uid();
  v_room public.chat_rooms%ROWTYPE;
  v_uid uuid;
BEGIN
  IF v_admin IS NULL THEN
    RAISE EXCEPTION 'UNAUTHENTICATED' USING ERRCODE = '28000';
  END IF;
  SELECT * INTO v_room FROM public.chat_rooms WHERE id = p_room_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Room not found';
  END IF;
  IF v_room.room_type = 'order' THEN
    RAISE EXCEPTION 'ORDER_CHAT_CLOSED';
  END IF;
  IF v_room.is_active AND v_room.status <> 'closed' THEN
    RAISE EXCEPTION 'ALREADY_OPEN';
  END IF;
  IF NOT public._admin_write_scope(public._ops_scope_region(v_room.region_id)) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;

  PERFORM set_config('chat.reopen_via_rpc', 'true', true);
  UPDATE public.chat_rooms
     SET is_active = true, status = 'assigned', closed_at = NULL,
         closed_by = NULL, closed_reason = NULL, auto_delete_at = NULL,
         assigned_admin_id = v_admin, assigned_at = now(), updated_at = now()
   WHERE id = p_room_id;
  PERFORM set_config('chat.reopen_via_rpc', '', true);

  PERFORM public.write_audit(
    'SUPPORT_REOPENED', 'chat_rooms', p_room_id::text,
    jsonb_build_object('previous_status', v_room.status,
                       'previous_closed_at', v_room.closed_at,
                       'previous_assigned_admin_id', v_room.assigned_admin_id)
  );

  FOR v_uid IN SELECT DISTINCT p FROM unnest(v_room.participant_ids) p
                WHERE p IS NOT NULL AND p <> v_admin LOOP
    PERFORM public._notify_user(v_uid,
      U&'\062A\0645\062A \0625\0639\0627\062F\0629 \0641\062A\062D \0645\062D\0627\062F\062B\0629 \0627\0644\062F\0639\0645',
      U&'\0623\0639\0627\062F \0627\0644\0645\0633\0624\0648\0644 \0641\062A\062D \0645\062D\0627\062F\062B\0629 \0627\0644\062F\0639\0645 \0627\0644\0645\063A\0644\0642\0629. \064A\0645\0643\0646\0643 \0645\062A\0627\0628\0639\0629 \0627\0644\0645\062D\0627\062F\062B\0629 \0648\0627\0644\0631\062F \0639\0644\064A\0647\0627.',
      'Chat reopened',
      'The admin reopened your closed support chat. You can continue the conversation.',
      'message', 'room', p_room_id, 'reopened',
      '/support/room/' || p_room_id::text,
      'chat-reopened-' || p_room_id::text || '-' || v_uid::text);
  END LOOP;
END;
$function$;

REVOKE ALL ON FUNCTION public.reopen_support_chat(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.reopen_support_chat(uuid) TO authenticated;

DO $post681$
BEGIN
  ASSERT position('681:' in (
    SELECT prosrc FROM pg_proc WHERE oid = 'public.chat_rooms_fixup_update()'::regprocedure
  )) > 0, '681: chat_rooms_fixup_update is not the 681 body';
  ASSERT position('681:' in (
    SELECT prosrc FROM pg_proc WHERE oid = 'public.reopen_support_chat(uuid)'::regprocedure
  )) > 0, '681: reopen_support_chat is not the 681 body';
  ASSERT position('chat.reopen_via_rpc' in (
    SELECT prosrc FROM pg_proc WHERE oid = 'public.reopen_support_chat(uuid)'::regprocedure
  )) > 0, '681: reopen_support_chat must raise the reopen flag';
  ASSERT (SELECT prosecdef FROM pg_proc
           WHERE oid = 'public.reopen_support_chat(uuid)'::regprocedure),
    '681: reopen_support_chat lost SECURITY DEFINER';
  ASSERT (SELECT proconfig FROM pg_proc
           WHERE oid = 'public.reopen_support_chat(uuid)'::regprocedure) @> ARRAY['search_path=public, pg_temp'],
    '681: reopen_support_chat lost its pinned search_path';
  ASSERT EXISTS (
    SELECT 1 FROM pg_trigger
     WHERE tgname = 'chat_rooms_fixup_update'
       AND tgrelid = 'public.chat_rooms'::regclass
       AND NOT tgisinternal
  ), '681: chat_rooms_fixup_update trigger is missing';
END
$post681$;
