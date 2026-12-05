-- 755: top-rated merchants in the customer's area, ranked from delivered-order
-- reviews only (Delwaqty ideas batch 3, #2: «الأعلى تقييماً في منطقتك»).
--
-- Why this exists (V1-047, verified on live master 794f6a33):
--   * The old auto-provision (archive 118) INSERTed every new merchant with
--     rating = 5.0. handle_new_user no longer provisions at all (475) and
--     resolve_my_merchant now provisions with rating = 0 (406), BUT merchants
--     provisioned before 406 still carry rating = 5.0 with total_reviews = 0:
--     the rating engine (_sync_merchant_rating, 545) only rewrites
--     rating/total_reviews when a review row changes, so a shop with no
--     reviews keeps its 5.0 forever. Seed data (archive 003) also writes
--     ratings directly, independent of the reviews table.
--   * The existing "recommended" tab trusts merchants.rating directly
--     (rating >= 4.0, no minimum count, no area scope, no delivered-order
--     check), so a legacy 5.0/0-review shop tops it.
-- This migration fixes both halves:
--   §1 backfills merchants.rating/total_reviews from the reviews table
--      (the _sync_merchant_rating formula), correcting legacy fake 5.0s.
--   §2 adds top_rated_merchants(), which recomputes the average and the
--      count from reviews on every call and never trusts the columns.
-- NO top-level BEGIN/COMMIT: the applier owns the transaction.

-- A0: prerequisites. Fail loudly instead of half-applying.
DO $a0$
BEGIN
  IF to_regclass('public.merchants') IS NULL
     OR to_regclass('public.reviews') IS NULL
     OR to_regclass('public.orders') IS NULL THEN
    RAISE EXCEPTION '755 requires the merchants, reviews and orders tables';
  END IF;
  IF to_regprocedure('public._sync_merchant_rating()') IS NULL THEN
    RAISE EXCEPTION '755 requires _sync_merchant_rating() (the rating engine)';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'merchants'
                    AND column_name IN ('is_demo', 'is_demo_hidden')) THEN
    RAISE EXCEPTION '755 requires merchants.is_demo and merchants.is_demo_hidden (726)';
  END IF;
  IF to_regprocedure('public.top_rated_merchants(double precision, double precision, double precision, integer, integer)') IS NOT NULL THEN
    RAISE EXCEPTION '755: top_rated_merchants() already exists; refusing to overwrite an unknown body';
  END IF;
END $a0$;

-- §1: backfill. Recompute rating/total_reviews from merchant reviews only
-- (product_id IS NULL), exactly the _sync_merchant_rating formula. Only rows
-- whose stored values differ are touched, so correct rows are a no-op and
-- legacy fake 5.0 rows are corrected. Idempotent. The
-- merchants_guard_sensitive_fields trigger blocks authenticated/anon from
-- changing rating/total_reviews, but this runs as the applier (postgres),
-- so the trigger does not fire for it.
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

-- §2: the ranking RPC. Recomputes from reviews on every call; never trusts
-- merchants.rating/total_reviews. Returns only public merchant fields
-- (no phone, no email, no owner). SECURITY DEFINER so it can read the
-- merchants table (including is_demo/is_demo_hidden) regardless of the
-- caller's RLS; the result is public data, the same as merchants_public.
CREATE OR REPLACE FUNCTION public.top_rated_merchants(
  p_lat double precision,
  p_lon double precision,
  p_radius_km double precision DEFAULT 15,
  p_min_reviews integer DEFAULT 3,
  p_limit integer DEFAULT 10
)
RETURNS TABLE (
  merchant_id uuid,
  name text,
  type text,
  image_url text,
  rating numeric,
  review_count bigint,
  delivered_orders bigint,
  distance_km double precision,
  is_open boolean,
  delivery_fee numeric
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF p_lat IS NULL OR p_lon IS NULL
     OR p_lat < -90 OR p_lat > 90 OR p_lon < -180 OR p_lon > 180 THEN
    RAISE EXCEPTION 'top_rated_merchants: a valid customer position is required';
  END IF;
  IF p_radius_km IS NULL OR p_radius_km <= 0 THEN
    RAISE EXCEPTION 'top_rated_merchants: p_radius_km must be positive';
  END IF;
  IF p_min_reviews IS NULL OR p_min_reviews < 1 THEN
    RAISE EXCEPTION 'top_rated_merchants: p_min_reviews must be >= 1';
  END IF;
  IF p_limit IS NULL OR p_limit < 1 THEN
    RAISE EXCEPTION 'top_rated_merchants: p_limit must be >= 1';
  END IF;

  RETURN QUERY
  WITH agg AS (
    SELECT
      m.id AS id,
      m.name AS name,
      m.type AS type,
      m.logo_url AS image_url,
      m.is_open AS is_open,
      m.delivery_fee AS delivery_fee,
      round(avg(r.rating)::numeric, 1) AS rating,
      count(r.id) AS review_count,
      (SELECT count(*)
         FROM public.orders o
        WHERE o.merchant_id = m.id AND o.status = 'delivered') AS delivered_orders,
      -- Haversine, mirroring the app's haversineKm (6371.0088 km earth
      -- radius, asin clamped to 1). Matches discovery_distance.dart.
      (6371.0088 * 2 * asin(LEAST(1.0, sqrt(
        power(sin(radians(m.latitude - p_lat) / 2), 2) +
        cos(radians(p_lat)) * cos(radians(m.latitude)) *
        power(sin(radians(m.longitude - p_lon) / 2), 2)
      ))))::double precision AS distance_km
    FROM public.merchants m
    JOIN public.reviews r
      ON r.merchant_id = m.id AND r.product_id IS NULL
    WHERE m.status = 'active'
      AND NOT COALESCE(m.is_demo, false)
      AND NOT COALESCE(m.is_demo_hidden, false)
      AND m.latitude IS NOT NULL AND m.longitude IS NOT NULL
      AND NOT (m.latitude = 0 AND m.longitude = 0)
    GROUP BY m.id, m.name, m.type, m.logo_url, m.is_open, m.delivery_fee,
             m.latitude, m.longitude
  )
  SELECT
    a.id, a.name, a.type, a.image_url, a.rating, a.review_count,
    a.delivered_orders, a.distance_km, a.is_open, a.delivery_fee
  FROM agg a
  WHERE a.review_count >= p_min_reviews
    AND a.delivered_orders >= 1
    AND a.distance_km <= p_radius_km
  ORDER BY a.rating DESC, a.review_count DESC, a.delivered_orders DESC, a.id ASC
  LIMIT p_limit;
END;
$function$;

REVOKE ALL ON FUNCTION public.top_rated_merchants(double precision, double precision, double precision, integer, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.top_rated_merchants(double precision, double precision, double precision, integer, integer) TO anon, authenticated;
