-- Run after 1001. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
--
-- 1001: a stock update that matched nothing says so, when it should have matched. Proves:
--   A. when the restore's UPDATE matches no row while the product exists, is in this merchant and is
--      tracked, the return is refused as RETURN_STOCK_NOT_MOVED, names the product, and writes
--      nothing at all - no return, no line, stock untouched;
--   B. the same return, once the UPDATE can match again, succeeds and moves the stock: the raise is
--      not a permanent refusal, and it is the row count that decides, not the presence of the product;
--   C. an untracked product (stock_quantity IS NULL) still returns: the goods are recorded, the
--      money is recorded, stock_restored is 0 and no stock moves. This is the case the wrong fix
--      would have broken, and it is why the check is a lookup at zero rather than a bare raise;
--   D. the undo path has the same tripwire: an undo whose stock UPDATE matches nothing while the
--      product is tracked and here is refused as RETURN_STOCK_NOT_MOVED and leaves the return in
--      place, instead of reporting an undo that put nothing back.
--
-- The trigger in this file is how a test makes an UPDATE match nothing on a row that exists, without
-- changing the row: a BEFORE UPDATE trigger returning NULL skips the row, so ROW_COUNT is 0 while
-- the WHERE would have matched. That is the same shape as the real-world causes (a row-level policy
-- blocking the update silently, a trigger swallowing it), and it is the only way to reach the branch
-- from a test at all - which is itself the point: through the WHERE clause alone the branch is
-- unreachable, and that is why the old code could report success for years.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
DO $$
DECLARE
  own uuid := gen_random_uuid();
  mer uuid := gen_random_uuid();
  shf uuid := gen_random_uuid();
  p_track uuid := gen_random_uuid();   -- tracked, 100 on the shelf
  p_gap   uuid := gen_random_uuid();   -- stock_quantity NULL, so a restore finds no row
  s_track uuid := gen_random_uuid();   -- one line, 1 unit at 10.00
  s_gap   uuid := gen_random_uuid();   -- one line, 2 units at 10.00
  r jsonb;
  v_id uuid;
  v_err text;
  v_stock int;
  v_restored numeric;
  v_returns int;
  v_caught boolean;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (own, 'z1001.owner@example.invalid');
  INSERT INTO public.merchants(id, name, owner_user_id, type, status) VALUES (mer, 'z1001-shop', own, 'food', 'active');
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, pro, status, grace_days)
    VALUES (mer, '1001-K1', 'core_monthly', true, 'active', 3);
  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity, is_available) VALUES
    (p_track, mer, 'tracked', 10, 100, true),
    (p_gap,   mer, 'untracked', 10, NULL, true);
  INSERT INTO public.pos_shifts(id, merchant_id, opened_by, opening_float, client_op_id)
    VALUES (shf, mer, own, 100, gen_random_uuid());
  INSERT INTO public.pos_sales(id, merchant_id, cashier_user_id, items, subtotal, discount, total_amount,
                               payment_method, status, idempotency_key, shift_id)
    VALUES (s_track, mer, own,
            jsonb_build_array(jsonb_build_object('product_id', p_track, 'name', 'tracked', 'qty', 1,
              'unit_price', 10, 'line_total', 10, 'stock_applied', 1)),
            10, 0, 10, 'cash', 'completed', 's1001-track', shf),
           (s_gap, mer, own,
            jsonb_build_array(jsonb_build_object('product_id', p_gap, 'name', 'untracked', 'qty', 2,
              'unit_price', 10, 'line_total', 20, 'stock_applied', 0)),
            20, 0, 20, 'cash', 'completed', 's1001-gap', shf);

  PERFORM set_config('request.jwt.claims', json_build_object('sub', own, 'role', 'authenticated')::text, true);

  -- The skip switch. A trigger returning NULL skips the row, so the UPDATE matches nothing while the
  -- product exists, belongs to this merchant and is tracked.
  EXECUTE 'CREATE FUNCTION public._t1001_skip_stock() RETURNS trigger LANGUAGE plpgsql AS $f$ '
       || 'BEGIN IF coalesce(current_setting(''t1001.skip'', true), '''') = NEW.id::text THEN RETURN NULL; END IF; RETURN NEW; END $f$';
  EXECUTE 'CREATE TRIGGER t1001_skip_stock BEFORE UPDATE ON public.products FOR EACH ROW EXECUTE FUNCTION public._t1001_skip_stock()';

  -- A. tracked, here, and the update matches nothing: refused, and nothing written.
  PERFORM set_config('t1001.skip', p_track::text, true);
  v_caught := false;
  BEGIN
    r := public.cashier_return_sale(mer, s_track::text, '[{"line_index":0,"qty":1}]'::jsonb, 'a', gen_random_uuid());
  EXCEPTION WHEN raise_exception THEN
    v_err := SQLERRM;
    v_caught := true;
  END;
  ASSERT v_caught,
    '1001 A: the return must be refused when the stock update matches nothing, it returned '
      || coalesce(r::text, '<no exception>');
  ASSERT position('RETURN_STOCK_NOT_MOVED' IN v_err) > 0,
    '1001 A: expected RETURN_STOCK_NOT_MOVED, got ' || v_err;
  ASSERT position(p_track::text IN v_err) > 0,
    '1001 A: the refusal must name the product, got ' || v_err;
  SELECT count(*) INTO v_returns FROM public.pos_returns WHERE sale_id = s_track;
  ASSERT v_returns = 0, '1001 A: the refused return must write nothing, found ' || v_returns || ' return row(s)';
  SELECT stock_quantity INTO v_stock FROM public.products WHERE id = p_track;
  ASSERT v_stock = 100, '1001 A: stock must not move on a refusal, found ' || v_stock;
  -- A stock move written outside the subtransaction would leave the shelf right and the ledger
  -- wrong, so the refusal is checked against pos_stock_moves too, not just against products.
  ASSERT (SELECT count(*) FROM public.pos_stock_moves WHERE sale_id = s_track) = 0,
    '1001 A: the refused return must write no stock move';

  -- B. the same return with the update able to match: it goes through and moves the stock.
  PERFORM set_config('t1001.skip', '', true);
  r := public.cashier_return_sale(mer, s_track::text, '[{"line_index":0,"qty":1}]'::jsonb, 'b', gen_random_uuid());
  SELECT stock_quantity INTO v_stock FROM public.products WHERE id = p_track;
  ASSERT v_stock = 101, '1001 B: the return must move the stock, found ' || v_stock;
  SELECT l.stock_restored INTO v_restored FROM public.pos_return_lines l
   WHERE l.return_id = (SELECT id FROM public.pos_returns WHERE sale_id = s_track ORDER BY created_at DESC LIMIT 1)
     AND l.line_index = 0;
  ASSERT v_restored = 1, '1001 B: the line must record 1 unit restored, found ' || coalesce(v_restored::text, 'null');

  -- C. untracked product: no raise, goods and money recorded, stock_restored 0, nothing moves.
  r := public.cashier_return_sale(mer, s_gap::text, '[{"line_index":0,"qty":2}]'::jsonb, 'c', gen_random_uuid());
  ASSERT (r->>'ok')::boolean IS TRUE, '1001 C: the untracked return must be accepted, got ' || r::text;
  SELECT l.stock_restored INTO v_restored FROM public.pos_return_lines l
   WHERE l.return_id = (SELECT id FROM public.pos_returns WHERE sale_id = s_gap ORDER BY created_at DESC LIMIT 1)
     AND l.line_index = 0;
  ASSERT v_restored = 0, '1001 C: an untracked product must record 0 restored, found ' || coalesce(v_restored::text, 'null');
  SELECT stock_quantity INTO v_stock FROM public.products WHERE id = p_gap;
  ASSERT v_stock IS NULL, '1001 C: an untracked product must stay untracked, found ' || coalesce(v_stock::text, 'null');

  -- D. the undo path, same tripwire: refused, and the return is left in place.
  SELECT id INTO v_id FROM public.pos_returns WHERE sale_id = s_track ORDER BY created_at DESC LIMIT 1;
  PERFORM set_config('t1001.skip', p_track::text, true);
  v_caught := false;
  BEGIN
    r := public.cashier_return_undo(mer, v_id, gen_random_uuid());
  EXCEPTION WHEN raise_exception THEN
    v_err := SQLERRM;
    v_caught := true;
  END;
  ASSERT v_caught,
    '1001 D: the undo must be refused when its stock update matches nothing, it returned '
      || coalesce(r::text, '<no exception>');
  ASSERT position('RETURN_STOCK_NOT_MOVED' IN v_err) > 0,
    '1001 D: expected RETURN_STOCK_NOT_MOVED, got ' || v_err;
  ASSERT (SELECT count(*) FROM public.pos_returns WHERE id = v_id) = 1,
    '1001 D: the refused undo must leave the return in place';
  SELECT stock_quantity INTO v_stock FROM public.products WHERE id = p_track;
  ASSERT v_stock = 101, '1001 D: the refused undo must not move stock, found ' || v_stock;
  ASSERT (SELECT count(*) FROM public.pos_stock_moves WHERE sale_id = s_track AND kind = 'return_undo') = 0,
    '1001 D: the refused undo must write no return_undo stock move';

  -- and with the update able to match, the undo goes through and takes the unit back off.
  PERFORM set_config('t1001.skip', '', true);
  r := public.cashier_return_undo(mer, v_id, gen_random_uuid());
  SELECT stock_quantity INTO v_stock FROM public.products WHERE id = p_track;
  ASSERT v_stock = 100, '1001 D: the undo must move the stock back, found ' || v_stock;

  RAISE NOTICE '1001 test: A-D ok';
END
$$;
ROLLBACK;
