-- 1135_rollback_scope_test.sql
--
-- Run after 1135's rollback. Fixtures rolled back.
--
-- What is pinned here: the two checks 1135 put at the door of _pos_stock_apply_internal
-- survive the rollback. They are the one part of 1135 the rollback keeps, and the reason is
-- in that file's body: public.pos_stock_apply - 1131's RPC, still granted to authenticated
-- after the rollback - hands the helper p_batch_id and p_receipt_id straight from the caller,
-- and the bodies 1131 shipped look those ids up by id alone. _pos_stock_move_place selects
-- the batch by id and writes under the batch's own merchant_id, so reversing the checks lets
-- any signed-in merchant move another merchant's batch by naming it.
--
-- Against the rollback as it stood at df3d5e87, A fails: the move succeeds and the other
-- merchant's store room changes. Against the rollback in this branch it refuses with
-- BATCH_NOT_IN_SCOPE and nothing moves. B and C would pass on the broken file only by
-- accident of RLS, which is why they are read back as the owner after the call, not by the
-- caller: a refusal the caller cannot see is not a refusal.
--
-- D is the control on the checks themselves: the caller's own batch still moves, so the test
-- cannot be satisfied by a helper that refuses every batch.

BEGIN;
-- Assertions must be forced on, not inherited: with plpgsql.check_asserts off every ASSERT
-- below is a no-op and this file passes while proving nothing.
SET LOCAL plpgsql.check_asserts = on;

-- The calls happen as the merchant; the readings happen as the owner. Two blocks because the
-- role switch is what the RPC sees, and the readings must not be filtered by the same policies
-- the caller is subject to.
DO $calls$
DECLARE
  own_a uuid := gen_random_uuid();
  own_b uuid := gen_random_uuid();
  mer_a uuid := gen_random_uuid();
  mer_b uuid := gen_random_uuid();
  p_a   uuid := gen_random_uuid();
  p_b   uuid := gen_random_uuid();
  batch_a bigint;
  batch_b bigint;
  rec_b   bigint;
  v_res jsonb;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (own_a, 'zz-test-1135rb-a@example.invalid');
  INSERT INTO auth.users(id, email) VALUES (own_b, 'zz-test-1135rb-b@example.invalid');
  INSERT INTO public.users(id, email, role, account_status)
    VALUES (own_a, 'zz-test-1135rb-a@example.invalid', 'merchant', 'active')
    ON CONFLICT (id) DO UPDATE SET role = excluded.role, account_status = excluded.account_status;
  INSERT INTO public.users(id, email, role, account_status)
    VALUES (own_b, 'zz-test-1135rb-b@example.invalid', 'merchant', 'active')
    ON CONFLICT (id) DO UPDATE SET role = excluded.role, account_status = excluded.account_status;

  INSERT INTO public.merchants(id, owner_user_id, name, type, status)
    VALUES (mer_a, own_a, 'zz-test-1135rb shop A', 'restaurant', 'active');
  INSERT INTO public.merchants(id, owner_user_id, name, type, status)
    VALUES (mer_b, own_b, 'zz-test-1135rb shop B', 'restaurant', 'active');

  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity, is_available)
    VALUES (p_a, mer_a, 'zz-test-1135rb product A', 10, 0, true);
  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity, is_available)
    VALUES (p_b, mer_b, 'zz-test-1135rb product B', 10, 0, true);

  -- B's batch with five in the store room, and a receipt of B's.
  INSERT INTO public.pos_stock_batches(merchant_id, product_id, batch_no, created_by)
    VALUES (mer_b, p_b, 'B-1', own_b) RETURNING id INTO batch_b;
  INSERT INTO public.pos_stock_levels(batch_id, product_id, place, qty)
    VALUES (batch_b, p_b, 'store', 5);
  INSERT INTO public.pos_stock_receipts(merchant_id, supplier, created_by)
    VALUES (mer_b, 'zz-test-1135rb supplier', own_b) RETURNING id INTO rec_b;

  -- A's own batch, for the path that has to keep working.
  INSERT INTO public.pos_stock_batches(merchant_id, product_id, batch_no, created_by)
    VALUES (mer_a, p_a, 'A-1', own_a) RETURNING id INTO batch_a;
  INSERT INTO public.pos_stock_levels(batch_id, product_id, place, qty)
    VALUES (batch_a, p_a, 'store', 5);

  PERFORM set_config('delwaqty.rb_batch_b', batch_b::text, true);
  PERFORM set_config('delwaqty.rb_batch_a', batch_a::text, true);

  PERFORM set_config('request.jwt.claim.sub', own_a::text, true);
  PERFORM set_config('request.jwt.claims',
                     json_build_object('sub', own_a, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);

  -- A. naming another merchant's batch.
  v_res := public.pos_stock_apply(mer_a, p_a, 'move', 1, 'shelf', batch_b, 'store');
  PERFORM set_config('delwaqty.rb_a', coalesce(v_res::text, 'null'), true);

  -- C. receiving against another merchant's receipt.
  v_res := public.pos_stock_apply(mer_a, p_a, 'receive', 1, 'store', NULL, NULL,
                                  'zz-test-1135rb receive', NULL, NULL, NULL, 1, 'A-2', rec_b, NULL);
  PERFORM set_config('delwaqty.rb_c', coalesce(v_res::text, 'null'), true);

  -- D. the caller's own batch, which must still move.
  v_res := public.pos_stock_apply(mer_a, p_a, 'move', 2, 'shelf', batch_a, 'store');
  PERFORM set_config('delwaqty.rb_d', coalesce(v_res::text, 'null'), true);

  PERFORM set_config('role', 'none', true);
END;
$calls$;

DO $asserts$
DECLARE
  batch_a bigint := current_setting('delwaqty.rb_batch_a')::bigint;
  batch_b bigint := current_setting('delwaqty.rb_batch_b')::bigint;
  v_res jsonb;
  v_qty numeric;
  v_moves int;
BEGIN
  -- A. the refusal. This is the assertion the rollback at df3d5e87 fails.
  v_res := current_setting('delwaqty.rb_a')::jsonb;
  ASSERT v_res->>'ok' = 'false' AND v_res->>'code' = 'BATCH_NOT_IN_SCOPE',
    format('1135 rollback A: moving another merchant''s batch must be refused BATCH_NOT_IN_SCOPE, got %s', v_res);

  -- B. and nothing moved, read back as the owner rather than as the caller.
  SELECT qty INTO v_qty FROM public.pos_stock_levels WHERE batch_id = batch_b AND place = 'store';
  ASSERT v_qty = 5,
    format('1135 rollback B: the other merchant''s store room must still hold 5, it holds %s', v_qty);
  SELECT count(*) INTO v_moves FROM public.pos_stock_moves WHERE batch_id = batch_b;
  ASSERT v_moves = 0,
    format('1135 rollback B: no move may be recorded against the other merchant''s batch, found %s', v_moves);

  -- C. the receipt, same shape.
  v_res := current_setting('delwaqty.rb_c')::jsonb;
  ASSERT v_res->>'ok' = 'false' AND v_res->>'code' = 'RECEIPT_NOT_IN_SCOPE',
    format('1135 rollback C: receiving against another merchant''s receipt must be refused RECEIPT_NOT_IN_SCOPE, got %s', v_res);

  -- D. the control: the caller's own batch still moves, 5 -> 3 in the store room, 2 on the shelf.
  v_res := current_setting('delwaqty.rb_d')::jsonb;
  ASSERT v_res->>'ok' = 'true',
    format('1135 rollback D: moving the caller''s own batch must succeed, got %s', v_res);
  SELECT qty INTO v_qty FROM public.pos_stock_levels WHERE batch_id = batch_a AND place = 'store';
  ASSERT v_qty = 3, format('1135 rollback D: the caller''s store room must go 5 -> 3, it holds %s', v_qty);
  SELECT qty INTO v_qty FROM public.pos_stock_levels WHERE batch_id = batch_a AND place = 'shelf';
  ASSERT v_qty = 2, format('1135 rollback D: the caller''s shelf must hold 2, it holds %s', v_qty);

  -- E. the grant surface the rollback leaves behind: the RPC reachable by authenticated, the
  -- helper it calls not, and neither reachable by anon.
  ASSERT has_function_privilege('authenticated',
    'public.pos_stock_apply(uuid, uuid, text, numeric, text, bigint, text, text, text, date, date, numeric, text, bigint, uuid)',
    'execute'),
    '1135 rollback E: pos_stock_apply must stay executable by authenticated - that is the surface these checks protect';
  ASSERT NOT has_function_privilege('anon',
    'public.pos_stock_apply(uuid, uuid, text, numeric, text, bigint, text, text, text, date, date, numeric, text, bigint, uuid)',
    'execute'),
    '1135 rollback E: pos_stock_apply must not be executable by anon';
  ASSERT NOT has_function_privilege('authenticated',
    'public._pos_stock_apply_internal(uuid, uuid, text, numeric, text, bigint, text, text, text, date, date, numeric, text, bigint, uuid)',
    'execute'),
    '1135 rollback E: the helper must not be executable by authenticated';
END;
$asserts$;

ROLLBACK;
