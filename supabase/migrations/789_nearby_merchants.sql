-- 789: a customer who does not know a shop's name can still find one.
--
-- Finding (simulation lab 2026-12-05, confirmed on prod): discovery is text
-- search only - search_merchants_ar and search_products_ar, Arabic name typing.
-- There is no proximity function anywhere, so a villager who does not know the
-- exact shop name has no way in. anon holds no EXECUTE on either search, so a
-- logged-out visitor sees no shop at all and must register first.
--
-- Owner rule (main, 2026-12-05): shops serving the customer's delivery area,
-- ordered by distance, no typing required, with the categories they sell, and a
-- signed-out visitor can see it. Existing search keeps working unchanged.
--
-- What this file does
--   1. public.nearby_merchants(p_latitude, p_longitude, p_limit): the nearest
--      active shops whose own delivery reach covers the customer's point, with
--      distance_km and the product categories each shop sells. SECURITY DEFINER
--      over the merchants_public view, so it inherits the demo-shop hiding and
--      the active-only filter instead of re-implementing them.
--   2. Reach precedence is 672's, unchanged: the merchant's active
--      delivery_zones radius, then merchant_profiles.max_delivery_radius_km,
--      then platform_settings.default_max_delivery_radius_km. A shop that
--      declares no reach of its own is bounded by the platform default, exactly
--      as create_order bounds it - so a shop is never listed for a delivery it
--      would refuse at checkout.
--   3. EXECUTE for anon and authenticated. The returned columns are a curated
--      public set: no owner id, no email, no settlement model. Shop name,
--      address, pin and rating are already public through merchants_public.
--   4. Closed shops stay in the list (is_open tells the caller) but sort after
--      every open shop: a villager who taps a closed shop at 8pm has wasted the
--      trip, and the list exists to end a search, not to be an index. Distance
--      decides the order within each group, on the RAW distance - two shops at
--      0.551 and 0.554 km both display 0.55, and the nearer one must still sort
--      first.
--   5. Nothing about a shop that is not public is returned, and nothing about
--      the shop's private settings either: the only merchant source is
--      merchants_public (726), and the returned columns are the curated public
--      set. An earlier draft also returned reach_km; it is gone, because when a
--      shop's reach comes from merchant_profiles.max_delivery_radius_km that
--      column would publish a private setting to a signed-out caller. Whether
--      the shop serves the point is the answer; the size of its reach is not.
--   6. anon is deliberate: a visitor who has not signed up must be able to see
--      what exists near them before deciding to register - that is the whole
--      point of the owner's rule. The cost is that an unauthenticated caller
--      can make the database rank shops. It is bounded here rather than left to
--      the gateway: the limit is clamped to 50, and a bounding-box prefilter on
--      the widest reach any shop declares rejects rows with plain numeric
--      comparisons before any haversine is computed. No aggregate over the
--      whole catalog runs per call, and the function is STABLE and reads only
--      published rows.
--
-- Deliberate limits, stated plainly: a shop with no pin cannot be placed on a
-- distance list, so it is not returned here - it stays reachable through the
-- existing name search and the home list. A caller with no location (NULL or
-- out-of-range coordinates) gets no rows rather than a guess.
--
-- Apply order: independent of 788. It reads merchants_public (726), products
-- (704) and the 672 radius setting, and replaces nothing.
-- No top-level BEGIN/COMMIT: the applier wraps the batch.
--
-- Rollback: supabase/rollback/789_nearby_merchants_rollback.sql

CREATE OR REPLACE FUNCTION public.nearby_merchants(
  p_latitude numeric,
  p_longitude numeric,
  p_limit integer DEFAULT 20
)
RETURNS TABLE (
  id uuid,
  name text,
  "type" text,
  description text,
  logo_url text,
  cover_url text,
  address text,
  latitude numeric,
  longitude numeric,
  rating numeric,
  total_reviews integer,
  delivery_fee numeric,
  min_order numeric,
  delivery_time_min integer,
  is_open boolean,
  is_featured boolean,
  distance_km numeric,
  categories text[]
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $fn$
  SELECT s.id,
         s.name,
         s.type,
         s.description,
         s.logo_url,
         s.cover_url,
         s.address,
         s.latitude,
         s.longitude,
         s.rating,
         s.total_reviews,
         s.delivery_fee,
         s.min_order,
         s.delivery_time_min,
         s.is_open,
         s.is_featured,
         -- 789 review: rounding is for display only. The ORDER BY below uses
         -- the raw s.distance_km, so two shops that both show 1.0 km still sort
         -- by their real distance, and the reach comparison is never rounded.
         round(s.distance_km, 2) AS distance_km,
         s.categories
    FROM (
      SELECT v.id,
             v.name,
             v.type,
             v.description,
             v.logo_url,
             v.cover_url,
             v.address,
             v.latitude,
             v.longitude,
             v.rating,
             v.total_reviews,
             v.delivery_fee,
             v.min_order,
             v.delivery_time_min,
             v.is_open,
             v.is_featured,
             public.haversine_km(
               p_latitude::double precision, p_longitude::double precision,
               v.latitude::double precision, v.longitude::double precision)::numeric AS distance_km,
             COALESCE(c.categories, ARRAY[]::text[]) AS categories
        FROM public.merchants_public v
        CROSS JOIN LATERAL (
          SELECT COALESCE(
                   (SELECT max(dz.radius_km) FROM public.delivery_zones dz
                     WHERE dz.merchant_id = v.id AND dz.is_active),
                   (SELECT mp.max_delivery_radius_km FROM public.merchant_profiles mp
                     WHERE mp.merchant_id = v.id AND mp.is_active
                     ORDER BY mp.updated_at DESC NULLS LAST
                     LIMIT 1),
                   (SELECT ps.default_max_delivery_radius_km FROM public.platform_settings ps
                     WHERE ps.id = 'default'),
                   15) AS reach_km
        ) r
        -- 789: the widest reach ANY shop declares, used only to reject rows with
        -- cheap numeric comparisons before a haversine is computed for them. It
        -- can never exclude a shop the exact reach test below would keep.
        CROSS JOIN LATERAL (
          SELECT GREATEST(
                   COALESCE((SELECT max(dz.radius_km) FROM public.delivery_zones dz
                              WHERE dz.is_active), 0::numeric),
                   COALESCE((SELECT max(mp.max_delivery_radius_km) FROM public.merchant_profiles mp
                              WHERE mp.is_active), 0::numeric),
                   COALESCE((SELECT ps.default_max_delivery_radius_km FROM public.platform_settings ps
                              WHERE ps.id = 'default'), 15::numeric)
                 ) AS max_reach
        ) b
        LEFT JOIN LATERAL (
          SELECT array_agg(DISTINCT pr.category ORDER BY pr.category) AS categories
            FROM public.products pr
           WHERE pr.merchant_id = v.id
             AND pr.is_available IS TRUE
             AND pr.category IS NOT NULL
             AND btrim(pr.category) <> ''
        ) c ON TRUE
       WHERE p_latitude IS NOT NULL AND p_longitude IS NOT NULL
         AND p_latitude BETWEEN -90 AND 90
         AND p_longitude BETWEEN -180 AND 180
         AND v.latitude IS NOT NULL AND v.longitude IS NOT NULL
         AND abs(v.latitude - p_latitude) <= b.max_reach / 111.0
         -- 789 review: measure the shorter arc, so two pins a few km apart on
         -- either side of the antimeridian are not dropped by the box. The
         -- exact haversine below already handles the wrap.
         AND LEAST(abs(v.longitude - p_longitude), 360 - abs(v.longitude - p_longitude))
               <= b.max_reach / (111.0 * GREATEST(cos(radians(p_latitude::double precision))::numeric, 0.01))
         AND public.haversine_km(
               p_latitude::double precision, p_longitude::double precision,
               v.latitude::double precision, v.longitude::double precision) <= r.reach_km
    ) s
   ORDER BY s.is_open DESC, s.distance_km ASC, s.rating DESC, s.id
   LIMIT GREATEST(1, LEAST(COALESCE(p_limit, 20), 50));
$fn$;

REVOKE ALL ON FUNCTION public.nearby_merchants(numeric, numeric, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.nearby_merchants(numeric, numeric, integer) TO anon, authenticated;

-- ─── postchecks ──────────────────────────────────────────────────────────
DO $apply$
BEGIN
  IF to_regprocedure('public.nearby_merchants(numeric,numeric,integer)') IS NULL THEN
    RAISE EXCEPTION '789: nearby_merchants was not created';
  END IF;
  IF NOT has_function_privilege('anon','public.nearby_merchants(numeric,numeric,integer)','EXECUTE') THEN
    RAISE EXCEPTION '789: anon cannot execute nearby_merchants - a signed-out visitor still sees nothing';
  END IF;
  IF NOT has_function_privilege('authenticated','public.nearby_merchants(numeric,numeric,integer)','EXECUTE') THEN
    RAISE EXCEPTION '789: authenticated cannot execute nearby_merchants';
  END IF;
  IF EXISTS (
    SELECT 1 FROM pg_proc p, aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) a
     WHERE p.oid = 'public.nearby_merchants(numeric,numeric,integer)'::regprocedure
       AND a.grantee = 0 AND a.privilege_type = 'EXECUTE'
  ) THEN
    RAISE EXCEPTION '789: nearby_merchants is executable by PUBLIC';
  END IF;
  -- The five token checks that stood here asked whether the body the database now
  -- holds carries text this file itself writes: merchants_public, delivery_zones,
  -- default_max_delivery_radius_km, the ORDER BY, and round(s.distance_km, 2).
  -- Nothing below 789 in the chain defines nearby_merchants - 789 is the file that
  -- creates it - so there is no pre-image for those tokens to differ from, and a
  -- check that cannot fail is the defect tool/check_postcheck_tokens.py names.
  -- Which body sits at this number is a question for the chain pin, not for this file.
  --
  -- The rule, for the next file that reads this: capture a pre-image where a later
  -- migration re-emits a body an earlier one installed. Where this file is the only
  -- emitter there is no pre-image to capture, and the block must assert a property of
  -- the deployed object rather than a substring of the file it has just written.
  --
  -- Review: rounding is display only. If the rounded value ever becomes the
  -- sort key, two shops 4 m apart stop ordering by distance.
  --
  -- What is left asks the catalog, which is the part the file cannot state for itself.
  IF NOT (SELECT p.prosecdef FROM pg_proc p
           WHERE p.oid = 'public.nearby_merchants(numeric,numeric,integer)'::regprocedure) THEN
    RAISE EXCEPTION '789: nearby_merchants is no longer SECURITY DEFINER - it would read merchants_public as the invoker and demo hiding depends on the definer';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p
     WHERE p.oid = 'public.nearby_merchants(numeric,numeric,integer)'::regprocedure
       AND EXISTS (SELECT 1 FROM unnest(COALESCE(p.proconfig, '{}'::text[])) c
                    WHERE c LIKE 'search_path=%')
  ) THEN
    RAISE EXCEPTION '789: nearby_merchants has no pinned search_path - a caller-controlled path can shadow merchants_public';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_proc p, unnest(p.proargnames) n
              WHERE p.oid = 'public.nearby_merchants(numeric,numeric,integer)'::regprocedure
                AND n = 'reach_km') THEN
    RAISE EXCEPTION '789: nearby_merchants publishes reach_km - that is a private shop setting';
  END IF;
  -- the existing name search must still be exactly what it was
  IF to_regprocedure('public.search_merchants_ar(text,integer)') IS NULL THEN
    RAISE EXCEPTION '789: search_merchants_ar is missing';
  END IF;
END
$apply$;

NOTIFY pgrst, 'reload schema';
