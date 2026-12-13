-- Rollback for qa_tip_gaps_r21.sql: restores the 749 driver_record_tip body verbatim (749_settlement_fix.sql:1761-1811 on master 6fab14d1). Produced by: qa-testing-r21 lane.
CREATE OR REPLACE FUNCTION public.driver_record_tip(p_order_id uuid, p_amount numeric, p_source text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_d uuid; v_bal numeric; v_cust uuid;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  IF p_amount IS NULL OR p_amount <= 0 OR p_amount > 1000000 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT');
  END IF;
  IF p_source NOT IN ('customer', 'merchant') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_SOURCE');
  END IF;
  -- The caller is the customer (p_source='customer') or the merchant
  -- (p_source='merchant'); the captain is resolved from the order.
  IF p_order_id IS NOT NULL THEN
    SELECT driver_id, user_id INTO v_d, v_cust FROM public.orders WHERE id = p_order_id;
    IF v_d IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
    IF p_source = 'customer' THEN
      -- 749 fix round: the payer must be the order's customer. orders.user_id
      -- is the customer column (000_baseline orders DDL). The old body did
      -- nothing here, so any signed-in user could tip any order.
      IF v_cust IS DISTINCT FROM auth.uid() THEN
        RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
      END IF;
    ELSIF NOT EXISTS (SELECT 1 FROM public.merchants m WHERE m.id = (SELECT merchant_id FROM public.orders WHERE id = p_order_id) AND m.owner_user_id = auth.uid()) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
    END IF;
  ELSE
    -- Shop-to-captain tip with no order: the caller must be a merchant; the
    -- captain is the merchant's currently assigned driver — not resolvable
    -- here, so a shop tip always carries an order. Rejected without one.
    RETURN jsonb_build_object('ok', false, 'code', 'ORDER_REQUIRED');
  END IF;
  -- 749 fix round: one tip per (order, source). The unique index is the race
  -- guard; this pre-check (and the catch below) return a clean code instead of
  -- a raw 23505, so a double tap on the tip button is not an error screen.
  IF EXISTS (SELECT 1 FROM public.driver_tips_ledger
              WHERE order_id = p_order_id AND source = p_source) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_TIPPED');
  END IF;
  SELECT COALESCE(sum(amount), 0) INTO v_bal FROM public.driver_tips_ledger WHERE driver_id = v_d;
  BEGIN
    INSERT INTO public.driver_tips_ledger (driver_id, order_id, source, amount, balance_after, reason, actor_id)
    VALUES (v_d, p_order_id, p_source, round(p_amount, 2), v_bal + round(p_amount, 2), 'tip — no commission, ever', auth.uid());
  EXCEPTION WHEN unique_violation THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_TIPPED');
  END;
  RETURN jsonb_build_object('ok', true, 'driver_id', v_d, 'tips_balance', v_bal + round(p_amount, 2));
END;
$function$;
