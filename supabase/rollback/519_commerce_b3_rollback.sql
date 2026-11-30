-- Rollback for 519 (manual). Drops the new RPCs and policies, restores the old chat_rooms_auto_route, removes order rooms created
-- through the RPC and drops the lead time columns (their data is lost). No BEGIN/COMMIT.
DROP FUNCTION IF EXISTS public.order_chat_open(uuid);
DROP FUNCTION IF EXISTS public.order_chat_join_admin(uuid);
DROP FUNCTION IF EXISTS public.get_order_invoice(uuid);
DROP FUNCTION IF EXISTS public.merchant_statement(uuid, date, date);
DROP POLICY IF EXISTS chat_rooms_no_direct_order_room ON public.chat_rooms;
DROP POLICY IF EXISTS chat_rooms_no_retype_to_order ON public.chat_rooms;
DROP INDEX IF EXISTS public.chat_rooms_one_order_room;
DELETE FROM public.chat_rooms WHERE room_type = 'order';
ALTER TABLE public.products DROP COLUMN IF EXISTS lead_time_days;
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
