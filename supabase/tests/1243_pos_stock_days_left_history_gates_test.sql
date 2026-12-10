-- 1243 item 5, the history half: the board shows days_left only when there is enough sales
-- history to divide by.
--
-- The rule (the merchant screen is drawn on it): no "days left" without enough history.
-- Enough means at least three sale movements AND a first sale at least seven days ago.
-- 986 section 8 proves the number when the gates pass (and that it divides the sellable
-- stock). It does not prove that the gates hold: with either gate removed the whole suite
-- stayed green, so a product sold once yesterday would read "enough for N days".
--
-- Written against the rule, not the implementation. Each refusal has a control beside it
-- that differs only in the state under test.
--   A  one sale, long ago          -> days_left NULL        (too few movements)
--   B  one sale, yesterday         -> days_left NULL
--   C  three sales, all < 7 days   -> days_left NULL        (too young)
--   D  three sales, first 8 days   -> days_left is a number (the control for B and C)
--
-- Fixtures are named zz1243h. Synthetic only. Rolled back.
BEGIN;

DO $$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_mer   uuid := gen_random_uuid();
  v_a uuid := gen_random_uuid();
  v_b uuid := gen_random_uuid();
  v_c uuid := gen_random_uuid();
  v_d uuid := gen_random_uuid();
  v_board jsonb;
  v_item  jsonb;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (v_owner, v_owner::text || '@example.invalid')
    ON CONFLICT DO NOTHING;
  INSERT INTO public.users(id, email, role) VALUES (v_owner, v_owner::text || '@example.invalid', 'merchant')
    ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (v_mer, v_owner, 'zz1243h store', 10, 0, 'active', true);
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (v_a, v_mer, 'zz1243h A', 10, true, 10),
           (v_b, v_mer, 'zz1243h B', 10, true, 10),
           (v_c, v_mer, 'zz1243h C', 10, true, 10),
           (v_d, v_mer, 'zz1243h D', 10, true, 10);

  INSERT INTO public.pos_stock_moves(merchant_id, product_id, kind, qty, created_at) VALUES
    (v_mer, v_a, 'sale', -5, now() - interval '20 days'),
    (v_mer, v_b, 'sale', -5, now() - interval '1 day'),
    (v_mer, v_c, 'sale', -2, now() - interval '5 days'),
    (v_mer, v_c, 'sale', -2, now() - interval '3 days'),
    (v_mer, v_c, 'sale', -2, now() - interval '1 day'),
    (v_mer, v_d, 'sale', -2, now() - interval '8 days'),
    (v_mer, v_d, 'sale', -2, now() - interval '4 days'),
    (v_mer, v_d, 'sale', -2, now() - interval '1 day');

  v_board := public.cashier_inventory_board(v_mer);

  SELECT i INTO v_item FROM jsonb_array_elements(v_board->'items') i WHERE i->>'id' = v_d::text;
  ASSERT (v_item->>'days_left') IS NOT NULL,
    format('1243h D: the control failed, three sales over eight days should give a forecast, got %s', v_item);

  SELECT i INTO v_item FROM jsonb_array_elements(v_board->'items') i WHERE i->>'id' = v_a::text;
  ASSERT (v_item->>'days_left') IS NULL,
    format('1243h A: one sale gave a days_left of %s, which is a number with no history behind it', v_item->>'days_left');

  SELECT i INTO v_item FROM jsonb_array_elements(v_board->'items') i WHERE i->>'id' = v_b::text;
  ASSERT (v_item->>'days_left') IS NULL,
    format('1243h B: one sale yesterday gave a days_left of %s', v_item->>'days_left');

  SELECT i INTO v_item FROM jsonb_array_elements(v_board->'items') i WHERE i->>'id' = v_c::text;
  ASSERT (v_item->>'days_left') IS NULL,
    format('1243h C: three sales on a product first sold five days ago gave a days_left of %s', v_item->>'days_left');
END $$;

ROLLBACK;
