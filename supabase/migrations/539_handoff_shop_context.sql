-- my_pending_handoffs: add merchant_id and merchant_name so a shop-specific
-- wallet page can show only its own handoffs, and an unscoped list can label
-- each row with the actual shop. Output-only change: same filters, same order,
-- two extra jsonb keys. No table or privilege changes.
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
             'merchant_id', h.merchant_id, 'merchant_name', m.name,
             'delivered_at', h.delivered_at) AS x
      FROM public.direct_handoffs h
      LEFT JOIN public.drivers d ON d.id = h.driver_id
      LEFT JOIN public.merchants m ON m.id = h.merchant_id
     WHERE h.state NOT IN ('both_confirmed', 'resolved')
       AND (d.user_id = v_uid OR m.owner_user_id = v_uid)
     ORDER BY h.delivered_at DESC LIMIT 50) q), '[]'::jsonb));
END;
$function$;
