-- 842_drop_assign_order_manual_rollback.sql
--
-- Recreates assign_order_manual exactly as the baseline had it (000:5268) with
-- its original grants. Its gate still names DISPATCH_MANUAL, which is outside
-- _valid_permission(), so it is owner-only again, as it was.

SET lock_timeout = '5s';

CREATE OR REPLACE FUNCTION public.assign_order_manual(p_order_id uuid, p_driver_id uuid, p_admin_id uuid DEFAULT NULL::uuid, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_order orders%ROWTYPE;
BEGIN
  IF NOT (public._is_owner_uid(auth.uid())
          OR public.admin_has_permission('DISPATCH_MANUAL', NULL)) THEN
    RAISE EXCEPTION 'forbidden';
  END IF;
  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF v_order.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'NOT_FOUND');
  END IF;
  IF v_order.dispatch_status <> 'PENDING_DISPATCH' OR v_order.driver_id IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'STALE');
  END IF;
  UPDATE public.orders
    SET driver_id = p_driver_id, dispatch_status = 'ASSIGNED', status = 'preparing'
    WHERE id = p_order_id;
  UPDATE public.order_dispatch
    SET status = 'accepted', candidate_driver_id = p_driver_id, assigned_by = p_admin_id, updated_at = now()
    WHERE order_id = p_order_id;
  PERFORM public.log_admin_action('DISPATCH_MANUAL', 'order', p_order_id::text,
    NULL, jsonb_build_object('driver', p_driver_id), p_reason, 'GLOBAL');
  RETURN jsonb_build_object('ok', true);
END;
$function$;

REVOKE ALL ON FUNCTION public.assign_order_manual(uuid, uuid, uuid, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.assign_order_manual(uuid, uuid, uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.assign_order_manual(uuid, uuid, uuid, text) TO postgres;
GRANT EXECUTE ON FUNCTION public.assign_order_manual(uuid, uuid, uuid, text) TO service_role;
