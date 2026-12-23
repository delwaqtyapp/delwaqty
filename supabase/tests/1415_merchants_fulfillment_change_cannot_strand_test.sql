-- Run after 673, 1408 and 1415. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
--
-- 1415: the THIRD door. 1408 guards the combined save and the type setter; this file guards the
-- table, so the assertions below write to public.merchants directly - the path an authenticated
-- admin's PATCH /rest/v1/merchants takes - and never call either RPC.
--   1. the trigger is on the table, BEFORE UPDATE, restricted to the column that matters
--   2. the function runs as its owner, is not executable by a client role, and takes FOR UPDATE
--   3. THE FIXTURE IS INSIDE THE WINDOW: the helper is asked for the basket immediately before the
--      refused update, so a fixture that drifts past thirty minutes reds instead of passing quietly
--   4. a direct UPDATE to shipping with a basket mid-checkout is REFUSED
--   5. the refusal is the rule's, not a permission error: it names the code
--   6. a merchant with no basket can still be moved to shipping directly
--   7. shipping -> delivery is allowed with a basket open, because it only ever makes a group valid
--   8. a no-op update on the same value is allowed
--   9. the boundary pair: the guard reads >= now() - 30 minutes and create_order still reads <
--  10. the payload carries no store identity, only a count
--  11. THE DOOR AS THE CALLER IT IS ABOUT: the same direct UPDATE refused while running as an
--      authenticated COUNTRY ADMIN, with the harness asserted first so a refusal for the wrong
--      reason reds - and C5 beside it as a cheap tripwire on the three spellings of a role test
-- Fixture assumptions, all four of them explicit: the multi_store_cart flag is on (a group is refused without
-- it), every create_order call names a product that belongs to the merchant named in the same call, the basket
-- is opened on the merchant the refusal assertions act on, and the order is inside the thirty-minute window -
-- asserted by B0 rather than assumed.
--
-- A TEST FILE THAT HAS NEVER EXECUTED IS A DRAFT. There is no pgTAP in the keeper's environment, so every
-- assertion below runs for the first time in CI, and "not run locally" is not a formality: it means nobody
-- knows whether the setup raises. v1 of this file did - it called create_order with a product row that was
-- generated but never inserted, so the setup DO block raised PRODUCT_NOT_FOUND and the file errored before a
-- single assertion ran, which is a test that has never tested anything. Underneath that, it opened the basket
-- on one merchant and asserted the refusal on the other. When a test is the only evidence that a guard works,
-- the setup is part of the guard: this fixture opens the basket on the merchant it is about to flip, gives
-- every create_order call a product that belongs to the merchant named in the same call, and asserts the
-- helper sees that basket immediately before the refused update.
BEGIN;

SELECT plan(17);

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims', json_build_object('sub',u,'role','authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
END $f$;

CREATE FUNCTION pg_temp.no_user() RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims', '', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
END $f$;

-- THE FOURTH FIXTURE ASSUMPTION, and the one that made this file raise the first time it ran:
-- create_order raises FEATURE_DISABLED for any checkout_group_id unless the multi_store_cart flag is on
-- (673, the group branch). A basket is a group by definition, so every assertion below depends on this row.
-- The flip must not run under a customer JWT - guard_platform_settings_owner_fields refuses that.
DO $flag$
BEGIN
  PERFORM pg_temp.no_user();
  UPDATE public.platform_settings
     SET feature_flags = coalesce(feature_flags,'{}'::jsonb) || '{"multi_store_cart": true}'::jsonb
   WHERE id = 'default';
END $flag$;

CREATE TEMP TABLE t1415 AS
  SELECT gen_random_uuid() AS owner_id, gen_random_uuid() AS cust_id,
         gen_random_uuid() AS ma, gen_random_uuid() AS mb, gen_random_uuid() AS mc,
         gen_random_uuid() AS pa, gen_random_uuid() AS pb, gen_random_uuid() AS pc,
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

-- ma and mb share one basket; mc is a clean store for the allowed cases
INSERT INTO public.merchants(id,name,status,is_open,latitude,longitude,delivery_fee,fulfillment_type)
SELECT ma,'zz1415-store-a','active',true,0,0,15,'delivery' FROM t1415
UNION ALL SELECT mb,'zz1415-store-b','active',true,0,0,20,'delivery' FROM t1415
UNION ALL SELECT mc,'zz1415-store-c','active',true,0,0,25,'delivery' FROM t1415;

INSERT INTO public.products(id,merchant_id,name,price,is_available,stock_quantity)
SELECT pa,ma,'zz1415-prod-a',10,true,100 FROM t1415
UNION ALL SELECT pb,mb,'zz1415-prod-b',10,true,100 FROM t1415
UNION ALL SELECT pc,mc,'zz1415-prod-c',10,true,100 FROM t1415;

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

-- 2b. the lock that makes the guard not a check-then-act. FOR NO KEY UPDATE (what a non-key UPDATE
-- takes) does NOT conflict with the FOR KEY SHARE an order insert takes; FOR UPDATE does, so the
-- trigger must take it. A definition that loses this line is a guard with a race, and only this
-- assertion would say so.
SELECT ok(
  pg_get_functiondef('public.merchants_fulfillment_change_cannot_strand()'::regprocedure)
    LIKE '%FROM public.merchants WHERE id = NEW.id FOR UPDATE%',
  'A4: the trigger takes FOR UPDATE on the merchant row before it reads the baskets, so a concurrent order insert cannot land between the read and the commit');

-- 3. a basket mid-checkout: store A and store B in one group, opened through the real door
DO $setup$
DECLARE r jsonb;
BEGIN
  PERFORM pg_temp.as_user((SELECT cust_id FROM t1415));
  PERFORM set_config('role', 'authenticated', true);
  r := public.create_order((SELECT ma FROM t1415),
        jsonb_build_array(jsonb_build_object('product_id',(SELECT pa FROM t1415),'quantity',1)),
        'zz1415-address', 0.001, 0.001, 'cash', null, null, 'zz1415-k1', (SELECT g FROM t1415));
  ASSERT r->>'ok' = 'true', '3 setup: the basket did not open for store A: ' || r::text;
  r := public.create_order((SELECT mb FROM t1415),
        jsonb_build_array(jsonb_build_object('product_id',(SELECT pb FROM t1415),'quantity',1)),
        'zz1415-address', 0.001, 0.001, 'cash', null, null, 'zz1415-k2', (SELECT g FROM t1415));
  ASSERT r->>'ok' = 'true', '3 setup: store B did not join the same group: ' || r::text;
  PERFORM set_config('role', 'postgres', true);
END
$setup$;

-- 3b. THE FIXTURE IS INSIDE THE WINDOW, asserted rather than assumed. If the order above is older
-- than thirty minutes the guard passes for the wrong reason and B1 would prove nothing; this makes
-- that red instead of quiet. The count also pins the redacted shape: one OTHER store, no names.
SELECT is(
  public._fulfillment_open_baskets((SELECT ma FROM t1415)),
  jsonb_build_array(jsonb_build_object(
    'checkout_group_id', (SELECT g FROM t1415),
    'started_at', (SELECT min(o.created_at) FROM public.orders o WHERE o.checkout_group_id = (SELECT g FROM t1415)),
    'other_stores', 1)),
  'B0: immediately before the refused update the helper sees this store''s basket, inside the window, with a count of one other store and no identity');

-- the direct PATCH path: a plain UPDATE on the table, not an RPC
SELECT throws_ok(
  $$UPDATE public.merchants SET fulfillment_type = 'shipping' WHERE id = (SELECT ma FROM t1415)$$,
  '23514',
  NULL,
  'B1: a direct UPDATE to shipping is refused while the merchant has a basket mid-checkout');

SELECT ok(
  (SELECT fulfillment_type FROM public.merchants WHERE id = (SELECT ma FROM t1415)) = 'delivery',
  'B2: the refused update left the row exactly as it was');

-- 6. a merchant with no basket can still be moved
SELECT lives_ok(
  $$UPDATE public.merchants SET fulfillment_type = 'shipping' WHERE id = (SELECT mc FROM t1415)$$,
  'B3: a merchant with no basket mid-checkout can still be moved to shipping directly');

-- 7. the direction that only makes a group valid
SELECT lives_ok(
  $$UPDATE public.merchants SET fulfillment_type = 'delivery' WHERE id = (SELECT mc FROM t1415)$$,
  'B4: shipping -> delivery is allowed, because it cannot invalidate a group');

-- 8. a no-op
SELECT lives_ok(
  $$UPDATE public.merchants SET fulfillment_type = 'delivery' WHERE id = (SELECT ma FROM t1415)$$,
  'B5: an update that leaves fulfillment_type alone is allowed');

-- 7b. THE DOOR, RUN BY THE CALLER THE DOOR IS ABOUT. B1 proves a direct UPDATE is refused, but it
-- runs as postgres, so a body that returned early for an authenticated caller would keep every
-- assertion above green and reopen the third door - the mutation is one line, and it is the one the
-- security lane named. This assertion is the behavioural counterpart: the same direct UPDATE, made
-- by an authenticated ADMIN through the table.
--
-- WHY THE FIXTURE IS SHAPED THIS WAY, since it is the reason this is not a one-liner: "merchants
-- admin update" needs admin_has_permission('MERCHANT_EDIT') AND _admin_write_scope(_merchant_region_id(id)).
-- _merchant_region_id is _point_region_id(latitude, longitude) and these merchants sit at 0,0, so the
-- region is NULL, and _admin_write_scope(NULL) returns false for everyone but the owner or a COUNTRY
-- admin. The owner is not is_admin(), so the only caller that both passes the policy and is exempted
-- by 673's guard is a country admin: an active admin with a 'descendants' assignment on a region
-- whose parent_region_id IS NULL (356:33-48). That admin is built here rather than assumed, and the
-- three harness assumptions are asserted before the door is tested, so a fixture that fails to build
-- one reds with a message naming the harness instead of passing quietly.
CREATE TEMP TABLE tadmin AS SELECT gen_random_uuid() AS admin_id;
GRANT SELECT ON tadmin TO PUBLIC;

DO $admin$
DECLARE
  v_root       uuid;
  v_admin      uuid := (SELECT admin_id FROM tadmin);
  v_supervisor uuid := gen_random_uuid();
BEGIN
  SELECT id INTO v_root FROM public.regions
   WHERE parent_region_id IS NULL ORDER BY created_at LIMIT 1;
  ASSERT v_root IS NOT NULL, 'D0: harness assumption broken - no root region, so no country admin can be built and B7 would test nothing';

  INSERT INTO auth.users(id, email, raw_user_meta_data)
  VALUES (v_admin, 'zz1415-admin@example.invalid', '{"user_type":"admin"}'::jsonb);
  UPDATE public.users SET role = 'admin', user_type = 'admin', account_status = 'active',
         verification_status = 'approved'
   WHERE id = v_admin;

  -- Two admin rows, not one: admin_management carries CHECK (admin_id <> supervisor_id) at
  -- 000_baseline.sql:173, so an admin cannot be their own supervisor, and the first version of this
  -- fixture aborted the file on that constraint before a single assertion ran. The supervisor is a
  -- second plain admin created here rather than an existing row, so the fixture depends on nothing
  -- the seed happens to contain; the two rows supervise each other, which the CHECK permits and
  -- which keeps both of them active admins without a chain that has to start somewhere.
  INSERT INTO auth.users(id, email, raw_user_meta_data)
  VALUES (v_supervisor, 'zz1415-supervisor@example.invalid', '{"user_type":"admin"}'::jsonb);
  UPDATE public.users SET role = 'admin', user_type = 'admin', account_status = 'active',
         verification_status = 'approved'
   WHERE id = v_supervisor;

  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active, created_by)
  VALUES (v_admin, v_supervisor, true, v_admin),
         (v_supervisor, v_admin, true, v_admin);
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by)
  VALUES (v_admin, v_root, 'descendants', v_admin);
  INSERT INTO public.admin_permission_grants(admin_id, permission, granted_by)
  VALUES (v_admin, 'MERCHANT_EDIT', v_admin);
END
$admin$;

-- D1-D3: the harness, asserted. If the admin is not an admin, not country-scoped, or lacks the
-- permission, the refusal below could come from the policy rather than from the guard, and the
-- assertion would pass while proving nothing - which is the failure mode this file was rebuilt for.
DO $harness$
BEGIN
  PERFORM pg_temp.as_user((SELECT admin_id FROM tadmin));
  PERFORM set_config('role', 'authenticated', true);
  ASSERT public.is_admin(), 'D1: harness assumption broken - the fixture caller is not an admin, so 673 would refuse it and B7 proves nothing about the new guard';
  ASSERT public._is_country_admin_uid(auth.uid()), 'D2: harness assumption broken - the fixture caller is not country-scoped, so _admin_write_scope refuses the row and B7 would pass for the wrong reason';
  ASSERT public.admin_has_permission('MERCHANT_EDIT'), 'D3: harness assumption broken - the fixture caller lacks MERCHANT_EDIT, so the policy refuses before the trigger runs';
END
$harness$;

-- WHY 23514 MEANS THE GUARD AND NOTHING ELSE, which is what makes a green here worth having:
--   * 1415's guard raises USING ERRCODE = '23514' (1415:167);
--   * 673's refusal is a bare `raise exception`, so it arrives as P0001, not 23514;
--   * a policy refusal raises nothing at all - RLS on UPDATE filters the row, the statement affects
--     zero rows, and throws_ok sees "no exception", which fails rather than passes;
--   * merchants_fulfillment_type_check allows 'shipping', and the only other 23514 in the tree is
--     641's product-images limit, on a different table.
-- And the country admin does reach the row: _admin_write_scope returns true for a country admin at
-- 356:72-74, before the p_region_id IS NULL refusal at :81, so the NULL region these 0,0 merchants
-- produce does not stop it.
SELECT throws_ok(
  $$UPDATE public.merchants SET fulfillment_type = 'shipping' WHERE id = (SELECT ma FROM t1415)$$,
  '23514',
  NULL,
  'B7: a direct UPDATE from an authenticated ADMIN - the caller the third door is about - is refused by the guard, not by the policy and not by 673''s admin exemption');

DO $restore$
BEGIN
  PERFORM set_config('role', 'postgres', true);
  PERFORM pg_temp.no_user();
END
$restore$;

SELECT is(
  (SELECT fulfillment_type FROM public.merchants WHERE id = (SELECT ma FROM t1415)) = 'delivery',
  true,
  'B7b: the refused admin update left the row as it was, so the refusal above was not a partial write');

-- 9. the helper this file replaced: the boundary pair, and the payload that carries no names
-- C1-C4 read the definitions through to_regprocedure and coalesce, not through a regprocedure cast.
-- A cast to a function that does not exist raises, which aborts the file and tests nothing: the first CI run of
-- this file did exactly that, on a 10-arg create_order signature that 788 dropped when it replaced the function
-- with a 12-arg one. Through to_regprocedure a missing function yields NULL, coalesce turns that into '', the
-- LIKE is false, and the result is `not ok` - an assertion that failed, which is what a test is for.
SELECT ok(
  coalesce(pg_get_functiondef(to_regprocedure('public._fulfillment_open_baskets(uuid)')), '')
    LIKE '%HAVING min(o.created_at) >= now() - interval ''30 minutes''%',
  'C1: the guard''s freshness test is >= now() - 30 minutes, so a group exactly thirty minutes old is a basket here');

SELECT ok(
  coalesce(pg_get_functiondef(to_regprocedure(
    'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)')), '')
    LIKE '%< now() - interval ''30 minutes''%',
  'C2: create_order still expires on `< now() - 30 minutes`, which is the predicate C1 now matches - the pair is pinned, because a test of the guard alone passes on a guard that is wrong. The signature is 788''s twelve arguments, read off the tree: 788 dropped the ten-argument function, so a cast naming it resolves nothing');

SELECT ok(
  coalesce(pg_get_functiondef(to_regprocedure('public._fulfillment_open_baskets(uuid)')), '')
    NOT LIKE '%merchant_name%',
  'C3: the helper no longer returns a store name, so neither RPC nor the trigger can disclose one');

SELECT ok(
  coalesce(pg_get_functiondef(to_regprocedure('public._fulfillment_open_baskets(uuid)')), '')
    LIKE '%other_stores%',
  'C4: the payload carries a count of the other stores, which is what a caller can act on without learning who they are');

-- C5. THE DOOR IS NOT ROLE-CONDITIONED, and this assertion exists because B1 cannot say so: B1 runs
-- as postgres, so a body that returned early for an authenticated caller would keep every assertion
-- above green and reopen the third door. The mutation this must catch is exactly
-- `IF current_user = 'authenticated' THEN RETURN NEW; END IF;` added to the trigger body.
--
-- WHAT THIS IS, AND WHAT IT IS NOT. This paragraph used to end by saying the behavioural half "is
-- not in this file yet", and that sentence is stale rather than wrong: it was written before B7
-- landed (25e7afb70, then 994020256) and was never updated when it did. The behavioural counterpart
-- is B7 above - the same direct UPDATE, run as an authenticated COUNTRY ADMIN with MERCHANT_EDIT -
-- and D1-D3 assert that harness first, so B7 cannot pass because the caller was the wrong caller.
--
-- C5 is the text half, and it refuses all three literal spellings, one NOT LIKE each below:
-- current_user, session_user and current_setting('role').
--
-- WHAT NEITHER HALF CATCHES, stated so the next reader knows what this pair is worth. A role test
-- that names no literal and exempts a caller B7 does not run as. B7 runs as an authenticated country
-- admin, so a body whose early return is `IF <some helper>() THEN RETURN NEW` and which exempts
-- service_role passes B7 and passes C5, because no literal spelling appears. A service_role arm was
-- not added here: it would be the first execution of a SET ROLE path nobody has run, and a raise
-- there aborts the file before any assertion runs, which is the failure this file's own header
-- records from v1. The gap is named rather than closed by an assertion that has never executed.
SELECT ok(
  coalesce(pg_get_functiondef(to_regprocedure('public.merchants_fulfillment_change_cannot_strand()')), '')
    NOT LIKE '%current_user%'
  AND coalesce(pg_get_functiondef(to_regprocedure('public.merchants_fulfillment_change_cannot_strand()')), '')
    NOT LIKE '%session_user%'
  AND coalesce(pg_get_functiondef(to_regprocedure('public.merchants_fulfillment_change_cannot_strand()')), '')
    NOT LIKE '%current_setting%',
  'C5: the trigger body carries no role test at all, so no caller is exempt from the guard - the one mutation that would keep B1 green while reopening the door');

SELECT * FROM finish(true);

ROLLBACK;
