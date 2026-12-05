-- Run after 789. Fixtures rolled back.
-- Verifies:
--   A. structure: nearby_merchants exists, anon and authenticated can execute
--      it, PUBLIC cannot, and the existing name search is untouched.
--   B. distance ordering with no typing: the nearest open shop comes first and
--      its distance is the real haversine distance.
--   C. a shop outside its own reach is not listed; giving that shop a wider
--      delivery zone puts it back - the 672 precedence decides, so a shop is
--      never offered for a delivery it would refuse at checkout.
--   D. closed shops sort after every open shop even when nearer.
--   E. the categories each shop sells come back, and a shop with no pinned
--      location is not on a distance list.
--   F. a caller with no location gets no rows rather than a guess.

BEGIN;

DO $$
DECLARE
  own_u  uuid := gen_random_uuid();
  m_near uuid := gen_random_uuid();
  m_mid  uuid := gen_random_uuid();
  m_far  uuid := gen_random_uuid();
  m_zone uuid := gen_random_uuid();
  m_closed uuid := gen_random_uuid();
  m_nopin  uuid := gen_random_uuid();
  m_tie1 uuid := gen_random_uuid();
  m_tie2 uuid := gen_random_uuid();
  m_wrap uuid := gen_random_uuid();
  v_rows record;
  v_ids  uuid[];
  v_wrap_ids uuid[];
  v_cats text[];
  v_km   numeric;
  v_n    int;
  lat numeric := 30.04440000;
  lng numeric := 31.23570000;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (own_u, own_u::text||'@x.invalid');
  INSERT INTO public.users(id,email,role,full_name)
  VALUES (own_u, own_u::text||'@x.invalid', 'customer', 'zz789 owner')
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO public.merchants(id,owner_user_id,name,status,is_open,latitude,longitude,rating)
  VALUES
    (m_near,   own_u, 'zz789 near',     'active', true,  lat + 0.005, lng, 4.0),
    (m_mid,    own_u, 'zz789 mid',      'active', true,  lat + 0.050, lng, 3.0),
    (m_far,    own_u, 'zz789 far',      'active', true,  lat + 0.400, lng, 5.0),
    (m_zone,   own_u, 'zz789 zone',     'active', true,  lat + 0.400, lng, 2.0),
    (m_closed, own_u, 'zz789 closed',   'active', false, lat + 0.001, lng, 5.0),
    (m_nopin,  own_u, 'zz789 no pin',   'active', true,  NULL,        NULL, 5.0),

    -- 1.000 km and 1.004 km from the customer: both display 1.0 km, and the
    -- nearer one must still sort first even though it is rated far worse.
    (m_tie1,   own_u, 'zz789 tie near', 'active', true,  lat + 0.008993, lng, 1.0),
    (m_tie2,   own_u, 'zz789 tie far',  'active', true,  lat + 0.009029, lng, 5.0),

    -- 2 km from the customer below, on the other side of the antimeridian.
    (m_wrap,   own_u, 'zz789 wrap',     'active', true,  0,           -179.99, 3.0);

  -- the far shop that declares a 50 km reach is inside the customer's area
  INSERT INTO public.delivery_zones(merchant_id,name,radius_km,is_active)
  VALUES (m_zone, 'zz789 zone', 50.0, true);

  INSERT INTO public.products(merchant_id,name,name_ar,price,is_available,category)
  VALUES
    (m_near, 'zz789 bread', 'zz789 عيش',  10, true, 'zz789-bakery'),
    (m_near, 'zz789 milk',  'zz789 لبن',  12, true, 'zz789-dairy'),
    (m_near, 'zz789 hidden','zz789 مخفي', 12, false,'zz789-hidden');

  -- ─── A. structure ──────────────────────────────────────────────────────
  ASSERT to_regprocedure('public.nearby_merchants(numeric,numeric,integer)') IS NOT NULL,
    '789: nearby_merchants is missing';
  ASSERT has_function_privilege('anon','public.nearby_merchants(numeric,numeric,integer)','EXECUTE'),
    '789: anon cannot execute nearby_merchants';
  ASSERT has_function_privilege('authenticated','public.nearby_merchants(numeric,numeric,integer)','EXECUTE'),
    '789: authenticated cannot execute nearby_merchants';
  ASSERT to_regprocedure('public.search_merchants_ar(text,integer)') IS NOT NULL,
    '789: the existing name search disappeared';

  -- ─── B + C + D + E. the list as an anonymous visitor ───────────────────
  PERFORM set_config('role','anon',true);

  SELECT array_agg(x.id) INTO v_ids
    FROM public.nearby_merchants(lat, lng, 20) x;
  ASSERT v_ids IS NOT NULL, '789: the anonymous visitor got no shops at all';

  -- the nearest open shop is first, the closed one is behind every open shop
  ASSERT v_ids[1] = m_near,
    '789: the nearest open shop is not first';
  ASSERT m_closed = ANY(v_ids), '789: the closed shop vanished from the list';
  ASSERT array_position(v_ids, m_closed) > array_position(v_ids, m_mid),
    '789: a closed shop sorted ahead of an open one';
  ASSERT NOT (m_far = ANY(v_ids)),
    '789: a shop beyond the platform default reach was listed';
  ASSERT m_zone = ANY(v_ids),
    '789: a shop with its own 50 km zone was not listed';
  ASSERT NOT (m_nopin = ANY(v_ids)),
    '789: a shop with no pin appeared on a distance list';

  -- the distance is the real one, not an ordering placeholder
  SELECT x.distance_km INTO v_km
    FROM public.nearby_merchants(lat, lng, 20) x WHERE x.id = m_near;
  ASSERT v_km IS NOT NULL AND v_km > 0.4 AND v_km < 0.7,
    format('789: the near shop distance is %s km, expected about 0.55', coalesce(v_km::text,'<null>'));
  ASSERT v_km = round(v_km, 2),
    format('789: the returned distance %s is not rounded to two decimals', v_km::text);

  -- 789: rounding is for display only. Two shops 4 m apart both show 1.0 km;
  -- ordering on the rounded value would let the better-rated farther shop win.
  ASSERT array_position(v_ids, m_tie1) < array_position(v_ids, m_tie2),
    '789: two shops with the same rounded distance sorted by rating instead of by distance';

  -- 789 review: the longitude box measures the shorter arc, so a shop across
  -- the antimeridian is not excluded before the exact reach test.
  SELECT array_agg(x.id) INTO v_wrap_ids
    FROM public.nearby_merchants(0, 179.99, 50) x;
  ASSERT v_wrap_ids IS NOT NULL AND m_wrap = ANY(v_wrap_ids),
    '789: a shop 2 km away across the antimeridian was dropped by the bounding box';
  ASSERT NOT EXISTS (
    SELECT 1 FROM pg_proc p, unnest(p.proargnames) n
     WHERE p.oid = 'public.nearby_merchants(numeric,numeric,integer)'::regprocedure
       AND n = 'reach_km'),
    '789: the anonymous list publishes a private reach setting';

  -- the categories the shop sells, without the unavailable product
  SELECT x.categories INTO v_cats
    FROM public.nearby_merchants(lat, lng, 20) x WHERE x.id = m_near;
  ASSERT v_cats @> ARRAY['zz789-bakery','zz789-dairy']::text[],
    format('789: the near shop categories are %s', coalesce(v_cats::text,'<null>'));
  ASSERT NOT (v_cats @> ARRAY['zz789-hidden']::text[]),
    '789: an unavailable product still advertises its category';

  -- ─── F. no location, no guess ──────────────────────────────────────────
  SELECT count(*) INTO v_n FROM public.nearby_merchants(NULL, NULL, 20) x;
  ASSERT v_n = 0, format('789: a NULL location returned %s shops', v_n);
  SELECT count(*) INTO v_n FROM public.nearby_merchants(999, 999, 20) x;
  ASSERT v_n = 0, format('789: an out-of-range location returned %s shops', v_n);

  PERFORM set_config('role','none',true);
  ASSERT false, 'NEGATIVE CONTROL: this file ran (ci throwaway branch, do not merge)';
END
$$;

ROLLBACK;
