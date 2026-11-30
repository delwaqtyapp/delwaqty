-- Rollback for 539 (my_pending_handoffs shop context). Restores the exact
-- 535-era function body (live pre-image: functiondef md5 132455cb01fab2ce43465ebb896696e2,
-- prosrc md5 02207f1db39408f6deaa39382d729426) and reasserts the ACL.
-- CREATE OR REPLACE keeps the existing ACL; the REVOKE/GRANT below is explicit
-- so the end state never depends on what ran before.
CREATE OR REPLACE FUNCTION public.my_pending_handoffs()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  RETURN jsonb_build_object('ok', true, 'items', COALESCE((SELECT jsonb_agg(x ORDER BY (x->>'delivered_at') DESC) FROM (
    SELECT jsonb_build_object('order_id', h.order_id, 'order_ref', left(h.order_id::text, 8), 'amount', h.amount, 'state', h.state,
             'role', CASE WHEN d.user_id = v_uid THEN 'driver' ELSE 'merchant' END,
             'my_confirmed', CASE WHEN d.user_id = v_uid THEN h.driver_confirmed_at IS NOT NULL ELSE h.merchant_confirmed_at IS NOT NULL END,
             'delivered_at', h.delivered_at) AS x
      FROM public.direct_handoffs h
      LEFT JOIN public.drivers d ON d.id = h.driver_id
      LEFT JOIN public.merchants m ON m.id = h.merchant_id
     WHERE h.state NOT IN ('both_confirmed', 'resolved')
       AND (d.user_id = v_uid OR m.owner_user_id = v_uid)
     ORDER BY h.delivered_at DESC LIMIT 50) q), '[]'::jsonb));
END;
$function$;
REVOKE ALL ON FUNCTION public.my_pending_handoffs() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.my_pending_handoffs() TO authenticated, service_role;
