-- 621: admin_delete_chat may only be run by the owner or an admin in scope.
-- Security finding on #418: the 520 body lets any room participant delete a
-- support room (and its messages), so a customer or driver could erase the
-- support thread an admin needs. Participants keep every other room action;
-- only deletion is narrowed here.
--   * owner, super_admin, country_admin, admin: any non-order room;
--   * governorate_admin / center_admin / village_admin: only rooms whose
--     chat_rooms.region_id matches their own users.region_id;
--   * everyone else, and every order room (retention is the 30-day close), is
--     refused with 'forbidden' as before.
-- Precondition pins the live 520 body (md5 of prosrc). Re-runnable.
-- No top-level BEGIN/COMMIT.

DO $a0$
BEGIN
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.admin_delete_chat(uuid)'::regprocedure))
       <> '1d1cd7fb9fca40e466faa90d8fb72445'
     AND position('621:' in (SELECT prosrc FROM pg_proc WHERE oid = 'public.admin_delete_chat(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '621 A0: admin_delete_chat changed since review';
  END IF;
END
$a0$;

CREATE OR REPLACE FUNCTION public.admin_delete_chat(p_room_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  -- 621: owner/admin scope only; participants can no longer delete a room.
  v_role text;
  v_region uuid;
  v_room_type text;
  v_room_region uuid;
BEGIN
  SELECT u.role, u.region_id INTO v_role, v_region
    FROM public.users u WHERE u.id = auth.uid();

  SELECT cr.room_type, cr.region_id INTO v_room_type, v_room_region
    FROM public.chat_rooms cr WHERE cr.id = p_room_id;

  -- Order rooms are never deleted through this path (retention is the 30-day close).
  IF v_room_type = 'order' THEN
    RAISE EXCEPTION 'forbidden';
  END IF;

  IF v_role IS NULL
     OR NOT (
       v_role IN ('owner', 'admin', 'super_admin', 'country_admin')
       OR (
         v_role IN ('governorate_admin', 'center_admin', 'village_admin')
         AND v_region IS NOT NULL
         AND v_room_region IS NOT NULL
         AND v_region = v_room_region
       )
     ) THEN
    RAISE EXCEPTION 'forbidden';
  END IF;

  DELETE FROM public.chat_messages WHERE room_id = p_room_id;
  -- Storage objects cannot be deleted from SQL (storage guard trigger); attachments are left to storage cleanup.
  DELETE FROM public.chat_rooms WHERE id = p_room_id;
END;
$function$;

DO $post621$
BEGIN
  ASSERT position('621:' in (
    SELECT prosrc FROM pg_proc WHERE oid = 'public.admin_delete_chat(uuid)'::regprocedure
  )) > 0, '621: admin_delete_chat is not the 621 body';
  ASSERT (SELECT prosecdef FROM pg_proc
           WHERE oid = 'public.admin_delete_chat(uuid)'::regprocedure), '621: admin_delete_chat lost SECURITY DEFINER';
  ASSERT (SELECT proconfig FROM pg_proc
           WHERE oid = 'public.admin_delete_chat(uuid)'::regprocedure) @> ARRAY['search_path=public, pg_temp'],
    '621: admin_delete_chat lost its pinned search_path';
END
$post621$;
