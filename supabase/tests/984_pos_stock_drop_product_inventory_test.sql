-- 984: the copy is gone, and the screen has what it needs from the board.
--
-- Rolled back. Fixtures are named zz984 so nothing collides.
BEGIN;

DO $$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_mer   uuid := gen_random_uuid();
  v_p     uuid := gen_random_uuid();
  v_res   jsonb;
  v_item  jsonb;
BEGIN
  ASSERT to_regclass('public.product_inventory') IS NULL,
    '984: product_inventory must be gone';
  ASSERT NOT EXISTS (SELECT 1 FROM public.cashier_policy_pins WHERE table_name = 'product_inventory'),
    '984: the pin for a dropped table must go with it';
  ASSERT NOT EXISTS (SELECT 1 FROM public.cashier_policy_pin_drift()),
    '984: dropping the copy must not leave policy pin drift';

  INSERT INTO auth.users(id,email) VALUES (v_owner, v_owner::text||'@example.invalid')
    ON CONFLICT DO NOTHING;
  INSERT INTO public.users(id,email,role) VALUES (v_owner, v_owner::text||'@example.invalid','merchant')
    ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (v_mer, v_owner, 'zz984 store', 10, 0, 'active', true);
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity, reorder_level)
    VALUES (v_p, v_mer, 'zz984 rice', 20, true, 7, 5);

  -- The three fields the merchant screen renders that do not come from the levels.
  v_res := public.cashier_inventory_board(v_mer);
  SELECT i INTO v_item FROM jsonb_array_elements(v_res->'items') i WHERE i->>'id' = v_p::text;
  ASSERT v_item IS NOT NULL, '984: the board must still list the product';
  ASSERT (v_item->>'total')::numeric = 7, '984: the board total is the stock the screen shows';
  ASSERT (v_item->>'price')::numeric = 20, '984: the board must carry the price the screen renders';
  ASSERT (v_item->'is_available')::text = 'true', '984: the board must carry availability';
  ASSERT (v_item->>'reorder_level')::int = 5, '984: the board carries the reorder level the screen shows';
END
$$;

ROLLBACK;
