-- Run after migration 556. Self-contained; every fixture is rolled back.
-- Verifies the 556 revoke posture on merchants/products/service_providers:
--   1. anon has zero direct base-table reads (not even id), and the
--      customer surfaces (merchants_public) stay up;
--   2. authenticated keeps only the keep-list columns (merchants.id,
--      products.id) plus UPDATE; every other direct read is denied;
--      service_providers keeps nothing;
--   3. the deliveries view (security_invoker) still works for
--      authenticated through _delivery_merchant_labels, not the base table;
--   4. the re-pointed writers still work: owner updates own merchant,
--      owner writes product_lead_times through _product_merchant_id, the
--      orders guard passes the real owner and blocks a customer, and a
--      non-owner cannot write product_lead_times;
--   5. the structural re-points hold: orders_guard_sensitive reads
--      merchants only through _is_real_merchant_owner (definer), the
--      policy WITH CHECK uses _product_merchant_id, the deliveries view
--      no longer joins merchants.
-- Expected-error probes RAISE with ERRCODE 'ZZ556' when the denied action
-- unexpectedly succeeds.
BEGIN;
DO $$
DECLARE
  o uuid := gen_random_uuid();  -- merchant owner
  c uuid := gen_random_uuid();  -- customer (order placer)
  m uuid := gen_random_uuid();
  p uuid := gen_random_uuid();
  ord uuid := gen_random_uuid();
  v_def text;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (o,o::text||'@example.invalid'),(c,c::text||'@example.invalid')
    ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, status,latitude,longitude)
    VALUES (m, o, 'zz556-fixture', 'active',30.0444,31.2357);
  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (p, m, 'zz556', 10, true, 5);
  INSERT INTO public.orders(id, user_id, merchant_id, status, payment_status,
      payment_method, subtotal, total_amount)
    VALUES (ord, c, m, 'pending', 'pending', 'cash', 50, 65);

  -- ── 1. anon: nothing direct, views up ─────────────────────────────
  SET LOCAL ROLE anon;
  PERFORM set_config('request.jwt.claims', '{}', true);
  BEGIN PERFORM count(*) FROM public.merchants;
    RAISE EXCEPTION 'anon read merchants' USING ERRCODE = 'ZZ556';
  EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
  BEGIN PERFORM count(*) FROM public.products;
    RAISE EXCEPTION 'anon read products' USING ERRCODE = 'ZZ556';
  EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
  BEGIN PERFORM count(*) FROM public.service_providers;
    RAISE EXCEPTION 'anon read service_providers' USING ERRCODE = 'ZZ556';
  EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
  BEGIN PERFORM id FROM public.merchants LIMIT 1;
    RAISE EXCEPTION 'anon read merchants.id' USING ERRCODE = 'ZZ556';
  EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
  BEGIN PERFORM id FROM public.products LIMIT 1;
    RAISE EXCEPTION 'anon read products.id' USING ERRCODE = 'ZZ556';
  EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
  PERFORM count(*) FROM public.merchants_public;
  PERFORM count(*) FROM public.products_public;
  RESET ROLE;

  -- ── 2. authenticated customer: keep-list only ─────────────────────
  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', c, 'role', 'authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  PERFORM id FROM public.merchants LIMIT 1;   -- keep-list: allowed
  PERFORM id FROM public.products LIMIT 1;    -- keep-list: allowed
  BEGIN PERFORM name FROM public.merchants LIMIT 1;
    RAISE EXCEPTION 'auth read merchants.name' USING ERRCODE = 'ZZ556';
  EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
  BEGIN PERFORM email FROM public.merchants LIMIT 1;
    RAISE EXCEPTION 'auth read merchants.email' USING ERRCODE = 'ZZ556';
  EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
  BEGIN PERFORM price FROM public.products LIMIT 1;
    RAISE EXCEPTION 'auth read products.price' USING ERRCODE = 'ZZ556';
  EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
  BEGIN PERFORM id FROM public.service_providers LIMIT 1;
    RAISE EXCEPTION 'auth read service_providers.id' USING ERRCODE = 'ZZ556';
  EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
  PERFORM count(*) FROM public.merchants_public;
  PERFORM count(*) FROM public.deliveries;   -- invoker view, no merchants grant needed
  -- non-owner cannot write product_lead_times (re-pointed WITH CHECK)
  BEGIN
    INSERT INTO public.product_lead_times(product_id, merchant_id, lead_time_days)
      VALUES (p, m, 3);
    RAISE EXCEPTION 'non-owner wrote product_lead_times' USING ERRCODE = 'ZZ556';
  EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
  -- a customer cannot move an order status through the guard
  BEGIN
    UPDATE public.orders SET status = 'confirmed' WHERE id = ord;
    RAISE EXCEPTION 'customer moved order status' USING ERRCODE = 'ZZ556';
  EXCEPTION
    WHEN SQLSTATE 'ZZ556' THEN RAISE;
    WHEN OTHERS THEN
      IF SQLERRM NOT LIKE '%order RPCs%' AND SQLERRM NOT LIKE '%unsupported order status%'
      THEN RAISE; END IF;
  END;
  RESET ROLE;

  -- ── 3. owner: writers through the re-pointed paths ────────────────
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', o, 'role', 'authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  UPDATE public.merchants SET name = 'zz556-renamed' WHERE id = m;
  INSERT INTO public.product_lead_times(product_id, merchant_id, lead_time_days)
    VALUES (p, m, 3);
  UPDATE public.orders SET status = 'confirmed' WHERE id = ord;  -- guard passes the real owner
  RESET ROLE;

  -- ── 4. ACL posture (as the migration role) ────────────────────────
  ASSERT NOT has_table_privilege('anon', 'public.merchants', 'SELECT'),
    'anon holds table SELECT on merchants';
  ASSERT NOT has_column_privilege('anon', 'public.merchants', 'id', 'SELECT'),
    'anon holds merchants.id';
  ASSERT NOT has_column_privilege('authenticated', 'public.merchants', 'email', 'SELECT'),
    'authenticated holds merchants.email';
  ASSERT has_column_privilege('authenticated', 'public.merchants', 'id', 'SELECT'),
    'authenticated lost merchants.id keep-list';
  ASSERT has_column_privilege('authenticated', 'public.products', 'id', 'SELECT'),
    'authenticated lost products.id keep-list';
  ASSERT NOT has_column_privilege('authenticated', 'public.products', 'price', 'SELECT'),
    'authenticated holds products.price';
  ASSERT NOT has_column_privilege('authenticated', 'public.service_providers', 'id', 'SELECT'),
    'authenticated holds service_providers.id';
  ASSERT has_column_privilege('authenticated', 'public.merchants', 'name', 'UPDATE'),
    'authenticated lost merchants UPDATE';

  -- ── 5. structural re-points ───────────────────────────────────────
  ASSERT (SELECT prosecdef FROM pg_proc
           WHERE oid = 'public._is_real_merchant_owner(uuid)'::regprocedure),
    '_is_real_merchant_owner is not security definer';
  ASSERT (SELECT prosrc FROM pg_proc
           WHERE oid = 'public.orders_guard_sensitive()'::regprocedure)
         LIKE '%_is_real_merchant_owner%',
    'orders_guard_sensitive not re-pointed to _is_real_merchant_owner';
  ASSERT (SELECT prosrc FROM pg_proc
           WHERE oid = 'public.orders_guard_sensitive()'::regprocedure)
         NOT LIKE '%from public.merchants%',
    'orders_guard_sensitive still reads merchants directly';
  ASSERT (SELECT with_check FROM pg_policies
           WHERE schemaname = 'public' AND tablename = 'product_lead_times'
             AND policyname = 'product_lead_times_owner_write')
         LIKE '%_product_merchant_id%',
    'product_lead_times_owner_write not re-pointed to _product_merchant_id';
  v_def := pg_get_viewdef('public.deliveries'::regclass);
  ASSERT v_def LIKE '%_delivery_merchant_labels%',
    'deliveries view not re-pointed to _delivery_merchant_labels';
  ASSERT v_def NOT LIKE '% merchants %' AND v_def NOT LIKE '%public.merchants%',
    'deliveries view still joins the merchants base table';
END $$;
ROLLBACK;
