-- QA r21 fix (prepared, NOT merged, no migration number chosen -- DB keeper
-- owns numbers): merchant_create_delivery_batch gaps from
-- QA-COMMISSION-GAPS-R21-2026-12-12.md, read on master 6fab14d1 /
-- 749_settlement_fix.sql:2988-3023.
--   1. Hard ceiling of 10 distinct orders (owner batch sizes 5/6/10);
--      11+ refused BATCH_TOO_LARGE before any batch row exists.
--   2. Only orders.status='ready' are linked; others are skipped and the
--      response reports 'skipped' instead of silently swallowing them.
-- Everything else is the 749 body unchanged. Produced by: qa-testing-r21 lane.
CREATE OR REPLACE FUNCTION public.merchant_create_delivery_batch(p_order_ids uuid[], p_driver_id uuid DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_m uuid; v_b uuid; v_oid uuid; v_n integer := 0; v_goods numeric := 0;
  v_distinct integer;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT id INTO v_m FROM public.merchants WHERE owner_user_id = auth.uid();
  IF v_m IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_MERCHANT'); END IF;
  IF p_order_ids IS NULL OR array_length(p_order_ids, 1) IS NULL OR array_length(p_order_ids, 1) = 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_ORDERS');
  END IF;
  -- QA r21: owner batch sizes are 5/6/10 -- 10 is the ceiling. Count
  -- distinct ids so a duplicated id cannot inflate (or dodge) the cap.
  SELECT count(DISTINCT x) INTO v_distinct FROM unnest(p_order_ids) AS x;
  IF v_distinct > 10 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'BATCH_TOO_LARGE',
      'orders', v_distinct, 'max_orders', 10);
  END IF;
  IF p_driver_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.drivers WHERE id = p_driver_id) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  INSERT INTO public.delivery_batches (merchant_id, driver_id) VALUES (v_m, p_driver_id) RETURNING id INTO v_b;
  FOREACH v_oid IN ARRAY p_order_ids LOOP
    -- QA r21: only a 'ready' order may enter a batch; pending/preparing/
    -- delivering/delivered/cancelled orders are skipped, never linked.
    UPDATE public.orders SET batch_id = v_b
     WHERE id = v_oid AND merchant_id = v_m AND batch_id IS NULL
       AND status = 'ready';
    IF FOUND THEN
      v_n := v_n + 1;
      v_goods := v_goods + COALESCE(public._order_goods_value(v_oid), 0);
    END IF;
  END LOOP;
  IF v_n = 0 THEN
    DELETE FROM public.delivery_batches WHERE id = v_b;
    RETURN jsonb_build_object('ok', false, 'code', 'NO_ORDERS');
  END IF;
  RETURN jsonb_build_object('ok', true, 'batch_id', v_b, 'orders', v_n,
    'skipped', v_distinct - v_n, 'goods_total', v_goods);
END;
$function$;

-- Under-insured acceptance (4q): the merchant accepts an under-insured
-- captain knowing the shortfall - HE bears the risk AND the excess
-- (RESOLVED 01:21 EET). Recorded on the batch row.
--
