-- Run after 984 and 985. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
--
-- 999: a line whose refundable amount rounds to zero still has goods to give back. Proves:
--   A. a partial return of a line whose share rounds to zero is refused as ZERO_VALUE_LINE, carrying
--      the line, its name and its refundable quantity, and writes nothing at all;
--   B. the whole remaining line is the selection that does pay: 0.01 over three units gives back
--      0.01 in one visit instead of nothing, and the third unit is not stranded;
--   C. a line with no money at all is refused until the caller marks it zero_value, and then it
--      consumes the quantity, puts the goods back and moves no money;
--   D. zero_value on a line that has money is refused as ZERO_VALUE_NOT_ZERO and writes nothing;
--   E. a money-zero return blocks a void, because the void would restore the goods a second time,
--      and once the return is undone the void goes through;
--   F. undo of a money-zero return writes a zero-money undo row and takes the goods back off the
--      shelf;
--   G. replay of a money-zero return is a duplicate and still says zero_value;
--   H. one call can carry a money line and a zero line, and the money is exactly the money line;
--   I. half a unit does not put a whole one back: the restore is the line's cumulative target,
--      truncated, so a 1-unit line returned in two halves restores 0 and then 1;
--   J. a restore whose products UPDATE found no row is made up on the next return instead of being
--      lost, because what is already restored is read from stock_restored rather than recalculated.
BEGIN;
-- Assertions must be forced on, not inherited: with plpgsql.check_asserts off every ASSERT below is
-- a no-op and this file passes while proving nothing. 984's and 985's files set it; this one relied
-- on the server default, which is the same blind-green pattern from the other side.
SET LOCAL plpgsql.check_asserts = on;
DO $$
DECLARE
  own uuid := gen_random_uuid();
  oth uuid := gen_random_uuid();
  mer uuid := gen_random_uuid();
  shf uuid := gen_random_uuid();
  p_penny uuid := gen_random_uuid();
  p_free  uuid := gen_random_uuid();
  p_ten   uuid := gen_random_uuid();
  s_penny uuid := gen_random_uuid();   -- one line: 0.01 over 3 units
  s_free  uuid := gen_random_uuid();   -- line 0 free (2 units), line 1 5.00
  s_mixed uuid := gen_random_uuid();   -- line 0 free (1 unit), line 1 10.00
  p_w     uuid := gen_random_uuid();   -- weighed, on the shelf at 100
  s_w     uuid := gen_random_uuid();   -- one weighed line: 1 unit at 10.00
  p_gap   uuid := gen_random_uuid();   -- stock_quantity NULL, so a restore finds no row
  s_gap   uuid := gen_random_uuid();   -- four units at 10.00
  r jsonb; r2 jsonb;
  v_ret int; v_moves int; v_stock numeric; v_total numeric; v_cash numeric;
  v_id uuid; v_num bigint; v_err text; v_restored numeric;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (own, 'z999.owner@example.invalid'), (oth, 'z999.other@example.invalid');
  INSERT INTO public.merchants(id, name, owner_user_id, type, status) VALUES (mer, 'z999-shop', own, 'food', 'active');
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, pro, status, grace_days)
    VALUES (mer, '999-K1', 'core_monthly', true, 'active', 3);
  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity, is_available) VALUES
    (p_penny, mer, 'penny', 0.003333, 100, true),
    (p_free,  mer, 'free',  0,        100, true),
    (p_ten,   mer, 'ten',   10,       100, true);
  INSERT INTO public.pos_shifts(id, merchant_id, opened_by, opening_float, client_op_id)
    VALUES (shf, mer, own, 100, gen_random_uuid());
  -- s_free carries a settled commission, so a zero-value return that touched the commission would
  -- leave a flag behind. It must not: it moves no money, so there is nothing to settle.
  INSERT INTO public.platform_commissions(member_id, reference_type, reference_id, gross_amount,
                                          commission_rate, commission_amount, net_amount, currency, status)
    VALUES (own, 'pos_sale', s_free, 5, 3.0, 0.15, 4.85, 'EGP', 'settled');

  PERFORM set_config('request.jwt.claims', json_build_object('sub', own, 'role', 'authenticated')::text, true);

  -- s_penny: 3 units, 0.01 in total, so each unit's share of the money is a third of a piastre
  INSERT INTO public.pos_sales(id, merchant_id, cashier_user_id, items, subtotal, discount, total_amount,
                               payment_method, status, idempotency_key, shift_id)
    VALUES (s_penny, mer, own,
            jsonb_build_array(jsonb_build_object('product_id', p_penny, 'name', 'penny', 'qty', 3,
              'unit_price', 0.003333, 'line_total', 0.01, 'stock_applied', 3)),
            0.01, 0, 0.01, 'cash', 'completed', 's999-penny', shf);
  -- s_free: a free line (2 units) next to a 5.00 line
  INSERT INTO public.pos_sales(id, merchant_id, cashier_user_id, items, subtotal, discount, total_amount,
                               payment_method, status, idempotency_key, shift_id)
    VALUES (s_free, mer, own,
            jsonb_build_array(
              jsonb_build_object('product_id', p_free, 'name', 'free', 'qty', 2, 'unit_price', 0,
                'line_total', 0, 'stock_applied', 2),
              jsonb_build_object('product_id', p_ten, 'name', 'ten', 'qty', 1, 'unit_price', 5,
                'line_total', 5, 'stock_applied', 1)),
            5, 0, 5, 'cash', 'completed', 's999-free', shf);
  -- s_mixed: a free line (1 unit) next to a 10.00 line
  INSERT INTO public.pos_sales(id, merchant_id, cashier_user_id, items, subtotal, discount, total_amount,
                               payment_method, status, idempotency_key, shift_id)
    VALUES (s_mixed, mer, own,
            jsonb_build_array(
              jsonb_build_object('product_id', p_free, 'name', 'free', 'qty', 1, 'unit_price', 0,
                'line_total', 0, 'stock_applied', 1),
              jsonb_build_object('product_id', p_ten, 'name', 'ten', 'qty', 1, 'unit_price', 10,
                'line_total', 10, 'stock_applied', 1)),
            10, 0, 10, 'cash', 'completed', 's999-mixed', shf);

  -- ============ A. the stranded unit is named, and nothing is written ============
  r := public.cashier_return_sale(mer, 's999-penny', '[{"line_index":0,"qty":1}]'::jsonb, 'x', gen_random_uuid());
  ASSERT r->>'ok' = 'false', 'A: a unit with no money must be refused, got ' || r::text;
  ASSERT r->>'code' = 'ZERO_VALUE_LINE', 'A: the refusal must be named ZERO_VALUE_LINE, got ' || r::text;
  ASSERT (r->>'line_index')::int = 0, 'A: the refusal must carry the line, got ' || r::text;
  ASSERT (r->>'refundable_qty')::numeric = 3, 'A: the refusal must carry the refundable qty (3), got ' || r::text;
  ASSERT r->>'name' = 'penny', 'A: the refusal must carry the line name, got ' || r::text;
  ASSERT (r->>'net_total')::numeric = 0.01, 'A: the refusal must carry the line net, got ' || r::text;
  SELECT count(*) INTO v_ret FROM public.pos_returns WHERE sale_id = s_penny;
  ASSERT v_ret = 0, 'A: a refusal must write no return row, wrote ' || v_ret;
  SELECT count(*) INTO v_moves FROM public.pos_stock_moves WHERE sale_id = s_penny;
  ASSERT v_moves = 0, 'A: a refusal must write no stock move, wrote ' || v_moves;
  SELECT stock_quantity INTO v_stock FROM public.products WHERE id = p_penny;
  ASSERT v_stock = 100, 'A: a refusal must not touch the shelf, it is ' || v_stock;

  -- ============ B. the whole remaining line pays what is left on it ============
  r := public.cashier_return_sale(mer, 's999-penny', '[{"line_index":0,"qty":3}]'::jsonb, 'full', gen_random_uuid());
  ASSERT r->>'ok' = 'true', 'B: the whole line must go through, got ' || r::text;
  ASSERT (r->>'total_refund')::numeric = 0.01, 'B: the whole line must give back 0.01, got ' || r->>'total_refund';
  ASSERT (r->>'refund_cash')::numeric = 0.01, 'B: the 0.01 must leave the drawer, got ' || r->>'refund_cash';
  ASSERT r->>'zero_value' = 'false', 'B: a paid return is not a zero-value return, got ' || r->text;
  SELECT stock_quantity INTO v_stock FROM public.products WHERE id = p_penny;
  ASSERT v_stock = 103, 'B: the three units must be back on the shelf, stock is ' || v_stock;

  -- ============ C. a line with no money: refused, then explicit, then recorded ============
  r := public.cashier_return_sale(mer, 's999-free', '[{"line_index":0,"qty":2}]'::jsonb, 'x', gen_random_uuid());
  ASSERT r->>'code' = 'ZERO_VALUE_LINE', 'C: a free line must be named, got ' || r::text;
  ASSERT (r->>'refundable_qty')::numeric = 2, 'C: the whole 2 units are refundable, got ' || r::text;
  r := public.cashier_return_sale(mer, 's999-free', '[{"line_index":0,"qty":2,"zero_value":true}]'::jsonb,
                                  'free goods back', gen_random_uuid());
  ASSERT r->>'ok' = 'true', 'C: an explicit zero-value return must go through, got ' || r::text;
  ASSERT (r->>'total_refund')::numeric = 0, 'C: it must move no money, got ' || r->>'total_refund';
  ASSERT (r->>'refund_cash')::numeric = 0 AND (r->>'refund_debt')::numeric = 0 AND (r->>'refund_other')::numeric = 0,
    'C: no money of any kind, got ' || r::text;
  ASSERT r->>'zero_value' = 'true', 'C: the answer must say it was a zero-value return, got ' || r->text;
  v_id := (r->>'return_id')::uuid; v_num := (r->>'number')::bigint;
  SELECT total_refund INTO v_total FROM public.pos_returns WHERE id = v_id;
  ASSERT v_total = 0, 'C: the stored return must total 0, it is ' || v_total;
  ASSERT EXISTS (SELECT 1 FROM public.pos_return_lines WHERE return_id = v_id AND line_index = 0
                  AND qty = 2 AND amount = 0 AND stock_restored = 2),
    'C: the line must be stored as 2 units, no money, 2 restored';
  ASSERT EXISTS (SELECT 1 FROM public.pos_stock_moves WHERE sale_id = s_free AND kind = 'return' AND qty = 2),
    'C: the stock move must be written';
  SELECT stock_quantity INTO v_stock FROM public.products WHERE id = p_free;
  ASSERT v_stock = 102, 'C: the two free units must be on the shelf, stock is ' || v_stock;
  ASSERT NOT EXISTS (SELECT 1 FROM public.pos_return_flags WHERE return_id = v_id),
    'C: a zero-value return moves no commission, so it must raise no commission flag even on a settled sale';

  -- ============ D. zero_value on a line that has money is refused ============
  r := public.cashier_return_sale(mer, s_free::text, '[{"line_index":1,"qty":1,"zero_value":true}]'::jsonb,
                                  'x', gen_random_uuid());
  ASSERT r->>'code' = 'ZERO_VALUE_NOT_ZERO', 'D: a line with money cannot be paid out as nothing, got ' || r::text;
  ASSERT (r->>'amount')::numeric = 5, 'D: the refusal must show the money it would have paid, got ' || r::text;
  SELECT count(*) INTO v_ret FROM public.pos_returns WHERE sale_id = s_free;
  ASSERT v_ret = 1, 'D: the refusal must write nothing, the sale has ' || v_ret || ' returns';

  -- ============ E. a money-zero return blocks a void, until it is undone ============
  BEGIN
    UPDATE public.pos_sales SET status = 'voided' WHERE id = s_free;
    RAISE EXCEPTION 'E: a sale with a money-zero return must not be voidable';
  EXCEPTION WHEN OTHERS THEN
    v_err := SQLERRM;
    ASSERT v_err LIKE '%SALE_HAS_RETURNS%', 'E: expected SALE_HAS_RETURNS, got ' || v_err;
  END;
  ASSERT (SELECT status FROM public.pos_sales WHERE id = s_free) = 'completed',
    'E: the sale must still be completed';

  -- ============ F. undo takes the goods back off the shelf ============
  r := public.cashier_return_undo(mer, v_id, gen_random_uuid());
  ASSERT r->>'ok' = 'true', 'F: the undo must go through, got ' || r::text;
  ASSERT (r->>'total_refund')::numeric = 0, 'F: the undo of a zero return moves no money, got ' || r->>'total_refund';
  ASSERT EXISTS (SELECT 1 FROM public.pos_returns WHERE undoes_return_id = v_id AND kind = 'return_undo'
                  AND total_refund = 0),
    'F: the undo row must exist and total 0';
  ASSERT EXISTS (SELECT 1 FROM public.pos_return_lines l JOIN public.pos_returns u ON u.id = l.return_id
                  WHERE u.undoes_return_id = v_id AND l.line_index = 0 AND l.qty = -2 AND l.stock_restored = -2),
    'F: the undo must mirror the line with negative qty and restore';
  SELECT stock_quantity INTO v_stock FROM public.products WHERE id = p_free;
  ASSERT v_stock = 100, 'F: the undo must take the two units back out, stock is ' || v_stock;
  r2 := public.cashier_return_undo(mer, v_id, gen_random_uuid());
  ASSERT r2->>'code' = 'ALREADY_UNDONE', 'F: a second undo must be refused, got ' || r2::text;

  -- ============ G. replay is a duplicate and still says zero_value ============
  r := public.cashier_return_sale(mer, s_free::text, '[{"line_index":0,"qty":2,"zero_value":true}]'::jsonb,
                                  'free goods back', (SELECT client_op_id FROM public.pos_returns WHERE id = v_id));
  ASSERT r->>'ok' = 'true' AND r->>'duplicate' = 'true', 'G: the replay must be a duplicate, got ' || r::text;
  ASSERT (r->>'number')::bigint = v_num, 'G: the replay must return the stored number, got ' || r::text;
  ASSERT r->>'zero_value' = 'true', 'G: the replay must still say zero_value, got ' || r->text;
  SELECT count(*) INTO v_ret FROM public.pos_returns WHERE sale_id = s_free;
  ASSERT v_ret = 2, 'G: the replay must write no third row, the sale has ' || v_ret;

  -- ============ H. a money line and a zero line in one call ============
  r := public.cashier_return_sale(mer, 's999-mixed',
                                  '[{"line_index":0,"qty":1,"zero_value":true},{"line_index":1,"qty":1}]'::jsonb,
                                  'mixed', gen_random_uuid());
  ASSERT r->>'ok' = 'true', 'H: the mixed return must go through, got ' || r::text;
  ASSERT (r->>'total_refund')::numeric = 10, 'H: the money must be exactly the money line, got ' || r->>'total_refund';
  ASSERT (r->>'refund_cash')::numeric = 10, 'H: all of it from the drawer, got ' || r->>'refund_cash';
  ASSERT r->>'zero_value' = 'true', 'H: the answer must say a zero line was carried, got ' || r->text;
  ASSERT (SELECT count(*) FROM public.pos_return_lines WHERE return_id = (r->>'return_id')::uuid) = 2,
    'H: both lines must be stored';
  ASSERT EXISTS (SELECT 1 FROM public.pos_return_lines WHERE return_id = (r->>'return_id')::uuid
                  AND line_index = 0 AND amount = 0 AND stock_restored = 1),
    'H: the free line must be stored with no money and its unit restored';
  SELECT stock_quantity INTO v_stock FROM public.products WHERE id = p_free;
  ASSERT v_stock = 101, 'H: the free unit must be back, stock is ' || v_stock;

  -- ============ E2. an undone return stops blocking the void ============
  r := public.cashier_return_undo(mer, (SELECT l.return_id FROM public.pos_return_lines l
                                          JOIN public.pos_returns p ON p.id = l.return_id
                                         WHERE p.sale_id = s_penny LIMIT 1), gen_random_uuid());
  ASSERT r->>'ok' = 'true', 'E2: the undo of the paid return must go through, got ' || r::text;
  UPDATE public.pos_sales SET status = 'voided', voided_at = now() WHERE id = s_penny;
  ASSERT (SELECT status FROM public.pos_sales WHERE id = s_penny) = 'voided',
    'E2: a sale whose only return has been undone must be voidable';
  -- ============ I. half a unit puts exactly half a unit back ============
  -- The transient overstatement this file exists to close: a 1-unit line, half returned. Rounding
  -- would restore a whole unit here and the shelf would claim goods the shop does not have until the
  -- other half comes back. The target is the proportional share (0.5), and since 1423 the column
  -- holds it as itself.
  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity, is_available)
    VALUES (p_w, mer, 'weighed', 10, 100, true);
  INSERT INTO public.pos_sales(id, merchant_id, cashier_user_id, items, subtotal, discount, total_amount,
                               payment_method, status, idempotency_key, shift_id)
    VALUES (s_w, mer, own,
            jsonb_build_array(jsonb_build_object('product_id', p_w, 'name', 'weighed', 'qty', 1,
              'unit_price', 10, 'line_total', 10, 'stock_applied', 1, 'is_weight_based', true)),
            10, 0, 10, 'cash', 'completed', 's999-w', shf);
  r := public.cashier_return_sale(mer, 's999-w', '[{"line_index":0,"qty":0.5}]'::jsonb, 'half', gen_random_uuid());
  ASSERT r->>'ok' = 'true', 'I: half a unit must be returnable, got ' || r::text;
  ASSERT (r->>'total_refund')::numeric = 5, 'I: half of a 10.00 line is 5.00, got ' || r->>'total_refund';
  SELECT stock_quantity INTO v_stock FROM public.products WHERE id = p_w;
  ASSERT v_stock = 100.5, 'I: half a unit must put exactly half back, stock is ' || v_stock;
  SELECT stock_restored INTO v_restored FROM public.pos_return_lines
   WHERE return_id = (r->>'return_id')::uuid AND line_index = 0;
  ASSERT v_restored = 0.5, 'I: the line must record the half restored, it recorded ' || v_restored;
  ASSERT EXISTS (SELECT 1 FROM public.pos_stock_moves WHERE sale_id = s_w AND kind = 'return'),
    'I: a fractional restore must write its stock move';
  r := public.cashier_return_sale(mer, 's999-w', '[{"line_index":0,"qty":0.5}]'::jsonb, 'other half', gen_random_uuid());
  ASSERT r->>'ok' = 'true', 'I: the other half must be returnable, got ' || r::text;
  SELECT stock_quantity INTO v_stock FROM public.products WHERE id = p_w;
  ASSERT v_stock = 101, 'I: the unit must be back once the line is fully returned, stock is ' || v_stock;
  SELECT stock_restored INTO v_restored FROM public.pos_return_lines
   WHERE return_id = (r->>'return_id')::uuid AND line_index = 0;
  ASSERT v_restored = 0.5, 'I: the completing return must restore the other half, it restored ' || v_restored;

  -- ============ J. a restore that found no row is made up on the next return ============
  -- The reconciliation: stock_restored stays 0 when the products UPDATE finds no row, and recalculating
  -- the previous visit's share would keep subtracting a restore that never happened, leaving the shelf
  -- short forever. Reading the column means the shortfall lands on the shelf with the next return.
  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity, is_available)
    VALUES (p_gap, mer, 'gap', 10, NULL, true);
  INSERT INTO public.pos_sales(id, merchant_id, cashier_user_id, items, subtotal, discount, total_amount,
                               payment_method, status, idempotency_key, shift_id)
    VALUES (s_gap, mer, own,
            jsonb_build_array(jsonb_build_object('product_id', p_gap, 'name', 'gap', 'qty', 4,
              'unit_price', 10, 'line_total', 40, 'stock_applied', 4)),
            40, 0, 40, 'cash', 'completed', 's999-gap', shf);
  r := public.cashier_return_sale(mer, 's999-gap', '[{"line_index":0,"qty":1}]'::jsonb, 'one', gen_random_uuid());
  ASSERT r->>'ok' = 'true', 'J: the return must go through, got ' || r::text;
  SELECT stock_restored INTO v_restored FROM public.pos_return_lines
   WHERE return_id = (r->>'return_id')::uuid AND line_index = 0;
  ASSERT v_restored = 0, 'J: a restore that found no product row must record 0, it recorded ' || v_restored;
  UPDATE public.products SET stock_quantity = 100 WHERE id = p_gap;
  r := public.cashier_return_sale(mer, 's999-gap', '[{"line_index":0,"qty":1}]'::jsonb, 'two', gen_random_uuid());
  ASSERT r->>'ok' = 'true', 'J: the second return must go through, got ' || r::text;
  SELECT stock_quantity INTO v_stock FROM public.products WHERE id = p_gap;
  ASSERT v_stock = 102, 'J: two of four units returned must leave the shelf at 102, catching up the missed one, it is ' || v_stock;
  SELECT stock_restored INTO v_restored FROM public.pos_return_lines
   WHERE return_id = (r->>'return_id')::uuid AND line_index = 0;
  ASSERT v_restored = 2, 'J: the second return must restore the cumulative target (2), it restored ' || v_restored;
END $$;
ROLLBACK;
