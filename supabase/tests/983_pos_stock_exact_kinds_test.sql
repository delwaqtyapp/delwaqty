-- 983: the ledger says what happened, and the first-run disagreement is a screen.
--
-- What this file proves:
--   * the kind constraint accepts every kind a live writer emits, including return_undo,
--     and refuses a kind nobody writes;
--   * a writer that states its kind AND records its own movement produces exactly one
--     ledger row (the old trigger wrote a second, guessed row for the three writers that
--     insert after their update);
--   * a writer that states its kind but does not record a movement still gets exactly one
--     row, with that kind;
--   * the real sale path (_price_order_line) lands on the ledger as 'sale';
--   * every legacy writer body states its kind after this migration;
--   * closing a reconciliation row records who and when, for both actions, and only
--     accepted_copy moves stock;
--   * the board answers history_state = 'not_enough' instead of inventing days_left.
--
-- Rolled back. Fixtures are named zz983 so nothing collides.
BEGIN;

DO $$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_mer   uuid := gen_random_uuid();
  v_p     uuid := gen_random_uuid();
  v_p2    uuid := gen_random_uuid();
  v_p3    uuid := gen_random_uuid();
  v_p4    uuid := gen_random_uuid();
  v_p5    uuid := gen_random_uuid();
  v_res   jsonb;
  v_n     integer;
  v_name  text;
  v_item  jsonb;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (v_owner, v_owner::text||'@example.invalid')
    ON CONFLICT DO NOTHING;
  INSERT INTO public.users(id,email,role) VALUES (v_owner, v_owner::text||'@example.invalid','merchant')
    ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (v_mer, v_owner, 'zz983 store', 10, 0, 'active', true);

  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (v_p,  v_mer, 'zz983 rice',  20, true, 10),
           (v_p2, v_mer, 'zz983 tea',   15, true, 20),
           (v_p3, v_mer, 'zz983 sugar', 12, true, 20),
           (v_p4, v_mer, 'zz983 salt',   5, true, 100),
           (v_p5, v_mer, 'zz983 oil',    9, true, 100);

  -- ── 1. the constraint takes every kind a live writer emits ────────────────
  -- return_undo is the one 967 dropped: 856 wrote it, 967's list did not contain it, so
  -- cashier_return_undo would have failed on its own movement row.
  INSERT INTO public.pos_stock_moves(merchant_id, product_id, kind, qty)
    VALUES (v_mer, v_p, 'return_undo', -1);
  ASSERT (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'return_undo') = 1,
    '983: the kind constraint must accept return_undo';

  BEGIN
    INSERT INTO public.pos_stock_moves(merchant_id, product_id, kind, qty)
      VALUES (v_mer, v_p, 'mystery_kind', 1);
    RAISE EXCEPTION '983: the kind constraint accepted a kind nobody writes';
  EXCEPTION WHEN check_violation THEN
    NULL;
  END;

  -- ── 2. a writer that records its own movement gets exactly one row ────────
  SELECT count(*) INTO v_n FROM public.pos_stock_moves WHERE product_id = v_p;
  PERFORM set_config('pos.stock_kind', 'return', true);
  PERFORM set_config('pos.stock_ledger', 'caller', true);
  UPDATE public.products SET stock_quantity = stock_quantity + 5 WHERE id = v_p;
  INSERT INTO public.pos_stock_moves(merchant_id, product_id, kind, qty)
    VALUES (v_mer, v_p, 'return', 5);
  PERFORM set_config('pos.stock_kind', '', true);
  PERFORM set_config('pos.stock_ledger', '', true);

  ASSERT (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p) = v_n + 1,
    '983: a caller that records its own movement must not also get one from the trigger';
  ASSERT (SELECT count(*) FROM public.pos_stock_moves
           WHERE product_id = v_p AND kind = 'restock' AND qty = 5) = 0,
    '983: the trigger must not guess restock for a return';

  -- ── 3. a writer that states its kind and records nothing gets one row ─────
  SELECT count(*) INTO v_n FROM public.pos_stock_moves WHERE product_id = v_p;
  PERFORM set_config('pos.stock_kind', 'count_adjustment', true);
  UPDATE public.products SET stock_quantity = stock_quantity - 2 WHERE id = v_p;
  PERFORM set_config('pos.stock_kind', '', true);

  ASSERT (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p) = v_n + 1,
    '983: a writer that records nothing must still get exactly one row';
  ASSERT (SELECT count(*) FROM public.pos_stock_moves
           WHERE product_id = v_p AND kind = 'count_adjustment' AND qty = -2) = 1,
    '983: the trigger must use the kind the writer stated';

  -- ── 4. the real sale path lands as sale ──────────────────────────────────
  v_res := public._price_order_line(v_mer, jsonb_build_object('product_id', v_p, 'quantity', 2));
  ASSERT (v_res ? 'unit_price'), '983: _price_order_line did not price the line';
  ASSERT (SELECT count(*) FROM public.pos_stock_moves
           WHERE product_id = v_p AND kind = 'sale' AND qty = -2) = 1,
    '983: a till sale must be on the ledger as sale';

  -- ── 5. every legacy writer states its kind ───────────────────────────────
  FOREACH v_name IN ARRAY ARRAY['_price_order_line','_pos_void_core','_finalize_order_cancel',
                                'staff_create_walk_in_sale','cashier_sync_push',
                                'cashier_return_sale','cashier_return_undo','admin_upsert_product']
  LOOP
    ASSERT (SELECT p.prosrc FROM pg_proc p
             WHERE p.proname = v_name AND p.pronamespace = 'public'::regnamespace LIMIT 1)
           LIKE '%pos.stock_kind%',
      '983: ' || v_name || ' does not state its kind';
  END LOOP;

  -- ── 6. kept_till closes the row and moves nothing ────────────────────────
  INSERT INTO public.pos_stock_reconcile(merchant_id, product_id, till_qty, copy_qty, delta)
    VALUES (v_mer, v_p2, 20, 50, 30);
  v_res := public.cashier_stock_reconcile_resolve(v_mer, v_p2, 'kept_till');
  ASSERT COALESCE((v_res->>'ok')::boolean, false), '983: kept_till must succeed';
  ASSERT (SELECT resolved_by FROM public.pos_stock_reconcile WHERE product_id = v_p2) = v_owner,
    '983: kept_till must record who decided';
  ASSERT (SELECT resolved_at FROM public.pos_stock_reconcile WHERE product_id = v_p2) IS NOT NULL,
    '983: kept_till must record when it was decided';
  ASSERT (SELECT resolution FROM public.pos_stock_reconcile WHERE product_id = v_p2) = 'kept_till',
    '983: kept_till must be the recorded resolution';
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p2) = 20,
    '983: kept_till must not move stock';

  v_res := public.cashier_stock_reconcile_resolve(v_mer, v_p2, 'kept_till');
  ASSERT v_res->>'code' = 'ALREADY_RESOLVED',
    '983: a closed row must not be closed twice';

  -- ── 7. accepted_copy is a recorded count, not a preference ───────────────
  INSERT INTO public.pos_stock_reconcile(merchant_id, product_id, till_qty, copy_qty, delta)
    VALUES (v_mer, v_p3, 20, 50, 30);
  v_res := public.cashier_stock_reconcile_resolve(v_mer, v_p3, 'accepted_copy');
  ASSERT COALESCE((v_res->>'ok')::boolean, false), '983: accepted_copy must succeed';
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p3) = 50,
    '983: accepted_copy must raise the till to the accepted number';
  ASSERT (SELECT shelf_qty FROM public.products WHERE id = v_p3) = 50,
    '983: accepted_copy must land on the shelf through the levels';
  ASSERT (SELECT count(*) FROM public.pos_stock_moves
           WHERE product_id = v_p3 AND kind = 'count_adjustment' AND qty = 30) = 1,
    '983: accepted_copy must be a count adjustment on the ledger';
  ASSERT (SELECT resolved_by FROM public.pos_stock_reconcile WHERE product_id = v_p3) = v_owner
     AND (SELECT resolution FROM public.pos_stock_reconcile WHERE product_id = v_p3) = 'accepted_copy',
    '983: accepted_copy must record who accepted it';

  -- ── 8. the board says "not enough history" instead of inventing days_left ─
  -- one sale, two days old: a rate would be arithmetic on a single data point
  INSERT INTO public.pos_stock_moves(merchant_id, product_id, kind, qty, created_at)
    VALUES (v_mer, v_p4, 'sale', -1, now() - interval '2 days');

  -- three sales, first one nine days old: a rate that means something
  INSERT INTO public.pos_stock_moves(merchant_id, product_id, kind, qty, created_at)
    VALUES (v_mer, v_p5, 'sale', -1, now() - interval '9 days'),
           (v_mer, v_p5, 'sale', -1, now() - interval '5 days'),
           (v_mer, v_p5, 'sale', -1, now() - interval '1 day');

  v_res := public.cashier_inventory_board(v_mer);

  SELECT i INTO v_item FROM jsonb_array_elements(v_res->'items') i WHERE i->>'id' = v_p4::text;
  ASSERT v_item->>'history_state' = 'not_enough',
    '983: one sale is not enough history';
  ASSERT (v_item->'days_left') = 'null'::jsonb,
    '983: days_left must be null when the history is too thin';

  SELECT i INTO v_item FROM jsonb_array_elements(v_res->'items') i WHERE i->>'id' = v_p5::text;
  ASSERT v_item->>'history_state' = 'ok',
    '983: three sales over nine days is enough history';
  ASSERT (v_item->'days_left') IS NOT NULL AND (v_item->'days_left') <> 'null'::jsonb,
    '983: days_left must be a number once the history is there';

  ASSERT (v_res->>'reconcile_count')::int = 0,
    '983: both reconcile rows are closed, so the board must show none open';
END
$$;

ROLLBACK;
