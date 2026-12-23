-- 983: an admin stock edit is a count adjustment, once, and a new product opens a batch.
-- 'count_adjustment' - an admin typing a corrected number is a count correction, not a sale
-- and not a restock - and leaves ledger ownership to the trigger. Nothing asserted that, so
-- an admin edit could have landed in the ledger as an inferred 'sale' without a test failing.
--
-- Asserted: exactly one 'count_adjustment' carrying the delta, no inferred kind on the
-- product, the ledger summing to the stock, and the insert branch opening a batch without
-- inventing a count adjustment.
--
-- Rolled back. Fixtures are named zz983a so nothing collides.
BEGIN;

DO $$
DECLARE
  v_err   text;
  v_state text;
  v_stock_before numeric;
  v_owner uuid := gen_random_uuid();   -- platform owner: is_admin() and _admin_write_scope both pass
  v_mer   uuid := gen_random_uuid();
  v_mowner uuid := gen_random_uuid();
  v_p     uuid := gen_random_uuid();
  v_new   uuid;
  v_res   jsonb;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (v_owner, v_owner::text||'@example.invalid'),
                                          (v_mowner, v_mowner::text||'@example.invalid')
    ON CONFLICT DO NOTHING;
  INSERT INTO public.users(id,email,role) VALUES (v_owner, v_owner::text||'@example.invalid','owner'),
                                                 (v_mowner, v_mowner::text||'@example.invalid','merchant')
    ON CONFLICT(id) DO UPDATE SET role = EXCLUDED.role;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (v_mer, v_mowner, 'zz983a store', 10, 0, 'active', true);

  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (v_p, v_mer, 'zz983a rice', 20, true, 10);

  -- ── an edit that changes the count ───────────────────────────────────────
  v_res := public.admin_upsert_product(v_p, v_mer, 'zz983a rice', NULL, 20, NULL, NULL, NULL, true, 7);
  ASSERT (v_res->>'success')::boolean, format('983: the admin edit failed: %s', v_res::text);

  ASSERT (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'count_adjustment') = 1,
    format('983: an admin stock edit must write exactly one count_adjustment, got %s',
           (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'count_adjustment'));
  ASSERT (SELECT qty FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'count_adjustment') = -3,
    format('983: the count adjustment must carry the delta (-3), got %s',
           (SELECT qty FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'count_adjustment'));
  ASSERT NOT EXISTS (
    SELECT 1 FROM public.pos_stock_moves m
     WHERE m.product_id = v_p AND m.kind NOT IN ('opening','count_adjustment')),
    format('983: the admin edit wrote an inferred kind: %s',
           (SELECT string_agg(DISTINCT kind, ',') FROM public.pos_stock_moves WHERE product_id = v_p));
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 7,
    format('983: the admin edit must set the counted 7, got %s',
           (SELECT stock_quantity FROM public.products WHERE id = v_p));
  ASSERT (SELECT sum(qty) FROM public.pos_stock_moves WHERE product_id = v_p) = 7,
    format('983: the ledger must add up to the stock (7), got %s',
           (SELECT sum(qty) FROM public.pos_stock_moves WHERE product_id = v_p));

  -- ── the insert branch ────────────────────────────────────────────────────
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
  -- The caller is the merchant OWNER, not the admin, and that is the point rather than a
  -- convenience: products' UPDATE policy is _is_merchant_owner_only (359), so an admin is
  -- filtered by RLS before any row is fetched and the guard below is never reached. A guard
  -- proved with a caller who cannot see the row is a guard proved unreachable. The admin is
  -- restored before the positive control, which is the admin's own door.
  --
  -- What this does not assert: that an admin's literal write is refused by the guard. An admin
  -- is not the merchant owner, so RLS filters the row out before the trigger and the statement
  -- updates nothing and raises nothing; that is a different layer and it is not tested here.
  --
  -- Named here as a property, not fixed here: for an admin the guard never speaks, and the
  -- write is refused silently - zero rows, no error. The guard's live audience is the merchant
  -- owner and anon, and anyone reading products_stock_accounting() later will assume it covers
  -- admins too. A write that fails silently is the same class of defect as a check that passes
  -- without running.
  PERFORM set_config('request.jwt.claim.sub', v_mowner::text, true);
  PERFORM set_config('role','authenticated',true);
  v_err := NULL; v_state := NULL;
  BEGIN
    UPDATE public.products SET stock_quantity = stock_quantity - 1 WHERE id = v_p;
  EXCEPTION WHEN OTHERS THEN
    v_err := SQLERRM; v_state := SQLSTATE;
  END;
  PERFORM set_config('role','none',true);
  ASSERT v_state = '42501',
    format('983 admin_upsert_product: a client arithmetic write to products.stock_quantity was not refused at all (state %s, error %s)',
           coalesce(v_state,'-'), coalesce(v_err,'none'));
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = v_stock_before,
    '983 admin_upsert_product: the refused arithmetic write moved the number anyway';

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
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  ASSERT v_state = '42501' AND v_err LIKE 'STOCK_WRITE_REFUSED:%',
    format('983 admin_upsert_product: the literal client write did not reach the guard (state %s, error %s)',
           coalesce(v_state,'-'), coalesce(v_err,'none'));
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = v_stock_before,
    '983 admin_upsert_product: the guard let the number move';
  -- Positive control: the door's own write follows immediately and the assertions after it
  -- prove the number moved through the sanctioned path, so this negative cannot pass on a
  -- feature that does not work.
  v_res := public.admin_upsert_product(NULL, v_mer, 'zz983a oil', NULL, 60, NULL, NULL, NULL, true, 5);
  ASSERT (v_res->>'success')::boolean, format('983: the admin insert failed: %s', v_res::text);
  v_new := (v_res->>'product_id')::uuid;
  ASSERT (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_new AND kind = 'opening' AND qty = 5) = 1,
    '983: a product created with stock must open one batch on the ledger';
  ASSERT NOT EXISTS (
    SELECT 1 FROM public.pos_stock_moves m WHERE m.product_id = v_new AND m.kind = 'count_adjustment'),
    '983: creating a product is not a count correction';
END $$;

ROLLBACK;
