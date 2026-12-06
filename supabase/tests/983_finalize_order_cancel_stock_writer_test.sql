-- 983: cancelling an order puts the stock back through the trigger, once, with the right kind.
--
-- Why this file exists: _finalize_order_cancel is one of the writers 983 only tells the KIND
-- to. It does not insert a movement of its own and it does not claim the ledger row, so the
-- accounting trigger writes it - which means this path is the one place 983's kind stamping
-- has to hold, or a cancellation lands in the ledger as an inferred 'restock' instead of a
-- 'void_restore', and the board's ledger filter shows the wrong story for a cancelled order.
--
-- Asserted: exactly one movement, kind 'void_restore', carrying the units that came back; the
-- stock restored once; the ledger sums to the stock; the order is cancelled; and a second
-- cancellation (already closed) writes nothing at all.
--
-- Rolled back. Fixtures are named zz983c so nothing collides.
BEGIN;

DO $$
DECLARE
  v_user  uuid := gen_random_uuid();
  v_owner uuid := gen_random_uuid();
  v_mer   uuid := gen_random_uuid();
  v_p     uuid := gen_random_uuid();
  v_order uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users(id,email) VALUES (v_user, v_user::text||'@example.invalid'),
                                          (v_owner, v_owner::text||'@example.invalid')
    ON CONFLICT DO NOTHING;
  INSERT INTO public.users(id,email,role) VALUES (v_user, v_user::text||'@example.invalid','customer'),
                                                 (v_owner, v_owner::text||'@example.invalid','merchant')
    ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (v_mer, v_owner, 'zz983c store', 10, 0, 'active', true);

  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (v_p, v_mer, 'zz983c rice', 20, true, 10);

  -- The order as a placed order leaves it: stock already decremented, not yet delivered.
  INSERT INTO public.orders(id, user_id, merchant_id, status, payment_status, payment_method,
                            subtotal, total_amount, stock_decremented)
    VALUES (v_order, v_user, v_mer, 'confirmed', 'pending', 'cash', 40, 40, true);
  INSERT INTO public.order_items(order_id, product_id, quantity, unit_price, total_price)
    VALUES (v_order, v_p, 2, 20, 40);

  PERFORM set_config('pos.stock_kind', 'sale', true);
  PERFORM set_config('pos.stock_ledger', 'caller', true);
  UPDATE public.products SET stock_quantity = 8, updated_at = now() WHERE id = v_p;
  PERFORM set_config('pos.stock_kind', '', true);
  PERFORM set_config('pos.stock_ledger', '', true);
  INSERT INTO public.pos_stock_moves(merchant_id, product_id, kind, qty, created_by)
    VALUES (v_mer, v_p, 'sale', -2, v_owner);

  -- ── the cancellation ─────────────────────────────────────────────────────
  PERFORM public._finalize_order_cancel(v_order, 'system', 'zz983 cancel');

  ASSERT (SELECT status FROM public.orders WHERE id = v_order) = 'cancelled',
    '983: the order must be cancelled';

  ASSERT (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'void_restore') = 1,
    format('983: a cancellation must write exactly one void_restore movement, got %s',
           (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'void_restore'));
  ASSERT (SELECT qty FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'void_restore') = 2,
    format('983: the restore must carry the two units that came back, got %s',
           (SELECT qty FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'void_restore'));
  ASSERT NOT EXISTS (
    SELECT 1 FROM public.pos_stock_moves m
     WHERE m.product_id = v_p AND m.kind NOT IN ('sale','opening','void_restore')),
    format('983: the cancellation wrote an inferred kind: %s',
           (SELECT string_agg(DISTINCT kind, ',') FROM public.pos_stock_moves WHERE product_id = v_p));

  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 10,
    format('983: the cancellation must put the two units back once, stock is %s',
           (SELECT stock_quantity FROM public.products WHERE id = v_p));
  ASSERT (SELECT sum(qty) FROM public.pos_stock_moves WHERE product_id = v_p) = 10,
    format('983: the ledger must add up to the stock (10), got %s',
           (SELECT sum(qty) FROM public.pos_stock_moves WHERE product_id = v_p));

  -- ── a second cancellation is a no-op ─────────────────────────────────────
  PERFORM public._finalize_order_cancel(v_order, 'system', 'zz983 cancel again');
  ASSERT (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'void_restore') = 1,
    '983: a second cancellation wrote a second restore';
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 10,
    '983: a second cancellation restored the stock again';

  ASSERT (SELECT shelf_qty FROM public.products WHERE id = v_p) = 10
     AND (SELECT store_qty FROM public.products WHERE id = v_p) = 0,
    '983: shelf + store must still equal the total after the cancellation';
END $$;

ROLLBACK;
