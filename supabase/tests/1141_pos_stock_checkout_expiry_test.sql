-- 1141: the checkout door and expired stock, which is the door 986 does not test.
--
-- 986 asserts expiry through pos_stock_apply, the till's door. 1140 drives the checkout
-- door (_price_order_line) but only for over-stock and availability. Nothing in the tree
-- asserted the pair that matters for a customer ordering from the app: an ordinary online
-- checkout must not be satisfied by stock that is past its date, and it must still sell
-- normally when the fresh batches are enough.
--
-- The refusal case on its own would pass on a system that refused everything, so every
-- refusal here has its control beside it:
--
--   1. expired only            -> refused EXPIRED_ONLY, and nothing moves
--   2. the same product, dated -> sells, one batch, one ledger row
--   3. live and expired, live  -> sells out of the live batch and leaves the dead one alone
--      enough
--   4. batch records half      -> STOCK_RECORDS_INCOMPLETE, naming both numbers, and it
--      written (1191)            points at the stock count that fixes it
--   5. records complete, short -> INSUFFICIENT_STOCK, so the new arm did not swallow the
--                                 message a genuinely empty shelf has always had
--   6. the write itself        -> a writer that states 'sale' and nothing else is refused by
--                                 the accountant too, and a replayed sale still lands
--
-- Fixtures are named zz1141. Synthetic only.
BEGIN;

DO $$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_mer   uuid := gen_random_uuid();
  v_a     uuid := gen_random_uuid();   -- expired only, then dated ahead
  v_b     uuid := gen_random_uuid();   -- live 2 + expired 1
  v_c     uuid := gen_random_uuid();   -- column 10, records 3
  v_d     uuid := gen_random_uuid();   -- records 3, column 3
  v_e     uuid := gen_random_uuid();   -- expired only, for the writer that states its kind
  v_ba    bigint;
  v_bb    bigint;
  v_bc    bigint;
  v_be    bigint;
  v_dead  bigint;
  v_res   jsonb;
  v_err   text;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (v_owner, v_owner::text || '@example.invalid')
    ON CONFLICT DO NOTHING;
  INSERT INTO public.users(id, email, role)
    VALUES (v_owner, v_owner::text || '@example.invalid', 'merchant')
    ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (v_mer, v_owner, 'zz1141 shop', 10, 0, 'active', true);
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

  -- ── 1. a checkout covered only by an expired batch is refused ───────────────
  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (v_a, v_mer, 'zz1141 cheese', 80, true, 2);
  SELECT id INTO v_ba FROM public.pos_stock_batches WHERE product_id = v_a;
  UPDATE public.pos_stock_batches SET expiry_date = current_date - 3 WHERE id = v_ba;

  v_err := NULL;
  BEGIN
    v_res := public._price_order_line(v_mer,
               jsonb_build_object('product_id', v_a, 'quantity', 1), true);
  EXCEPTION WHEN others THEN v_err := SQLERRM; END;
  -- The gate's message carries the product name; the accountant's carries the numbers it
  -- found. Matching the name is what proves the door refused before any write, rather than
  -- the write being attempted and then refused.
  ASSERT v_err LIKE 'EXPIRED_ONLY zz1141 cheese%',
    format('1141: an online checkout took stock past its date, or refused it somewhere other than the gate (got %s)',
           coalesce(v_err, 'no exception'));
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_a) = 2,
    '1141: a refused checkout moved the stock column';
  ASSERT (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_ba AND place = 'shelf') = 2,
    '1141: a refused checkout moved the batch';
  ASSERT (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_a) = 1,
    '1141: a refused checkout wrote a ledger row (the opening batch is the only one)';
  ASSERT (SELECT count(*) FROM public.pos_stock_flags WHERE product_id = v_a) = 0,
    '1141: a refused checkout raised an expired-sale flag';

  -- ── 2. the control: the same product, the same call, the batch in date ──────
  UPDATE public.pos_stock_batches SET expiry_date = current_date + 10 WHERE id = v_ba;
  v_res := public._price_order_line(v_mer,
             jsonb_build_object('product_id', v_a, 'quantity', 1), true);
  ASSERT (v_res->>'stock_decremented')::boolean,
    '1141: an in-date checkout did not decrement the stock';
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_a) = 1,
    '1141: an in-date checkout did not move the stock column';
  ASSERT (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_ba AND place = 'shelf') = 1,
    '1141: an in-date checkout did not take the unit off the batch';
  ASSERT (SELECT batch_id FROM public.pos_stock_moves
           WHERE product_id = v_a AND kind = 'sale' ORDER BY id DESC LIMIT 1) = v_ba,
    '1141: the ledger row for an in-date checkout does not name the batch it came off';

  -- ── 3. live and expired in one product, the live ones enough ────────────────
  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (v_b, v_mer, 'zz1141 rice', 20, true, 2);
  SELECT id INTO v_bb FROM public.pos_stock_batches WHERE product_id = v_b;
  INSERT INTO public.pos_stock_batches(merchant_id, product_id, expiry_date)
    VALUES (v_mer, v_b, current_date - 1) RETURNING id INTO v_dead;
  INSERT INTO public.pos_stock_levels(batch_id, product_id, place, qty)
    VALUES (v_dead, v_b, 'shelf', 1);
  PERFORM public._pos_stock_write_totals(v_b);
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_b) = 3,
    '1141: fixture failed, the mixed product should hold three units';

  v_res := public._price_order_line(v_mer,
             jsonb_build_object('product_id', v_b, 'quantity', 2), true);
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_b) = 1,
    '1141: the mixed checkout did not move the stock column';
  ASSERT (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_bb AND place = 'shelf') = 0,
    '1141: the mixed checkout did not take from the live batch';
  ASSERT (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_dead AND place = 'shelf') = 1,
    '1141: the mixed checkout took from the expired batch while the live one had enough';
  ASSERT (SELECT batch_id FROM public.pos_stock_moves
           WHERE product_id = v_b AND kind = 'sale' ORDER BY id DESC LIMIT 1) = v_bb,
    '1141: the ledger row for the mixed checkout does not name the live batch';
  ASSERT (SELECT count(*) FROM public.pos_stock_flags WHERE product_id = v_b) = 0,
    '1141: a sale out of live stock raised an expired-sale flag';

  -- ── 4. the batch records are half written, and the refusal has to say so ────
  -- The column says ten and the records hold three: a partial backfill, or a legacy writer
  -- that moved the column and not the levels. Saying INSUFFICIENT_STOCK here tells the
  -- merchant he has nothing, when he has seven units the records cannot see.
  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (v_c, v_mer, 'zz1141 oil', 60, true, 10);
  DELETE FROM public.pos_stock_levels  WHERE product_id = v_c;
  DELETE FROM public.pos_stock_batches WHERE product_id = v_c;
  DELETE FROM public.pos_stock_moves   WHERE product_id = v_c;
  INSERT INTO public.pos_stock_batches(merchant_id, product_id) VALUES (v_mer, v_c) RETURNING id INTO v_bc;
  INSERT INTO public.pos_stock_levels(batch_id, product_id, place, qty) VALUES (v_bc, v_c, 'shelf', 3);

  v_err := NULL;
  BEGIN
    v_res := public._price_order_line(v_mer,
               jsonb_build_object('product_id', v_c, 'quantity', 5), true);
  EXCEPTION WHEN others THEN v_err := SQLERRM; END;
  ASSERT v_err LIKE 'STOCK_RECORDS_INCOMPLETE zz1141 oil%',
    format('1141: half-written batch records were refused as something else (got %s)',
           coalesce(v_err, 'no exception'));
  ASSERT v_err LIKE '%the batch records hold 3%' AND v_err LIKE '%stock column says 10%',
    format('1141: the refusal has to name both numbers, got %s', coalesce(v_err, 'no exception'));
  ASSERT v_err LIKE '%Count the product%',
    '1141: the refusal has to point at the way back, which is a stock count';
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_c) = 10,
    '1141: the records-incomplete refusal moved the stock column';
  ASSERT (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_bc AND place = 'shelf') = 3,
    '1141: the records-incomplete refusal moved the batch';

  -- ── 5. the control for 4: complete records, genuinely short ─────────────────
  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (v_d, v_mer, 'zz1141 salt', 10, true, 3);
  v_err := NULL;
  BEGIN
    v_res := public._price_order_line(v_mer,
               jsonb_build_object('product_id', v_d, 'quantity', 5), true);
  EXCEPTION WHEN others THEN v_err := SQLERRM; END;
  ASSERT v_err LIKE 'INSUFFICIENT_STOCK zz1141 salt%',
    format('1141: a product whose records are complete and short must keep its own message (got %s)',
           coalesce(v_err, 'no exception'));

  -- ── 6. the write is refused as well as the decision ────────────────────────
  -- A writer that reaches the column directly states the kind and nothing else. That is
  -- every writer but the replay, and it is refused by the accountant even though the gate
  -- was never asked. Then the replay, which is the one case the exception exists for.
  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (v_e, v_mer, 'zz1141 lentils', 40, true, 2);
  SELECT id INTO v_be FROM public.pos_stock_batches WHERE product_id = v_e;
  UPDATE public.pos_stock_batches SET expiry_date = current_date - 2 WHERE id = v_be;

  v_err := NULL;
  BEGIN
    PERFORM set_config('pos.stock_kind', 'sale', true);
    UPDATE public.products SET stock_quantity = stock_quantity - 1 WHERE id = v_e;
    PERFORM set_config('pos.stock_kind', '', true);
  EXCEPTION WHEN others THEN
    v_err := SQLERRM;
    PERFORM set_config('pos.stock_kind', '', true);
  END;
  ASSERT v_err LIKE '%is past its date%',
    format('1141: the accountant let a live write take a dead batch (got %s)', coalesce(v_err, 'no exception'));
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_e) = 2,
    '1141: a write refused by the accountant still moved the column';
  ASSERT (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_be AND place = 'shelf') = 2,
    '1141: a write refused by the accountant still moved the batch';

  PERFORM set_config('pos.stock_kind', 'sale', true);
  PERFORM set_config('pos.stock_ledger', 'caller', true);
  PERFORM set_config('pos.stock_replay', '1', true);
  UPDATE public.products SET stock_quantity = stock_quantity - 1 WHERE id = v_e;
  PERFORM set_config('pos.stock_kind', '', true);
  PERFORM set_config('pos.stock_ledger', '', true);
  PERFORM set_config('pos.stock_replay', '', true);

  ASSERT (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_be AND place = 'shelf') = 1,
    '1141: a replayed sale no longer reaches the dead batch, so an offline sale would be lost';
  ASSERT (SELECT count(*) FROM public.pos_stock_flags
           WHERE product_id = v_e AND kind = 'expired_sale' AND qty = 1) = 1,
    '1141: a replayed sale out of a dead batch has to leave a flag a person can read';
  -- The replay states that it owns the ledger, so the accountant must not write a second
  -- movement for it. 1134 fixed exactly that double row, and a test that let it come back
  -- would be a test that only looked at the flag.
  ASSERT (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_e AND kind = 'sale') = 0,
    '1141: the accountant wrote a movement for a writer that said it owned the ledger';
END $$;

ROLLBACK;
