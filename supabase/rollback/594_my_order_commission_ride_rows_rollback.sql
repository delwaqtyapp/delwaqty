-- Restores the 590 body of my_order_commission verbatim (order and order_driver rows only).
CREATE OR REPLACE FUNCTION public.my_order_commission(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated' USING ERRCODE = '28000';
  END IF;
  RETURN COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
             'role', CASE pc.reference_type WHEN 'order' THEN 'merchant' ELSE 'driver' END,
             'gross', pc.gross_amount, 'rate', pc.commission_rate,
             'commission', pc.commission_amount, 'net', pc.net_amount, 'currency', pc.currency)
           ORDER BY pc.reference_type)
      FROM public.platform_commissions pc
     WHERE pc.reference_id = p_order_id
       AND pc.member_id = v_uid
       AND pc.reference_type IN ('order', 'order_driver')), '[]'::jsonb);
END;
$function$;
REVOKE ALL ON FUNCTION public.my_order_commission(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.my_order_commission(uuid) TO authenticated, service_role;
