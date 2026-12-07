-- Run after 1123. Fixtures rolled back.
--
-- 1123: pos_create_sale answers a replay before it re-checks whether the shop may sell. A till that
-- commits a sale and then loses the acknowledgement retries with the same idempotency key, and before
-- 1123 that retry met the 690 suspension check first, so a recorded sale and a sale that never
-- happened were refused identically with MERCHANT_SUSPENDED.
--
-- Verifies:
--   A. a sale commits and its shelf moves;
--   B. after the shop is suspended, the replay of the same key returns the sale that was recorded,
--      marked idempotent, and does not move the shelf again;
--   C. a FRESH sale at the same suspended shop is still refused with MERCHANT_SUSPENDED, so the
--      reorder did not become a way to sell at a suspended shop;
--   D. once the shop is active again a fresh sale goes through, so the moved checks do not block
--      ordinary trading;
--   E. the replay created no second sale: one row for the replayed key, and only the two committed
--      sales for the shop.
--
-- On the body 1000 installs this file fails at B: the replay raises MERCHANT_SUSPENDED instead of
-- returning the sale. That is the point of the file. C is the assertion that stops the wrong fix:
-- deleting the suspension check instead of moving it makes B pass and C fail.
--
-- Fixture shape follows 691 and 1000 (auth user + public.users + merchant + product + commission rule
-- + active cashier license), because the license gate is on the same path and has to be satisfied for
-- a sale to reach the replay at all.

BEGIN;
-- Assertions must be forced on, not inherited: with plpgsql.check_asserts off every ASSERT below is
-- a no-op and this file passes while proving nothing.
SET LOCAL plpgsql.check_asserts = on;

DO $$
DECLARE
  own uuid := gen_random_uuid();
  mer uuid := gen_random_uuid();
  prod uuid := gen_random_uuid();
  v_res jsonb;
  v_sale uuid;
  v_replay uuid;
  v_shelf int;
  v_rows int;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (own, 'zz-test-1123-owner@example.invalid');
  INSERT INTO public.users(id,email,role,account_status)
    VALUES (own, 'zz-test-1123-owner@example.invalid', 'merchant', 'active')
  ON CONFLICT (id) DO UPDATE SET role = excluded.role,
                                 account_status = excluded.account_status;
  INSERT INTO public.merchants(id, owner_user_id, name, type, status)
    VALUES (mer, own, 'zz-test-1123 shop', 'restaurant', 'active');
  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity, is_available)
    VALUES (prod, mer, 'zz-test-1123 item', 10, 10, true);
  INSERT INTO public.commission_rules(entity_type, entity_key, rate, is_active, effective_from)
    VALUES ('account', own::text, 3.0, true, CURRENT_DATE);
  -- 945's license gate: _cashier_entitlement_ok must be true or the sale refuses
  -- CASHIER_LICENSE_REQUIRED before it reaches the replay lookup.
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, status, expires_at)
    VALUES (mer, 'zz-test-1123-lic-' || left(mer::text, 8), 'trial', 'active', now() + interval '30 days');

  PERFORM set_config('request.jwt.claim.sub', own::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',own,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);

  -- A. the sale this file replays later
  SELECT public.pos_create_sale(mer, jsonb_build_array(jsonb_build_object('product_id', prod, 'qty', 1)),
         0, 'cash', NULL, NULL, 'zz-test-1123-key-1') INTO v_res;
  ASSERT (v_res->>'ok')::boolean IS TRUE,
    format('1123 A: the first sale was not created: %s', coalesce(v_res::text, 'null'));
  v_sale := (v_res->>'sale_id')::uuid;

  PERFORM set_config('role','none',true);
  SELECT stock_quantity INTO v_shelf FROM public.products WHERE id = prod;
  ASSERT v_shelf = 9,
    format('1123 A: the sale must take 1 off a shelf of 10, got %s', coalesce(v_shelf::text,'null'));

  -- B. the shop is suspended between the commit and the retry. Written as the database owner on
  -- purpose: the point of the case is the shop's state, not how it got there, and 673's guard would
  -- refuse a client write here.
  UPDATE public.merchants SET status = 'suspended' WHERE id = mer;
  PERFORM set_config('role','authenticated',true);

  BEGIN
    SELECT public.pos_create_sale(mer, jsonb_build_array(jsonb_build_object('product_id', prod, 'qty', 1)),
           0, 'cash', NULL, NULL, 'zz-test-1123-key-1') INTO v_res;
  EXCEPTION WHEN OTHERS THEN
    RAISE EXCEPTION '1123 B: the replay of a committed sale was refused after the shop was suspended (%): the till cannot tell this from a sale that never happened', SQLERRM;
  END;
  ASSERT (v_res->>'idempotent')::boolean IS TRUE,
    format('1123 B: the replay did not answer as a replay: %s', coalesce(v_res::text,'null'));
  v_replay := (v_res->>'sale_id')::uuid;
  ASSERT v_replay = v_sale,
    format('1123 B: the replay returned %s, not the recorded sale %s', v_replay, v_sale);

  PERFORM set_config('role','none',true);
  SELECT stock_quantity INTO v_shelf FROM public.products WHERE id = prod;
  ASSERT v_shelf = 9,
    format('1123 B: the replay moved the shelf to %s; a replay must not price or decrement anything', coalesce(v_shelf::text,'null'));
  PERFORM set_config('role','authenticated',true);

  -- C. the half that stops the wrong fix: a sale that is NOT already recorded is still refused.
  BEGIN
    SELECT public.pos_create_sale(mer, jsonb_build_array(jsonb_build_object('product_id', prod, 'qty', 1)),
           0, 'cash', NULL, NULL, 'zz-test-1123-key-2') INTO v_res;
    RAISE EXCEPTION 'ZZ1123 C: a fresh sale at a suspended shop was accepted';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'MERCHANT_SUSPENDED' THEN
      RAISE EXCEPTION '1123 C: wrong refusal for a fresh sale at a suspended shop: % (%)', SQLERRM, SQLSTATE;
    END IF;
  END;

  -- D. the moved checks still let a shop that may sell, sell.
  PERFORM set_config('role','none',true);
  UPDATE public.merchants SET status = 'active' WHERE id = mer;
  PERFORM set_config('role','authenticated',true);
  SELECT public.pos_create_sale(mer, jsonb_build_array(jsonb_build_object('product_id', prod, 'qty', 1)),
         0, 'cash', NULL, NULL, 'zz-test-1123-key-3') INTO v_res;
  ASSERT (v_res->>'ok')::boolean IS TRUE AND (v_res->>'idempotent')::boolean IS NOT TRUE,
    format('1123 D: a fresh sale at an active shop was not created: %s', coalesce(v_res::text, 'null'));

  -- E. one row for the replayed key, and only the two committed sales.
  PERFORM set_config('role','none',true);
  SELECT count(*) INTO v_rows FROM public.pos_sales WHERE merchant_id = mer AND idempotency_key = 'zz-test-1123-key-1';
  ASSERT v_rows = 1,
    format('1123 E: the replayed key has %s rows; a replay must not insert', v_rows);
  SELECT count(*) INTO v_rows FROM public.pos_sales WHERE merchant_id = mer;
  ASSERT v_rows = 2,
    format('1123 E: the shop has %s sales, expected the two that committed', v_rows);
  SELECT stock_quantity INTO v_shelf FROM public.products WHERE id = prod;
  ASSERT v_shelf = 8,
    format('1123 E: the shelf must be 8 after two real sales of 1 and one replay, got %s', coalesce(v_shelf::text,'null'));
  PERFORM set_config('role','none',true);
END $$;

ROLLBACK;
