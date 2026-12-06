-- Synthetic fixture suite; all data rolls back.
BEGIN;
SELECT plan(1);
SELECT lives_ok($test$
DO $fixture$
DECLARE
 c uuid:=gen_random_uuid(); mo uuid:=gen_random_uuid(); mo2 uuid:=gen_random_uuid();
 du uuid:=gen_random_uuid(); du2 uuid:=gen_random_uuid();
 m1 uuid:=gen_random_uuid(); dr uuid:=gen_random_uuid(); dr2 uuid:=gen_random_uuid();
 o1 uuid:=gen_random_uuid(); o2 uuid:=gen_random_uuid(); o3 uuid:=gen_random_uuid();
 orphan uuid:=gen_random_uuid();
 v jsonb;
BEGIN
 INSERT INTO auth.users(id,email) SELECT z,z::text||'@example.invalid' FROM unnest(ARRAY[c,mo,mo2,du,du2]) z;
 INSERT INTO public.users(id,email,full_name,role) SELECT z,z::text||'@example.invalid','Shop fixture','customer' FROM unnest(ARRAY[c,mo,mo2,du,du2]) z ON CONFLICT(id) DO NOTHING;
 INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open,latitude,longitude)
 VALUES (m1, mo, 'Shop Fixture One', 15, 20, 'active', true,30.0444,31.2357);
 INSERT INTO public.drivers(id,user_id,full_name,is_active,is_verified,verification_status)
 VALUES (dr,du,'Shop driver',true,true,'verified'),(dr2,du2,'Other driver',true,true,'verified');
 INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status, payment_status, payment_method, subtotal, delivery_fee, total_amount)
 VALUES (o1, c, m1, 'Shop Fixture One', dr, 'delivering', 'pending', 'instapay', 50, 20, 70),
        (o2, c, m1, 'Shop Fixture One', dr, 'delivering', 'pending', 'instapay', 50, 20, 70),
        (o3, c, m1, 'Shop Fixture One', dr, 'delivering', 'pending', 'instapay', 50, 20, 70);
 -- pending handoff, a merchant_confirmed one, and a both_confirmed one (must drop out).
 INSERT INTO public.direct_handoffs(order_id, merchant_id, driver_id, amount, state)
 VALUES (o1, m1, dr, 30, 'pending'),
        (o3, m1, dr, 30, 'both_confirmed');
 INSERT INTO public.direct_handoffs(order_id, merchant_id, driver_id, amount, state, merchant_confirmed_at)
 VALUES (o2, m1, dr, 30, 'merchant_confirmed', now());
 -- pre-539-style row: merchant lookup misses (no FK on merchant_id) so shop name is null.
 INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status, payment_status, payment_method, subtotal, delivery_fee, total_amount)
 VALUES ('11111111-1111-1111-1111-111111111539', c, m1, 'Shop Fixture One', dr, 'delivering', 'pending', 'instapay', 50, 20, 70);
 INSERT INTO public.direct_handoffs(order_id, merchant_id, driver_id, amount, state)
 VALUES ('11111111-1111-1111-1111-111111111539', orphan, dr, 25, 'pending');

 -- driver view: own shop fields present, both_confirmed filtered out, orphan row null-named
 PERFORM set_config('request.jwt.claim.sub', du::text, true); PERFORM set_config('role','authenticated',true);
 v := public.my_pending_handoffs();
 IF jsonb_array_length(v->'items') <> 3 THEN RAISE EXCEPTION 'driver item count %', v; END IF;
 IF (SELECT count(*) FROM jsonb_array_elements(v->'items') e
     WHERE e->>'role'='driver' AND e->>'merchant_id'=m1::text AND e->>'merchant_name'='Shop Fixture One') <> 2
   THEN RAISE EXCEPTION 'driver shop fields %', v; END IF;
 IF (SELECT count(*) FROM jsonb_array_elements(v->'items') e WHERE e->>'merchant_name' IS NULL AND e->>'merchant_id'=orphan::text) <> 1
   THEN RAISE EXCEPTION 'orphan merchant name should be null %', v; END IF;
 IF (SELECT count(*) FROM jsonb_array_elements(v->'items') e WHERE e->>'order_id'=o3::text) <> 0
   THEN RAISE EXCEPTION 'both_confirmed row listed'; END IF;
 -- merchant_confirmed row: merchant side already confirmed
 IF (SELECT (e->>'my_confirmed')::boolean FROM jsonb_array_elements(v->'items') e WHERE e->>'order_id'=o2::text) IS DISTINCT FROM FALSE
   THEN RAISE EXCEPTION 'driver my_confirmed on o2 %', v; END IF;

 -- merchant owner view: same shop fields, role merchant, o2 already confirmed by merchant
 PERFORM set_config('request.jwt.claim.sub', mo::text, true);
 v := public.my_pending_handoffs();
 IF jsonb_array_length(v->'items') <> 2 THEN RAISE EXCEPTION 'merchant item count %', v; END IF;
 IF (SELECT count(*) FROM jsonb_array_elements(v->'items') e
     WHERE e->>'role'='merchant' AND e->>'merchant_id'=m1::text AND e->>'merchant_name'='Shop Fixture One') <> 2
   THEN RAISE EXCEPTION 'merchant shop fields %', v; END IF;
 IF (SELECT (e->>'my_confirmed')::boolean FROM jsonb_array_elements(v->'items') e WHERE e->>'order_id'=o2::text) IS DISTINCT FROM TRUE
   THEN RAISE EXCEPTION 'merchant my_confirmed on o2 %', v; END IF;

 -- strangers see nothing
 PERFORM set_config('request.jwt.claim.sub', mo2::text, true);
 IF jsonb_array_length(public.my_pending_handoffs()->'items') <> 0 THEN RAISE EXCEPTION 'stranger merchant sees handoffs'; END IF;
 PERFORM set_config('request.jwt.claim.sub', du2::text, true);
 IF jsonb_array_length(public.my_pending_handoffs()->'items') <> 0 THEN RAISE EXCEPTION 'other driver sees handoffs'; END IF;

 -- anon denied by ACL
 PERFORM set_config('request.jwt.claim.sub','',true); PERFORM set_config('role','anon',true);
 BEGIN PERFORM public.my_pending_handoffs(); RAISE EXCEPTION 'anon handoffs';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 PERFORM set_config('role','none',true);
END $fixture$;
$test$, 'handoff shop context: driver/merchant shop fields, stranger empty, unchanged filters, anon denial');
SELECT * FROM finish();
ROLLBACK;
