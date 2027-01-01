-- 1243: the derived-column guard, exercised by the path that actually reaches it.
--
-- products.shelf_qty and store_qty are refused outside the bookkeeping contexts by
-- 1243's block 6a0 in products_stock_accounting, with
--   'STOCK_WRITE_REFUSED: shelf_qty and store_qty are derived from the batches and cannot be written'
-- and SQLSTATE 42501. Nothing in the tree has ever reached that block.
--
-- 986 and 967 both write shelf_qty as `authenticated` and catch insufficient_privilege
-- without reading the message, and at that point 6a0 is not what refuses them: 6a is, and
-- it refuses every authenticated write whatever the column. Both files pass with 6a0
-- deleted, and both pass with 6a deleted, because each guard alone is enough for the
-- assertion they make. Measured: the two blocks raise the same SQLSTATE with different
-- words, so only the words distinguish them.
--
-- 6a0 is the only guard that binds a non-client writer - service_role, postgres, or any
-- definer that does not set pos.stock_ctx - so the path it protects is a write by one of
-- those, and no test has ever built one. This file builds it, and asserts the message
-- rather than the state, because the state is what the other two already get wrong.
--
-- The positive controls are the other half, and they are what stops this file passing for
-- the wrong reason: the same role writing the same columns inside the bookkeeping context
-- must be allowed, and an unrelated column must be writable with no context at all. A
-- guard that refused everything would pass the first half of this file.
--
-- Rolled back. Fixtures are named zz6a0 so nothing collides.

BEGIN;

DO $$
DECLARE
  v_owner  uuid := gen_random_uuid();
  v_mer    uuid := gen_random_uuid();
  v_p      uuid := gen_random_uuid();
  v_state  text;
  v_err    text;
  v_shelf  numeric;
  v_store  numeric;
  v_name   text;
  v_msg    constant text := 'STOCK_WRITE_REFUSED: shelf_qty and store_qty are derived from the batches and cannot be written';
BEGIN
  INSERT INTO auth.users(id, email) VALUES (v_owner, v_owner::text||'@example.invalid')
    ON CONFLICT DO NOTHING;
  INSERT INTO public.users(id, email, role) VALUES (v_owner, v_owner::text||'@example.invalid', 'merchant')
    ON CONFLICT DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (v_mer, v_owner, 'zz6a0 store', 10, 0, 'active', true);
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (v_p, v_mer, 'zz6a0 rice', 20, true, 10);

  ASSERT (SELECT shelf_qty FROM public.products WHERE id = v_p) = 10
     AND (SELECT store_qty FROM public.products WHERE id = v_p) = 0,
    '1243: fixture failed, an inserted product must start with shelf_qty = stock_quantity and store_qty = 0';

  -- ── 1. a non-client writer, no bookkeeping context: refused, and it says which guard ──
  -- current_user here is the session role, not 'authenticated', so 6a does not bind it. If
  -- 6a0 is deleted this UPDATE succeeds and the two assertions below fail with the value
  -- it wrote, which is the whole point of the case.
  v_state := NULL; v_err := NULL;
  BEGIN
    UPDATE public.products SET shelf_qty = 99 WHERE id = v_p;
  EXCEPTION WHEN insufficient_privilege THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_err = MESSAGE_TEXT;
  END;
  ASSERT v_state = '42501',
    '1243: a direct write to products.shelf_qty outside the bookkeeping context must be refused, and this one was not - 6a0 did not fire';
  ASSERT v_err = v_msg,
    '1243: the refusal must be 6a0''s derived-column message, got: ' || COALESCE(v_err, 'null');

  -- store_qty is the same guard, and asserting it separately is what catches a future edit
  -- that narrows the block to one column.
  v_state := NULL; v_err := NULL;
  BEGIN
    UPDATE public.products SET store_qty = 99 WHERE id = v_p;
  EXCEPTION WHEN insufficient_privilege THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_err = MESSAGE_TEXT;
  END;
  ASSERT v_state = '42501' AND v_err = v_msg,
    '1243: a direct write to products.store_qty outside the bookkeeping context must be refused with the derived-column message, got state ' || COALESCE(v_state, 'null') || ' / ' || COALESCE(v_err, 'null');

  -- and nothing moved: a refusal that wrote the value anyway would be a worse defect than
  -- the missing guard.
  SELECT shelf_qty, store_qty INTO v_shelf, v_store FROM public.products WHERE id = v_p;
  ASSERT v_shelf = 10 AND v_store = 0,
    format('1243: the refused writes must have changed nothing, shelf_qty=%s store_qty=%s', v_shelf, v_store);

  -- ── 2. the bookkeeping contexts are allowed, which is what keeps the guard from being a wall ──
  PERFORM set_config('pos.stock_ctx', 'apply', true);
  UPDATE public.products SET shelf_qty = 7 WHERE id = v_p;
  SELECT shelf_qty INTO v_shelf FROM public.products WHERE id = v_p;
  ASSERT v_shelf = 7,
    format('1243: inside pos.stock_ctx = apply the derived columns must be writable, shelf_qty is %s', v_shelf);

  PERFORM set_config('pos.stock_ctx', 'totals', true);
  UPDATE public.products SET store_qty = 3 WHERE id = v_p;
  SELECT store_qty INTO v_store FROM public.products WHERE id = v_p;
  ASSERT v_store = 3,
    format('1243: inside pos.stock_ctx = totals the derived columns must be writable, store_qty is %s', v_store);

  -- ── 3. the guard is scoped to the derived columns, not to writes in general ──
  PERFORM set_config('pos.stock_ctx', '', true);
  UPDATE public.products SET name = 'zz6a0 rice renamed' WHERE id = v_p;
  SELECT name INTO v_name FROM public.products WHERE id = v_p;
  ASSERT v_name = 'zz6a0 rice renamed',
    format('1243: a non-derived column must stay writable with no bookkeeping context, name is %s', COALESCE(v_name, 'null'));

  -- ── 4. the client path: 6a, whose refusal nothing could tell apart either ──
  -- 6a0 covers the two derived columns; 6a covers every authenticated write whatever the
  -- column. Writing stock_quantity is therefore 6a's alone - 6a0 does not fire on it - and
  -- asserting the message is what makes a broken 6a visible instead of being absorbed by
  -- 6a0's identical SQLSTATE. Deleting 6a makes this UPDATE succeed and both assertions
  -- below fail.
  SET LOCAL ROLE authenticated;
  v_state := NULL; v_err := NULL;
  BEGIN
    UPDATE public.products SET stock_quantity = 999 WHERE id = v_p;
  EXCEPTION WHEN insufficient_privilege THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_err = MESSAGE_TEXT;
  END;
  RESET ROLE;
  ASSERT v_state = '42501',
    '1243: an authenticated direct write to products.stock_quantity must be refused, and this one was not - 6a did not fire';
  ASSERT v_err = 'STOCK_WRITE_REFUSED: stock is written through pos_stock_apply or the cashier RPCs, not by a direct table write',
    '1243: the client refusal must be 6a''s message, got: ' || COALESCE(v_err, 'null');
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 10,
    format('1243: the refused client write must have changed nothing, stock_quantity is %s',
           (SELECT stock_quantity FROM public.products WHERE id = v_p));
END
$$;

ROLLBACK;
