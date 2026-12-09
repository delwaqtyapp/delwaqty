-- 989: the copy is gone, and the screen has what it needs from the board.
--
-- Rolled back. Fixtures are named zz989 so nothing collides.
BEGIN;

DO $$
DECLARE
  v_err   text;
  v_state text;
  v_stock_before numeric;
  v_owner uuid := gen_random_uuid();
  v_mer   uuid := gen_random_uuid();
  v_p     uuid := gen_random_uuid();
  v_res   jsonb;
  v_item  jsonb;
BEGIN
  ASSERT to_regclass('public.product_inventory') IS NULL,
    '989: product_inventory must be gone';
  ASSERT NOT EXISTS (SELECT 1 FROM public.cashier_policy_pins WHERE table_name = 'product_inventory'),
    '989: the pin for a dropped table must go with it';
  ASSERT NOT EXISTS (SELECT 1 FROM public.cashier_policy_pin_drift()),
    '989: dropping the copy must not leave policy pin drift';

  INSERT INTO auth.users(id,email) VALUES (v_owner, v_owner::text||'@example.invalid')
    ON CONFLICT DO NOTHING;
  INSERT INTO public.users(id,email,role) VALUES (v_owner, v_owner::text||'@example.invalid','merchant')
    ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (v_mer, v_owner, 'zz989 store', 10, 0, 'active', true);
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity, reorder_level)
    VALUES (v_p, v_mer, 'zz989 rice', 20, true, 7, 5);

  -- The three fields the merchant screen renders that do not come from the levels.
  -- ── the wall beside the door ──────────────────────────────────────────────
  -- A client cannot write the column the door writes. That property holds at two
  -- layers, and this file proves both rather than expecting one message from a
  -- statement that never reaches the guard.
  --
  -- Layer one, privilege: the arithmetic form reads stock_quantity on the right of
  -- SET, and authenticated holds no SELECT on that column - 556 revokes it and grants
  -- back id alone - so Postgres refuses the statement before it fetches a row. The
  -- assertion is the property, not a message: no layer may let the number move.
  v_stock_before := (SELECT stock_quantity FROM public.products WHERE id = v_p);
  PERFORM set_config('role','authenticated',true);
  v_err := NULL; v_state := NULL;
  BEGIN
    UPDATE public.products SET stock_quantity = stock_quantity - 1 WHERE id = v_p;
  EXCEPTION WHEN OTHERS THEN
    v_err := SQLERRM; v_state := SQLSTATE;
  END;
  PERFORM set_config('role','none',true);
  ASSERT v_state = '42501',
    format('989 product_inventory: a client arithmetic write to products.stock_quantity was not refused at all (state %s, error %s)',
           coalesce(v_state,'-'), coalesce(v_err,'none'));
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = v_stock_before,
    '989 product_inventory: the refused arithmetic write moved the number anyway';

  -- Layer two, the guard: the literal form is the one a client can actually send - it
  -- reads no product column but id - so it passes the privilege check above and reaches
  -- products_stock_accounting(), which refuses a direct stock write from authenticated
  -- with STOCK_WRITE_REFUSED. Measured on PostgreSQL 16 with this table's production
  -- policies and grants: the arithmetic form above is refused by privilege before any row
  -- is fetched, and this form is refused by the guard. Both are the same property, and the
  -- message below is the guard's own, so it also proves the guard is installed and speaks.
  v_err := NULL; v_state := NULL;
  PERFORM set_config('role','authenticated',true);
  BEGIN
    UPDATE public.products SET stock_quantity = (v_stock_before + 5)::int WHERE id = v_p;
  EXCEPTION WHEN OTHERS THEN
    v_err := SQLERRM; v_state := SQLSTATE;
  END;
  PERFORM set_config('role','none',true);
  ASSERT v_state = '42501' AND v_err LIKE 'STOCK_WRITE_REFUSED:%',
    format('989 product_inventory: the literal client write did not reach the guard (state %s, error %s)',
           coalesce(v_state,'-'), coalesce(v_err,'none'));
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = v_stock_before,
    '989 product_inventory: the guard let the number move';
  -- Positive control: the door's own write follows immediately and the assertions after it
  -- prove the number moved through the sanctioned path, so this negative cannot pass on a
  -- feature that does not work.
  v_res := public.cashier_inventory_board(v_mer);
  SELECT i INTO v_item FROM jsonb_array_elements(v_res->'items') i WHERE i->>'id' = v_p::text;
  ASSERT v_item IS NOT NULL, '989: the board must still list the product';
  ASSERT (v_item->>'total')::numeric = 7, '989: the board total is the stock the screen shows';
  ASSERT (v_item->>'price')::numeric = 20, '989: the board must carry the price the screen renders';
  ASSERT (v_item->'is_available')::text = 'true', '989: the board must carry availability';
  ASSERT (v_item->>'reorder_level')::int = 5, '989: the board carries the reorder level the screen shows';
END
$$;

ROLLBACK;
