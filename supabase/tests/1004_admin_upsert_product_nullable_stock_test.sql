-- 1004 regression: admin_upsert_product with the stock argument omitted
--
-- The bug this pins: the parameter defaulted to 0 and the UPDATE wrote
-- COALESCE(p_stock_quantity, 0), so an admin who renamed a product without
-- touching the stock field rewrote its stock to 0. On a product whose stock was
-- NULL that was worse than a wipe: NULL means not tracked, and 986's trigger
-- turns a 0 written over NULL into an opening batch, so the rename silently
-- started tracking the product at zero.
--
-- WHEN THIS IS RED AND WHEN IT IS GREEN
--   - red on master: the RPC defaults the parameter to 0, so assertions 1 and 3
--     fail with stock 0 where 5 and NULL are expected.
--   - red on a branch with 989 and the widening but not 1004: same assertions,
--     same reason. 989 only removes the product_inventory write; the widening
--     (1018) only changes the type.
--   - green only once 1004_admin_upsert_product_nullable_stock.sql has applied,
--     because that is the file that changes the default and the UPDATE.
-- It is not a test that was always broken. It describes a live defect and goes
-- green the moment the fix lands.
--
-- Transactional: every write rolls back.
--
-- Fixture note: the caller is a role='owner' user, which is_admin() accepts and
-- which _admin_write_scope() lets through without a region assignment (356:69).
-- That keeps the test independent of the seeded qa accounts.

BEGIN;

DO $$
DECLARE
  v_owner     uuid := gen_random_uuid();
  v_merchant  uuid := gen_random_uuid();
  v_tracked   uuid := gen_random_uuid();
  v_untracked uuid := gen_random_uuid();
  v_fresh     uuid;
  v_stock     numeric(12,3);
  v_ok        boolean;
BEGIN
  INSERT INTO public.users(id, email, full_name, role, user_type,
                           verification_status, account_status, status)
  VALUES (v_owner, 'zz-test-1004-owner@example.invalid', 'zz-test-1004-owner',
          'owner', 'owner', 'approved', 'active', 'active');

  INSERT INTO public.merchants(id, owner_user_id, name, status)
  VALUES (v_merchant, v_owner, 'zz-test-1004', 'active');

  -- a tracked product, stock 5
  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
  VALUES (v_tracked, v_merchant, 'zz-1004-tracked', 10, true, 5);

  -- an untracked product: stock NULL
  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
  VALUES (v_untracked, v_merchant, 'zz-1004-untracked', 10, true, NULL);

  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  PERFORM set_config('role', 'authenticated', true);

  -- 1. a rename that omits the stock argument leaves tracked stock alone
  PERFORM public.admin_upsert_product(v_tracked, v_merchant, 'zz-1004-tracked renamed');
  PERFORM set_config('role', 'postgres', true);
  SELECT stock_quantity INTO v_stock FROM public.products WHERE id = v_tracked;
  ASSERT v_stock = 5,
    '1004: a rename with the stock argument omitted changed tracked stock to ' || coalesce(v_stock::text, 'NULL');

  -- 2. an explicit 0 still means zero
  PERFORM set_config('role', 'authenticated', true);
  PERFORM public.admin_upsert_product(v_tracked, v_merchant, 'zz-1004-tracked renamed',
                                      NULL, NULL, NULL, NULL, NULL, NULL, 0);
  PERFORM set_config('role', 'postgres', true);
  SELECT stock_quantity INTO v_stock FROM public.products WHERE id = v_tracked;
  ASSERT v_stock = 0,
    '1004: an explicit 0 did not set stock to 0, it is ' || coalesce(v_stock::text, 'NULL');

  -- 3. an untracked product stays untracked through a rename
  PERFORM set_config('role', 'authenticated', true);
  PERFORM public.admin_upsert_product(v_untracked, v_merchant, 'zz-1004-untracked renamed');
  PERFORM set_config('role', 'postgres', true);
  SELECT stock_quantity INTO v_stock FROM public.products WHERE id = v_untracked;
  ASSERT v_stock IS NULL,
    '1004: a rename started tracking an untracked product at ' || coalesce(v_stock::text, 'NULL');

  -- 4. a NEW product with the argument omitted starts at 0, not NULL: the INSERT
  --    branch keeps COALESCE(p_stock_quantity, 0) on purpose, and this pins it so
  --    nobody later "fixes" it into leaving NULL.
  PERFORM set_config('role', 'authenticated', true);
  v_ok := (public.admin_upsert_product(NULL, v_merchant, 'zz-1004-new') ->> 'success')::boolean;
  ASSERT v_ok, '1004: creating a product with no stock argument did not succeed';
  PERFORM set_config('role', 'postgres', true);
  SELECT stock_quantity INTO v_stock
    FROM public.products WHERE merchant_id = v_merchant AND name = 'zz-1004-new';
  ASSERT v_stock = 0,
    '1004: a new product with no stock argument should be 0, it is ' || coalesce(v_stock::text, 'NULL');

  -- 5. the preflight passes against the function this file replaces
  PERFORM public._admin_upsert_product_preflight_1004();

  -- 6. and it REFUSES a namesake whose tenth argument is not integer. This is the
  --    case the earlier string-based check could not tell apart from the passing
  --    one: it raised in both, so nothing distinguished "widened" from "not
  --    widened" and a preflight that always failed looked like a preflight.
  --    The real function is renamed aside so exactly one namesake remains.
  ALTER FUNCTION public.admin_upsert_product(uuid, uuid, text, text, numeric,
    numeric, text, text, boolean, integer)
    RENAME TO admin_upsert_product_1004_real;

  CREATE FUNCTION public.admin_upsert_product(p_id uuid, p_merchant_id uuid,
    p_name text, p_description text DEFAULT NULL::text, p_price numeric DEFAULT 0,
    p_compare_at_price numeric DEFAULT NULL::numeric, p_category text DEFAULT NULL::text,
    p_image_url text DEFAULT NULL::text, p_is_available boolean DEFAULT true,
    p_stock_quantity numeric DEFAULT NULL)
  RETURNS jsonb LANGUAGE sql AS $stub$ SELECT '{}'::jsonb $stub$;

  BEGIN
    PERFORM public._admin_upsert_product_preflight_1004();
    ASSERT false,
      '1004: the preflight accepted a numeric p_stock_quantity, so it cannot tell a widened function from the one this file replaces';
  EXCEPTION WHEN raise_exception THEN
    ASSERT SQLERRM LIKE '1004: expected the integer p_stock_quantity%',
      '1004: the preflight refused for the wrong reason: ' || SQLERRM;
  END;

  -- 7. and it refuses a second function of the same name, which is what
  --    CREATE OR REPLACE leaves behind when it is handed a new parameter type.
  CREATE FUNCTION public.admin_upsert_product(p_id uuid, p_merchant_id uuid,
    p_name text, p_description text DEFAULT NULL::text, p_price numeric DEFAULT 0,
    p_compare_at_price numeric DEFAULT NULL::numeric, p_category text DEFAULT NULL::text,
    p_image_url text DEFAULT NULL::text, p_is_available boolean DEFAULT true,
    p_stock_quantity text DEFAULT NULL)
  RETURNS jsonb LANGUAGE sql AS $stub2$ SELECT '{}'::jsonb $stub2$;

  BEGIN
    PERFORM public._admin_upsert_product_preflight_1004();
    ASSERT false, '1004: the preflight accepted two admin_upsert_product overloads';
  EXCEPTION WHEN raise_exception THEN
    ASSERT SQLERRM LIKE '1004: expected exactly one%',
      '1004: the overload guard refused for the wrong reason: ' || SQLERRM;
  END;
END $$;

ROLLBACK;
