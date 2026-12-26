-- 967: the writer paths still reach the batches.
-- guard did not simply refuse them and that none of them reaches stock by some other
-- route. Each path asserts three things: the call still succeeds, a new ledger row
-- appeared carrying a batch_id, and shelf + store still equals the total.
--
-- COVERED HERE: adjust_stock, set_stock_absolute, cashier_add_product.
--
-- NOT COVERED YET, and named rather than skipped silently:
--   _price_order_line            needs the p_item jsonb shape from 234
--   cashier_sync_push            needs a device secret and a queued ops payload
--   staff_create_walk_in_sale    needs a staff member on a shift
--   cashier_return_sale          needs a completed sale to return against
--   cashier_return_undo          needs the return above
--   _pos_void_core               needs a POS sale to void
--   _finalize_order_cancel       needs an order with items and a cancel
--   admin_upsert_product         needs an admin whose region scope covers the shop
--   merchant_apply_preset        needs a preset name and its expected product set
-- Those are the six heavy fixtures plus two scope ones, and they are the next thing
-- written, because they are the paths nobody would otherwise notice breaking.
--
-- Rolled back. Fixtures are named zz967p so nothing collides.
BEGIN;

DO $$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_mer   uuid := gen_random_uuid();
  v_p     uuid := gen_random_uuid();
  v_res   jsonb;
  v_n0    integer;
  v_n1    integer;
  v_batch bigint;
  v_qty   numeric;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (v_owner, v_owner::text||'@example.invalid')
    ON CONFLICT DO NOTHING;
  INSERT INTO public.users(id,email,role) VALUES (v_owner, v_owner::text||'@example.invalid','merchant')
    ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (v_mer, v_owner, 'zz967p store', 10, 0, 'active', true);
  -- cashier_add_product goes through _cashier_actor, whose entitlement gate requires a live
  -- cashier licence (471:321; 612 replaced it with a platform-owner exemption that does not
  -- cover a merchant owner). The fixture had none, so the till path refused the shop with
  -- NOT_ALLOWED and the assertion read a correct refusal as a broken RPC. adjust_stock and
  -- set_stock_absolute do not go through the actor, which is why only the third path failed.
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, status, expires_at)
    VALUES (v_mer, 'zz967p-lic', 'trial', 'active', now() + interval '30 days');

  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (v_p, v_mer, 'zz967p rice', 20, true, 5);

  -- ── adjust_stock: a decrement is a sale-shaped movement on a batch ─────────
  SELECT count(*) INTO v_n0 FROM public.pos_stock_moves WHERE product_id = v_p;
  v_res := public.adjust_stock(v_p, -2, NULL);
  ASSERT (v_res->>'ok')::boolean, format('967p: adjust_stock refused: %s', v_res);
  ASSERT (v_res->>'stock_quantity')::numeric = 3, format('967p: adjust_stock reported %s not 3', v_res->>'stock_quantity');
  SELECT count(*) INTO v_n1 FROM public.pos_stock_moves WHERE product_id = v_p;
  ASSERT v_n1 = v_n0 + 1, format('967p: adjust_stock wrote %s ledger rows, expected 1', v_n1 - v_n0);
  SELECT batch_id, qty INTO v_batch, v_qty FROM public.pos_stock_moves
   WHERE product_id = v_p ORDER BY id DESC LIMIT 1;
  ASSERT v_batch IS NOT NULL, '967p: adjust_stock left a ledger row with no batch';
  ASSERT v_qty = -2, format('967p: adjust_stock ledger qty is %s not -2', v_qty);

  -- ── set_stock_absolute: an absolute count, booked as a count correction ────
  SELECT count(*) INTO v_n0 FROM public.pos_stock_moves WHERE product_id = v_p;
  v_res := public.set_stock_absolute(v_p, 9, NULL);
  ASSERT (v_res->>'ok')::boolean, format('967p: set_stock_absolute refused: %s', v_res);
  ASSERT (v_res->>'stock_quantity')::numeric = 9, format('967p: set_stock_absolute reported %s not 9', v_res->>'stock_quantity');
  SELECT count(*) INTO v_n1 FROM public.pos_stock_moves
   WHERE product_id = v_p AND kind = 'count_adjustment';
  ASSERT v_n1 = 1, format('967p: set_stock_absolute must book exactly one count_adjustment, got %%', v_n1);
  ASSERT (SELECT batch_id FROM public.pos_stock_moves
           WHERE product_id = v_p AND kind = 'count_adjustment' ORDER BY id DESC LIMIT 1) IS NOT NULL,
    '967p: the count correction has no batch';

  -- ── cashier_add_product: a product created from the till gets its opening batch ──
  v_res := public.cashier_add_product(
    jsonb_build_object('merchant_id', v_mer, 'name', 'zz967p tea',
                       'price', 30, 'stock_quantity', 4));
  ASSERT COALESCE((v_res->>'ok')::boolean, false), format('967p: cashier_add_product refused: %%', v_res);
  ASSERT (SELECT count(*) FROM public.pos_stock_batches b
            JOIN public.products p ON p.id = b.product_id
           WHERE p.merchant_id = v_mer AND p.name = 'zz967p tea' AND b.is_opening) = 1,
    '967p: a product created from the till must get an opening batch';
  ASSERT (SELECT COALESCE(SUM(l.qty),0) FROM public.pos_stock_levels l
            JOIN public.products p ON p.id = l.product_id
           WHERE p.merchant_id = v_mer AND p.name = 'zz967p tea') = 4,
    '967p: the till-created product must hold its 4 units in a batch';

  -- ── the invariant across every product this test touched ──────────────────
  ASSERT NOT EXISTS (
    SELECT 1 FROM public.products p
     WHERE p.merchant_id = v_mer AND p.stock_quantity IS NOT NULL
       AND p.stock_quantity <> round(p.shelf_qty + p.store_qty, 3)),
    '967p: stock_quantity must equal shelf_qty + store_qty on every tracked product';
END $$;

ROLLBACK;
