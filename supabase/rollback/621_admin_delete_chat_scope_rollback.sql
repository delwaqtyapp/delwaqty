-- Rollback for 621: restores the 520 body of admin_delete_chat (participants
-- may delete a non-order room again). Guarded: the body is replaced only while
-- the live one is still the 621 body.
-- No BEGIN/COMMIT: the applier owns the transaction.
DO $rb$
BEGIN
  IF position('621:' in (SELECT prosrc FROM pg_proc
                          WHERE oid = 'public.admin_delete_chat(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '621 rollback: admin_delete_chat is not the 621 body; review by hand';
  END IF;
END
$rb$;

CREATE OR REPLACE FUNCTION public.admin_delete_chat(p_room_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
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
