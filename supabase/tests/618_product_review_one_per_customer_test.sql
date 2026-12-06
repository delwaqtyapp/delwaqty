-- 618: one review per customer per product. Synthetic fixtures; all data
-- rolls back. Runs the inserts as authenticated so the 545 insert policy
-- (own delivered order containing the product) is exercised too.
BEGIN;
SELECT plan(1);
SELECT lives_ok($test$
DO $fixture$
DECLARE
 c uuid:=gen_random_uuid(); c2 uuid:=gen_random_uuid(); mo uuid:=gen_random_uuid();
 du uuid:=gen_random_uuid();
 m1 uuid:=gen_random_uuid(); p1 uuid:=gen_random_uuid();
 dr uuid:=gen_random_uuid();
 o1 uuid:=gen_random_uuid(); o2 uuid:=gen_random_uuid(); o3 uuid:=gen_random_uuid();
BEGIN
 INSERT INTO auth.users(id,email) SELECT z,z::text||'@example.invalid' FROM unnest(ARRAY[c,c2,mo,du]) z;
 INSERT INTO public.users(id,email,full_name,role) SELECT z,z::text||'@example.invalid','Fixture User','customer' FROM unnest(ARRAY[c,c2,mo,du]) z ON CONFLICT(id) DO NOTHING;
 INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open,latitude,longitude)
 VALUES (m1, mo, 'Fixture Shop', 15, 20, 'active', true,30.0444,31.2357);
 INSERT INTO public.products(id, merchant_id, name, price) VALUES (p1, m1, 'Reviewed product', 10);
 INSERT INTO public.drivers(id,user_id,full_name,is_active,is_verified,verification_status)
 VALUES (dr,du,'Fixture Captain',true,true,'verified');
 INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status, payment_status, payment_method, subtotal, delivery_fee, total_amount)
 VALUES (o1, c, m1, 'Fixture Shop', dr, 'delivered', 'pending', 'instapay', 10, 20, 30),
        (o2, c, m1, 'Fixture Shop', dr, 'delivered', 'pending', 'instapay', 10, 20, 30),
        (o3, c2, m1, 'Fixture Shop', dr, 'delivered', 'pending', 'instapay', 10, 20, 30);
 INSERT INTO public.order_items(order_id, product_id, unit_price, total_price)
 VALUES (o1, p1, 10, 10), (o2, p1, 10, 10), (o3, p1, 10, 10);

 PERFORM set_config('request.jwt.claim.sub', c::text, true); PERFORM set_config('role','authenticated',true);
 INSERT INTO public.reviews(user_id, merchant_id, product_id, order_id, rating) VALUES (c, m1, p1, o1, 4);
 -- the same customer, a second delivered order with the same product: refused.
 BEGIN
  INSERT INTO public.reviews(user_id, merchant_id, product_id, order_id, rating) VALUES (c, m1, p1, o2, 5);
  RAISE EXCEPTION 'second product review by the same customer accepted';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 -- editing the existing review is still allowed.
 UPDATE public.reviews SET rating = 5, comment = 'edited' WHERE user_id = c AND product_id = p1;
 IF (SELECT rating FROM public.reviews WHERE user_id = c AND product_id = p1) <> 5 THEN
   RAISE EXCEPTION 'own product review could not be edited';
 END IF;
 -- another customer still gets their own review of the same product.
 PERFORM set_config('request.jwt.claim.sub', c2::text, true);
 INSERT INTO public.reviews(user_id, merchant_id, product_id, order_id, rating) VALUES (c2, m1, p1, o3, 3);
 EXECUTE 'reset role';
 IF (SELECT count(*) FROM public.reviews WHERE product_id = p1) <> 2 THEN
   RAISE EXCEPTION 'expected two product reviews (one per customer)';
 END IF;
 -- product reviews still stay out of the merchant aggregate.
 IF (SELECT total_reviews FROM public.merchants WHERE id = m1) <> 0 THEN
   RAISE EXCEPTION 'product reviews leaked into the merchant aggregate';
 END IF;
END
$fixture$;
$test$, '618 one review per customer per product');
SELECT * FROM finish();
ROLLBACK;
