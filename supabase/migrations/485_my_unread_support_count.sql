-- 485: unread support messages for the caller (customer or admin), used by the
-- messages button and the Support indicator. SECURITY INVOKER: row level
-- security already limits which chat_messages the caller can see; the filter
-- below only picks messages sent by the other side in support rooms the
-- caller takes part in (or, for admins, rooms assigned to them or unassigned).
CREATE OR REPLACE FUNCTION public.my_unread_support_count()
 RETURNS integer
 LANGUAGE sql
 STABLE
 SECURITY INVOKER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT coalesce(count(*), 0)::int
    FROM public.chat_messages m
    JOIN public.chat_rooms r ON r.id = m.room_id
   WHERE auth.uid() IS NOT NULL
     AND m.is_read = false
     AND m.sender_id IS DISTINCT FROM auth.uid()
     AND r.room_type = 'support'
     AND coalesce(r.is_active, true)
     AND r.status IS DISTINCT FROM 'closed'
     AND (
       auth.uid() = ANY (r.participant_ids)
       OR r.assigned_admin_id = auth.uid()
       OR (r.assigned_admin_id IS NULL AND public._is_active_admin_uid(auth.uid()))
     );
$function$;

REVOKE ALL ON FUNCTION public.my_unread_support_count() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.my_unread_support_count() TO authenticated;

-- Mark-read for the participant side. Customers have no UPDATE policy on the
-- other side's messages, so the unread count could never clear. This sets only
-- is_read/read_at, only on messages from the other side, only for rooms the
-- caller takes part in.
CREATE OR REPLACE FUNCTION public.mark_support_room_read(p_room_id uuid)
 RETURNS integer
 LANGUAGE plpgsql
 VOLATILE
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
$function$;

REVOKE ALL ON FUNCTION public.mark_support_room_read(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.mark_support_room_read(uuid) TO authenticated;
