-- Rollback for qa_batch_gaps_r21.sql: restores the 749 merchant_create_delivery_batch body verbatim (749_settlement_fix.sql:2988-3023 on master 6fab14d1). Produced by: qa-testing-r21 lane.
CREATE OR REPLACE FUNCTION public.merchant_create_delivery_batch(p_order_ids uuid[], p_driver_id uuid DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_m uuid; v_b uuid; v_oid uuid; v_n integer := 0; v_goods numeric := 0;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT id INTO v_m FROM public.merchants WHERE owner_user_id = auth.uid();
  IF v_m IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_MERCHANT'); END IF;
  IF p_order_ids IS NULL OR array_length(p_order_ids, 1) IS NULL OR array_length(p_order_ids, 1) = 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_ORDERS');
  END IF;
  IF p_driver_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.drivers WHERE id = p_driver_id) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  INSERT INTO public.delivery_batches (merchant_id, driver_id) VALUES (v_m, p_driver_id) RETURNING id INTO v_b;
  FOREACH v_oid IN ARRAY p_order_ids LOOP
    UPDATE public.orders SET batch_id = v_b
     WHERE id = v_oid AND merchant_id = v_m AND batch_id IS NULL;
    IF FOUND THEN
      v_n := v_n + 1;
      v_goods := v_goods + COALESCE(public._order_goods_value(v_oid), 0);
    END IF;
  END LOOP;
  IF v_n = 0 THEN
    DELETE FROM public.delivery_batches WHERE id = v_b;
    RETURN jsonb_build_object('ok', false, 'code', 'NO_ORDERS');
  END IF;
  RETURN jsonb_build_object('ok', true, 'batch_id', v_b, 'orders', v_n, 'goods_total', v_goods);
END;
$function$;

-- Under-insured acceptance (4q): the merchant accepts an under-insured
-- captain knowing the shortfall - HE bears the risk AND the excess
-- (RESOLVED 01:21 EET). Recorded on the batch row.
--
