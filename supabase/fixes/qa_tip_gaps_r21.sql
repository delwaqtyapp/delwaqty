-- QA r21 fix (prepared, NOT merged, no migration number chosen -- DB keeper
-- owns numbers): two driver_record_tip gaps from
-- QA-WALLET-GAPS-R21-2026-12-12.md, read on master 6fab14d1 /
-- 749_settlement_fix.sql:1761-1811.
--   1. amount that rounds to 0.00 (e.g. 0.001) -> clean INVALID_AMOUNT
--      instead of a raw CHECK violation on driver_tips_ledger.amount.
--   2. orders.status is read (FOR UPDATE) and a 'cancelled' order is
--      refused with INVALID_STATE before any ledger write.
-- Everything else is the 749 body unchanged. Produced by: qa-testing-r21 lane.
CREATE OR REPLACE FUNCTION public.driver_record_tip(p_order_id uuid, p_amount numeric, p_source text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_d uuid; v_bal numeric; v_cust uuid; v_status text;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  -- QA r21 gap 1: 0.001 passed p_amount > 0, then round(,2)=0.00 hit the
  -- ledger CHECK (amount > 0) as a raw error. Judge the amount that will
  -- actually be stored, and refuse it with the clean code.
  IF p_amount IS NULL OR round(p_amount, 2) <= 0 OR p_amount > 1000000 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT');
  END IF;
  IF p_source IS NULL OR p_source NOT IN ('customer', 'merchant') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_SOURCE');
  END IF;
  -- The caller is the customer (p_source='customer') or the merchant
  -- (p_source='merchant'); the captain is resolved from the order.
  IF p_order_id IS NOT NULL THEN
    -- QA r21 gap 2: read the order status under a row lock so a cancel
    -- racing this tip cannot slip between the check and the insert.
    SELECT driver_id, user_id, status INTO v_d, v_cust, v_status
      FROM public.orders WHERE id = p_order_id FOR UPDATE;
    IF v_d IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
    -- QA r21 gap 2: a cancelled order must not accept a tip. (Whether tips
    -- should additionally require 'delivered' is a product decision, not
    -- assumed here; existing tests tip delivered orders.)
    IF v_status = 'cancelled' THEN
      RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE', 'status', v_status);
    END IF;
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
  -- QA r21 gap 4: balance_after is a sum snapshot; the order-row lock only
  -- serializes tips on the SAME order. Two orders for one captain raced and
  -- both wrote a stale balance_after (sum stayed true). Lock the captain's
  -- row (always after the order row, so lock order is consistent) before
  -- reading the sum, serializing every tip for this captain.
  PERFORM 1 FROM public.drivers WHERE id = v_d FOR UPDATE;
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
