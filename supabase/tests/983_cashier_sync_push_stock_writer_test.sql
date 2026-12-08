-- 983: the offline sale path writes one movement per line, with the kind the writer states,
-- ledger row. On cashier_sync_push that is the difference between one movement per sale line
-- and two - the writer's, plus the trigger's guess from the sign of the delta - and the second
-- row is stock drifting by a whole sale line, silently, on the merchant's profit line. No test
-- called this door end to end and counted rows.
--
-- What is asserted, and why each one costs money if it is wrong:
--   1. the movement's kind is 'sale': stated by the writer, not inferred from the sign
--   2. exactly one movement per sale line - two lines of the same product are two rows, not
--      four - and each line carries the stock_applied that came off that line, so a later void
--      restores the line it belongs to instead of the first line's amount twice (#37)
--   3. the movement carries the op's created_offline_at, which is the discriminator between
--      the writer's row and a trigger row (the trigger writes created_at = now(), no offline time)
--   4. a replay of the same op is a duplicate: no second movement, no second decrement
--   5. a stock_count through the same door writes exactly one 'count_adjustment' row carrying
--      the delta, and its replay writes none either
--
-- Rolled back. Fixtures are named zz983 so nothing collides.
BEGIN;

DO $$
DECLARE
  v_err   text;
  v_state text;
  v_stock_before numeric;
  v_owner  uuid := gen_random_uuid();
  v_mer    uuid := gen_random_uuid();
  v_p      uuid := gen_random_uuid();
  v_op1    uuid := gen_random_uuid();
  v_op2    uuid := gen_random_uuid();
  v_offline timestamptz := now() - interval '5 minutes';
  v_saleop jsonb;
  v_countop jsonb;
  v_res    jsonb;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (v_owner, v_owner::text||'@example.invalid')
    ON CONFLICT DO NOTHING;
  INSERT INTO public.users(id,email,role) VALUES (v_owner, v_owner::text||'@example.invalid','merchant')
    ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (v_mer, v_owner, 'zz983 store', 10, 0, 'active', true);

  -- The owner path still runs the licence check. Without an eligible row every op below comes
  -- back LICENSE_REQUIRED, and the stock assertions would then pass on nothing at all.
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, status, grace_days)
    VALUES (v_mer, 'zz983-'||substr(v_mer::text,1,8), 'trial', 'issued', 3);

  -- 1115 resolves a sale's shift from the cashier and the op's offline time, and refuses with
  -- SHIFT_UNKNOWN when no shift covers it - which is right: a sale that cannot be placed in a
  -- shift is a sale nobody can reconcile against the cash. This fixture had no shift at all, so
  -- the door refused the sale and the stock assertions below were asserting on nothing.
  INSERT INTO public.pos_shifts(id, merchant_id, opened_by, opened_at, opening_float)
    VALUES (gen_random_uuid(), v_mer, v_owner, v_offline - interval '1 hour', 0);

  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (v_p, v_mer, 'zz983 rice', 20, true, 10);

  -- The opening balance is the fixture's starting point, not the subject: exactly one row, on
  -- the shelf, before the sale. If that is not what 967 built, every count below is meaningless.
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 10,
    '983: the fixture product must start at 10';
  ASSERT (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p) = 1
     AND (SELECT kind FROM public.pos_stock_moves WHERE product_id = v_p) = 'opening',
    '983: the fixture must start with exactly one opening movement and nothing else';

  -- ── the sale: two lines of the same product, 2 then 1 ─────────────────────
  v_saleop := jsonb_build_object(
    'type','sale','op_id',v_op1,'created_offline_at', v_offline,
    'payload', jsonb_build_object(
      'items', jsonb_build_array(
        jsonb_build_object('product_id',v_p,'name','zz983 rice','qty',2,'unit_price',20,
                           'discount_amount',0,'is_weight_based',false),
        jsonb_build_object('product_id',v_p,'name','zz983 rice','qty',1,'unit_price',20,
                           'discount_amount',0,'is_weight_based',false)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',60))));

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
    format('983 cashier_sync_push: a client arithmetic write to products.stock_quantity was not refused at all (state %s, error %s)',
           coalesce(v_state,'-'), coalesce(v_err,'none'));
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = v_stock_before,
    '983 cashier_sync_push: the refused arithmetic write moved the number anyway';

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
    format('983 cashier_sync_push: the literal client write did not reach the guard (state %s, error %s)',
           coalesce(v_state,'-'), coalesce(v_err,'none'));
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = v_stock_before,
    '983 cashier_sync_push: the guard let the number move';
  -- Positive control: the door's own write follows immediately and the assertions after it
  -- prove the number moved through the sanctioned path, so this negative cannot pass on a
  -- feature that does not work.
  v_res := public.cashier_sync_push(v_mer, jsonb_build_array(v_saleop));
  ASSERT (v_res->'results'->0->>'ok')::boolean,
    format('983: the sale was not accepted: %s', v_res::text);

  -- 1. the kind, stated rather than guessed
  ASSERT NOT EXISTS (
    SELECT 1 FROM public.pos_stock_moves m
     WHERE m.product_id = v_p AND m.kind NOT IN ('sale','opening')),
    format('983: the sale path wrote an inferred kind: %s',
           (SELECT string_agg(DISTINCT kind, ',') FROM public.pos_stock_moves WHERE product_id = v_p));

  -- 2. exactly one movement per line
  ASSERT (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'sale') = 2,
    format('983: two sale lines must write exactly two movements, got %s',
           (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'sale'));
  ASSERT (SELECT sum(qty) FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'sale') = -3,
    format('983: the sale movements must add up to the three units that left the shelf, got %s',
           (SELECT sum(qty) FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'sale'));

  -- 3. the writer's row, not the trigger's: it carries the offline time the till sent
  ASSERT NOT EXISTS (
    SELECT 1 FROM public.pos_stock_moves m
     WHERE m.product_id = v_p AND m.kind = 'sale' AND m.created_offline_at IS DISTINCT FROM v_offline),
    '983: a sale movement without the op''s offline time is a trigger row, not the writer''s';

  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 7,
    format('983: stock must fall once to 7, got %s', (SELECT stock_quantity FROM public.products WHERE id = v_p));
  ASSERT (SELECT shelf_qty FROM public.products WHERE id = v_p) = 7
     AND (SELECT store_qty FROM public.products WHERE id = v_p) = 0,
    '983: the shelf must carry the whole decrement and the store none of it';

  -- the applied quantity is stamped on the line it came from, per line
  ASSERT (SELECT (items->0->>'stock_applied')::numeric FROM public.pos_sales
           WHERE merchant_id = v_mer AND idempotency_key = v_op1::text) = 2,
    '983: line 0 must carry stock_applied = 2';
  ASSERT (SELECT (items->1->>'stock_applied')::numeric FROM public.pos_sales
           WHERE merchant_id = v_mer AND idempotency_key = v_op1::text) = 1,
    '983: line 1 must carry its own stock_applied = 1, not line 0''s';

  -- ── the replay: the same op arrives again after a lost answer ─────────────
  v_res := public.cashier_sync_push(v_mer, jsonb_build_array(v_saleop));
  ASSERT (v_res->'results'->0->>'duplicate')::boolean,
    format('983: a replayed sale must come back duplicate, got %s', v_res::text);
  ASSERT (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'sale') = 2,
    '983: a replayed sale wrote a second movement';
  ASSERT (SELECT count(*) FROM public.pos_sales WHERE merchant_id = v_mer) = 1,
    '983: a replayed sale wrote a second pos_sales row';
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 7,
    format('983: a replayed sale decremented again, stock is %s',
           (SELECT stock_quantity FROM public.products WHERE id = v_p));

  -- ── a count through the same door ────────────────────────────────────────
  v_countop := jsonb_build_object(
    'type','stock_count','op_id',v_op2,'created_offline_at', now(),
    'payload', jsonb_build_object('product_id',v_p,'counted',5,'note','zz983 count'));

  v_res := public.cashier_sync_push(v_mer, jsonb_build_array(v_countop));
  ASSERT (v_res->'results'->0->>'ok')::boolean,
    format('983: the stock count was not accepted: %s', v_res::text);
  ASSERT (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'count_adjustment') = 1,
    format('983: a count must write exactly one count_adjustment row, got %s',
           (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'count_adjustment'));
  ASSERT (SELECT qty FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'count_adjustment') = -2,
    format('983: the count row must carry the delta (-2), got %s',
           (SELECT qty FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'count_adjustment'));
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 5,
    format('983: the count must set stock to the counted 5, got %s',
           (SELECT stock_quantity FROM public.products WHERE id = v_p));

  v_res := public.cashier_sync_push(v_mer, jsonb_build_array(v_countop));
  ASSERT (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'count_adjustment') = 1,
    '983: a replayed count wrote a second count_adjustment row';
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 5,
    '983: a replayed count changed the stock';

  -- The invariant the whole ledger rests on, on the one product this test touched.
  ASSERT (SELECT shelf_qty FROM public.products WHERE id = v_p) = 5
     AND (SELECT store_qty FROM public.products WHERE id = v_p) = 0,
    '983: shelf + store must still equal the total after the sale and the count';
END $$;

ROLLBACK;
