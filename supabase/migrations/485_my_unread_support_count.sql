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
