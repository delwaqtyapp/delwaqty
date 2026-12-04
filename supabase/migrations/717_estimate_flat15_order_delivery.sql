-- 717: estimate_delivery_fee returns the flat platform fee for merchant orders (R4-10).
-- Why: create_order charges a flat 15 EGP for food/grocery orders, but the estimate
-- added distance + weight on top of the pricing row (food 5 km -> 23.50, grocery
-- 5 km -> 28.50, grocery 10 km -> 46.00). No customer screen calls the estimate for
-- orders today, but any screen wired to it later would show one price and charge
-- another. The owner decision is flat 15 EGP platform-wide for orders.
-- Courier (and every other delivery service) keeps the distance formula: the
-- courier fare IS the distance quote and request_courier_delivery stores it as the
-- amount the driver collects, so changing it would break courier pricing.
-- Re-runnable (CREATE OR REPLACE). Signature and grants unchanged.
DO $$
BEGIN
  IF to_regprocedure('public.estimate_delivery_fee(text, numeric, numeric, text)') IS NULL THEN
    RAISE EXCEPTION '717: estimate_delivery_fee(text, numeric, numeric, text) is missing';
  END IF;
END $$;

CREATE OR REPLACE FUNCTION public.estimate_delivery_fee(p_service_type text, p_distance_km numeric, p_weight_kg numeric DEFAULT 1.0, p_priority text DEFAULT 'standard'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_pricing RECORD;
  v_fee DECIMAL;
  v_multiplier DECIMAL := 1.0;
BEGIN
  -- R4-10 / 717: merchant orders are flat 15 EGP (owner decision). The distance
  -- row must never leak a second price into an order flow.
  IF p_service_type IN ('food_delivery', 'grocery_delivery') THEN
    RETURN jsonb_build_object(
      'success', true,
      'fee', 15.00,
      'base_fee', 15.00,
      'distance_fee', 0.00,
      'weight_fee', 0.00,
      'multiplier', 1.0,
      'currency', 'EGP'
    );
  END IF;

  SELECT * INTO v_pricing FROM delivery_pricing WHERE service_type = p_service_type AND is_active = true;
  IF v_pricing IS NULL THEN
    RETURN jsonb_build_object('success', false, 'reason', 'pricing_not_found');
  END IF;

  v_fee := v_pricing.base_fee + (v_pricing.per_km * p_distance_km) + (v_pricing.per_kg * p_weight_kg);

  IF p_priority = 'priority' THEN
    v_multiplier := v_pricing.priority_multiplier;
  ELSIF p_priority = 'express' THEN
    v_multiplier := v_pricing.express_multiplier;
  END IF;

  v_fee := v_fee * v_multiplier;

  IF v_fee < v_pricing.minimum_fee THEN
    v_fee := v_pricing.minimum_fee;
  END IF;

  RETURN jsonb_build_object(
    'success', true,
    'fee', ROUND(v_fee, 2),
    'base_fee', v_pricing.base_fee,
    'distance_fee', ROUND(v_pricing.per_km * p_distance_km, 2),
    'weight_fee', ROUND(v_pricing.per_kg * p_weight_kg, 2),
    'multiplier', v_multiplier,
    'currency', v_pricing.currency
  );
END;
$function$;
REVOKE ALL ON FUNCTION public.estimate_delivery_fee(p_service_type text, p_distance_km numeric, p_weight_kg numeric, p_priority text) FROM PUBLIC;
