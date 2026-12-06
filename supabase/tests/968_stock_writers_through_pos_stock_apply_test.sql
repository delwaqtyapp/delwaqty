-- 968: the twelve stock writers go through pos_stock_apply, the one door.
--
-- Migration 967 opened the door (pos_stock_apply) and put a guard on the
-- table (a trigger refusing direct client writes to products.stock_quantity).
-- This migration walks the twelve live writers through that door and widens
-- the guard to all three totals (stock_quantity, shelf_qty, store_qty).
--
-- What this test proves, per path:
--   1. the guard refuses a direct authenticated write to EACH of the three
--      totals (967 only guarded stock_quantity; 968 adds shelf_qty/store_qty).
--   2. pos_stock_apply gained op 'void_restore' and p_sale_id: a sale books
--      its moves under its sale_id, and a void_restore with the same sale_id
--      puts exactly that amount back.
--   3. the void's restore query (the shape _pos_void_core uses: sum the
--      'sale' moves for a sale_id) sees what the sale took.
--   4. _finalize_order_cancel restocks through pos_stock_apply ('return'),
--      one ledger row per product, totals correct.
--   5. adjust_stock and set_stock_absolute set the absolute total through
--      pos_stock_apply ('count'), ledger kind 'count_adjustment'.
--   6. the per-path matrix, on the installed definitions: each of the ten
--      rewired writers routes through pos_stock_apply; the two writers that
--      only INSERT a product (cashier_add_product, merchant_apply_preset) do
--      not, by design — the 967 AFTER INSERT trigger opens their batch.
--   7. idempotency still holds on the extended signature.
--   8. the invariant shelf_qty + store_qty = stock_quantity.
--
-- Rolled back. Fixtures are named zz968 so nothing collides.
BEGIN;

DO $$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_mer   uuid := gen_random_uuid();
  v_p     uuid := gen_random_uuid();
  v_p2    uuid := gen_random_uuid();
  v_untracked uuid := gen_random_uuid();
  v_sale  uuid := gen_random_uuid();
  v_order uuid := gen_random_uuid();
  v_op    uuid := gen_random_uuid();
  v_b     bigint;
  v_res   jsonb;
  v_n     integer;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (v_owner, v_owner::text||'@example.invalid')
    ON CONFLICT DO NOTHING;
  INSERT INTO public.users(id,email,role) VALUES (v_owner, v_owner::text||'@example.invalid','merchant')
    ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (v_mer, v_owner, 'zz968 store', 10, 0, 'active', true);

  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

  -- A tracked product with 10 on the shelf, and a second one for the cancel.
  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (v_p, v_mer, 'zz968 rice', 20, true, 10);
  SELECT id INTO v_b FROM public.pos_stock_batches WHERE product_id = v_p;
  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (v_p2, v_mer, 'zz968 beans', 15, true, 6);

  -- ── 1. the guard refuses a direct client write to EACH of the three totals ──
  PERFORM set_config('role','authenticated',true);
  BEGIN
    UPDATE public.products SET shelf_qty = 999 WHERE id = v_p;
    RAISE EXCEPTION '968: a direct authenticated write to products.shelf_qty was allowed';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;   -- the guard, as designed
  END;
  BEGIN
    UPDATE public.products SET store_qty = 999 WHERE id = v_p;
    RAISE EXCEPTION '968: a direct authenticated write to products.store_qty was allowed';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;   -- the guard, as designed
  END;
  BEGIN
    UPDATE public.products SET stock_quantity = 999 WHERE id = v_p;
    RAISE EXCEPTION '968: a direct authenticated write to products.stock_quantity was allowed';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;   -- the guard, as designed
  END;
  RESET ROLE;
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 10
     AND (SELECT shelf_qty FROM public.products WHERE id = v_p) = 10
     AND (SELECT store_qty FROM public.products WHERE id = v_p) = 0,
    '968: the three refused client writes must have changed nothing';

  -- ── 2. the extension: a sale books its moves under its sale_id ────────────
  v_res := public.pos_stock_apply(
    p_merchant_id => v_mer, p_product_id => v_p, p_op => 'sale', p_qty => 3,
    p_reason => 'sale', p_note => 'walk-in sale', p_sale_id => v_sale);
  ASSERT (v_res->>'ok')::boolean, '968: sale with a sale_id failed: %', v_res;
  ASSERT (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_b AND place = 'shelf') = 7,
    '968: the sale must come off the shelf batch';
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 7,
    '968: the sale must move the total';
  ASSERT (SELECT count(*) FROM public.pos_stock_moves
           WHERE product_id = v_p AND kind = 'sale' AND qty = -3 AND sale_id = v_sale) = 1,
    '968: the sale move must carry the sale_id';

  -- ── 2b. void_restore with the same sale_id puts exactly that amount back ──
  v_res := public.pos_stock_apply(
    p_merchant_id => v_mer, p_product_id => v_p, p_op => 'void_restore', p_qty => 3,
    p_place => 'shelf', p_reason => 'void', p_note => 'void ' || v_sale::text, p_sale_id => v_sale);
  ASSERT (v_res->>'ok')::boolean, '968: void_restore failed: %', v_res;
  ASSERT (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_b AND place = 'shelf') = 10,
    '968: the void must put the units back on the shelf batch';
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 10,
    '968: the void must restore the total';
  ASSERT (SELECT count(*) FROM public.pos_stock_moves
           WHERE product_id = v_p AND kind = 'void_restore' AND qty = 3 AND sale_id = v_sale) = 1,
    '968: the void_restore move must carry the sale_id, under its own kind';

  -- ── 3. the void's restore query sees what the sale took ───────────────────
  ASSERT (SELECT COALESCE(-sum(qty),0) FROM public.pos_stock_moves
           WHERE sale_id = v_sale AND kind = 'sale' AND product_id = v_p) = 3,
    '968: the sale moves for a sale_id must add up to what the void restores';

  -- ── 4. _finalize_order_cancel restocks through pos_stock_apply ────────────
  INSERT INTO public.orders(id, merchant_id, user_id, status, stock_decremented, payment_status, total_amount)
    VALUES (v_order, v_mer, v_owner, 'confirmed', true, 'unpaid', 100);
  INSERT INTO public.order_items(order_id, product_id, quantity)
    VALUES (v_order, v_p2, 2);
  -- The order took 2 beans; take them off the levels the way the sale did.
  v_res := public.pos_stock_apply(
    p_merchant_id => v_mer, p_product_id => v_p2, p_op => 'sale', p_qty => 2, p_reason => 'sale');
  ASSERT (v_res->>'ok')::boolean, '968: the order sale failed: %', v_res;
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p2) = 4,
    '968: the order sale must move the total to 4';
  PERFORM public._finalize_order_cancel(v_order, 'zz968 test', 'customer changed mind', true, false, false);
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p2) = 6,
    '968: the cancel must restock the beans to 6';
  ASSERT (SELECT count(*) FROM public.pos_stock_moves
           WHERE product_id = v_p2 AND kind = 'return' AND qty = 2
             AND note = 'cancel ' || v_order::text) = 1,
    '968: the cancel must book exactly one return row for the restock, not two';
  ASSERT (SELECT status FROM public.orders WHERE id = v_order) = 'cancelled',
    '968: the cancel must still close the order';

  -- ── 5. adjust_stock and set_stock_absolute set the absolute total ─────────
  v_res := public.set_stock_absolute(v_p, 5);
  ASSERT (v_res->>'ok')::boolean, '968: set_stock_absolute failed: %', v_res;
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 5,
    '968: set_stock_absolute must set the total to 5';
  ASSERT (SELECT count(*) FROM public.pos_stock_moves
           WHERE product_id = v_p AND kind = 'count_adjustment' AND reason = 'set_stock_absolute') >= 1,
    '968: set_stock_absolute must book a count_adjustment, not a direct write';
  v_res := public.adjust_stock(v_p, 2);
  ASSERT (v_res->>'ok')::boolean, '968: adjust_stock failed: %', v_res;
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 7,
    '968: adjust_stock +2 must move the total from 5 to 7';
  ASSERT (SELECT count(*) FROM public.pos_stock_moves
           WHERE product_id = v_p AND kind = 'count_adjustment' AND reason = 'adjust_stock') >= 1,
    '968: adjust_stock must book a count_adjustment, not a direct write';

  -- ── 5b. an untracked product is made tracked by the direct fallback ───────
  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (v_untracked, v_mer, 'zz968 untracked', 5, true, NULL);
  v_res := public.set_stock_absolute(v_untracked, 4);
  ASSERT (v_res->>'ok')::boolean, '968: set_stock_absolute on an untracked product failed: %', v_res;
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_untracked) = 4,
    '968: the untracked fallback must set the total to 4';
  ASSERT (SELECT count(*) FROM public.pos_stock_batches WHERE product_id = v_untracked) = 1,
    '968: the untracked fallback must open the product''s first batch (the 967 trigger)';

  -- ── 6. the per-path matrix, on the installed definitions ───────────────────
  -- The ten rewired writers route through pos_stock_apply.
  SELECT count(*) INTO v_n FROM pg_proc p
   WHERE p.proname IN ('_price_order_line','_pos_void_core','_finalize_order_cancel',
                       'adjust_stock','set_stock_absolute','admin_upsert_product',
                       'cashier_return_sale','cashier_return_undo','cashier_sync_push',
                       'staff_create_walk_in_sale')
     AND pg_get_functiondef(p.oid) LIKE '%pos_stock_apply%';
  ASSERT v_n = 10,
    '968: all ten rewired writers must route through pos_stock_apply, found %', v_n;
  -- The two writers that only INSERT a product do not route through it, by
  -- design: the 967 AFTER INSERT trigger opens their batch.
  SELECT count(*) INTO v_n FROM pg_proc p
   WHERE p.proname IN ('cashier_add_product','merchant_apply_preset')
     AND pg_get_functiondef(p.oid) LIKE '%INSERT INTO public.products%';
  ASSERT v_n = 2,
    '968: cashier_add_product and merchant_apply_preset must create by INSERT, found %', v_n;
  SELECT count(*) INTO v_n FROM pg_proc p
   WHERE p.proname IN ('cashier_add_product','merchant_apply_preset')
     AND pg_get_functiondef(p.oid) LIKE '%pos_stock_apply%';
  ASSERT v_n = 0,
    '968: the two INSERT-only writers must not route through pos_stock_apply, found %', v_n;

  -- ── 7. idempotency still holds on the extended signature ───────────────────
  v_res := public.pos_stock_apply(
    p_merchant_id => v_mer, p_product_id => v_p, p_op => 'sale', p_qty => 1,
    p_client_op_id => v_op);
  ASSERT (v_res->>'ok')::boolean, '968: the first op failed: %', v_res;
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 6,
    '968: the first op must move the total from 7 to 6';
  v_res := public.pos_stock_apply(
    p_merchant_id => v_mer, p_product_id => v_p, p_op => 'sale', p_qty => 1,
    p_client_op_id => v_op);
  ASSERT (v_res->>'code') = 'ALREADY_APPLIED',
    '968: replaying the same client_op_id must say ALREADY_APPLIED, got %', v_res;
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 6,
    '968: the replay must not move stock again';

  -- ── 8. the invariant, on every tracked product ─────────────────────────────
  ASSERT NOT EXISTS (
    SELECT 1 FROM public.products p
     WHERE p.merchant_id = v_mer AND p.stock_quantity IS NOT NULL
       AND p.stock_quantity <> round(p.shelf_qty + p.store_qty)::int),
    '968: stock_quantity must equal shelf_qty + store_qty on every tracked product';
END $$;

ROLLBACK;
