-- 983: a return and its undo each write exactly one movement, with their own kind.
-- asking whether a movement existed at now(), that ordering meant the trigger wrote its guess
-- first and the writer wrote its row second: two rows for one return, one of them the wrong
-- kind. 983 makes both writers state 'return' / 'return_undo' and tell the trigger the caller
-- owns the row. Nothing called either function and counted the rows.
--
-- Asserted, per writer:
--   1. exactly one movement, of that writer's kind, with the quantity that moved
--   2. the stock is back where it started (return) and back down (undo) - once, not twice
--   3. the ledger adds up to the stock: opening + sale + return, then + undo
--   4. a replay of the same client op id is a duplicate that writes nothing
--
-- Rolled back. Fixtures are named zz983r so nothing collides.
BEGIN;

DO $$
DECLARE
  v_err   text;
  v_state text;
  v_stock_before numeric;
  v_owner uuid := gen_random_uuid();
  v_mer   uuid := gen_random_uuid();
  v_p     uuid := gen_random_uuid();
  v_sale  uuid := gen_random_uuid();
  v_ret   uuid := gen_random_uuid();
  v_shift uuid := gen_random_uuid();
  v_op1   uuid := gen_random_uuid();
  v_op2   uuid := gen_random_uuid();
  v_res   jsonb;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (v_owner, v_owner::text||'@example.invalid')
    ON CONFLICT DO NOTHING;
  INSERT INTO public.users(id,email,role) VALUES (v_owner, v_owner::text||'@example.invalid','merchant')
    ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (v_mer, v_owner, 'zz983r store', 10, 0, 'active', true);
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, status, grace_days)
    VALUES (v_mer, 'zz983r-'||substr(v_mer::text,1,8), 'trial', 'issued', 3);

  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

  -- a return needs an open shift on the shop
  INSERT INTO public.pos_shifts(id, merchant_id, client_op_id, opened_by, opening_float)
    VALUES (v_shift, v_mer, gen_random_uuid(), v_owner, 0);

  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (v_p, v_mer, 'zz983r rice', 20, true, 10);

  -- The sale: two units out, with the ledger row its writer records.
  INSERT INTO public.pos_sales
    (id, merchant_id, cashier_user_id, items, subtotal, discount, total_amount,
     payment_method, idempotency_key, shift_id)
  VALUES (v_sale, v_mer, v_owner,
          jsonb_build_array(jsonb_build_object(
            'product_id', v_p, 'name', 'zz983r rice', 'qty', 2, 'unit_price', 20,
            'line_total', 40, 'stock_applied', 2, 'is_weight_based', false)),
          40, 0, 40, 'cash', 'zz983r-'||v_sale::text, v_shift);
  PERFORM set_config('pos.stock_kind', 'sale', true);
  PERFORM set_config('pos.stock_ledger', 'caller', true);
  UPDATE public.products SET stock_quantity = 8, updated_at = now() WHERE id = v_p;
  PERFORM set_config('pos.stock_kind', '', true);
  PERFORM set_config('pos.stock_ledger', '', true);
  INSERT INTO public.pos_stock_moves(merchant_id, product_id, kind, qty, sale_id, created_by)
    VALUES (v_mer, v_p, 'sale', -2, v_sale, v_owner);

  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 8,
    'zz983r: the fixture sale must have taken the two units';

  -- ── the return ───────────────────────────────────────────────────────────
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
    format('983 cashier_return_sale: a client arithmetic write to products.stock_quantity was not refused at all (state %s, error %s)',
           coalesce(v_state,'-'), coalesce(v_err,'none'));
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = v_stock_before,
    '983 cashier_return_sale: the refused arithmetic write moved the number anyway';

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
    format('983 cashier_return_sale: the literal client write did not reach the guard (state %s, error %s)',
           coalesce(v_state,'-'), coalesce(v_err,'none'));
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = v_stock_before,
    '983 cashier_return_sale: the guard let the number move';
  -- Positive control: the door's own write follows immediately and the assertions after it
  -- prove the number moved through the sanctioned path, so this negative cannot pass on a
  -- feature that does not work.
  v_res := public.cashier_return_sale(v_mer, v_sale::text,
             jsonb_build_array(jsonb_build_object('line_index', 0, 'qty', 2)),
             'zz983 return', v_op1);
  ASSERT (v_res->>'ok')::boolean,
    format('983: the return was not accepted: %s', v_res::text);

  -- 1. one movement, this writer's kind
  ASSERT (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'return') = 1,
    format('983: a return must write exactly one return movement, got %s',
           (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'return'));
  ASSERT (SELECT qty FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'return') = 2,
    format('983: the return movement must carry the two units that came back, got %s',
           (SELECT qty FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'return'));

  -- 2. the stock came back once
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 10,
    format('983: the return must put the two units back once, stock is %s',
           (SELECT stock_quantity FROM public.products WHERE id = v_p));
  ASSERT (SELECT stock_restored FROM public.pos_return_lines WHERE return_id = (v_res->>'return_id')::uuid) = 2,
    '983: the return line must record the two units it restored';

  -- 3. the ledger adds up
  ASSERT (SELECT sum(qty) FROM public.pos_stock_moves WHERE product_id = v_p) = 10,
    format('983: opening + sale + return must equal the stock (10), got %s',
           (SELECT sum(qty) FROM public.pos_stock_moves WHERE product_id = v_p));

  -- 4. a replay writes nothing
  v_res := public.cashier_return_sale(v_mer, v_sale::text,
             jsonb_build_array(jsonb_build_object('line_index', 0, 'qty', 2)),
             'zz983 return', v_op1);
  ASSERT (v_res->>'duplicate')::boolean,
    format('983: a replayed return must come back duplicate, got %s', v_res::text);
  ASSERT (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'return') = 1,
    '983: a replayed return wrote a second movement';
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 10,
    '983: a replayed return restored the stock again';

  -- ── the undo ─────────────────────────────────────────────────────────────
  v_ret := (v_res->>'return_id')::uuid;
  v_res := public.cashier_return_undo(v_mer, v_ret, v_op2);
  ASSERT (v_res->>'ok')::boolean,
    format('983: the undo was not accepted: %s', v_res::text);

  ASSERT (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'return_undo') = 1,
    format('983: an undo must write exactly one return_undo movement, got %s',
           (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'return_undo'));
  ASSERT (SELECT qty FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'return_undo') = -2,
    format('983: the undo movement must carry the two units going back out, got %s',
           (SELECT qty FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'return_undo'));
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 8,
    format('983: the undo must take the two units out once, stock is %s',
           (SELECT stock_quantity FROM public.products WHERE id = v_p));
  ASSERT (SELECT sum(qty) FROM public.pos_stock_moves WHERE product_id = v_p) = 8,
    format('983: the ledger must add up after the undo (8), got %s',
           (SELECT sum(qty) FROM public.pos_stock_moves WHERE product_id = v_p));

  v_res := public.cashier_return_undo(v_mer, v_ret, v_op2);
  ASSERT (v_res->>'duplicate')::boolean,
    format('983: a replayed undo must come back duplicate, got %s', v_res::text);
  ASSERT (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'return_undo') = 1,
    '983: a replayed undo wrote a second movement';
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 8,
    '983: a replayed undo moved the stock again';

  -- The invariant, on the one product this test touched.
  ASSERT (SELECT shelf_qty FROM public.products WHERE id = v_p) = 8
     AND (SELECT store_qty FROM public.products WHERE id = v_p) = 0,
    '983: shelf + store must still equal the total after the return and its undo';
END $$;

ROLLBACK;
