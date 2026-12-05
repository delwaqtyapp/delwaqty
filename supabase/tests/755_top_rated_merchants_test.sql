-- 755: top-rated merchants in the customer's area. Synthetic fixtures; all
-- data rolls back. Reviews are inserted as the test owner (RLS bypassed),
-- so the fixture constructs the exact states the RPC must accept or reject;
-- the 545 RLS policy itself is already covered by 545/618. The rating
-- engine trigger (_sync_merchant_rating) fires on review inserts, so the
-- merchants.rating/total_reviews columns are the trigger's values, except
-- m4, whose 5.0 is written directly to simulate a legacy V1-047 row.
BEGIN;
SELECT plan(7);

-- SETUP: fixtures. Origin (30.0, 31.0); radius 15 km.
--   m1  Top Shop        0 km    5 reviews 5,5,5,4,5  -> 4.8 / 5, 5 delivered (+1 product review)
--   m2  Five Star Few   1.11 km 3 reviews 5,5,5      -> 5.0 / 3, 3 delivered
--   m10 Five Star Many  0.56 km 5 reviews 5,5,5,5,5  -> 5.0 / 5, 3 delivered
--   m9  Mid Rated       3.34 km 3 reviews 4,4,4      -> 4.0 / 3, 2 delivered
--   m3  Too Few         0.96 km 2 reviews 5,5        -> 5.0 / 2, 2 delivered (below min)
--   m4  Fake Five       0 km    0 reviews, rating column 5.0 (legacy V1-047)
--   m5  No Deliveries   2.22 km 4 reviews 5,5,5,4    -> 4.75 / 4, 0 delivered (cancelled only)
--   m6  Demo Shop       0 km    5 reviews 5,5,5,5,5  -> 5.0 / 5, 3 delivered, is_demo
--   m7  Hidden Shop     0 km    5 reviews 5,5,5,5,5  -> 5.0 / 5, 3 delivered, demo + hidden
--   m8  Far Away        ~20 km  5 reviews 5,5,5,5,5  -> 5.0 / 5, 3 delivered (outside radius)
SELECT lives_ok($test$
DO $fixture$
DECLARE
  c1 uuid := gen_random_uuid();
  mo uuid := gen_random_uuid();
  du uuid := gen_random_uuid();
  dr uuid := gen_random_uuid();
  p1 uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); m2 uuid := gen_random_uuid(); m3 uuid := gen_random_uuid();
  m4 uuid := gen_random_uuid(); m5 uuid := gen_random_uuid(); m6 uuid := gen_random_uuid();
  m7 uuid := gen_random_uuid(); m8 uuid := gen_random_uuid(); m9 uuid := gen_random_uuid();
  m10 uuid := gen_random_uuid();
  v_oid uuid;
  v_r int;
  v_spec record;
BEGIN
  INSERT INTO auth.users(id, email)
    SELECT z, z::text || '@example.invalid' FROM unnest(ARRAY[c1, mo, du]) z;
  INSERT INTO public.users(id, email, full_name, role)
    SELECT z, z::text || '@example.invalid', 'Fixture User', 'customer'
    FROM unnest(ARRAY[c1, mo, du]) z ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.drivers(id, user_id, full_name, is_active, is_verified, verification_status)
    VALUES (dr, du, 'Fixture Captain', true, true, 'verified');

  CREATE TEMP TABLE IF NOT EXISTS _755_fx(name text PRIMARY KEY, id uuid);
  INSERT INTO _755_fx(name, id) VALUES
    ('m1', m1), ('m2', m2), ('m3', m3), ('m4', m4), ('m5', m5),
    ('m6', m6), ('m7', m7), ('m8', m8), ('m9', m9), ('m10', m10),
    ('c1', c1), ('dr', dr), ('p1', p1);

  INSERT INTO public.merchants(id, owner_user_id, name, latitude, longitude, delivery_fee, min_order, status, is_open, is_demo, is_demo_hidden, rating)
  VALUES
    (m1, mo, 'Top Shop', 30.0, 31.0, 15, 0, 'active', true, false, false, 0),
    (m2, mo, 'Five Star Few', 30.01, 31.0, 15, 0, 'active', true, false, false, 0),
    (m3, mo, 'Too Few', 30.0, 31.01, 15, 0, 'active', true, false, false, 0),
    (m4, mo, 'Fake Five', 30.0, 31.0, 15, 0, 'active', true, false, false, 5.0),
    (m5, mo, 'No Deliveries', 30.02, 31.0, 15, 0, 'active', true, false, false, 0),
    (m6, mo, 'Demo Shop', 30.0, 31.0, 15, 0, 'active', true, true, false, 0),
    (m7, mo, 'Hidden Shop', 30.0, 31.0, 15, 0, 'active', true, true, true, 0),
    (m8, mo, 'Far Away', 30.18, 31.0, 15, 0, 'active', true, false, false, 0),
    (m9, mo, 'Mid Rated', 30.03, 31.0, 15, 0, 'active', true, false, false, 0),
    (m10, mo, 'Five Star Many', 30.005, 31.0, 15, 0, 'active', true, false, false, 0);

  INSERT INTO public.products(id, merchant_id, name, price) VALUES (p1, m1, 'Fixture product', 10);

  -- One order + one merchant review per rating in the spec.
  FOR v_spec IN
    SELECT * FROM (VALUES
      (m1, ARRAY[5,5,5,4,5], 'delivered'),
      (m2, ARRAY[5,5,5], 'delivered'),
      (m3, ARRAY[5,5], 'delivered'),
      (m5, ARRAY[5,5,5,4], 'cancelled'),
      (m6, ARRAY[5,5,5,5,5], 'delivered'),
      (m7, ARRAY[5,5,5,5,5], 'delivered'),
      (m8, ARRAY[5,5,5,5,5], 'delivered'),
      (m9, ARRAY[4,4,4], 'delivered'),
      (m10, ARRAY[5,5,5,5,5], 'delivered')
    ) AS s(mid, ratings, st)
  LOOP
    FOREACH v_r IN ARRAY v_spec.ratings LOOP
      v_oid := gen_random_uuid();
      INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status, payment_status, payment_method, subtotal, delivery_fee, total_amount)
        VALUES (v_oid, c1, v_spec.mid, 'Fixture', dr, v_spec.st, 'pending', 'instapay', 10, 15, 25);
      INSERT INTO public.reviews(user_id, merchant_id, product_id, order_id, rating)
        VALUES (c1, v_spec.mid, NULL, v_oid, v_r);
    END LOOP;
  END LOOP;

  -- m1 product review: needs an order_item on one of m1's delivered orders.
  SELECT id INTO v_oid FROM public.orders WHERE merchant_id = m1 AND status = 'delivered' LIMIT 1;
  INSERT INTO public.order_items(order_id, product_id, unit_price, total_price)
    VALUES (v_oid, p1, 10, 10);
  INSERT INTO public.reviews(user_id, merchant_id, product_id, order_id, rating)
    VALUES (c1, m1, p1, v_oid, 5);
END
$fixture$;
$test$, '755 SETUP: top-rated fixtures');

-- §1 backfill: a legacy fake 5.0 is corrected to the true aggregate.
SELECT lives_ok($test$
DO $s1$
DECLARE
  v_m4 uuid := (SELECT id FROM _755_fx WHERE name = 'm4');
  v_m1 uuid := (SELECT id FROM _755_fx WHERE name = 'm1');
BEGIN
  IF (SELECT rating FROM public.merchants WHERE id = v_m4) <> 5.0 THEN
    RAISE EXCEPTION 'm4 did not keep its fake 5.0 (got %)', (SELECT rating FROM public.merchants WHERE id = v_m4);
  END IF;
  -- The §1 backfill statement, verbatim from the migration.
  UPDATE public.merchants m
     SET rating = COALESCE((
           SELECT round(avg(r.rating)::numeric, 1)
             FROM public.reviews r
            WHERE r.merchant_id = m.id AND r.product_id IS NULL), 0),
         total_reviews = (
           SELECT count(*) FROM public.reviews r
            WHERE r.merchant_id = m.id AND r.product_id IS NULL)
   WHERE m.rating IS DISTINCT FROM COALESCE((
           SELECT round(avg(r.rating)::numeric, 1)
             FROM public.reviews r
            WHERE r.merchant_id = m.id AND r.product_id IS NULL), 0)
      OR m.total_reviews IS DISTINCT FROM (
           SELECT count(*) FROM public.reviews r
            WHERE r.merchant_id = m.id AND r.product_id IS NULL);
  IF (SELECT rating FROM public.merchants WHERE id = v_m4) <> 0 THEN
    RAISE EXCEPTION 'backfill did not correct m4 rating (got %)', (SELECT rating FROM public.merchants WHERE id = v_m4);
  END IF;
  IF (SELECT total_reviews FROM public.merchants WHERE id = v_m4) <> 0 THEN
    RAISE EXCEPTION 'backfill did not correct m4 total_reviews';
  END IF;
  -- A correct merchant is untouched by the backfill.
  IF (SELECT rating FROM public.merchants WHERE id = v_m1) <> 4.8 THEN
    RAISE EXCEPTION 'backfill changed m1 rating (got %)', (SELECT rating FROM public.merchants WHERE id = v_m1);
  END IF;
  IF (SELECT total_reviews FROM public.merchants WHERE id = v_m1) <> 5 THEN
    RAISE EXCEPTION 'backfill changed m1 total_reviews';
  END IF;
END
$s1$;
$test$, '755 §1: backfill corrects a legacy fake 5.0');

-- §2 ranking: exact order and values at the origin.
SELECT lives_ok($test$
DO $s2$
DECLARE
  v_m10 uuid := (SELECT id FROM _755_fx WHERE name = 'm10');
  v_m2 uuid := (SELECT id FROM _755_fx WHERE name = 'm2');
  v_m1 uuid := (SELECT id FROM _755_fx WHERE name = 'm1');
  v_m9 uuid := (SELECT id FROM _755_fx WHERE name = 'm9');
  v_ids uuid[];
  v_ratings numeric[];
  v_counts bigint[];
BEGIN
  SELECT array_agg(merchant_id ORDER BY rn), array_agg(rating ORDER BY rn), array_agg(review_count ORDER BY rn)
    INTO v_ids, v_ratings, v_counts
    FROM (SELECT *, row_number() OVER () AS rn FROM public.top_rated_merchants(30.0, 31.0)) s;
  IF v_ids <> ARRAY[v_m10, v_m2, v_m1, v_m9] THEN
    RAISE EXCEPTION 'wrong ranking order (got %)', v_ids;
  END IF;
  IF v_ratings <> ARRAY[5.0, 5.0, 4.8, 4.0]::numeric[] THEN
    RAISE EXCEPTION 'wrong ratings (got %)', v_ratings;
  END IF;
  IF v_counts <> ARRAY[5, 3, 5, 3]::bigint[] THEN
    RAISE EXCEPTION 'wrong review counts (got %)', v_counts;
  END IF;
  -- m1 sits on the origin: distance 0. m10 is ~0.56 km away.
  IF (SELECT distance_km FROM public.top_rated_merchants(30.0, 31.0) WHERE merchant_id = v_m1) <> 0 THEN
    RAISE EXCEPTION 'm1 distance is not 0';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.top_rated_merchants(30.0, 31.0)
                  WHERE merchant_id = v_m10 AND distance_km BETWEEN 0.5 AND 0.6) THEN
    RAISE EXCEPTION 'm10 distance out of range';
  END IF;
END
$s2$;
$test$, '755 §2: ranking order and values');

-- §2 exclusions: the six ineligible merchants never appear.
SELECT lives_ok($test$
DO $s3$
DECLARE
  v_bad uuid[] := ARRAY(SELECT id FROM _755_fx WHERE name IN ('m3', 'm4', 'm5', 'm6', 'm7', 'm8'));
  v_found uuid[];
BEGIN
  SELECT array_agg(merchant_id) INTO v_found
    FROM public.top_rated_merchants(30.0, 31.0)
   WHERE merchant_id = ANY (v_bad);
  IF v_found IS NOT NULL THEN
    RAISE EXCEPTION 'ineligible merchants in the ranking (got %)', v_found;
  END IF;
  -- Spot-check the reasons still hold in the data.
  IF (SELECT count(*) FROM public.reviews WHERE merchant_id = (SELECT id FROM _755_fx WHERE name = 'm3') AND product_id IS NULL) <> 2 THEN
    RAISE EXCEPTION 'm3 fixture changed (not 2 reviews)';
  END IF;
  IF (SELECT count(*) FROM public.orders WHERE merchant_id = (SELECT id FROM _755_fx WHERE name = 'm5') AND status = 'delivered') <> 0 THEN
    RAISE EXCEPTION 'm5 fixture changed (has delivered orders)';
  END IF;
END
$s3$;
$test$, '755 §2: ineligible merchants excluded');

-- §2 product reviews: they never inflate the merchant aggregate.
SELECT lives_ok($test$
DO $s4$
DECLARE
  v_m1 uuid := (SELECT id FROM _755_fx WHERE name = 'm1');
BEGIN
  IF (SELECT review_count FROM public.top_rated_merchants(30.0, 31.0) WHERE merchant_id = v_m1) <> 5 THEN
    RAISE EXCEPTION 'product review inflated m1 review_count';
  END IF;
  IF (SELECT total_reviews FROM public.merchants WHERE id = v_m1) <> 5 THEN
    RAISE EXCEPTION 'product review leaked into merchants.total_reviews';
  END IF;
  IF (SELECT count(*) FROM public.reviews WHERE merchant_id = v_m1) <> 6 THEN
    RAISE EXCEPTION 'm1 fixture changed (not 6 review rows incl. product)';
  END IF;
END
$s4$;
$test$, '755 §2: product reviews excluded from the aggregate');

-- §2 parameters: min_reviews, limit, radius all narrow the list.
SELECT lives_ok($test$
DO $s5$
DECLARE
  v_m10 uuid := (SELECT id FROM _755_fx WHERE name = 'm10');
  v_m2 uuid := (SELECT id FROM _755_fx WHERE name = 'm2');
  v_m1 uuid := (SELECT id FROM _755_fx WHERE name = 'm1');
  v_ids uuid[];
BEGIN
  SELECT array_agg(merchant_id ORDER BY rn) INTO v_ids
    FROM (SELECT *, row_number() OVER () AS rn FROM public.top_rated_merchants(30.0, 31.0, 15, 5, 10)) s;
  IF v_ids <> ARRAY[v_m10, v_m1] THEN
    RAISE EXCEPTION 'min_reviews=5 wrong (got %)', v_ids;
  END IF;
  SELECT array_agg(merchant_id ORDER BY rn) INTO v_ids
    FROM (SELECT *, row_number() OVER () AS rn FROM public.top_rated_merchants(30.0, 31.0, 15, 3, 2)) s;
  IF v_ids <> ARRAY[v_m10, v_m2] THEN
    RAISE EXCEPTION 'limit=2 wrong (got %)', v_ids;
  END IF;
  SELECT array_agg(merchant_id ORDER BY rn) INTO v_ids
    FROM (SELECT *, row_number() OVER () AS rn FROM public.top_rated_merchants(30.0, 31.0, 2, 3, 10)) s;
  IF v_ids <> ARRAY[v_m10, v_m2, v_m1] THEN
    RAISE EXCEPTION 'radius=2 wrong (got %)', v_ids;
  END IF;
END
$s5$;
$test$, '755 §2: parameters narrow the list');

-- §2 invalid input: the RPC fails loudly instead of returning the world.
SELECT lives_ok($test$
DO $s6$
BEGIN
  BEGIN PERFORM * FROM public.top_rated_merchants(NULL, 31.0); RAISE EXCEPTION 'NULL lat accepted';
  EXCEPTION WHEN raise_exception THEN NULL; END;
  BEGIN PERFORM * FROM public.top_rated_merchants(30.0, NULL); RAISE EXCEPTION 'NULL lon accepted';
  EXCEPTION WHEN raise_exception THEN NULL; END;
  BEGIN PERFORM * FROM public.top_rated_merchants(30.0, 31.0, 0); RAISE EXCEPTION 'radius 0 accepted';
  EXCEPTION WHEN raise_exception THEN NULL; END;
  BEGIN PERFORM * FROM public.top_rated_merchants(30.0, 31.0, 15, 0); RAISE EXCEPTION 'min_reviews 0 accepted';
  EXCEPTION WHEN raise_exception THEN NULL; END;
  BEGIN PERFORM * FROM public.top_rated_merchants(30.0, 31.0, 15, 3, 0); RAISE EXCEPTION 'limit 0 accepted';
  EXCEPTION WHEN raise_exception THEN NULL; END;
  BEGIN PERFORM * FROM public.top_rated_merchants(100.0, 31.0); RAISE EXCEPTION 'lat 100 accepted';
  EXCEPTION WHEN raise_exception THEN NULL; END;
END
$s6$;
$test$, '755 §2: invalid input rejected');

SELECT * FROM finish();
ROLLBACK;
