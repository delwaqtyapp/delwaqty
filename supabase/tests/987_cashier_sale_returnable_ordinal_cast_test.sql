-- Run after 984 and 987. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
--
-- 987: cashier_sale_returnable prices an existing sale's lines without failing function
-- resolution. Before 987 the call raised
--
--   function public._pos_line_net(jsonb, numeric, bigint) does not exist
--
-- because the ordinality index is bigint and _pos_line_net's third parameter is int. The error
-- happens while the line list is being built, so every call on an existing sale failed and the
-- return dialog could never open.
--
-- What this can and cannot prove: the defect is in function resolution, which happens at run
-- time, so a fixture that reaches the line query is the test. There is no wrong value to catch -
-- the old body raises before any value exists. The assertions below therefore check that the
-- lines come back, that they come back per line, and that their nets add up to the sale total,
-- which is the property _pos_line_net exists to guarantee.
BEGIN;
DO $$
DECLARE
  own uuid := gen_random_uuid();
  mer uuid := gen_random_uuid();
  shf uuid := gen_random_uuid();
  s_sale uuid := gen_random_uuid();
  r jsonb;
  v_lines int;
  v_sum numeric;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (own, 'z987.owner@example.invalid');
  INSERT INTO public.merchants(id, name, owner_user_id, type, status)
    VALUES (mer, 'z987-shop', own, 'food', 'active');
  INSERT INTO public.pos_shifts(id, merchant_id, opened_by, opening_float, client_op_id)
    VALUES (shf, mer, own, 100, gen_random_uuid());

  -- Two lines worth 0.01 and 10.00 against a 10.01 sale: one cheap line, one ordinary line, so a
  -- per-line net that ignored the line would show up in the sum.
  INSERT INTO public.pos_sales(id, merchant_id, cashier_user_id, items, subtotal, discount,
                               total_amount, payment_method, status, idempotency_key, shift_id)
    VALUES (s_sale, mer, own,
            jsonb_build_array(
              jsonb_build_object('product_id', gen_random_uuid(), 'name', 'penny', 'qty', 3,
                                 'unit_price', 0.01, 'line_total', 0.01, 'stock_applied', 3),
              jsonb_build_object('product_id', gen_random_uuid(), 'name', 'ten', 'qty', 2,
                                 'unit_price', 5, 'line_total', 10, 'stock_applied', 2)),
            10.01, 0, 10.01, 'cash', 'completed', 's987', shf);

  PERFORM set_config('request.jwt.claims', json_build_object('sub', own, 'role', 'authenticated')::text, true);

  r := public.cashier_sale_returnable(mer, 's987');
  ASSERT r->>'ok' = 'true', 'the lookup must succeed on an existing sale, got ' || r::text;
  ASSERT (r->>'sale_id')::uuid = s_sale, 'the lookup must name the sale it found, got ' || r::text;

  v_lines := jsonb_array_length(r->'lines');
  ASSERT v_lines = 2, 'the lookup must return one entry per line, got ' || v_lines;

  ASSERT (r->'lines'->0->>'line_index')::int = 0, 'the first line must be index 0, got ' || r->'lines'->0->>'line_index';
  ASSERT (r->'lines'->1->>'line_index')::int = 1, 'the second line must be index 1, got ' || r->'lines'->1->>'line_index';

  -- net_total is the whole reason the function calls _pos_line_net, so it must be there and it
  -- must be per line rather than the sale total on both rows.
  ASSERT (r->'lines'->0->>'net_total')::numeric < (r->'lines'->1->>'net_total')::numeric,
    'the two lines must not carry the same net, got ' || r->'lines'::text;

  SELECT sum((l->>'net_total')::numeric) INTO v_sum FROM jsonb_array_elements(r->'lines') l;
  ASSERT v_sum = 10.01, 'the line nets must add up to the sale total (10.01), got ' || v_sum;

  ASSERT (r->'lines'->0->>'refundable_qty')::numeric = 3
     AND (r->'lines'->1->>'refundable_qty')::numeric = 2,
    'nothing has been returned, so every unit must still be refundable, got ' || r->'lines'::text;
  ASSERT (r->>'returned_total')::numeric = 0, 'nothing has been returned, got ' || r->>'returned_total';
  ASSERT jsonb_array_length(r->'returns') = 0, 'the sale has no return history yet, got ' || r->'returns'::text;
END $$;
ROLLBACK;
