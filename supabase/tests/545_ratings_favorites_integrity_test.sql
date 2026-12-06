-- Synthetic fixture suite; all data rolls back.
BEGIN;
SELECT plan(1);
SELECT lives_ok($test$
DO $fixture$
DECLARE
 c uuid:=gen_random_uuid(); c2 uuid:=gen_random_uuid(); mo uuid:=gen_random_uuid();
 du uuid:=gen_random_uuid(); du2 uuid:=gen_random_uuid();
 m1 uuid:=gen_random_uuid(); p1 uuid:=gen_random_uuid(); p2 uuid:=gen_random_uuid();
 dr uuid:=gen_random_uuid(); dr2 uuid:=gen_random_uuid();
 o1 uuid:=gen_random_uuid();
 n int;
BEGIN
 INSERT INTO auth.users(id,email) SELECT z,z::text||'@example.invalid' FROM unnest(ARRAY[c,c2,mo,du,du2]) z;
 INSERT INTO public.users(id,email,full_name,role) SELECT z,z::text||'@example.invalid','Fixture User','customer' FROM unnest(ARRAY[c,c2,mo,du,du2]) z ON CONFLICT(id) DO NOTHING;
 INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open,latitude,longitude)
 VALUES (m1, mo, 'Fixture Shop', 15, 20, 'active', true,30.0444,31.2357);
 INSERT INTO public.products(id, merchant_id, name, price) VALUES (p1, m1, 'In order', 10), (p2, m1, 'Not in order', 10);
 INSERT INTO public.drivers(id,user_id,full_name,is_active,is_verified,verification_status)
 VALUES (dr,du,'Ahmed Captain Fixture',true,true,'verified'),(dr2,du2,'Other Captain',true,true,'verified');
 INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status, payment_status, payment_method, subtotal, delivery_fee, total_amount)
 VALUES (o1, c, m1, 'Fixture Shop', dr, 'delivered', 'pending', 'instapay', 10, 20, 30);
 INSERT INTO public.order_items(order_id, product_id, unit_price, total_price) VALUES (o1, p1, 10, 10);

 -- 1. category-level service reviews: one per user and category (superuser inserts, index only).
 INSERT INTO public.service_reviews(user_id, category_type, provider_id, user_name, rating) VALUES (c, 'plumbing', NULL, 'X', 5);
 BEGIN
  INSERT INTO public.service_reviews(user_id, category_type, provider_id, user_name, rating) VALUES (c, 'plumbing', NULL, 'X', 4);
  RAISE EXCEPTION 'duplicate category-level review accepted';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 INSERT INTO public.service_reviews(user_id, category_type, provider_id, user_name, rating) VALUES (c, 'electric', NULL, 'X', 4);

 -- 2. reviews: product review needs the product in the customer's delivered order.
 PERFORM set_config('request.jwt.claim.sub', c::text, true); PERFORM set_config('role','authenticated',true);
 INSERT INTO public.reviews(user_id, merchant_id, product_id, order_id, rating) VALUES (c, m1, p1, o1, 1);
 BEGIN
  INSERT INTO public.reviews(user_id, merchant_id, product_id, order_id, rating) VALUES (c, m1, p2, o1, 1);
  RAISE EXCEPTION 'product review for a product not in the order accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
  INSERT INTO public.reviews(user_id, merchant_id, product_id, order_id, rating) VALUES (c, m1, p1, o1, 2);
  RAISE EXCEPTION 'duplicate product review accepted';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 BEGIN
  INSERT INTO public.reviews(user_id, merchant_id, product_id, order_id, rating) VALUES (c, m1, p1, NULL, 1);
  RAISE EXCEPTION 'orderless product review accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 -- the merchant review of the same order still has its own slot, once.
 INSERT INTO public.reviews(user_id, merchant_id, order_id, rating) VALUES (c, m1, o1, 5);
 BEGIN
  INSERT INTO public.reviews(user_id, merchant_id, order_id, rating) VALUES (c, m1, o1, 4);
  RAISE EXCEPTION 'second merchant review for one order accepted';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 EXECUTE 'reset role';
 -- aggregate separation: only the merchant review (5) counts, the product review (1) does not.
 IF (SELECT total_reviews FROM public.merchants WHERE id = m1) <> 1
    OR (SELECT rating FROM public.merchants WHERE id = m1) <> 5 THEN
   RAISE EXCEPTION 'merchant aggregate includes product reviews: %',
     (SELECT row(rating,total_reviews) FROM public.merchants WHERE id = m1);
 END IF;

 -- 3. favorites.
 BEGIN
  INSERT INTO public.favorites(user_id, product_id, merchant_id) VALUES (c, p1, m1);
  RAISE EXCEPTION 'favorite with two targets accepted';
 EXCEPTION WHEN check_violation THEN NULL; END;
 BEGIN
  INSERT INTO public.favorites(user_id) VALUES (c);
  RAISE EXCEPTION 'favorite with no target accepted';
 EXCEPTION WHEN check_violation THEN NULL; END;
 INSERT INTO public.favorites(user_id, merchant_id) VALUES (c, m1);
 BEGIN
  INSERT INTO public.favorites(user_id, merchant_id) VALUES (c, m1);
  RAISE EXCEPTION 'duplicate merchant favorite accepted';
 EXCEPTION WHEN unique_violation THEN NULL; END;

 PERFORM set_config('request.jwt.claim.sub', c::text, true); PERFORM set_config('role','authenticated',true);
 INSERT INTO public.favorites(user_id, driver_id) VALUES (c, dr);
 BEGIN
  INSERT INTO public.favorites(user_id, driver_id) VALUES (c, dr2);
  RAISE EXCEPTION 'favorite for a captain who never delivered for the customer accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 -- another customer cannot favorite dr either (no delivered order of their own).
 PERFORM set_config('request.jwt.claim.sub', c2::text, true);
 BEGIN
  INSERT INTO public.favorites(user_id, driver_id) VALUES (c2, dr);
  RAISE EXCEPTION 'captain favorite without own delivery accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 SELECT count(*) INTO n FROM public.my_favorite_captains();
 IF n <> 0 THEN RAISE EXCEPTION 'stranger sees captains'; END IF;
 PERFORM set_config('request.jwt.claim.sub', c::text, true);
 SELECT count(*) INTO n FROM public.my_favorite_captains();
 IF n <> 1 THEN RAISE EXCEPTION 'owner sees % captains', n; END IF;
 IF (SELECT display_name FROM public.my_favorite_captains()) <> 'Ahmed' THEN
   RAISE EXCEPTION 'captain display name must be first name only';
 END IF;
 -- anon cannot execute.
 PERFORM set_config('request.jwt.claim.sub','',true); PERFORM set_config('role','anon',true);
 BEGIN PERFORM public.my_favorite_captains(); RAISE EXCEPTION 'anon executed my_favorite_captains';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 EXECUTE 'reset role';
END $fixture$;
$test$, '545 ratings and favorites integrity');
SELECT * FROM finish();
ROLLBACK;
