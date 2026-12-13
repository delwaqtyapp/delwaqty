-- 983: a staff walk-in sale writes one 'sale' movement and a replay writes none.
-- writer's row second. 983 gives the writer its kind and tells the trigger the caller owns
-- the row. Nothing called this function end to end and counted the rows.
--
-- Asserted: one 'sale' movement carrying the units that left; the stock down once; the ledger
-- summing to the stock; the sale row attributed to the staff member (staff_id set, which is
-- what sends its void down the staff arm of _pos_void_core); and a replay of the same op id
-- coming back as an idempotent replay with nothing written.
--
-- Rolled back. Fixtures are named zz983w so nothing collides.
BEGIN;

DO $$
DECLARE
  v_err   text;
  v_state text;
  v_stock_before numeric;
  v_owner uuid := gen_random_uuid();
  v_staff_user uuid := gen_random_uuid();
  v_mer   uuid := gen_random_uuid();
  v_branch uuid := gen_random_uuid();
  v_staff uuid := gen_random_uuid();
  v_p     uuid := gen_random_uuid();
  v_op    uuid := gen_random_uuid();
  v_res   jsonb;
  v_p2    uuid;
  v_op2   uuid;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (v_owner, v_owner::text||'@example.invalid'),
                                          (v_staff_user, v_staff_user::text||'@example.invalid')
    ON CONFLICT DO NOTHING;
  INSERT INTO public.users(id,email,role) VALUES (v_owner, v_owner::text||'@example.invalid','merchant'),
                                                 (v_staff_user, v_staff_user::text||'@example.invalid','merchant')
    ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, type, delivery_fee, min_order, status, is_open)
    VALUES (v_mer, v_owner, 'zz983w store', 'grocery', 10, 0, 'active', true);
  INSERT INTO public.branches(id, merchant_id, name) VALUES (v_branch, v_mer, 'zz983w branch');
  INSERT INTO public.merchant_staff(id, merchant_id, user_id, username, full_name, role,
                                    branch_id, is_active, must_change_password)
    VALUES (v_staff, v_mer, v_staff_user, 'zz983w-cashier', 'zz983w cashier', 'cashier',
            v_branch, true, false);

  -- The two surface flags the staff gate reads. Merged, not replaced, so the rest of the
  -- platform's flags keep whatever this database already had.
  INSERT INTO public.platform_settings(id, feature_flags)
    VALUES ('default', '{"staff_accounts":true,"cashier_mode_mobile":true}'::jsonb)
    ON CONFLICT (id) DO UPDATE
      SET feature_flags = coalesce(public.platform_settings.feature_flags, '{}'::jsonb)
                          || '{"staff_accounts":true,"cashier_mode_mobile":true}'::jsonb;

  PERFORM set_config('request.jwt.claim.sub', v_staff_user::text, true);

  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (v_p, v_mer, 'zz983w rice', 20, true, 10);
  INSERT INTO public.pos_shifts(merchant_id, opened_by_staff, opened_by, opening_float)
    VALUES (v_mer, v_staff, v_staff_user, 0);

  -- ── the sale ─────────────────────────────────────────────────────────────
  -- ── the wall beside the door ──────────────────────────────────────────────
  -- A client cannot write the column the door writes. That property holds at two
  -- layers, and this file proves both rather than expecting one message from a
  -- statement that never reaches the guard.
  --
  -- Layer one, privilege: the arithmetic form reads stock_quantity on the right of
  -- SET, and authenticated holds no SELECT on that column - 556 revokes it and grants
  -- back id alone - so Postgres refuses the statement before it fetches a row. The
  -- assertion is the property, not a message: no layer may let the number move.
  -- The caller is the merchant OWNER for the two direct-write blocks, not the staff member who
  -- takes the sale. products' UPDATE policy is _is_merchant_owner_only (359), so a staff member's
  -- row is filtered by RLS before the trigger runs: the statement updates zero rows and raises
  -- nothing, and the assertion could only fail on a message from a guard it never reached. A
  -- guard proved with a caller who cannot see the row is a guard proved unreachable. The staff
  -- subject is restored before the positive control, which is the staff door.
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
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
    format('983 staff_create_walk_in_sale: a client arithmetic write to products.stock_quantity was not refused at all (state %s, error %s)',
           coalesce(v_state,'-'), coalesce(v_err,'none'));
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = v_stock_before,
    '983 staff_create_walk_in_sale: the refused arithmetic write moved the number anyway';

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
    format('983 staff_create_walk_in_sale: the literal client write did not reach the guard (state %s, error %s)',
           coalesce(v_state,'-'), coalesce(v_err,'none'));
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = v_stock_before,
    '983 staff_create_walk_in_sale: the guard let the number move';
  -- Positive control: the door's own write follows immediately and the assertions after it
  -- prove the number moved through the sanctioned path, so this negative cannot pass on a
  -- feature that does not work. The staff member is the caller again, because the sale is
  -- the staff door's own path.
  PERFORM set_config('request.jwt.claim.sub', v_staff_user::text, true);
  v_res := public.staff_create_walk_in_sale(
             jsonb_build_array(jsonb_build_object('product_id', v_p, 'qty', 2)),
             jsonb_build_array(jsonb_build_object('method', 'cash', 'amount', 40)),
             v_op);
  ASSERT v_res ? 'id', format('983: the walk-in sale failed: %s', v_res::text);

  ASSERT (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'sale') = 1,
    format('983: a walk-in sale must write exactly one sale movement, got %s',
           (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'sale'));
  ASSERT (SELECT qty FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'sale') = -2,
    format('983: the sale movement must carry the two units that left, got %s',
           (SELECT qty FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'sale'));
  ASSERT NOT EXISTS (
    SELECT 1 FROM public.pos_stock_moves m
     WHERE m.product_id = v_p AND m.kind NOT IN ('sale','opening')),
    format('983: the walk-in sale wrote an inferred kind: %s',
           (SELECT string_agg(DISTINCT kind, ',') FROM public.pos_stock_moves WHERE product_id = v_p));

  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 8,
    format('983: the walk-in sale must take the two units once, stock is %s',
           (SELECT stock_quantity FROM public.products WHERE id = v_p));
  ASSERT (SELECT sum(qty) FROM public.pos_stock_moves WHERE product_id = v_p) = 8,
    format('983: the ledger must add up to the stock (8), got %s',
           (SELECT sum(qty) FROM public.pos_stock_moves WHERE product_id = v_p));

  -- staff_id set is what routes this sale's void down the staff arm, so it is part of what
  -- this fixture has to prove rather than an incidental detail.
  ASSERT (SELECT staff_id FROM public.pos_sales WHERE id = (v_res->>'id')::uuid) = v_staff,
    '983: a walk-in sale must be attributed to the staff member who took it';

  -- ── the replay ───────────────────────────────────────────────────────────
  v_res := public.staff_create_walk_in_sale(
             jsonb_build_array(jsonb_build_object('product_id', v_p, 'qty', 2)),
             jsonb_build_array(jsonb_build_object('method', 'cash', 'amount', 40)),
             v_op);
  ASSERT (v_res->>'idempotent_replay')::boolean,
    format('983: a replayed walk-in sale must come back as an idempotent replay, got %s', v_res::text);
  ASSERT (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'sale') = 1,
    '983: a replayed walk-in sale wrote a second movement';
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 8,
    '983: a replayed walk-in sale decremented again';

  ASSERT (SELECT shelf_qty FROM public.products WHERE id = v_p) = 8
     AND (SELECT store_qty FROM public.products WHERE id = v_p) = 0,
    '983: shelf + store must still equal the total after the sale';
  -- ── the over-stock sale ──────────────────────────────────────────────────
  -- The finding this case closes: a sale of 3 against a stock of 2 must be refused and must
  -- leave the number at 2. It is the same door as the sale above - staff_create_walk_in_sale,
  -- the till a merchant actually sells from - and nothing drove it over its stock before now.
  -- The sale row is inserted before the stock is taken, so the refusal has to undo the whole
  -- transaction, not only the decrement: this asserts the row is not left behind either.
  v_p2  := gen_random_uuid();
  v_op2 := gen_random_uuid();
  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (v_p2, v_mer, 'zz983w two left', 20, true, 2);

  PERFORM set_config('request.jwt.claim.sub', v_staff_user::text, true);
  v_err := NULL; v_state := NULL;
  BEGIN
    v_res := public.staff_create_walk_in_sale(
               jsonb_build_array(jsonb_build_object('product_id', v_p2, 'qty', 3)),
               jsonb_build_array(jsonb_build_object('method', 'cash', 'amount', 60)),
               v_op2);
  EXCEPTION WHEN OTHERS THEN
    v_err := SQLERRM; v_state := SQLSTATE;
  END;

  ASSERT v_err IS NOT NULL,
    format('983: a walk-in sale of 3 against a stock of 2 was not refused at all, it returned %s', v_res::text);
  -- The refusal can come from two layers on this build: the till's own guarded decrement
  -- ('insufficient stock for %'), or the ledger underneath it ('INSUFFICIENT_STOCK: asked %,
  -- found %'). Either is a refusal a merchant can act on, so the assertion is the property -
  -- refused, and the message names the shortage - not which layer spoke.
  ASSERT v_err LIKE 'insufficient stock for %' OR v_err LIKE 'INSUFFICIENT_STOCK: asked %',
    format('983: the over-stock sale was refused with a message that does not name the shortage: %s', coalesce(v_err,'none'));
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p2) = 2,
    format('983: the refused over-stock sale moved the number: stock is %s, not 2',
           (SELECT stock_quantity FROM public.products WHERE id = v_p2));
  ASSERT NOT EXISTS (SELECT 1 FROM public.pos_sales WHERE idempotency_key = v_op2::text),
    '983: the refused over-stock sale left a sale row behind';
  ASSERT NOT EXISTS (SELECT 1 FROM public.pos_stock_moves WHERE product_id = v_p2 AND kind = 'sale'),
    '983: the refused over-stock sale wrote a sale movement';
  -- Control: the same product, the same door, one unit fewer, must succeed. Without this the
  -- negative above would pass on a door that refuses everything.
  v_res := public.staff_create_walk_in_sale(
             jsonb_build_array(jsonb_build_object('product_id', v_p2, 'qty', 2)),
             jsonb_build_array(jsonb_build_object('method', 'cash', 'amount', 40)),
             v_op2);
  ASSERT v_res ? 'id', format('983: control failed, the sale of 2 against 2 was refused: %s', v_res::text);
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p2) = 0,
    format('983: control failed, stock after selling 2 of 2 is %s, not 0',
           (SELECT stock_quantity FROM public.products WHERE id = v_p2));

END $$;


ROLLBACK;
