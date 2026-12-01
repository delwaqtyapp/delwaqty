-- 594: my_order_commission also returns the driver commission row recorded against the ride of this order.
-- my_order_commission (590) returned [] to a driver on the main delivery path.
-- Orders delivered through a ride store the driver's platform_commissions row as reference_type 'ride' with
-- reference_id = the RIDE id (not the order id), and the 590 filter only matched 'order'/'order_driver' on the
-- order id. This version also matches 'ride' rows whose ride belongs to p_order_id (rides.order_id, indexed).
-- Read-only, own rows only (member_id = auth.uid()). Signature and grants unchanged. Re-runnable.
-- Pin: aborts if the live body is not the 590 body (md5 of prosrc b7d4032e3a34b67783bb8cb26f21298b, from the 590 file;
-- security to confirm on prod).
DO $$
BEGIN
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.my_order_commission(uuid)'::regprocedure))
     <> 'b7d4032e3a34b67783bb8cb26f21298b' THEN
    RAISE EXCEPTION 'my_order_commission body differs from 590; review before replacing';
  END IF;
END $$;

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
     WHERE pc.member_id = v_uid
       AND (
         (pc.reference_type IN ('order', 'order_driver') AND pc.reference_id = p_order_id)
         OR (pc.reference_type = 'ride'
             AND pc.reference_id IN (SELECT r.id FROM public.rides r WHERE r.order_id = p_order_id))
       )), '[]'::jsonb);
END;
$function$;
REVOKE ALL ON FUNCTION public.my_order_commission(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.my_order_commission(uuid) TO authenticated, service_role;
