-- Run after 673, 1408 and 1415. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
--
-- 1415: the THIRD door. 1408 guards the combined save and the type setter; this file guards the
-- table, so the assertions below write to public.merchants directly - the path an authenticated
-- admin's PATCH /rest/v1/merchants takes - and never call either RPC.
--   1. the trigger is on the table, BEFORE UPDATE, restricted to the column that matters
--   2. the function runs as its owner and is not executable by a client role
--   3. a direct UPDATE to shipping with a basket mid-checkout is REFUSED
--   4. the refusal is the rule's, not a permission error: it names the code
--   5. a merchant with no basket can still be moved to shipping directly
--   6. shipping -> delivery is allowed with a basket open, because it only ever makes a group valid
--   7. a no-op update on the same value is allowed
BEGIN;

SELECT plan(12);

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims', json_build_object('sub',u,'role','authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
END $f$;

CREATE TEMP TABLE t1415 AS
  SELECT gen_random_uuid() AS owner_id, gen_random_uuid() AS cust_id,
         gen_random_uuid() AS ma, gen_random_uuid() AS mb,
         gen_random_uuid() AS pa, gen_random_uuid() AS pb,
         gen_random_uuid() AS g;
GRANT SELECT ON t1415 TO PUBLIC;

INSERT INTO auth.users(id,email,raw_user_meta_data)
SELECT owner_id,'zz1415-owner@example.invalid','{"user_type":"owner"}'::jsonb FROM t1415
UNION ALL
SELECT cust_id,'zz1415-cust@example.invalid','{"user_type":"customer"}'::jsonb FROM t1415;
UPDATE public.users SET role='owner',user_type='owner',verification_status='approved'
 WHERE id=(SELECT owner_id FROM t1415);
UPDATE public.users SET role='customer',user_type='customer',verification_status='approved',
       full_name='zz1415 customer', phone='+201012345679'
 WHERE id=(SELECT cust_id FROM t1415);

INSERT INTO public.merchants(id,name,status,is_open,latitude,longitude,delivery_fee,fulfillment_type)
SELECT ma,'zz1415-store-a','active',true,0,0,15,'delivery' FROM t1415
UNION ALL SELECT mb,'zz1415-store-b','active',true,0,0,20,'delivery' FROM t1415;

INSERT INTO public.products(id,merchant_id,name,price,is_available,stock_quantity)
SELECT pa,ma,'zz1415-prod-a',10,true,100 FROM t1415;

-- 1. the trigger's shape
SELECT is(
  (SELECT count(*)::int
     FROM pg_trigger tg
     JOIN pg_class c ON c.oid = tg.tgrelid
    WHERE c.relname = 'merchants'
      AND tg.tgname = 'trg_merchants_fulfillment_change_cannot_strand'
      AND (tg.tgtype & 2) = 2          -- BEFORE
      AND (tg.tgtype & 16) = 16        -- UPDATE
      AND tg.tgattr::int2[] @> ARRAY[(SELECT attnum::int2 FROM pg_attribute
                                       WHERE attrelid = c.oid AND attname = 'fulfillment_type')]),
  1,
  'A1: the trigger exists on public.merchants, BEFORE UPDATE OF fulfillment_type');

-- 2. the function is SECURITY DEFINER and closed to clients
SELECT is(
  (SELECT p.prosecdef FROM pg_proc p
    WHERE p.oid = 'public.merchants_fulfillment_change_cannot_strand()'::regprocedure),
  true,
  'A2: the trigger function runs as its owner, which is the only way it can call a helper granted to service_role alone');
SELECT is(
  has_function_privilege('authenticated', 'public.merchants_fulfillment_change_cannot_strand()', 'EXECUTE')
  OR has_function_privilege('anon', 'public.merchants_fulfillment_change_cannot_strand()', 'EXECUTE'),
  false,
  'A3: neither anon nor authenticated can execute the trigger function directly');

-- 3. a basket mid-checkout, committed by store A, and a direct flip of store B
DO $setup$
DECLARE r jsonb;
BEGIN
  PERFORM pg_temp.as_user((SELECT owner_id FROM t1415));
  PERFORM set_config('role', 'authenticated', true);
  r := public.create_order((SELECT mb FROM t1415),
        jsonb_build_array(jsonb_build_object('product_id',(SELECT pb FROM t1415),'quantity',1)),
        'zz1415-address', 0.001, 0.001, 'cash', null, null, 'zz1415-k1', (SELECT g FROM t1415));
  ASSERT r->>'ok' = 'true', '3 setup: the basket did not open: ' || r::text;
  PERFORM set_config('role', 'postgres', true);
END
$setup$;

-- the direct PATCH path: a plain UPDATE on the table, not an RPC
SELECT throws_ok(
  $$UPDATE public.merchants SET fulfillment_type = 'shipping' WHERE id = (SELECT ma FROM t1415)$$,
  '23514',
  NULL,
  'B1: a direct UPDATE to shipping is refused while the merchant has a basket mid-checkout');

SELECT ok(
  (SELECT fulfillment_type FROM public.merchants WHERE id = (SELECT ma FROM t1415)) = 'delivery',
  'B2: the refused update left the row exactly as it was');

-- 5. a merchant with no basket can still be moved
SELECT lives_ok(
  $$UPDATE public.merchants SET fulfillment_type = 'shipping' WHERE id = (SELECT mb FROM t1415)$$,
  'B3: a merchant with no basket mid-checkout can still be moved to shipping directly');

-- 6. the direction that only makes a group valid
SELECT lives_ok(
  $$UPDATE public.merchants SET fulfillment_type = 'delivery' WHERE id = (SELECT mb FROM t1415)$$,
  'B4: shipping -> delivery is allowed, because it cannot invalidate a group');

-- 7. a no-op
SELECT lives_ok(
  $$UPDATE public.merchants SET fulfillment_type = 'delivery' WHERE id = (SELECT ma FROM t1415)$$,
  'B5: an update that leaves fulfillment_type alone is allowed');

-- C. the helper this file replaced: the boundary pair, and the payload that carries no names
SELECT ok(
  pg_get_functiondef('public._fulfillment_open_baskets(uuid)'::regprocedure)
    LIKE '%HAVING min(o.created_at) >= now() - interval ''30 minutes''%',
  'C1: the guard''s freshness test is >= now() - 30 minutes, so a group exactly thirty minutes old is a basket here');

SELECT ok(
  pg_get_functiondef('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)'::regprocedure)
    LIKE '%< now() - interval ''30 minutes''%',
  'C2: create_order still expires on `< now() - 30 minutes`, which is the predicate C1 now matches - the pair is pinned, because a test of the guard alone passes on a guard that is wrong');

SELECT ok(
  pg_get_functiondef('public._fulfillment_open_baskets(uuid)'::regprocedure) NOT LIKE '%merchant_name%',
  'C3: the helper no longer returns a store name, so neither RPC nor the trigger can disclose one');

SELECT ok(
  pg_get_functiondef('public._fulfillment_open_baskets(uuid)'::regprocedure) LIKE '%other_stores%',
  'C4: the payload carries a count of the other stores, which is what a caller can act on without learning who they are');

SELECT * FROM finish(true);

ROLLBACK;
