-- Run after 984. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
--
-- 984: cashier_sale_returnable prices an existing sale's lines without failing function
-- resolution. The body 984 installs passes the ordinality index straight to _pos_line_net, and
-- that index is bigint while the parameter is int, so before the cast the call raised
--
--   function public._pos_line_net(jsonb, numeric, bigint) does not exist
--
-- at every one of its call sites. The error happens while the line list is being built, so every
-- call on an existing sale failed and the return dialog could never open.
--
-- What this can and cannot prove: the defect is in function resolution, which happens at run
-- time, so a fixture that reaches the line query is the test. There is no wrong value to catch -
-- the uncast body raises before any value exists. The assertions below therefore check that the
-- lines come back, that they come back per line, and that their nets add up to the sale total,
-- which is the property _pos_line_net exists to guarantee.
--
-- It proves the cast only where the body under test has it: run against the body 984 installs
-- before the cast fix, the first assertion dies at the PERFORM with the resolution error above,
-- which is the failure this file is here to catch.
BEGIN;
-- Assertions must be forced on, not inherited. With plpgsql.check_asserts off every ASSERT below
-- is a no-op and this file passes while proving nothing, which is the failure this night was made
-- of. The CI psql sessions happen to leave it on; this file does not rely on that.
SET LOCAL plpgsql.check_asserts = on;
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
  INSERT INTO auth.users(id, email) VALUES (own, 'z984.owner@example.invalid');
  INSERT INTO public.merchants(id, name, owner_user_id, type, status)
    VALUES (mer, 'z984-shop', own, 'food', 'active');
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
            10.01, 0, 10.01, 'cash', 'completed', 's984', shf);

  PERFORM set_config('request.jwt.claims', json_build_object('sub', own, 'role', 'authenticated')::text, true);

  r := public.cashier_sale_returnable(mer, 's984');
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

-- THE STOCK RESTORE: a fractional return puts back nothing, and the cumulative target bounds it.
-- This block FAILS on the two-term round form: returning half of a one-unit line gives
-- round(0.5) = 1, so the shelf gains a unit that never left. With trunc(cumulative) the first half
-- restores 0 and the second half restores 1, which is exactly the unit that was taken.
-- What it cannot prove: anything about weighed goods, because products.stock_quantity is integer.
-- 1009 makes it numeric(12,3) and the rounding question goes away with it.
DO $$
DECLARE
  own uuid := gen_random_uuid();
  mer uuid := gen_random_uuid();
  shf uuid := gen_random_uuid();
  prd uuid := gen_random_uuid();
  s_sale uuid := gen_random_uuid();
  r jsonb;
  v_shelf numeric;
  v_restored numeric;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (own, 'z984.restore@example.invalid');
  INSERT INTO public.merchants(id, name, owner_user_id, type, status)
    VALUES (mer, 'z984-restore-shop', own, 'food', 'active');
  -- cashier_return_sale opens with cashier_license_gate, which raises LICENSE_REQUIRED when the
  -- merchant has no cashier_licenses row at all. The first fixture below never created one, so
  -- the first call died before reaching the code under test - the "never executed anywhere" gap,
  -- found on this file's first run. The returnable block above needs no licence because
  -- cashier_sale_returnable does not call the gate.
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, pro, status, grace_days)
    VALUES (mer, 'z984-K1', 'core_monthly', true, 'active', 3);
  INSERT INTO public.pos_shifts(id, merchant_id, opened_by, opening_float, client_op_id)
    VALUES (shf, mer, own, 100, gen_random_uuid());
  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity)
    VALUES (prd, mer, 'z984 one unit', 10, 1);
  INSERT INTO public.pos_sales(id, merchant_id, cashier_user_id, items, subtotal, discount,
                               total_amount, payment_method, status, idempotency_key, shift_id)
    VALUES (s_sale, mer, own,
            -- is_weight_based: a fractional qty on a line that is NOT weighed is refused as
            -- INVALID_QTY before any stock is touched, so the half-unit returns below need the
            -- line to be the kind that can carry a fraction.
            jsonb_build_array(jsonb_build_object('product_id', prd, 'name', 'one unit', 'qty', 1,
              'unit_price', 10, 'line_total', 10, 'stock_applied', 1, 'is_weight_based', true)),
            10, 0, 10, 'cash', 'completed', 'z984-restore', shf);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', own, 'role', 'authenticated')::text, true);

  -- half the line back: since 1423 the shelf holds the fraction, so it gains exactly
  -- the half that came back - not nothing (the integer column) and not a whole unit
  SELECT public.cashier_return_sale(mer, s_sale::text,
    jsonb_build_array(jsonb_build_object('line_index',0,'qty',0.5)), 'z984 half', gen_random_uuid()) INTO r;
  ASSERT (r->>'ok')::boolean, 'the fractional return must be accepted, got ' || coalesce(r::text,'null');
  SELECT stock_quantity INTO v_shelf FROM public.products WHERE id = prd;
  ASSERT v_shelf = 1.5,
    'half of a one-unit line must restore exactly half, so the shelf is 1.5; it moved to ' || coalesce(v_shelf::text,'null');

  -- the other half: the shelf gains exactly the one unit that was taken
  SELECT public.cashier_return_sale(mer, s_sale::text,
    jsonb_build_array(jsonb_build_object('line_index',0,'qty',0.5)), 'z984 other half', gen_random_uuid()) INTO r;
  ASSERT (r->>'ok')::boolean, 'the second fractional return must be accepted, got ' || coalesce(r::text,'null');
  SELECT stock_quantity INTO v_shelf FROM public.products WHERE id = prd;
  ASSERT v_shelf = 2, 'the two halves together must restore exactly one unit, got shelf ' || coalesce(v_shelf::text,'null');
  SELECT COALESCE(sum(stock_restored),0) INTO v_restored FROM public.pos_return_lines WHERE sale_id = s_sale;
  ASSERT v_restored = 1, 'the line records must sum to the one unit restored, got ' || coalesce(v_restored::text,'null');
END $$;

-- ─── the undo DERIVES the shelf from the live returns; it does not mirror the increment ───
-- The old form copied the undone line's stock_restored, negated. Each return records a truncated
-- cumulative difference, so what one return recorded is not what the remaining set is owed, and
-- undoing a return that happened to record 0 left the other returns' records standing while the
-- derived total for the quantity still returned had fallen. The shelf then held a unit the shop
-- did not have, and every later return read v_restored above its target and restored nothing, so
-- the error was permanent rather than transient.
-- The fixture is the smallest one that shows it: three units sold against stock_applied 1, so the
-- three single-unit returns record 0, 0 and 1, and undoing the FIRST is the case where mirroring
-- and deriving disagree.
DO $$
DECLARE
  own uuid := gen_random_uuid();
  mer uuid := gen_random_uuid();
  shf uuid := gen_random_uuid();
  prd uuid := gen_random_uuid();
  s_sale uuid := gen_random_uuid();
  r jsonb; r1 uuid;
  v_shelf numeric;
  v_net numeric;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (own, 'z984.undo@example.invalid');
  INSERT INTO public.merchants(id, name, owner_user_id, type, status)
    VALUES (mer, 'z984-undo-shop', own, 'food', 'active');
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, pro, status, grace_days)
    VALUES (mer, 'z984-U1', 'core_monthly', true, 'active', 3);
  INSERT INTO public.pos_shifts(id, merchant_id, opened_by, opening_float, client_op_id)
    VALUES (shf, mer, own, 100, gen_random_uuid());
  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity)
    VALUES (prd, mer, 'z984 three units', 1, 4);
  INSERT INTO public.pos_sales(id, merchant_id, cashier_user_id, items, subtotal, discount,
                               total_amount, payment_method, status, idempotency_key, shift_id)
    VALUES (s_sale, mer, own,
            jsonb_build_array(jsonb_build_object('product_id', prd, 'name', 'three units', 'qty', 3,
              'unit_price', 1, 'line_total', 3, 'stock_applied', 1, 'is_weight_based', true)),
            3, 0, 3, 'cash', 'completed', 'z984-undo', shf);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', own, 'role', 'authenticated')::text, true);

  -- three single-unit returns: the target for one unit is trunc(1*1/3) = 0, for two trunc(1*2/3) = 0,
  -- for three trunc(1*3/3) = 1, so the records are 0, 0, 1 and the shelf ends one unit up.
  SELECT public.cashier_return_sale(mer, s_sale::text,
    jsonb_build_array(jsonb_build_object('line_index',0,'qty',1)), 'z984 u1', gen_random_uuid()) INTO r;
  ASSERT (r->>'ok')::boolean, 'undo: the first unit must be accepted, got ' || coalesce(r::text,'null');
  r1 := (r->>'return_id')::uuid;
  SELECT public.cashier_return_sale(mer, s_sale::text,
    jsonb_build_array(jsonb_build_object('line_index',0,'qty',1)), 'z984 u2', gen_random_uuid()) INTO r;
  ASSERT (r->>'ok')::boolean, 'undo: the second unit must be accepted, got ' || coalesce(r::text,'null');
  SELECT public.cashier_return_sale(mer, s_sale::text,
    jsonb_build_array(jsonb_build_object('line_index',0,'qty',1)), 'z984 u3', gen_random_uuid()) INTO r;
  ASSERT (r->>'ok')::boolean, 'undo: the third unit must be accepted, got ' || coalesce(r::text,'null');
  SELECT stock_quantity INTO v_shelf FROM public.products WHERE id = prd;
  ASSERT v_shelf = 5, 'undo: the three units together must restore exactly one, shelf is ' || coalesce(v_shelf::text,'null');

  -- undo the FIRST return, the one that recorded 0. Two units are still returned, and the derived
  -- total for two units is 0, so the shelf must go back to where it started and the records must net
  -- to 0. Mirroring the increment writes 0 and leaves both wrong.
  SELECT public.cashier_return_undo(mer, r1, gen_random_uuid()) INTO r;
  ASSERT (r->>'ok')::boolean, 'undo: the undo must go through, got ' || coalesce(r::text,'null');
  SELECT stock_quantity INTO v_shelf FROM public.products WHERE id = prd;
  ASSERT v_shelf = 4,
    'undo: undoing the return that recorded 0 must DERIVE the shelf back to 4, not leave 5; shelf is ' || coalesce(v_shelf::text,'null');
  SELECT COALESCE(sum(stock_restored),0) INTO v_net FROM public.pos_return_lines WHERE sale_id = s_sale;
  ASSERT v_net = 0,
    'undo: the records must net to the target for two units (0), got ' || coalesce(v_net::text,'null');
  ASSERT EXISTS (SELECT 1 FROM public.pos_return_lines l JOIN public.pos_returns u ON u.id = l.return_id
                  WHERE u.undoes_return_id = r1 AND l.line_index = 0 AND l.stock_restored = -1),
    'undo: the mirror line must carry the derived difference (-1), not the negated increment (0)';

  -- and the freed unit must still be returnable: the next return reads a record below its target
  -- instead of above it, so the goods can come back.
  SELECT public.cashier_return_sale(mer, s_sale::text,
    jsonb_build_array(jsonb_build_object('line_index',0,'qty',1)), 'z984 u4', gen_random_uuid()) INTO r;
  ASSERT (r->>'ok')::boolean, 'undo: the freed unit must be returnable again, got ' || coalesce(r::text,'null');
  SELECT stock_quantity INTO v_shelf FROM public.products WHERE id = prd;
  ASSERT v_shelf = 5, 'undo: the fourth return must restore the one unit, shelf is ' || coalesce(v_shelf::text,'null');
END $$;

ROLLBACK;
