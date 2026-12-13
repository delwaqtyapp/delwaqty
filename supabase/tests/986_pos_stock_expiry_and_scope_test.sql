-- 986: what the review found, each one asserted against the path that runs.
--
--   1. the derived columns cannot be written by a client, including by writing only them
--   2. a batch id has to be this merchant's and this product's
--   3. a receipt id has to be this merchant's
--   4. a sale cannot take expired stock, and says EXPIRED_ONLY when that is all there is
--   5. a sale with live and dead stock takes the live one
--   6. the offline path still lands a sale out of a dead batch, and it is visible after
--   7. a write-off can take the dead batch (the action the refusal tells you to take)
--   8. the board forecasts on sellable stock, and an expired-only product offers none
--   9. the replay marker is the only thing that separates a live sale from a replay: a live
--      sale and a writer that states nothing are refused, a replay lands, and a downward
--      count still reaches the shelf
--
-- Rolled back. Fixtures are named zz986 so nothing collides.
BEGIN;

DO $$
DECLARE
  v_owner  uuid := gen_random_uuid();
  v_owner2 uuid := gen_random_uuid();
  v_mer    uuid := gen_random_uuid();
  v_mer2   uuid := gen_random_uuid();
  v_p      uuid := gen_random_uuid();   -- 10 live + 4 dead
  v_p2     uuid := gen_random_uuid();   -- 6 dead only
  v_p3     uuid := gen_random_uuid();   -- 10 live + 5 dead, with sale history
  v_b0     bigint;
  v_dead   bigint;
  v_dead2  bigint;
  v_dead3  bigint;
  v_other_batch bigint;
  v_other_receipt bigint;
  v_res    jsonb;
  v_err    text;
  v_board  jsonb;
  v_item   jsonb;
  v_before integer;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (v_owner, v_owner::text||'@example.invalid')
    ON CONFLICT DO NOTHING;
  INSERT INTO auth.users(id,email) VALUES (v_owner2, v_owner2::text||'@example.invalid')
    ON CONFLICT DO NOTHING;
  INSERT INTO public.users(id,email,role) VALUES (v_owner, v_owner::text||'@example.invalid','merchant')
    ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.users(id,email,role) VALUES (v_owner2, v_owner2::text||'@example.invalid','merchant')
    ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (v_mer, v_owner, 'zz986 store', 10, 0, 'active', true);
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (v_mer2, v_owner2, 'zz986 other store', 10, 0, 'active', true);

  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (v_p, v_mer, 'zz986 rice', 20, true, 10);
  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (v_p2, v_mer, 'zz986 cheese', 80, true, 6);
  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (v_p3, v_mer, 'zz986 oil', 60, true, 10);

  SELECT id INTO v_b0 FROM public.pos_stock_batches WHERE product_id = v_p;

  -- ── 1. a client cannot write the derived columns, even on their own ────────
  PERFORM set_config('role','authenticated',true);
  BEGIN
    UPDATE public.products SET shelf_qty = 99 WHERE id = v_p;
    RAISE EXCEPTION '986: a direct authenticated write to products.shelf_qty was allowed';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  BEGIN
    UPDATE public.products SET store_qty = 99 WHERE id = v_p;
    RAISE EXCEPTION '986: a direct authenticated write to products.store_qty was allowed';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  RESET ROLE;
  ASSERT (SELECT shelf_qty FROM public.products WHERE id = v_p) = 10,
    '986: the refused client write must have changed nothing';
  ASSERT (SELECT store_qty FROM public.products WHERE id = v_p) = 0,
    '986: the refused client write must have changed nothing in store';

  -- ── 2. a batch from another shop cannot be moved ───────────────────────────
  PERFORM set_config('request.jwt.claim.sub', v_owner2::text, true);
  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (gen_random_uuid(), v_mer2, 'zz986 other rice', 20, true, 5);
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  SELECT b.id INTO v_other_batch
    FROM public.pos_stock_batches b
    JOIN public.products p ON p.id = b.product_id
   WHERE p.merchant_id = v_mer2 LIMIT 1;
  ASSERT v_other_batch IS NOT NULL, '986: fixture failed, the other shop has no batch';

  v_res := public.pos_stock_apply(
    p_merchant_id => v_mer, p_product_id => v_p, p_op => 'move', p_qty => 1,
    p_batch_id => v_other_batch, p_from_place => 'shelf', p_place => 'store');
  ASSERT (v_res->>'code') = 'BATCH_NOT_IN_SCOPE',
    format('986: another shop''s batch was accepted, got %s', v_res);
  ASSERT (SELECT qty FROM public.pos_stock_levels
           WHERE batch_id = v_other_batch AND place = 'shelf') = 5,
    '986: the other shop''s shelf must be untouched';

  -- ── 3. a receipt from another shop cannot be attached ──────────────────────
  INSERT INTO public.pos_stock_receipts(merchant_id, supplier, created_by)
    VALUES (v_mer2, 'zz986 supplier', v_owner2)
    RETURNING id INTO v_other_receipt;
  v_res := public.pos_stock_apply(
    p_merchant_id => v_mer, p_product_id => v_p, p_op => 'receive', p_qty => 1,
    p_place => 'store', p_receipt_id => v_other_receipt, p_expiry_date => current_date + 200);
  ASSERT (v_res->>'code') = 'RECEIPT_NOT_IN_SCOPE',
    format('986: another shop''s receipt was accepted, got %s', v_res);
  ASSERT (SELECT count(*) FROM public.pos_stock_batches WHERE receipt_id = v_other_receipt) = 0,
    '986: no batch may hang off another shop''s receipt';

  -- ── 4. a sale cannot take expired stock ───────────────────────────────────
  SELECT id INTO v_dead2 FROM public.pos_stock_batches WHERE product_id = v_p2;
  UPDATE public.pos_stock_batches SET expiry_date = current_date - 2 WHERE id = v_dead2;
  SELECT stock_quantity INTO v_before FROM public.products WHERE id = v_p2;

  BEGIN
    v_res := public.pos_stock_apply(
      p_merchant_id => v_mer, p_product_id => v_p2, p_op => 'sale', p_qty => 1);
    v_err := NULL;
  EXCEPTION WHEN others THEN
    v_err := SQLERRM;
  END;
  ASSERT v_err LIKE 'EXPIRED_ONLY%',
    format('986: selling out of a dead batch must refuse, got %s', coalesce(v_err, 'no exception'));
  ASSERT v_err LIKE '%Withdraw the expired batch%',
    '986: the refusal has to say what to do, not only that it failed';
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p2) = v_before,
    '986: a refused sale must move nothing';
  ASSERT (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_dead2 AND place = 'shelf') = 6,
    '986: a refused sale must leave the dead batch alone';

  -- ── 5. live and dead stock in one product: the sale takes the live one ─────
  INSERT INTO public.pos_stock_batches(merchant_id, product_id, expiry_date)
    VALUES (v_mer, v_p, current_date - 1) RETURNING id INTO v_dead;
  INSERT INTO public.pos_stock_levels(batch_id, product_id, place, qty)
    VALUES (v_dead, v_p, 'shelf', 4);
  PERFORM public._pos_stock_write_totals(v_p);
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 14,
    '986: fixture failed, the product should hold 14 units';

  v_res := public.pos_stock_apply(
    p_merchant_id => v_mer, p_product_id => v_p, p_op => 'sale', p_qty => 2);
  ASSERT (v_res->>'ok')::boolean, format('986: the sale was refused: %s', v_res);
  ASSERT (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_dead AND place = 'shelf') = 4,
    '986: the sale must not touch the dead batch';
  ASSERT (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_b0 AND place = 'shelf') = 8,
    '986: the sale must come off the live batch';
  ASSERT (SELECT batch_id FROM public.pos_stock_moves
           WHERE product_id = v_p AND kind = 'sale' ORDER BY id DESC LIMIT 1) = v_b0,
    '986: the ledger row must name the live batch';

  -- ── 6. the offline path lands, and the flag is readable afterwards ─────────
  -- This is the shape of cashier_sync_push: it states its kind, states that it wrote the
  -- ledger row itself, states the replay marker, then updates the total. The sale already
  -- happened at the till. The marker is set here because the writer sets it: a test that
  -- modelled this path without it would be asserting the behaviour of a writer that no
  -- longer exists.
  PERFORM set_config('pos.stock_kind', 'sale', true);
  PERFORM set_config('pos.stock_ledger', 'caller', true);
  PERFORM set_config('pos.stock_replay', '1', true);
  UPDATE public.products SET stock_quantity = stock_quantity - 1 WHERE id = v_p2;
  PERFORM set_config('pos.stock_kind', '', true);
  PERFORM set_config('pos.stock_ledger', '', true);
  PERFORM set_config('pos.stock_replay', '', true);
  INSERT INTO public.pos_stock_moves(merchant_id, product_id, kind, qty, created_by)
    VALUES (v_mer, v_p2, 'sale', -1, v_owner);

  ASSERT (SELECT count(*) FROM public.pos_stock_flags
           WHERE product_id = v_p2 AND kind = 'expired_sale' AND qty = 1) = 1,
    '986: a sale out of a dead batch has to leave a flag a person can read';
  ASSERT (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_dead2 AND place = 'shelf') = 5,
    '986: the offline sale must still have moved the batch';

  -- A client cannot write the flag itself.
  PERFORM set_config('role','authenticated',true);
  BEGIN
    INSERT INTO public.pos_stock_flags(merchant_id, product_id, kind, qty)
      VALUES (v_mer, v_p2, 'expired_sale', 999);
    RAISE EXCEPTION '986: a client was allowed to write a flag';
  EXCEPTION WHEN others THEN
    IF SQLERRM = '986: a client was allowed to write a flag' THEN RAISE; END IF;
  END;
  RESET ROLE;

  -- ── 7. the action the refusal tells you to take actually works ─────────────
  v_res := public.pos_stock_apply(
    p_merchant_id => v_mer, p_product_id => v_p, p_op => 'write_off', p_qty => 4,
    p_reason => 'expired');
  ASSERT (v_res->>'ok')::boolean, format('986: the write-off was refused: %s', v_res);
  ASSERT (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_dead AND place = 'shelf') = 0,
    '986: the write-off must empty the dead batch';
  ASSERT (SELECT count(*) FROM public.pos_stock_flags
           WHERE product_id = v_p AND kind = 'expired_sale') = 0,
    '986: a write-off is the expected action and must not raise the flag';

  -- ── 8. the board forecasts on what can be sold ────────────────────────────
  -- v_p3: 10 live, plus 5 dead. Ten units sold across three movements, first 20 days
  -- ago, so the history gate passes. At 10 units per 30 days the live stock lasts 30
  -- days; dividing the total (15) would say 45.
  INSERT INTO public.pos_stock_batches(merchant_id, product_id, expiry_date)
    VALUES (v_mer, v_p3, current_date - 3) RETURNING id INTO v_dead3;
  INSERT INTO public.pos_stock_levels(batch_id, product_id, place, qty)
    VALUES (v_dead3, v_p3, 'shelf', 5);
  PERFORM public._pos_stock_write_totals(v_p3);
  INSERT INTO public.pos_stock_moves(merchant_id, product_id, kind, qty, created_at)
    VALUES (v_mer, v_p3, 'sale', -4, now() - interval '20 days'),
           (v_mer, v_p3, 'sale', -3, now() - interval '12 days'),
           (v_mer, v_p3, 'sale', -3, now() - interval '2 days');

  v_board := public.cashier_inventory_board(v_mer);

  SELECT i INTO v_item FROM jsonb_array_elements(v_board->'items') i WHERE i->>'id' = v_p3::text;
  ASSERT (v_item->>'sellable')::numeric = 10,
    format('986: sellable should be 10, got %s', v_item->>'sellable');
  ASSERT (v_item->>'total')::numeric = 15,
    format('986: total should still be 15, got %s', v_item->>'total');
  ASSERT (v_item->>'days_left')::numeric = 30,
    format('986: days_left must divide the sellable 10 (30 days), got %s', v_item->>'days_left');

  SELECT i INTO v_item FROM jsonb_array_elements(v_board->'items') i WHERE i->>'id' = v_p2::text;
  ASSERT (v_item->>'stock_state') = 'expired_only',
    format('986: an expired-only product must say so, got %s', v_item->>'stock_state');
  ASSERT (v_item->>'days_left') IS NULL,
    '986: an expired-only product must carry no forecast at all';
  ASSERT (v_item->>'needs_order')::boolean,
    '986: an expired-only product always needs an order';
  ASSERT (v_item->>'expired_sold_units')::numeric = 1,
    format('986: the flagged sale must be on the card, got %s', v_item->>'expired_sold_units');

  ASSERT (v_board->'counters'->>'expired_only')::int >= 1,
    '986: the board must count the expired-only products';
  ASSERT (v_board->'counters'->>'expired_sold_units')::numeric >= 1,
    '986: the board must count the units sold out of dead batches';

  -- The invariant across every product this test touched.
  ASSERT NOT EXISTS (
    SELECT 1 FROM public.products p
     WHERE p.merchant_id = v_mer
       AND p.stock_quantity IS NOT NULL
       AND p.stock_quantity <> round(COALESCE(p.shelf_qty,0) + COALESCE(p.store_qty,0))::int),
    '986: shelf + store must still equal the total on every tracked product';

  -- ── 9. the replay marker is the only thing that separates a live sale from a replay ──
  -- 1134 gives the live walk-in (staff_create_walk_in_sale) and the offline replay
  -- (cashier_sync_push) the identical pair of settings, kind 'sale' with ledger 'caller',
  -- so nothing derived from those two facts can tell them apart. The replay states one more,
  -- pos.stock_replay, and nothing else sets it. These are the ways that goes wrong.

  -- (a) a live sale of expired stock is refused. Same statement, same stated pair, no marker.
  PERFORM set_config('pos.stock_kind', 'sale', true);
  PERFORM set_config('pos.stock_ledger', 'caller', true);
  BEGIN
    UPDATE public.products SET stock_quantity = stock_quantity - 1 WHERE id = v_p2;
    RAISE EXCEPTION '986: a live sale was allowed to take expired stock';
  EXCEPTION WHEN others THEN
    IF SQLERRM LIKE '986:%' THEN RAISE; END IF;
    ASSERT SQLERRM LIKE 'EXPIRED_ONLY:%',
      format('986: a live sale of dead stock must be refused with EXPIRED_ONLY, got: %s', SQLERRM);
  END;
  ASSERT (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_dead2 AND place = 'shelf') = 5,
    format('986: the refused live sale moved the dead batch anyway, shelf is %s',
           (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_dead2 AND place = 'shelf'));

  -- (b) a writer that states nothing is a live sale. Silence is not permission, which is the
  -- whole reason the marker is a fact the replay sets rather than an absence it leaves.
  PERFORM set_config('pos.stock_kind', '', true);
  PERFORM set_config('pos.stock_ledger', '', true);
  BEGIN
    UPDATE public.products SET stock_quantity = stock_quantity - 1 WHERE id = v_p2;
    RAISE EXCEPTION '986: a writer that stated nothing was allowed to take expired stock';
  EXCEPTION WHEN others THEN
    IF SQLERRM LIKE '986:%' THEN RAISE; END IF;
    ASSERT SQLERRM LIKE 'EXPIRED_ONLY:%',
      format('986: a writer that states no kind is a live sale and must be refused, got: %s', SQLERRM);
  END;
  ASSERT (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_dead2 AND place = 'shelf') = 5,
    '986: the refused silent write moved the dead batch anyway';

  -- (c) a downward count still reaches the shelf whatever its date, and it is not flagged:
  -- a count that clears expired stock is the expected action, not an exception.
  PERFORM set_config('pos.stock_kind', 'count_adjustment', true);
  PERFORM set_config('pos.stock_ledger', 'caller', true);
  UPDATE public.products SET stock_quantity = stock_quantity - 1 WHERE id = v_p2;
  PERFORM set_config('pos.stock_kind', '', true);
  PERFORM set_config('pos.stock_ledger', '', true);
  ASSERT (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_dead2 AND place = 'shelf') = 4,
    format('986: a downward count must reach the dead batch, shelf is %s',
           (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_dead2 AND place = 'shelf'));
  ASSERT (SELECT count(*) FROM public.pos_stock_flags
           WHERE product_id = v_p2 AND kind = 'expired_sale') = 1,
    '986: a count that clears expired stock must not add a second expired_sale flag';
END $$;

ROLLBACK;
