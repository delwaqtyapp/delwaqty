-- 1142: the till door, and the same half-written records 1141 tests at checkout.
--
-- 1141 proves the checkout gate refuses a sale whose batch records are half written. The
-- till never asks that gate: a walk-in sale checks is_available and then moves the stock
-- column directly, so its only decision point is the accountant (_pos_stock_consume). 1223
-- puts the same three-line decision there, guarded by p_kind = 'sale' AND NOT the replay
-- marker, and this is the test that door needed.
--
-- What makes the guard right is as important as the refusal, so every arm has its control:
--
--   1. half-written records, a sale of five  -> STOCK_RECORDS_INCOMPLETE, both numbers, and
--                                               nothing moves
--   2. the same product, a sale of two        -> lands: the arm is not "refuse everything a
--                                               half-written product is asked for"
--   3. records complete and genuinely short   -> INSUFFICIENT_STOCK, the message an empty
--                                               shelf has always had, at the till
--   4. a write-off of everything on the shelf -> lands: the door that clears stock is not
--                                               blocked by the records it disagrees with
--   5. a downward count that brings the two   -> lands, and the next sale is an ordinary
--      back in line                              INSUFFICIENT_STOCK, because the records and
--                                                the column now agree
--   6. a replayed offline sale                -> never the records sentence: the money moved
--                                               at the till and the sale has to reach the
--                                               books
--
-- Fixtures are named zz1142. Synthetic only.
BEGIN;

DO $$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_mer   uuid := gen_random_uuid();
  v_p     uuid := gen_random_uuid();   -- column 10, records 3: the half-written product
  v_q     uuid := gen_random_uuid();   -- column 3, records 3: complete and short
  v_r     uuid := gen_random_uuid();   -- column 10, records 3: the write-off
  v_s     uuid := gen_random_uuid();   -- column 10, records 3: the count repair
  v_t     uuid := gen_random_uuid();   -- column 10, records 3: the replay
  v_bp    bigint;
  v_bq    bigint;
  v_br    bigint;
  v_bs    bigint;
  v_bt    bigint;
  v_err   text;
BEGIN
  -- auth.users mirrors into public.users through handle_new_user, and public.users.email is
  -- unique: the row this file wants is usually already there by the time it asks for it.
  INSERT INTO auth.users(id, email) VALUES (v_owner, v_owner::text || '@example.invalid')
    ON CONFLICT DO NOTHING;
  INSERT INTO public.users(id, email, role)
    VALUES (v_owner, v_owner::text || '@example.invalid', 'merchant')
    ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (v_mer, v_owner, 'zz1142 shop', 10, 0, 'active', true);
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

  -- A product whose column says ten and whose records hold three. The insert gives it a
  -- batch and a level at ten; the level is then moved to three without touching the column,
  -- which is exactly the state a partial backfill or an old writer leaves behind.
  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (v_p, v_mer, 'zz1142 oil', 60, true, 10);
  DELETE FROM public.pos_stock_levels  WHERE product_id = v_p;
  DELETE FROM public.pos_stock_batches WHERE product_id = v_p;
  DELETE FROM public.pos_stock_moves   WHERE product_id = v_p;
  INSERT INTO public.pos_stock_batches(merchant_id, product_id) VALUES (v_mer, v_p) RETURNING id INTO v_bp;
  INSERT INTO public.pos_stock_levels(batch_id, product_id, place, qty) VALUES (v_bp, v_p, 'shelf', 3);
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 10,
    '1142: fixture failed, the half-written product should still say ten';
  ASSERT (SELECT SUM(qty) FROM public.pos_stock_levels WHERE product_id = v_p) = 3,
    '1142: fixture failed, the half-written product should hold three in its records';

  -- ── 1. the till asks for more than the records hold ────────────────────────
  -- This is the walk-in door: state the kind, move the column, let the accountant decide.
  v_err := NULL;
  BEGIN
    PERFORM set_config('pos.stock_kind', 'sale', true);
    UPDATE public.products SET stock_quantity = stock_quantity - 5 WHERE id = v_p;
    PERFORM set_config('pos.stock_kind', '', true);
  EXCEPTION WHEN others THEN
    v_err := SQLERRM;
    PERFORM set_config('pos.stock_kind', '', true);
  END;
  ASSERT v_err LIKE 'STOCK_RECORDS_INCOMPLETE zz1142 oil%',
    format('1142: the till refused a half-written product as something else (got %s)',
           coalesce(v_err, 'no exception'));
  ASSERT v_err LIKE '%the batch records hold 3%' AND v_err LIKE '%stock column says 10%',
    format('1142: the till refusal has to name both numbers, got %s', coalesce(v_err, 'no exception'));
  ASSERT v_err LIKE '%Count the product%',
    '1142: the till refusal has to point at the way back, which is a stock count';
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 10,
    '1142: the till refusal moved the stock column';
  ASSERT (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_bp AND place = 'shelf') = 3,
    '1142: the till refusal moved the batch';

  -- ── 2. the control: the same product, a sale the records can cover ─────────
  PERFORM set_config('pos.stock_kind', 'sale', true);
  UPDATE public.products SET stock_quantity = stock_quantity - 2 WHERE id = v_p;
  PERFORM set_config('pos.stock_kind', '', true);
  ASSERT (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_bp AND place = 'shelf') = 1,
    '1142: a sale the records can cover was not taken from the shelf';
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 1,
    '1142: the sale left the column out of step with the records it just moved';

  -- ── 3. the control main asked for: complete records, genuinely short ───────
  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (v_q, v_mer, 'zz1142 salt', 10, true, 3);
  SELECT id INTO v_bq FROM public.pos_stock_batches WHERE product_id = v_q;
  v_err := NULL;
  BEGIN
    PERFORM set_config('pos.stock_kind', 'sale', true);
    UPDATE public.products SET stock_quantity = stock_quantity - 5 WHERE id = v_q;
    PERFORM set_config('pos.stock_kind', '', true);
  EXCEPTION WHEN others THEN
    v_err := SQLERRM;
    PERFORM set_config('pos.stock_kind', '', true);
  END;
  ASSERT v_err LIKE 'INSUFFICIENT_STOCK: asked 5%',
    format('1142: a complete-and-short product at the till must keep its own message (got %s)',
           coalesce(v_err, 'no exception'));
  ASSERT v_err NOT LIKE '%STOCK_RECORDS_INCOMPLETE%',
    '1142: the records sentence reached a product whose records are complete';
  ASSERT (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_bq AND place = 'shelf') = 3,
    '1142: the insufficient-stock refusal at the till still moved the batch';

  -- ── 4. the door that clears stock is not blocked ──────────────────────────
  -- A write-off exists to move stock the records and the column disagree about. If the new
  -- arm caught it, the half-written product could never be written off.
  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (v_r, v_mer, 'zz1142 rice', 20, true, 10);
  DELETE FROM public.pos_stock_levels  WHERE product_id = v_r;
  DELETE FROM public.pos_stock_batches WHERE product_id = v_r;
  DELETE FROM public.pos_stock_moves   WHERE product_id = v_r;
  INSERT INTO public.pos_stock_batches(merchant_id, product_id) VALUES (v_mer, v_r) RETURNING id INTO v_br;
  INSERT INTO public.pos_stock_levels(batch_id, product_id, place, qty) VALUES (v_br, v_r, 'shelf', 3);
  v_err := NULL;
  BEGIN
    PERFORM set_config('pos.stock_kind', 'write_off', true);
    UPDATE public.products SET stock_quantity = stock_quantity - 3 WHERE id = v_r;
    PERFORM set_config('pos.stock_kind', '', true);
  EXCEPTION WHEN others THEN
    v_err := SQLERRM;
    PERFORM set_config('pos.stock_kind', '', true);
  END;
  ASSERT v_err IS NULL,
    format('1142: a write-off of stock the records do hold was refused (got %s)', coalesce(v_err, 'none'));
  ASSERT (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_br AND place = 'shelf') = 0,
    '1142: the write-off did not take the shelf level';

  -- ── 5. the count is the repair, and it leaves the two in line ─────────────
  -- Column ten, records three. A downward count of three is the shopkeeper saying "three is
  -- the truth": it must land, and afterwards the product is ordinary, so the next sale says
  -- what an empty shelf says.
  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (v_s, v_mer, 'zz1142 lentils', 40, true, 10);
  DELETE FROM public.pos_stock_levels  WHERE product_id = v_s;
  DELETE FROM public.pos_stock_batches WHERE product_id = v_s;
  DELETE FROM public.pos_stock_moves   WHERE product_id = v_s;
  INSERT INTO public.pos_stock_batches(merchant_id, product_id) VALUES (v_mer, v_s) RETURNING id INTO v_bs;
  INSERT INTO public.pos_stock_levels(batch_id, product_id, place, qty) VALUES (v_bs, v_s, 'shelf', 3);
  v_err := NULL;
  BEGIN
    PERFORM set_config('pos.stock_kind', 'count_adjustment', true);
    UPDATE public.products SET stock_quantity = stock_quantity - 3 WHERE id = v_s;
    PERFORM set_config('pos.stock_kind', '', true);
  EXCEPTION WHEN others THEN
    v_err := SQLERRM;
    PERFORM set_config('pos.stock_kind', '', true);
  END;
  ASSERT v_err IS NULL,
    format('1142: the count that brings the records in line was refused (got %s)', coalesce(v_err, 'none'));
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_s) = 0,
    '1142: the count did not bring the column down to the records';

  v_err := NULL;
  BEGIN
    PERFORM set_config('pos.stock_kind', 'sale', true);
    UPDATE public.products SET stock_quantity = stock_quantity - 1 WHERE id = v_s;
    PERFORM set_config('pos.stock_kind', '', true);
  EXCEPTION WHEN others THEN
    v_err := SQLERRM;
    PERFORM set_config('pos.stock_kind', '', true);
  END;
  ASSERT v_err LIKE 'INSUFFICIENT_STOCK: asked 1%',
    format('1142: after the count, a sale of nothing must say there is nothing (got %s)',
           coalesce(v_err, 'no exception'));

  -- ── 6. a replay is never told its records are incomplete ──────────────────
  -- The offline sale happened; its money moved; the records may well be short. Refusing it
  -- with the records sentence would lose a sale that has already been made.
  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (v_t, v_mer, 'zz1142 replay', 30, true, 10);
  DELETE FROM public.pos_stock_levels  WHERE product_id = v_t;
  DELETE FROM public.pos_stock_batches WHERE product_id = v_t;
  DELETE FROM public.pos_stock_moves   WHERE product_id = v_t;
  INSERT INTO public.pos_stock_batches(merchant_id, product_id) VALUES (v_mer, v_t) RETURNING id INTO v_bt;
  INSERT INTO public.pos_stock_levels(batch_id, product_id, place, qty) VALUES (v_bt, v_t, 'shelf', 3);
  v_err := NULL;
  BEGIN
    PERFORM set_config('pos.stock_kind', 'sale', true);
    PERFORM set_config('pos.stock_ledger', 'caller', true);
    PERFORM set_config('pos.stock_replay', '1', true);
    UPDATE public.products SET stock_quantity = stock_quantity - 5 WHERE id = v_t;
    PERFORM set_config('pos.stock_kind', '', true);
    PERFORM set_config('pos.stock_ledger', '', true);
    PERFORM set_config('pos.stock_replay', '', true);
  EXCEPTION WHEN others THEN
    v_err := SQLERRM;
    PERFORM set_config('pos.stock_kind', '', true);
    PERFORM set_config('pos.stock_ledger', '', true);
    PERFORM set_config('pos.stock_replay', '', true);
  END;
  ASSERT v_err IS NULL OR v_err NOT LIKE '%STOCK_RECORDS_INCOMPLETE%',
    format('1142: a replayed offline sale was refused with the records sentence (got %s)',
           coalesce(v_err, 'no exception'));
  ASSERT v_err LIKE 'INSUFFICIENT_STOCK: asked 5%',
    format('1142: a replay that outruns the records has to keep the message about stock (got %s)',
           coalesce(v_err, 'no exception'));
END $$;

ROLLBACK;
