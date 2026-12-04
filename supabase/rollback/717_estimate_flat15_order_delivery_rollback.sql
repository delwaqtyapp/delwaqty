-- Rollback for 717: restore the pre-717 estimate_delivery_fee (distance formula
-- for every service type, including food/grocery orders). Verbatim baseline body.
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
