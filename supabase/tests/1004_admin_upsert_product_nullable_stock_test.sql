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
--   - red on any branch that has the widening (1018) but not 1004: same assertions,
--     same reason. 1018 only changes the parameter's type, not its default.
--   - assertions 5 to 7 pin the second writer. 356 writes product_inventory as well
--     as products, so on master the same omission zeroes the inventory row even when
--     products.stock_quantity is left alone; those three are red on master too, for
--     the same cause, and they exist so a later body that "keeps" the NULL default
--     but re-adds an unconditional inventory write cannot pass.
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
  v_second    uuid := gen_random_uuid();
  v_stock     numeric(12,3);
  v_inv       integer;
  v_inv_n     int;
  v_ok        boolean;
BEGIN
  -- The caller has to exist in auth.users as well as public.users: the RPC writes an
  -- audit row, and audit_log.actor is a foreign key to auth.users(id) (000_baseline:488).
  -- A fixture user that exists only in public.users aborts the whole block at the first
  -- RPC call with "insert or update on table audit_log violates foreign key constraint
  -- audit_log_actor_fkey", which is what the first run of this file did.
  INSERT INTO auth.users(id, email)
  VALUES (v_owner, 'zz-test-1004-owner@example.invalid')
  ON CONFLICT (id) DO NOTHING;

  -- handle_new_user pre-creates the row as a customer; force the fixture role, and
  -- create it if the trigger did not run.
  INSERT INTO public.users(id, email, full_name, role, user_type,
                           verification_status, account_status, status)
  VALUES (v_owner, 'zz-test-1004-owner@example.invalid', 'zz-test-1004-owner',
          'owner', 'owner', 'approved', 'active', 'active')
  ON CONFLICT (id) DO UPDATE
    SET role = 'owner', user_type = 'owner', verification_status = 'approved',
        account_status = 'active', status = 'active';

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

  -- 5. the second writer, with the stock field untouched. 356 upserts
  --    product_inventory from the same argument, so on master the rename above would
  --    have written 0 there even if products had kept its value.
  PERFORM set_config('role', 'postgres', true);
  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
  VALUES (v_second, v_merchant, 'zz-1004-second', 10, true, 7);
  -- The products insert above already fired trg_auto_sync_product_inventory
  -- (000_baseline:19484), which creates the inventory row at the product's stock. This
  -- upsert states the precondition instead of inheriting it, and it has to be an
  -- upsert: a plain insert is what the first run of this file did, and it aborted with
  -- "duplicate key value violates unique constraint product_inventory_product_id_key".
  INSERT INTO public.product_inventory(product_id, merchant_id, stock_quantity, is_in_stock)
  VALUES (v_second, v_merchant, 7, true)
  ON CONFLICT (product_id) DO UPDATE
    SET stock_quantity = EXCLUDED.stock_quantity, is_in_stock = EXCLUDED.is_in_stock;

  SELECT stock_quantity INTO v_inv FROM public.product_inventory WHERE product_id = v_second;
  ASSERT v_inv = 7,
    '1004: fixture precondition failed, product_inventory starts at ' || coalesce(v_inv::text, 'no row') || ' not 7';

  PERFORM set_config('role', 'authenticated', true);
  PERFORM public.admin_upsert_product(v_second, v_merchant, 'zz-1004-second renamed');
  PERFORM set_config('role', 'postgres', true);
  SELECT stock_quantity INTO v_inv FROM public.product_inventory WHERE product_id = v_second;
  ASSERT v_inv = 7,
    '1004: a rename with the stock argument omitted wrote ' || coalesce(v_inv::text, 'no row') || ' into product_inventory, expected 7';

  -- 6. an explicit 0 still reaches the inventory row, so the guard above skips only
  --    the omitted case and not the deliberate one.
  PERFORM set_config('role', 'authenticated', true);
  PERFORM public.admin_upsert_product(v_second, v_merchant, 'zz-1004-second renamed',
                                      NULL, NULL, NULL, NULL, NULL, NULL, 0);
  PERFORM set_config('role', 'postgres', true);
  SELECT stock_quantity INTO v_inv FROM public.product_inventory WHERE product_id = v_second;
  ASSERT v_inv = 0,
    '1004: an explicit 0 left product_inventory at ' || coalesce(v_inv::text, 'no row');

  -- 7. a new product with no stock argument still gets its inventory row, at 0,
  --    because a created product's stock is 0 by definition and the row must exist
  --    for the cashier surfaces that read it.
  SELECT id INTO v_fresh FROM public.products
   WHERE merchant_id = v_merchant AND name = 'zz-1004-new';
  ASSERT v_fresh IS NOT NULL, '1004: the product created in assertion 4 is missing';
  SELECT count(*), coalesce(min(stock_quantity), -1) INTO v_inv_n, v_inv
    FROM public.product_inventory WHERE product_id = v_fresh;
  ASSERT v_inv_n = 1 AND v_inv = 0,
    '1004: a new product with no stock argument has ' || v_inv_n || ' inventory row(s) at ' || v_inv;

  -- 8. the preflight passes against the function this file replaces
  PERFORM public._admin_upsert_product_preflight_1004();

  -- 9. and it REFUSES a namesake whose tenth argument is not integer. This is the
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

  -- 10. and it refuses a second function of the same name, which is what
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
