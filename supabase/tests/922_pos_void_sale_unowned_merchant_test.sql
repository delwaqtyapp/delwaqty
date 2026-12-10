-- Run after 922. Fixtures rolled back.
-- Verifies the one thing 922 changes, which nothing else in the suite exercised:
--
--   A. a merchant whose merchants.owner_user_id IS NULL, voided by an
--      authenticated caller who is neither the sale's cashier nor the owner,
--      must raise NOT_AUTHORIZED, and must leave the sale and the stock alone.
--   B. control: the same kind of sale, voided by its own cashier, still
--      succeeds and restores stock - so the refusal in A is the owner
--      comparison and not some other gate refusing everything.
--
-- Why this file exists: before 922 the gate read
--   v_sale.cashier_user_id <> v_uid AND v_merchant.owner_user_id <> v_uid AND ...
-- and merchants.owner_user_id is nullable. For an unowned merchant the middle
-- term is NULL, the whole AND is NULL, the IF is not taken, and any
-- authenticated user could void the sale: stock restored, commission reversed.
-- 922 replaces that comparison with IS DISTINCT FROM.
--
-- The rest of the suite never reaches that branch - 442 and 690 both build
-- owned merchants (442:49, 690:48) and 404/406 build unowned ones only for
-- resolve_my_merchant - so 922's green proved the file parsed and the splice
-- applied, not that the gate refuses. This file is that proof.
--
-- Mutation: with 922 disabled so the comparison stays `<>`, case A fails.

BEGIN;

DO $$
DECLARE
  v_attacker uuid := gen_random_uuid();
  v_cashier  uuid := gen_random_uuid();
  v_mer      uuid := gen_random_uuid();
  v_prod     uuid := gen_random_uuid();
  v_sale_a   uuid := gen_random_uuid();
  v_sale_b   uuid := gen_random_uuid();
  v_err      text;
  v_res      jsonb;
  v_status   text;
  v_stock    int;
BEGIN
  PERFORM set_config('role', 'none', true);

  INSERT INTO auth.users(id, email)
    SELECT z, z::text || '@x.invalid' FROM unnest(ARRAY[v_attacker, v_cashier]) z;
  -- auth.users fires on_auth_user_created -> handle_new_user(), which writes
  -- public.users; update the row rather than inserting a second one.
  UPDATE public.users SET account_status = 'active' WHERE id IN (v_attacker, v_cashier);

  -- The point of the fixture: no owner.
  INSERT INTO public.merchants(id, owner_user_id, name, type, status)
    VALUES (v_mer, NULL, '922 unowned shop', 'restaurant', 'active');

  -- Stock already reflects the two completed sales below (10 - 2).
  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity, is_available)
    VALUES (v_prod, v_mer, '922 product', 50, 8, true);

  INSERT INTO public.pos_sales
    (id, merchant_id, cashier_user_id, items, subtotal, total_amount, payment_method, status)
  VALUES
    (v_sale_a, v_mer, v_cashier,
     jsonb_build_array(jsonb_build_object('product_id', v_prod, 'qty', 1, 'stock_applied', 1)),
     50, 50, 'cash', 'completed'),
    (v_sale_b, v_mer, v_cashier,
     jsonb_build_array(jsonb_build_object('product_id', v_prod, 'qty', 1, 'stock_applied', 1)),
     50, 50, 'cash', 'completed');

  -- ─── A. an unrelated authenticated user must not void ────────────────
  PERFORM set_config('role', 'authenticated', true);
  PERFORM set_config('request.jwt.claims', jsonb_build_object('sub', v_attacker)::text, true);
  v_err := NULL;
  BEGIN
    v_res := public.pos_void_sale(v_sale_a, '922 unowned void');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err IS NOT NULL,
    '922 A: an authenticated user who is neither the cashier nor the owner voided a sale on an unowned merchant';
  ASSERT v_err = 'NOT_AUTHORIZED',
    format('922 A: expected NOT_AUTHORIZED, got %s', v_err);

  -- The refusal must be a refusal, not a partial write.
  PERFORM set_config('role', 'none', true);
  SELECT status INTO v_status FROM public.pos_sales WHERE id = v_sale_a;
  SELECT stock_quantity INTO v_stock FROM public.products WHERE id = v_prod;
  ASSERT v_status = 'completed', format('922 A: the refused void changed the sale status to %s', v_status);
  ASSERT v_stock = 8, format('922 A: the refused void changed stock to %s', v_stock);

  -- ─── B. control: the cashier still voids ─────────────────────────────
  PERFORM set_config('role', 'authenticated', true);
  PERFORM set_config('request.jwt.claims', jsonb_build_object('sub', v_cashier)::text, true);
  v_err := NULL;
  BEGIN
    v_res := public.pos_void_sale(v_sale_b, '922 cashier void');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err IS NULL, format('922 B: the cashier could not void (%s)', v_err);
  ASSERT (v_res ->> 'ok')::boolean, '922 B: the void did not return ok';

  PERFORM set_config('role', 'none', true);
  SELECT status INTO v_status FROM public.pos_sales WHERE id = v_sale_b;
  SELECT stock_quantity INTO v_stock FROM public.products WHERE id = v_prod;
  ASSERT v_status = 'voided', format('922 B: sale status is %s, expected voided', v_status);
  ASSERT v_stock = 9, format('922 B: stock is %s, expected 9 after the void restored one unit', v_stock);
END $$;

ROLLBACK;
