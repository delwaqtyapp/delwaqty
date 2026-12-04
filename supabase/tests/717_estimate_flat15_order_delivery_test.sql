-- Run after migration 717. Synthetic fixtures only, everything rolled back.
-- estimate_delivery_fee must return the flat 15 EGP for merchant orders
-- (food/grocery) at any distance, while courier keeps the distance formula
-- and an unknown service type still fails closed.
BEGIN;
DO $$
DECLARE
  v_est jsonb;
BEGIN
  DELETE FROM public.delivery_pricing
   WHERE service_type IN ('food_delivery', 'grocery_delivery', 'courier');
  -- Live row values (Round 4 probe): without the fix, food 5 km is 23.50,
  -- grocery 5 km is 28.50 and grocery 10 km is 46.00.
  INSERT INTO public.delivery_pricing(service_type, base_fee, per_km, per_kg,
    minimum_fee, priority_multiplier, express_multiplier, currency, is_active)
  VALUES
    ('food_delivery', 8, 3, 0.5, 0, 1.2, 1.5, 'EGP', true),
    ('grocery_delivery', 10, 3.5, 1, 0, 1.2, 1.5, 'EGP', true),
    ('courier', 15, 5, 2, 20, 1.2, 1.5, 'EGP', true);

  -- (1) food orders are flat 15 at any distance
  v_est := public.estimate_delivery_fee('food_delivery', 5, 1.0, 'standard');
  ASSERT (v_est->>'success')::boolean, '717 1a: ' || v_est::text;
  ASSERT (v_est->>'fee')::numeric = 15.00, '717 1b: food 5 km fee ' || (v_est->>'fee');
  ASSERT (v_est->>'base_fee')::numeric = 15.00, '717 1c: food base_fee';
  ASSERT (v_est->>'distance_fee')::numeric = 0.00, '717 1d: food distance_fee';
  ASSERT (v_est->>'weight_fee')::numeric = 0.00, '717 1e: food weight_fee';
  ASSERT v_est->>'currency' = 'EGP', '717 1f: food currency';
  v_est := public.estimate_delivery_fee('food_delivery', 10, 2.0, 'standard');
  ASSERT (v_est->>'fee')::numeric = 15.00, '717 1g: food 10 km fee ' || (v_est->>'fee');

  -- (2) grocery orders are flat 15 at any distance, even express
  v_est := public.estimate_delivery_fee('grocery_delivery', 5, 1.0, 'standard');
  ASSERT (v_est->>'fee')::numeric = 15.00, '717 2a: grocery 5 km fee ' || (v_est->>'fee');
  v_est := public.estimate_delivery_fee('grocery_delivery', 10, 1.0, 'standard');
  ASSERT (v_est->>'fee')::numeric = 15.00, '717 2b: grocery 10 km fee ' || (v_est->>'fee');
  v_est := public.estimate_delivery_fee('grocery_delivery', 5, 1.0, 'express');
  ASSERT (v_est->>'fee')::numeric = 15.00, '717 2c: grocery express fee ' || (v_est->>'fee');

  -- (3) courier keeps the distance formula (15 + 5*3 + 2*1 = 32.00)
  v_est := public.estimate_delivery_fee('courier', 3, 1.0, 'standard');
  ASSERT (v_est->>'success')::boolean, '717 3a: ' || v_est::text;
  ASSERT (v_est->>'fee')::numeric = 32.00, '717 3b: courier 3 km fee ' || (v_est->>'fee');

  -- (4) unknown service type still fails closed
  v_est := public.estimate_delivery_fee('bogus_service', 5, 1.0, 'standard');
  ASSERT NOT (v_est->>'success')::boolean, '717 4a: ' || v_est::text;
  ASSERT v_est->>'reason' = 'pricing_not_found', '717 4b: ' || v_est::text;

  RAISE NOTICE '717 flat-15 order estimate: all assertions passed';
END $$;
ROLLBACK;
