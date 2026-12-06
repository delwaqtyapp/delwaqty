-- 983: an admin stock edit is a count adjustment, once, and a new product opens a batch.
-- Numbered 994, not 983: 983 already belongs to another suite for migration 983, and a second suite for one migration takes the next free test number. This file covers migration 983.
--
-- Why this file exists: admin_upsert_product writes products.stock_quantity and inserts no
-- movement of its own, so the accounting trigger writes the row. 983 stamps the kind as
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
  -- Negative, for the writer this suite covers: a client cannot write the column the
  -- door writes. The refusal, when it raises, has to be the guard's own - message
  -- STOCK_WRITE_REFUSED and SQLSTATE 42501 - not "something raised", which a syntax
  -- error in this block would also satisfy. Where RLS filters the row before the
  -- trigger sees it, nothing is written either, and that branch asserts exactly that:
  -- the number did not move. Either way, a client cannot change stock directly.
  v_stock_before := (SELECT stock_quantity FROM public.products WHERE id = v_p);
  PERFORM set_config('role','authenticated',true);
  v_err := NULL; v_state := NULL;
  BEGIN
    UPDATE public.products SET stock_quantity = stock_quantity - 1 WHERE id = v_p;
  EXCEPTION WHEN OTHERS THEN
    v_err := SQLERRM; v_state := SQLSTATE;
  END;
  PERFORM set_config('role','none',true);
  ASSERT (v_state = '42501' AND v_err LIKE 'STOCK_WRITE_REFUSED:%')
      OR (v_state IS NULL
          AND (SELECT stock_quantity FROM public.products WHERE id = v_p) = v_stock_before),
    format('983 admin_upsert_product: a direct client write to products.stock_quantity was neither refused by the guard nor left the number alone (state %, error %)',
           coalesce(v_state,'-'), coalesce(v_err,'none'));
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = v_stock_before,
    '983 admin_upsert_product: the refused write moved the number anyway';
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
