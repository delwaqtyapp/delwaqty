-- 1362: a new product starts untracked, both create paths agree, and the board shows and counts it.
--
--   A  an admin insert that names no quantity  -> stock_quantity IS NULL, not 0
--   B  the board                               -> the product is VISIBLE, stock_state 'untracked',
--                                                 total NULL, counted under 'untracked' and not
--                                                 under 'out_of_stock'
--   C  a product already at 0                  -> still visible and still 'empty', untouched
--   D  the POS quick-add's body                -> its COALESCE to 0 is gone and its NULLIF remains
--
-- B is the case that fails before this file: the rows CTE filtered NULL-stock products out
-- (1243:843), so the product the till sells was absent from the board entirely. C is the case
-- that keeps the fix honest: this migration deliberately does not convert existing zero-stock
-- products, so they must keep rendering exactly as they did.
--
-- The fixture is 1311's: a platform owner passes is_admin() and _admin_write_scope. Everything is
-- rolled back.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;

DO $t$
DECLARE
  v_owner  uuid := gen_random_uuid();
  v_mowner uuid := gen_random_uuid();
  v_mer    uuid := gen_random_uuid();
  v_new    uuid;
  v_zero   uuid;
  v_res    jsonb;
  v_board  jsonb;
  v_item   jsonb;
  v_src    text;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (v_owner, v_owner::text || '@example.invalid'),
                                           (v_mowner, v_mowner::text || '@example.invalid')
    ON CONFLICT DO NOTHING;
  INSERT INTO public.users(id, email, role) VALUES (v_owner, v_owner::text || '@example.invalid', 'owner'),
                                                   (v_mowner, v_mowner::text || '@example.invalid', 'merchant')
    ON CONFLICT(id) DO UPDATE SET role = EXCLUDED.role;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (v_mer, v_mowner, 'zz1362 store', 10, 0, 'active', true);
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

  -- A: an admin insert that says nothing about quantity.
  v_res := public.admin_upsert_product(NULL, v_mer, 'zz1362 admin rice', NULL, 20);
  ASSERT (v_res ->> 'success')::boolean,
    format('1362 A: the admin insert failed: %s', v_res::text);
  SELECT id INTO v_new FROM public.products WHERE merchant_id = v_mer AND name = 'zz1362 admin rice';
  ASSERT v_new IS NOT NULL, '1362 A: the admin insert wrote no product row';
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_new) IS NULL,
    format('1362 A: a product created with no quantity is tracked at %s, not untracked',
           (SELECT stock_quantity FROM public.products WHERE id = v_new));

  -- B: the board shows it, labelled, and counts it in the right place.
  v_board := public.cashier_inventory_board(v_mer);
  ASSERT (v_board ->> 'ok')::boolean, format('1362 B: the board refused: %s', v_board::text);
  SELECT i INTO v_item FROM jsonb_array_elements(v_board -> 'items') i
   WHERE (i ->> 'id')::uuid = v_new;
  ASSERT v_item IS NOT NULL,
    '1362 B: the board hides a product the till sells - an untracked product is absent from items';
  ASSERT (v_item ->> 'stock_state') = 'untracked',
    format('1362 B: an untracked product renders as %s', v_item ->> 'stock_state');
  ASSERT (v_item -> 'total') = 'null'::jsonb,
    format('1362 B: an untracked product reports total %s instead of null', v_item ->> 'total');
  ASSERT (v_board -> 'counters' ->> 'untracked')::int >= 1,
    format('1362 B: the board does not count untracked products: counters %s',
           (v_board -> 'counters')::text);
  ASSERT (v_board -> 'counters' ->> 'out_of_stock')::int = 0,
    format('1362 B: an untracked product is counted as out_of_stock: counters %s',
           (v_board -> 'counters')::text);

  -- C: a product already at 0 is untouched by this migration.
  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (gen_random_uuid(), v_mer, 'zz1362 zero rice', 20, true, 0)
    RETURNING id INTO v_zero;
  v_board := public.cashier_inventory_board(v_mer);
  SELECT i INTO v_item FROM jsonb_array_elements(v_board -> 'items') i
   WHERE (i ->> 'id')::uuid = v_zero;
  ASSERT v_item IS NOT NULL, '1362 C: a product tracked at 0 vanished from the board';
  ASSERT (v_item ->> 'stock_state') = 'empty',
    format('1362 C: a product tracked at 0 renders as %s, not empty', v_item ->> 'stock_state');

  -- D: the POS quick-add no longer turns an absent count into zero.
  v_src := pg_get_functiondef('public.cashier_add_product(jsonb,uuid,text)'::regprocedure);
  ASSERT position('COALESCE(NULLIF(p_payload->>''stock_quantity'','''')::integer, 0)' in v_src) = 0,
    '1362 D: cashier_add_product still coalesces an absent quantity to 0';
  ASSERT position('NULLIF(p_payload->>''stock_quantity'','''')::integer' in v_src) > 0,
    '1362 D: cashier_add_product no longer reads the payload quantity through NULLIF';
END $t$;

ROLLBACK;
