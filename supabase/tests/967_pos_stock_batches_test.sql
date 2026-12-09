-- 967: stock has one truth and one door.
--
-- Truth: pos_stock_batches + pos_stock_levels. products.shelf_qty, store_qty and
-- stock_quantity are totals derived from those levels.
-- Door: pos_stock_apply for the app, the accounting trigger for the 13 legacy
-- writers, and a refusal for anything that reaches products.stock_quantity as a
-- client.
--
-- Rolled back. Fixtures are named zz967 so nothing collides.
BEGIN;

DO $$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_mer   uuid := gen_random_uuid();
  v_p     uuid := gen_random_uuid();
  v_untracked uuid := gen_random_uuid();
  v_b0 bigint;
  v_b1 bigint;
  v_b2 bigint;
  v_res jsonb;
  v_n integer;
  v_batch bigint;
  v_client_p uuid;
  v_owner2 uuid := gen_random_uuid();
  v_mer2 uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users(id,email) VALUES (v_owner, v_owner::text||'@example.invalid')
    ON CONFLICT DO NOTHING;
  INSERT INTO public.users(id,email,role) VALUES (v_owner, v_owner::text||'@example.invalid','merchant')
    ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (v_mer, v_owner, 'zz967 store', 10, 0, 'active', true);

  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

  -- ── 1. a product created with a quantity gets an opening batch on the shelf ──
  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (v_p, v_mer, 'zz967 rice', 20, true, 10);

  ASSERT (SELECT count(*) FROM public.pos_stock_batches WHERE product_id = v_p) = 1,
    '967: a product created with stock must get exactly one opening batch';
  SELECT id INTO v_b0 FROM public.pos_stock_batches WHERE product_id = v_p;
  ASSERT (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_b0 AND place = 'shelf') = 10,
    '967: the opening quantity must land on the shelf';
  ASSERT (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'opening' AND qty = 10) = 1,
    '967: the opening balance must be on the ledger';
  ASSERT (SELECT shelf_qty FROM public.products WHERE id = v_p) = 10
     AND (SELECT store_qty FROM public.products WHERE id = v_p) = 0,
    '967: totals must be derived from the opening batch';

  -- ── 2. a legacy writer's decrement becomes a batch movement, FEFO ──────────
  -- This is the shape of all 13 writers: an UPDATE of products.stock_quantity.
  -- Run as the definer owner, which is what the guard allows.
  UPDATE public.products SET stock_quantity = 7 WHERE id = v_p;

  ASSERT (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_b0 AND place = 'shelf') = 7,
    '967: a legacy decrement must come off the batch, not just the total';
  ASSERT (SELECT count(*) FROM public.pos_stock_moves
           WHERE product_id = v_p AND kind = 'sale' AND qty = -3 AND batch_id = v_b0) = 1,
    '967: a legacy decrement must write a sale row naming its batch';

  -- ── 3. a receipt makes a batch with its own dates and cost ────────────────
  v_res := public.pos_stock_apply(
    p_merchant_id => v_mer, p_product_id => v_p, p_op => 'receive', p_qty => 5,
    -- Relative, not a fixed date: these were 2027-01-31 and 2026-09-30, and the earlier of the
    -- two is now in the past, so 1135's "do not sell expired stock" excluded it from
    -- consumption and the FEFO assertion below read the other batch. The ordering this block
    -- is about is "the earlier of two live batches first", so both have to be live.
    p_place => 'store', p_expiry_date => current_date + 60, p_unit_cost => 12,
    p_batch_no => 'L-2027');
  ASSERT (v_res->>'ok')::boolean, format('967: receive failed: %s', v_res);
  v_b1 := (v_res->>'batch_id')::bigint;

  v_res := public.pos_stock_apply(
    p_merchant_id => v_mer, p_product_id => v_p, p_op => 'receive', p_qty => 5,
    p_place => 'store', p_expiry_date => current_date + 20, p_unit_cost => 11,
    p_batch_no => 'L-2026');
  ASSERT (v_res->>'ok')::boolean, format('967: second receive failed: %s', v_res);
  v_b2 := (v_res->>'batch_id')::bigint;

  ASSERT (SELECT tracks_expiry FROM public.products WHERE id = v_p),
    '967: a dated receipt must mark the product as tracking expiry';
  ASSERT (SELECT shelf_qty FROM public.products WHERE id = v_p) = 7
     AND (SELECT store_qty FROM public.products WHERE id = v_p) = 10,
    '967: received goods belong to the store room until someone moves them';

  -- ── 4. selling past the shelf draws from the store room, earliest expiry first ──
  UPDATE public.products SET stock_quantity = 9 WHERE id = v_p;   -- delta -8

  ASSERT (SELECT COALESCE(SUM(qty),0) FROM public.pos_stock_levels WHERE batch_id = v_b0) = 0,
    '967: the shelf batch must be emptied before the store room is touched';
  ASSERT (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_b2 AND place = 'store') = 4,
    '967: the earliest expiry must be consumed first';
  ASSERT (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_b1 AND place = 'store') = 5,
    '967: the later expiry must not be touched while the earlier one has stock';
  ASSERT (SELECT count(DISTINCT batch_id) FROM public.pos_stock_moves
           WHERE product_id = v_p AND kind = 'sale' AND created_at >= now() - interval '1 minute') = 2,
    '967: a sale spanning two batches must be recorded against each of them';

  -- ── 5. moving store -> shelf keeps the units in their batch ───────────────
  v_res := public.pos_stock_apply(
    p_merchant_id => v_mer, p_product_id => v_p, p_op => 'move', p_qty => 2,
    p_batch_id => v_b1, p_from_place => 'store', p_place => 'shelf');
  ASSERT (v_res->>'ok')::boolean, format('967: move failed: %s', v_res);
  ASSERT (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_b1 AND place = 'shelf') = 2,
    '967: moved units must appear on the shelf in the same batch';
  ASSERT (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_b1 AND place = 'store') = 3,
    '967: moved units must leave the store room';
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 9,
    '967: a move must not change the total';

  -- a move cannot take more than the place holds
  BEGIN
    PERFORM public.pos_stock_apply(
      p_merchant_id => v_mer, p_product_id => v_p, p_op => 'move', p_qty => 99,
      p_batch_id => v_b1, p_from_place => 'store', p_place => 'shelf');
    RAISE EXCEPTION '967: a move larger than the batch holds was accepted';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE '%NOT_ENOUGH_IN_PLACE%' THEN RAISE; END IF;
  END;

  -- ── 6. a count correction must say why, and records who ──────────────────
  v_res := public.pos_stock_apply(
    p_merchant_id => v_mer, p_product_id => v_p, p_op => 'count', p_qty => 12);
  ASSERT v_res->>'code' = 'REASON_REQUIRED',
    format('967: a count without a reason must be refused, got %s', v_res);
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 9,
    '967: a refused count must not move stock';

  v_res := public.pos_stock_apply(
    p_merchant_id => v_mer, p_product_id => v_p, p_op => 'count', p_qty => 12,
    p_reason => 'جرد: فرق 3', p_note => 'اتعدل بعد الجرد');
  ASSERT (v_res->>'ok')::boolean, format('967: count with a reason failed: %s', v_res);
  ASSERT (SELECT count(*) FROM public.pos_stock_moves
           WHERE product_id = v_p AND kind = 'count_adjustment' AND qty = 3
             AND reason = 'جرد: فرق 3' AND created_by = v_owner) = 1,
    '967: a count correction must be one ledger row carrying the reason and the author';
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 12,
    '967: the counted number must be the new total';

  -- ── 7. a write-off is its own kind, not a count fix ──────────────────────
  v_res := public.pos_stock_apply(
    p_merchant_id => v_mer, p_product_id => v_p, p_op => 'write_off', p_qty => 2,
    p_reason => 'تلف');
  ASSERT (v_res->>'ok')::boolean, format('967: write_off failed: %s', v_res);
  ASSERT (SELECT count(*) FROM public.pos_stock_moves
           WHERE product_id = v_p AND kind = 'write_off' AND qty = -2 AND reason = 'تلف') = 1,
    '967: a write-off must be recorded as a write-off, with its reason';
  ASSERT (SELECT count(*) FROM public.pos_stock_moves
           WHERE product_id = v_p AND kind = 'count_adjustment' AND qty = -2) = 0,
    '967: a write-off must never be booked as a count correction';

  -- ── 8. a client cannot write stock straight through the table ────────────
  PERFORM set_config('role','authenticated',true);
  BEGIN
    UPDATE public.products SET stock_quantity = 999 WHERE id = v_p;
    RAISE EXCEPTION '967: a direct authenticated write to products.stock_quantity was allowed';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;   -- the guard, as designed
  END;
  RESET ROLE;

  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 10,
    '967: the refused client write must have changed nothing';

  -- ── 9. an untracked product keeps its existing meaning ───────────────────
  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (v_untracked, v_mer, 'zz967 untracked', 5, true, NULL);
  ASSERT (SELECT count(*) FROM public.pos_stock_batches WHERE product_id = v_untracked) = 0,
    '967: an untracked product must get no batch';
  v_res := public.pos_stock_apply(
    p_merchant_id => v_mer, p_product_id => v_untracked, p_op => 'sale', p_qty => 1);
  ASSERT v_res->>'code' = 'STOCK_NOT_TRACKED',
    format('967: applying stock to an untracked product must say so, got %s', v_res);

  -- ── 9b. the dashboard's own insert, as a real client ─────────────────────
  -- The case the review caught: a merchant creating a product with an opening
  -- quantity from the app. The bookkeeping trigger runs as its owner, so the nested
  -- totals write does not reach the client guard and abort after the batch rows.
  v_client_p := gen_random_uuid();
  PERFORM set_config('role','authenticated',true);
  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (v_client_p, v_mer, 'zz967 client product', 7, true, 5);
  RESET ROLE;

  ASSERT (SELECT count(*) FROM public.pos_stock_batches WHERE product_id = v_client_p) = 1,
    '967: a client insert with an opening quantity must get its batch';
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_client_p) = 5
     AND (SELECT shelf_qty FROM public.products WHERE id = v_client_p) = 5,
    '967: a client insert with an opening quantity must end with totals that match its batch';

  -- and the same client still cannot move that stock by writing the table
  PERFORM set_config('role','authenticated',true);
  BEGIN
    UPDATE public.products SET shelf_qty = 99 WHERE id = v_client_p;
    RAISE EXCEPTION '967: a client wrote shelf_qty directly';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;
  RESET ROLE;

  -- ── 9c. another merchant cannot move this shop's stock ───────────────────
  -- pos_stock_apply is SECURITY DEFINER, so the ownership check has to run on
  -- auth.uid(), not on current_user - which inside a definer is the owner and would
  -- pass for everyone.
  INSERT INTO auth.users(id,email) VALUES (v_owner2, v_owner2::text||'@example.invalid')
    ON CONFLICT DO NOTHING;
  INSERT INTO public.users(id,email,role) VALUES (v_owner2, v_owner2::text||'@example.invalid','merchant')
    ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (v_mer2, v_owner2, 'zz967 other store', 10, 0, 'active', true);

  PERFORM set_config('request.jwt.claim.sub', v_owner2::text, true);
  v_res := public.pos_stock_apply(
    p_merchant_id => v_mer, p_product_id => v_p, p_op => 'sale', p_qty => 1);
  ASSERT v_res->>'code' = 'FORBIDDEN',
    format('967: another merchant moved this shop stock: %s', v_res);
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

  -- ── 10. the invariant, on every tracked product ──────────────────────────
  ASSERT NOT EXISTS (
    SELECT 1 FROM public.products p
     WHERE p.merchant_id = v_mer AND p.stock_quantity IS NOT NULL
       AND p.stock_quantity <> round(p.shelf_qty + p.store_qty)::int),
    '967: stock_quantity must equal shelf_qty + store_qty on every tracked product';

  -- ── 11. the writers this migration has to keep working are still there ────
  -- 14 were reported by reading every body. Two of them are not here:
  -- pharmacy_import_drug, dropped by 435_pharmacy_purge.sql:629; and
  -- auto_sync_product_inventory, which only ever wrote product_inventory and goes
  -- with that table in 969. The 12 below are the ones that write
  -- products.stock_quantity and that this trigger now accounts for.
  SELECT count(*) INTO v_n
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     AND p.proname IN ('_price_order_line','_pos_void_core','_finalize_order_cancel',
                       'adjust_stock','set_stock_absolute','admin_upsert_product',
                       'cashier_add_product','cashier_return_sale','cashier_return_undo',
                       'cashier_sync_push','staff_create_walk_in_sale','merchant_apply_preset');
  ASSERT v_n = 12, format('967: expected 12 remaining stock writers, found %%', v_n);
END $$;

ROLLBACK;
