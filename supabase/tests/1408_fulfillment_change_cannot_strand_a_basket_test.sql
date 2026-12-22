-- Run after 673 and 1408. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
--
-- 1408: a basket that has committed cannot be invalidated by a later configuration change.
--   1. no basket started          -> the flip succeeds, and the payload says so with an empty list
--   2. a basket mid-checkout      -> the flip is REFUSED, names the basket and its stores by name,
--                                    writes no audit row, and leaves the merchant untouched
--   3. the same basket completes  -> the next store's create_order succeeds, which is what the
--                                    refusal bought
--   4. the group is older than the freshness window -> the flip succeeds, because no store can
--                                    join that group any more and nothing can be stranded
--   5. after that flip, a NEW basket refuses the shipping store at create_order with
--      MIXED_FULFILLMENT and writes no order row - the money door is where the refusal happens
--   6. the payload shape is pinned in both branches: `blocked` is present and an array, so a later
--      edit cannot drop it while the tests still pass on the code alone
BEGIN;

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

CREATE TEMP TABLE t1408 AS
  SELECT gen_random_uuid() AS owner_id, gen_random_uuid() AS cust_id,
         gen_random_uuid() AS ma, gen_random_uuid() AS mb,
         gen_random_uuid() AS pa, gen_random_uuid() AS pb,
         gen_random_uuid() AS g, gen_random_uuid() AS g2;
GRANT SELECT ON t1408 TO PUBLIC;

INSERT INTO auth.users(id,email,raw_user_meta_data)
SELECT owner_id,'zz1408-owner@example.invalid','{"user_type":"owner"}'::jsonb FROM t1408
UNION ALL
SELECT cust_id,'zz1408-cust@example.invalid','{"user_type":"customer"}'::jsonb FROM t1408;
UPDATE public.users SET role='owner',user_type='owner',verification_status='approved'
 WHERE id=(SELECT owner_id FROM t1408);
-- 788 refuses a delivery order whose customer has no reachable recipient, so the
-- customer here carries a real Egyptian mobile and a real name: the basket this file
-- is about is a delivery basket, and every create_order below is a delivery order.
-- Without these two the first create_order raises RECIPIENT_PHONE_REQUIRED and nothing
-- after it runs - which is what this suite's first execution reported.
UPDATE public.users SET role='customer',user_type='customer',verification_status='approved',
       full_name='zz1408 customer', phone='+201012345678'
 WHERE id=(SELECT cust_id FROM t1408);

INSERT INTO public.merchants(id,name,status,is_open,latitude,longitude,delivery_fee,fulfillment_type)
SELECT ma,'zz1408-store-a','active',true,0,0,15,'delivery' FROM t1408
UNION ALL SELECT mb,'zz1408-store-b','active',true,0,0,20,'delivery' FROM t1408;

INSERT INTO public.products(id,merchant_id,name,price,is_available,stock_quantity)
SELECT pa,ma,'zz1408-prod-a',10,true,100 FROM t1408
UNION ALL SELECT pb,mb,'zz1408-prod-b',10,true,100 FROM t1408;

-- the flag flip must not run under a customer JWT (guard_platform_settings_owner_fields)
DO $f$
BEGIN
  PERFORM pg_temp.no_user();
  UPDATE public.platform_settings
     SET feature_flags = coalesce(feature_flags,'{}'::jsonb) || '{"multi_store_cart": true}'::jsonb
   WHERE id = 'default';
END $f$;

-- 1. no basket started: the flip succeeds and says so
DO $t$
DECLARE t record; r jsonb;
BEGIN
  SELECT * INTO t FROM t1408;
  PERFORM pg_temp.as_user(t.owner_id);
  -- the dialog's own path: the combined save, type only
  r := public.admin_save_merchant_delivery_policy(t.ma, 'shipping', NULL, NULL, NULL, 'zz1408 no basket');
  ASSERT r->>'ok' = 'true', '1: a flip with no basket in flight was not ok: ' || r::text;
  ASSERT r ? 'blocked', '1: the success payload has no blocked key';
  ASSERT jsonb_typeof(r->'blocked') = 'array', '1: blocked is not an array on success';
  ASSERT jsonb_array_length(r->'blocked') = 0, '1: blocked is not empty on success';
  -- the four keys the dialog renders before 1408 must all still be there
  ASSERT r ? 'fulfillment_type' AND r ? 'delivery_fee' AND r ? 'min_order' AND r ? 'delivery_time_min',
    '1: the combined save lost one of the four keys the dialog renders: ' || r::text;
  ASSERT (SELECT fulfillment_type FROM public.merchants WHERE id = t.ma) = 'shipping', '1: the merchant did not flip';
  -- back to delivery, which is never blocked
  r := public.admin_save_merchant_delivery_policy(t.ma, 'delivery', NULL, NULL, NULL, 'zz1408 back');
  ASSERT r->>'ok' = 'true', '1: shipping -> delivery was refused: ' || r::text;
END $t$;

-- 2. a basket mid-checkout: the flip is refused and the merchant is untouched
DO $t$
DECLARE t record; r jsonb; v_order uuid; v_before jsonb; v_audit_before int;
BEGIN
  SELECT * INTO t FROM t1408;
  PERFORM pg_temp.as_user(t.cust_id);
  r := public.create_order(t.ma, jsonb_build_array(jsonb_build_object('product_id',t.pa,'quantity',1)),
        'zz1408-address', 0.001, 0.001, 'cash', null, null, 'zz1408-k1', t.g);
  ASSERT r->>'ok' = 'true', '2 setup: the first store did not commit: ' || r::text;
  v_order := (r->>'order_id')::uuid;
  SELECT to_jsonb(o) INTO v_before FROM public.orders o WHERE o.id = v_order;

  PERFORM pg_temp.as_user(t.owner_id);
  -- case 1 already wrote audit rows for this merchant, so the refused call is measured as a
  -- delta rather than against zero
  SELECT count(*) INTO v_audit_before FROM public.audit_log a
   WHERE a.resource_id = t.ma::text AND a.action = 'MERCHANT_FULFILLMENT_TYPE_UPDATE';
  -- the path the admin dialog takes
  r := public.admin_save_merchant_delivery_policy(t.ma, 'shipping', NULL, NULL, NULL, 'zz1408 mid basket');
  ASSERT r->>'ok' = 'false', '2: the combined save allowed the flip while a basket was open: ' || r::text;
  ASSERT r->>'code' = 'FULFILLMENT_CHANGE_BLOCKED', '2: wrong code: ' || (r->>'code');
  ASSERT jsonb_typeof(r->'blocked') = 'array', '2: blocked is not an array on refusal';
  ASSERT jsonb_array_length(r->'blocked') = 1, '2: expected exactly one blocked basket, got ' || r::text;
  ASSERT (r->'blocked'->0->>'checkout_group_id')::uuid = t.g, '2: the blocked basket is not the open group';
  -- 1415 redacted this payload: it used to name every store in the basket, which told an admin scoped to
  -- one store which other merchants shared it. The assertion is now the opposite one, plus the count that
  -- replaced the names - a pin on the disclosure, not on the absence of a field.
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(r->'blocked') b,
                            jsonb_array_elements(b->'stores') s),
    '2: the blocked payload still names stores by identity - 1415 replaced that with a count: ' || r::text;
  ASSERT (r->'blocked'->0->>'other_stores')::int = 0,
    '2: the count of other stores in the blocked basket is wrong (expected 0 for a one-store basket): ' || r::text;
  ASSERT (SELECT fulfillment_type FROM public.merchants WHERE id = t.ma) = 'delivery',
    '2: a refused flip changed the merchant';
  ASSERT (SELECT to_jsonb(o) FROM public.orders o WHERE o.id = v_order) = v_before,
    '2: the committed order was touched by the refused flip';
  ASSERT (SELECT count(*) FROM public.audit_log a
           WHERE a.resource_id = t.ma::text AND a.action = 'MERCHANT_FULFILLMENT_TYPE_UPDATE') = v_audit_before,
    '2: a refused flip wrote an audit row';

  -- 2b. the second door: the type setter refuses the same change
  r := public.admin_set_merchant_fulfillment_type(t.ma, 'shipping', 'zz1408 mid basket setter');
  ASSERT r->>'ok' = 'false' AND r->>'code' = 'FULFILLMENT_CHANGE_BLOCKED',
    '2b: the setter allowed the flip while a basket was open: ' || r::text;
  ASSERT jsonb_array_length(r->'blocked') = 1, '2b: the setter does not name the blocked basket: ' || r::text;

  -- 3. the basket can still take its second store, which is what the refusal bought
  PERFORM pg_temp.as_user(t.cust_id);
  r := public.create_order(t.mb, jsonb_build_array(jsonb_build_object('product_id',t.pb,'quantity',1)),
        'zz1408-address', 0.001, 0.001, 'cash', null, null, 'zz1408-k2', t.g);
  ASSERT r->>'ok' = 'true', '3: the second store was refused after the flip was blocked: ' || r::text;
END $t$;

-- 4. the group is past the freshness window: the flip succeeds
DO $t$
DECLARE t record; r jsonb;
BEGIN
  SELECT * INTO t FROM t1408;
  PERFORM pg_temp.no_user();
  UPDATE public.orders SET created_at = now() - interval '45 minutes'
   WHERE checkout_group_id = t.g;

  PERFORM pg_temp.as_user(t.owner_id);
  r := public.admin_save_merchant_delivery_policy(t.ma, 'shipping', NULL, NULL, NULL, 'zz1408 aged group');
  ASSERT r->>'ok' = 'true', '4: a flip was refused for a group no store can join: ' || r::text;
  ASSERT jsonb_typeof(r->'blocked') = 'array' AND jsonb_array_length(r->'blocked') = 0,
    '4: the success payload does not carry an empty array: ' || r::text;
  ASSERT (SELECT fulfillment_type FROM public.merchants WHERE id = t.ma) = 'shipping', '4: the merchant did not flip';
END $t$;

-- 5. after the flip, a new basket refuses the shipping store at create_order, writing nothing
DO $t$
DECLARE t record; r jsonb; v_rows int;
BEGIN
  SELECT * INTO t FROM t1408;
  PERFORM pg_temp.as_user(t.cust_id);
  BEGIN
    PERFORM public.create_order(t.ma, jsonb_build_array(jsonb_build_object('product_id',t.pa,'quantity',1)),
      'zz1408-address', 0.001, 0.001, 'cash', null, null, 'zz1408-k3', t.g2);
    RAISE EXCEPTION 'TEST_FAIL_5: a shipping store opened a group';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'MIXED_FULFILLMENT' THEN RAISE EXCEPTION '5: wrong refusal: %', SQLERRM; END IF;
  END;
  SELECT count(*) INTO v_rows FROM public.orders WHERE checkout_group_id = t.g2;
  ASSERT v_rows = 0, '5: the refused create_order wrote ' || v_rows || ' order row(s)';
END $t$;

-- 5b. the window this file reasons about is still the window create_order enforces.
--
-- 1408 does not call create_order and does not gate on its signature - it has three arities in
-- this tree and 788 drops one of them - but it does copy that function's 30-minute freshness
-- rule, and a copy nobody checks is a constant that drifts into a wrong answer. So the coupling
-- is asserted where it lives: whichever create_order body is installed must still refuse a
-- group older than 30 minutes. If that window changes, this goes red and 1408's constant has to
-- change with it.
DO $t$
DECLARE
  v_hit int;
BEGIN
  SELECT count(*) INTO v_hit
    FROM pg_proc p
   WHERE p.pronamespace = 'public'::regnamespace
     AND p.proname = 'create_order'
     AND position('CHECKOUT_GROUP_EXPIRED' in p.prosrc) > 0
     AND position($q$interval '30 minutes'$q$ in p.prosrc) > 0;
  ASSERT v_hit >= 1,
    '5b: no installed create_order enforces the 30-minute group window 1408 copies - the constant in this file is now a guess';
END $t$;

-- 5c. the guard's CONDITION, not just its presence.
--
-- 5b ties this file's 30-minute constant to create_order's window. This case ties the guard
-- itself to what it is supposed to say: the direction (delivery -> shipping, never the reverse)
-- and the window (30 minutes, not a widened one). Presence alone would pass a later file that
-- reinstalled these bodies with the guard call still there and its condition changed - a widened
-- window or an inverted comparison - which is the one failure the structural postcheck cannot
-- see. The suite runs after the whole chain, so it is the only place that failure can be caught.
--
-- Whitespace is normalised before matching: a reformat should not go red, only a change of
-- meaning.
DO $t$
DECLARE
  v_norm text;
BEGIN
  SELECT regexp_replace(p.prosrc, '\s+', ' ', 'g') INTO v_norm
    FROM pg_proc p
   WHERE p.oid = 'public.admin_save_merchant_delivery_policy(uuid,text,numeric,numeric,integer,text,text[])'::regprocedure;
  ASSERT position($c$p_fulfillment_type = 'shipping' AND v_old.fulfillment_type = 'delivery'$c$ in v_norm) > 0,
    '5c: the combined save no longer guards delivery -> shipping with the direction this file wrote';

  SELECT regexp_replace(p.prosrc, '\s+', ' ', 'g') INTO v_norm
    FROM pg_proc p
   WHERE p.oid = 'public.admin_set_merchant_fulfillment_type(uuid,text,text)'::regprocedure;
  ASSERT position($c$p_fulfillment_type = 'shipping' AND v_old.fulfillment_type = 'delivery'$c$ in v_norm) > 0,
    '5c: the setter no longer guards delivery -> shipping with the direction this file wrote';

  SELECT regexp_replace(p.prosrc, '\s+', ' ', 'g') INTO v_norm
    FROM pg_proc p
   WHERE p.oid = 'public._fulfillment_open_baskets(uuid)'::regprocedure;
  -- 1415 moved this boundary from > to >= so the guard's open set equals create_order's not-expired set.
  -- The window is pinned twice - here and in 1415's own C1/C2 - so both pins move together: a boundary that
  -- drifts in one place and not the other is a lie in one of the two files.
  ASSERT position($c$min(o.created_at) >= now() - interval '30 minutes'$c$ in v_norm) > 0,
    '5c: the helper no longer uses the 30-minute freshness window the guard copies from create_order, at the boundary 1415 set';
END $t$;

-- 6. the payload shape is the contract, pinned here rather than inferred from the code
DO $t$
BEGIN
  ASSERT (SELECT pg_get_function_result('public.admin_set_merchant_fulfillment_type(uuid,text,text)'::regprocedure)) = 'jsonb',
    '6: the setter no longer returns jsonb, so the blocked list has nowhere to travel';
  ASSERT position('blocked' in pg_get_functiondef('public.admin_set_merchant_fulfillment_type(uuid,text,text)'::regprocedure)) > 0,
    '6: the setter body no longer mentions blocked';
  ASSERT (SELECT pg_get_function_result('public.admin_save_merchant_delivery_policy(uuid,text,numeric,numeric,integer,text,text[])'::regprocedure)) = 'jsonb',
    '6: the combined save no longer returns jsonb';
  -- ok must exist in BOTH branches of both doors, so no caller can miss it by reading the shape
  -- it has always read
  ASSERT position($q$'ok', true$q$ in pg_get_functiondef('public.admin_save_merchant_delivery_policy(uuid,text,numeric,numeric,integer,text,text[])'::regprocedure)) > 0
     AND position($q$'ok', false$q$ in pg_get_functiondef('public.admin_save_merchant_delivery_policy(uuid,text,numeric,numeric,integer,text,text[])'::regprocedure)) > 0,
    '6: the combined save does not carry ok in both branches';
  ASSERT position($q$'ok', true$q$ in pg_get_functiondef('public.admin_set_merchant_fulfillment_type(uuid,text,text)'::regprocedure)) > 0
     AND position($q$'ok', false$q$ in pg_get_functiondef('public.admin_set_merchant_fulfillment_type(uuid,text,text)'::regprocedure)) > 0,
    '6: the setter does not carry ok in both branches';
END $t$;

SELECT pg_temp.no_user();
ROLLBACK;
