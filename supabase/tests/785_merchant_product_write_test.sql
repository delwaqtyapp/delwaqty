-- 785: the merchant product write path, product validation, and the
-- products access surface it must not widen.
-- Run after migration 785. Synthetic fixtures (own owner, another merchant's
-- owner, one product each); everything rolls back. Nothing is borrowed from a
-- live database, so a database with no merchants still runs every assertion.
--
-- §1-§3  merchant_upsert_product: the validated create/edit path
-- §4     the table CHECK constraints (the backstop for a raw write)
-- §5     the threshold now persists on both sides (finding 3)
-- §6     admin_upsert_product returns a reason instead of a 23514
-- §7     §S: the products access surface (556/449) is unchanged and the
--        intended read paths work for anon, customer, merchant and admin
BEGIN;
SELECT plan(32);

CREATE TEMP TABLE _t785 (owner_id uuid, other_id uuid, m1 uuid, m2 uuid, p1 uuid, p2 uuid);
GRANT SELECT ON _t785 TO anon, authenticated;

-- fixture
SELECT lives_ok($t$
DO $f$
DECLARE o uuid := gen_random_uuid(); x uuid := gen_random_uuid();
        m1 uuid := gen_random_uuid(); m2 uuid := gen_random_uuid();
        p1 uuid := gen_random_uuid(); p2 uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users(id, email) VALUES (o, o::text||'@example.invalid'),
                                           (x, x::text||'@example.invalid');
  INSERT INTO public.users(id, email, full_name, role)
    VALUES (o, o::text||'@example.invalid', 'Product Owner', 'customer'),
           (x, x::text||'@example.invalid', 'Other Owner', 'customer')
    ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (m1, o, 'Fixture Shop One', 15, 20, 'active', true),
           (m2, x, 'Fixture Shop Two', 15, 20, 'active', true);
  INSERT INTO public.products(id, merchant_id, name, price, category)
    VALUES (p1, m1, 'Fixture product', 10, 'Fixture category'),
           (p2, m2, 'Other product', 10, 'Fixture category');
  INSERT INTO _t785 VALUES (o, x, m1, m2, p1, p2);
END
$f$;
$t$, 'fixture: two merchants, one product each');

-- §1 the happy path: create returns the row (base-table RETURNING is denied
-- to authenticated, so a definer reply is the only way the app can see it)
SELECT is((
  SELECT (public.merchant_upsert_product(m1,
    jsonb_build_object('name','شاي','price',12.5,'category','مشروبات',
                       'stock_quantity',5,'barcode','785-BAR-1')) ->> 'created')
    FROM _t785 WHERE (SELECT set_config('request.jwt.claim.sub', owner_id::text, true)) IS NOT NULL
), 'true', 'create returns created=true');

SELECT is((
  SELECT (public.merchant_upsert_product(m1,
    jsonb_build_object('name','عصير','price',9,'category','مشروبات',
                       'id','aaaaaaaa-0000-0000-0000-000000000785')) ->> 'product_id')
    FROM _t785 WHERE (SELECT set_config('request.jwt.claim.sub', owner_id::text, true)) IS NOT NULL
), 'aaaaaaaa-0000-0000-0000-000000000785', 'a client-supplied id is honoured');

-- §2 validation codes
SELECT is((SELECT public.merchant_upsert_product(m1, jsonb_build_object('name','x','price',0,'category','c')) ->> 'code' FROM _t785),
  'INVALID_PRICE', 'price 0 is refused');
SELECT is((SELECT public.merchant_upsert_product(m1, jsonb_build_object('name','x','price',-5,'category','c')) ->> 'code' FROM _t785),
  'INVALID_PRICE', 'negative price is refused');
SELECT is((SELECT public.merchant_upsert_product(m1, jsonb_build_object('name','x','price',1000001,'category','c')) ->> 'code' FROM _t785),
  'PRICE_TOO_HIGH', 'an absurd price is refused');
SELECT is((SELECT public.merchant_upsert_product(m1, jsonb_build_object('name','x','price',5,'category','c','stock_quantity',-3)) ->> 'code' FROM _t785),
  'NEGATIVE_STOCK', 'negative stock is refused');
SELECT is((SELECT public.merchant_upsert_product(m1, jsonb_build_object('name','   ','price',5,'category','c')) ->> 'code' FROM _t785),
  'NAME_REQUIRED', 'a blank name is refused');
SELECT is((SELECT public.merchant_upsert_product(m1, jsonb_build_object('name','x','price',5)) ->> 'code' FROM _t785),
  'CATEGORY_REQUIRED', 'a missing category is refused');
SELECT is((SELECT public.merchant_upsert_product(m1, jsonb_build_object('name','x','price','abc','category','c')) ->> 'code' FROM _t785),
  'INVALID_NUMBER', 'a non-numeric price is a code, not a 500');
SELECT is((SELECT public.merchant_upsert_product(m1,
    jsonb_build_object('name','x','price',5,'category','c','merchant_id',(SELECT m2::text FROM _t785),'is_featured',true)) ->> 'code' FROM _t785),
  'INVALID_FIELD', 'columns the merchant does not own are refused, not ignored');
SELECT is((SELECT public.merchant_upsert_product(m1,
    jsonb_build_object('name','dup','price',5,'category','c','barcode','785-BAR-1')) ->> 'code' FROM _t785),
  'BARCODE_DUPLICATE', 'a barcode already used in this shop is refused');

-- §3 scoping
SELECT is((SELECT public.merchant_upsert_product(m2, jsonb_build_object('name','x','price',5,'category','c')) ->> 'code' FROM _t785),
  'FORBIDDEN', 'a merchant cannot write another merchant''s catalogue');
SELECT is((SELECT public.merchant_upsert_product(m1,
    jsonb_build_object('id',(SELECT p2::text FROM _t785),'name','hijack')) ->> 'code' FROM _t785),
  'NOT_FOUND', 'another merchant''s product id is not addressable');
SELECT is((SELECT (public.merchant_upsert_product(m1,
    jsonb_build_object('id',(SELECT p1::text FROM _t785),'name','Fixture product renamed')) ->> 'created') FROM _t785),
  'false', 'editing an existing product is an update');
SELECT is((SELECT price::text FROM public.products WHERE id = (SELECT p1 FROM _t785)),
  '10.00', 'an edit that omits price keeps the stored price');
SELECT is((SELECT (public.merchant_upsert_product(NULL,
    jsonb_build_object('id',(SELECT p1::text FROM _t785),'description','edited without a merchant id')) ->> 'created') FROM _t785),
  'false', 'an edit may omit the merchant id: the row already carries it');
SELECT lives_ok($t$
DO $f$
BEGIN
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM set_config('role', 'authenticated', true);
  IF (public.merchant_upsert_product((SELECT m1 FROM _t785), '{"name":"x","price":5,"category":"c"}'::jsonb) ->> 'code')
     <> 'UNAUTHENTICATED' THEN
    RAISE EXCEPTION 'an anonymous caller was not refused';
  END IF;
  EXECUTE 'reset role';
END
$f$;
$t$, 'an anonymous caller gets UNAUTHENTICATED');

-- §4 the CHECK backstop: a raw write, no RPC, still cannot publish it
SELECT throws_ok($t$
  INSERT INTO public.products(merchant_id, name, price, category)
  VALUES ((SELECT m1 FROM _t785), 'free item', 0, 'c')
$t$, '23514', NULL, 'a raw INSERT of a free product hits the products_price_positive CHECK');
SELECT throws_ok($t$
  UPDATE public.products SET price = -1 WHERE id = (SELECT p1 FROM _t785)
$t$, '23514', NULL, 'a raw UPDATE to a negative price hits the products_price_positive CHECK');
SELECT throws_ok($t$
  INSERT INTO public.products(merchant_id, name, price, category, stock_quantity)
  VALUES ((SELECT m1 FROM _t785), 'negative stock', 5, 'c', -3)
$t$, '23514', NULL, 'a raw INSERT of negative stock hits the products_stock_non_negative CHECK');

-- §5 finding 3: the threshold the caller passes persists on both sides
SELECT lives_ok($t$
DO $f$
DECLARE t _t785%ROWTYPE; v_reorder integer; v_inv integer;
BEGIN
  SELECT * INTO t FROM _t785;
  PERFORM set_config('request.jwt.claim.sub', t.owner_id::text, true);
  PERFORM set_config('role', 'authenticated', true);
  PERFORM public.set_stock_absolute(t.p1, 7, 4);
  PERFORM set_config('role', 'postgres', true);
  SELECT reorder_level INTO v_reorder FROM public.products WHERE id = t.p1;
  SELECT low_stock_threshold INTO v_inv FROM public.product_inventory WHERE product_id = t.p1;
  IF v_reorder IS DISTINCT FROM 4 OR v_inv IS DISTINCT FROM 4 THEN
    RAISE EXCEPTION 'set_stock_absolute left reorder_level=% inventory=% (both must be 4)', v_reorder, v_inv;
  END IF;
  PERFORM set_config('role', 'authenticated', true);
  PERFORM public.adjust_stock(t.p1, 1, 6);
  PERFORM set_config('role', 'postgres', true);
  SELECT reorder_level INTO v_reorder FROM public.products WHERE id = t.p1;
  SELECT low_stock_threshold INTO v_inv FROM public.product_inventory WHERE product_id = t.p1;
  IF v_reorder IS DISTINCT FROM 6 OR v_inv IS DISTINCT FROM 6 THEN
    RAISE EXCEPTION 'adjust_stock left reorder_level=% inventory=% (both must be 6)', v_reorder, v_inv;
  END IF;
  PERFORM set_config('role', 'authenticated', true);
  PERFORM public.cashier_set_reorder_level(t.m1, t.p1, 8);
  PERFORM set_config('role', 'postgres', true);
  SELECT reorder_level INTO v_reorder FROM public.products WHERE id = t.p1;
  SELECT low_stock_threshold INTO v_inv FROM public.product_inventory WHERE product_id = t.p1;
  IF v_reorder IS DISTINCT FROM 8 OR v_inv IS DISTINCT FROM 8 THEN
    RAISE EXCEPTION 'cashier_set_reorder_level left reorder_level=% inventory=% (both must be 8)', v_reorder, v_inv;
  END IF;
END
$f$;
$t$, 'the low-stock threshold persists on products and product_inventory from all three setters');

-- §6 the admin path answers with a reason, not a raw constraint error.
-- (is_admin() needs a real admin fixture, so the guard is asserted at the
-- source: the reason string has to be there for the app to receive it.)
SELECT ok(position('invalid_price' IN
                   (SELECT prosrc FROM pg_proc
                     WHERE oid = 'public.admin_upsert_product(uuid,uuid,text,text,numeric,numeric,text,text,boolean,integer)'::regprocedure)) > 0
          AND position('invalid_stock' IN
                   (SELECT prosrc FROM pg_proc
                     WHERE oid = 'public.admin_upsert_product(uuid,uuid,text,text,numeric,numeric,text,text,boolean,integer)'::regprocedure)) > 0,
  '§6: admin_upsert_product validates price and stock instead of letting 23514 escape');

-- §7 §S: the products access surface (556/449) — unchanged by 785
SELECT ok(NOT EXISTS (
  SELECT 1 FROM pg_class c CROSS JOIN LATERAL aclexplode(c.relacl) x
    JOIN pg_roles g ON g.oid = x.grantee
   WHERE c.oid = 'public.products'::regclass AND g.rolname = 'anon'
), '§S: anon holds no table privilege on products');
SELECT ok(NOT EXISTS (
  SELECT 1 FROM pg_attribute a
   WHERE a.attrelid = 'public.products'::regclass AND a.attnum > 0 AND NOT a.attisdropped
     AND (has_column_privilege('anon', a.attrelid, a.attnum, 'SELECT')
       OR has_column_privilege('anon', a.attrelid, a.attnum, 'INSERT')
       OR has_column_privilege('anon', a.attrelid, a.attnum, 'UPDATE'))
), '§S: anon holds no column privilege on products');
SELECT ok(has_column_privilege('authenticated', 'public.products', 'id', 'SELECT')
          AND NOT has_column_privilege('authenticated', 'public.products', 'name', 'SELECT')
          AND NOT has_column_privilege('authenticated', 'public.products', 'price', 'SELECT')
          AND NOT has_column_privilege('authenticated', 'public.products', 'sku', 'SELECT'),
  '§S: authenticated still reads only products.id');
SELECT lives_ok($t$
DO $f$
DECLARE t _t785%ROWTYPE;
BEGIN
  SELECT * INTO t FROM _t785;
  PERFORM set_config('request.jwt.claim.sub', t.owner_id::text, true);
  PERFORM set_config('role', 'authenticated', true);
  -- the customer/merchant read paths, both definer functions
  IF NOT EXISTS (SELECT 1 FROM public.get_my_products(t.m1) WHERE id = t.p1) THEN
    RAISE EXCEPTION 'get_my_products does not return the owner''s own product';
  END IF;
  EXECUTE 'reset role';
  -- the customer path is the view, and it must not carry the private columns
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public' AND table_name = 'products_public'
                AND column_name IN ('sku','barcode','reorder_level','stock_quantity')) THEN
    RAISE EXCEPTION 'products_public exposes a private products column';
  END IF;
END
$f$;
$t$, '§S: the owner reads through get_my_products and customers read the view without private columns');

-- §8 an edit must not silently change stock semantics, and a value that cannot
-- fit the column must answer with a code, not a cast error.
SELECT lives_ok($t$
DO $f$
DECLARE t _t785%ROWTYPE; v jsonb; v_stock integer; p uuid;
BEGIN
  SELECT * INTO t FROM _t785;
  -- a product that never runs out (NULL stock means unlimited to checkout)
  INSERT INTO public.products(id, merchant_id, name, price, category, stock_quantity)
  VALUES (gen_random_uuid(), t.m1, 'Unlimited item', 20, 'Fixture category', NULL)
  RETURNING id INTO p;
  PERFORM set_config('request.jwt.claim.sub', t.owner_id::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_upsert_product(t.m1, jsonb_build_object('id', p, 'price', 25));
  PERFORM set_config('role', 'postgres', true);
  SELECT stock_quantity INTO v_stock FROM public.products WHERE id = p;
  IF (v->>'ok')::boolean IS NOT TRUE OR v_stock IS NOT NULL THEN
    RAISE EXCEPTION 'an edit that omits stock_quantity left stock_quantity=% (reply %)', v_stock, v;
  END IF;
END
$f$;
$t$, '§8: an edit that omits stock_quantity keeps unlimited (NULL) stock instead of writing 0');

SELECT lives_ok($t$
DO $f$
DECLARE t _t785%ROWTYPE; v jsonb; v_stock integer;
BEGIN
  SELECT * INTO t FROM _t785;
  PERFORM set_config('request.jwt.claim.sub', t.owner_id::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_upsert_product(t.m1,
         jsonb_build_object('name', 'New item', 'price', 9, 'category', 'Fixture category'));
  PERFORM set_config('role', 'postgres', true);
  IF (v->>'ok')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION 'creating a product without stock failed: %', v;
  END IF;
  SELECT stock_quantity INTO v_stock FROM public.products WHERE id = (v->>'product_id')::uuid;
  IF v_stock IS DISTINCT FROM 0 THEN
    RAISE EXCEPTION 'a new product without stock_quantity started at % instead of 0', v_stock;
  END IF;
END
$f$;
$t$, '§8: a new product with no stock_quantity still starts at 0');

SELECT set_config('request.jwt.claim.sub', (SELECT owner_id::text FROM _t785), true);
SELECT set_config('role', 'authenticated', true);
SELECT is((public.merchant_upsert_product((SELECT m1 FROM _t785),
            jsonb_build_object('name','Price bomb','price',100000000,'category','c')) ->> 'code'),
  'PRICE_TOO_HIGH', '§8: a price too large for the column answers PRICE_TOO_HIGH, not a cast error');
SELECT is((public.merchant_upsert_product((SELECT m1 FROM _t785),
            jsonb_build_object('name','Stock bomb','price',10,'category','c','stock_quantity',2147483648)) ->> 'code'),
  'STOCK_TOO_HIGH', '§8: a stock count too large for the column answers STOCK_TOO_HIGH, not a cast error');
SELECT set_config('role', 'postgres', true);

SELECT lives_ok($t$
DO $f$
DECLARE t _t785%ROWTYPE; v jsonb; v_reorder integer; v_inv integer;
BEGIN
  SELECT * INTO t FROM _t785;
  PERFORM set_config('request.jwt.claim.sub', t.owner_id::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_upsert_product(t.m1, jsonb_build_object('id', t.p1, 'reorder_level', null));
  PERFORM set_config('role', 'postgres', true);
  IF (v->>'ok')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION 'clearing the threshold failed: %', v;
  END IF;
  SELECT reorder_level INTO v_reorder FROM public.products WHERE id = t.p1;
  SELECT low_stock_threshold INTO v_inv FROM public.product_inventory WHERE product_id = t.p1;
  IF v_reorder IS NOT NULL OR v_inv IS NOT NULL THEN
    RAISE EXCEPTION 'clearing the threshold left products.reorder_level=% and inventory.low_stock_threshold=% (both must be NULL)', v_reorder, v_inv;
  END IF;
END
$f$;
$t$, '§8: clearing reorder_level clears it on products and product_inventory together');

SELECT * FROM finish();
ROLLBACK;
