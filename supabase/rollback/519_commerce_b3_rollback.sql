-- Rollback for 519 (manual). Drops the new RPCs, helpers, policies and the lead time table/column, restores the old
-- chat_rooms_auto_route and chat_ensure_room_active. It deletes ONLY order rooms made by order_chat_open (reference_number 'ORD-%')
-- and, by cascade, their messages; order rooms that existed before 519 are never touched. Lead time data is lost. No BEGIN/COMMIT.
DROP FUNCTION IF EXISTS public.order_chat_open(uuid);
DROP FUNCTION IF EXISTS public.order_chat_join_admin(uuid);
DROP FUNCTION IF EXISTS public.get_order_invoice(uuid);
DROP FUNCTION IF EXISTS public.merchant_statement(uuid, date, date);
DROP POLICY IF EXISTS chat_messages_order_participants ON public.chat_messages;
DROP POLICY IF EXISTS chat_messages_order_no_delete ON public.chat_messages;
DROP POLICY IF EXISTS chat_rooms_no_direct_order_room ON public.chat_rooms;
DROP POLICY IF EXISTS chat_rooms_no_retype_to_order ON public.chat_rooms;
DROP POLICY IF EXISTS chat_rooms_order_participants ON public.chat_rooms;
DROP POLICY IF EXISTS chat_rooms_order_no_delete ON public.chat_rooms;
DROP INDEX IF EXISTS public.chat_rooms_one_order_room;
DELETE FROM public.chat_rooms WHERE room_type = 'order' AND reference_number LIKE 'ORD-%';
DROP TABLE IF EXISTS public.product_lead_times;
ALTER TABLE public.merchants DROP COLUMN IF EXISTS default_lead_time_days;
CREATE OR REPLACE FUNCTION public.chat_rooms_auto_route()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_admin_id uuid;
BEGIN
  IF NEW.priority = 'emergency' OR NEW.status = 'closed' THEN
    RETURN NEW;
  END IF;
  IF NEW.assigned_admin_id IS NOT NULL THEN
    RETURN NEW;
  END IF;
  v_admin_id := public.resolve_support_admin(NEW.region_id, true);
  IF v_admin_id IS NOT NULL THEN
    PERFORM public._assign_chat_to_admin(NEW.id, v_admin_id, 'assigned');
  END IF;
  RETURN NEW;
END;
$function$;
CREATE OR REPLACE FUNCTION public.chat_ensure_room_active()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_active boolean;
BEGIN
  SELECT is_active INTO v_active
    FROM public.chat_rooms
   WHERE id = NEW.room_id;
  IF v_active IS FALSE THEN
    RAISE EXCEPTION 'chat room is closed';
  END IF;
  RETURN NEW;
END;
$function$;
DROP FUNCTION IF EXISTS public._chat_room_is_order(uuid);
DROP FUNCTION IF EXISTS public._chat_order_room_ok(uuid);
DROP FUNCTION IF EXISTS public._order_chat_expired(uuid);
