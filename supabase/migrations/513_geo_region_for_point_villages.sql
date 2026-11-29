-- 513: geo_region_for_point uses the village/area polygons added by 505-512 and always
-- tries to name a village when the caller asks for depth 3.
-- Same signature, same output columns, same ACL (CREATE OR REPLACE keeps grants).
--   1) deepest polygon (up to level p_max_depth: 1 governorate, 2 markaz/district/new_city,
--      3 village/area) that contains the point -> HIGH. Ties: smaller area, then region_id.
--   2) the point is in (or, outside every polygon, snapped within p_tolerance_m to) a unit above
--      village level and p_max_depth >= 3: the NEAREST village/area polygon of that unit, with no
--      distance cap. Within 2 km -> MEDIUM, farther -> APPROX (distance_m says how far).
--      A unit with no village polygon is returned as is.
--      Inside a governorate polygon but in a gap between unit polygons: nearest unit of that governorate first.
--   3) outside every polygon and no unit within tolerance: nearest governorate -> LOW.
--   A match on a polygon shared by several villages (regions.metadata.shared_coordinates, e.g.
--   Kom El Nour / Kafr El Dalil) is reported as APPROX, never HIGH.
-- APPROX and LOW answers must be confirmed by the user in the app; they are never saved silently.
-- The old 25 km nearest-centroid village guess is gone: it could name a village far away.
-- SQL callers (merchant/provider/ride regions, KPIs, admin scope) ignore the confidence column, so
-- _point_region_id now never returns an APPROX village: for APPROX it returns the containing unit
-- (the village's parent). Only the app, with the user's confirmation, may pick an APPROX village.
-- No BEGIN/COMMIT: the runner wraps the file. Callers (unchanged): _point_region_id (-> _merchant_region_id,
-- _provider_region_id, _ride_region, platform KPI functions) and the Dart RPC call in
-- supabase_region_data_source.dart.
CREATE OR REPLACE FUNCTION public.geo_region_for_point(
  p_lat double precision,
  p_lon double precision,
  p_max_depth integer DEFAULT 2,
  p_tolerance_m double precision DEFAULT 25000)
RETURNS TABLE(region_id uuid, code text, name_ar text, name_en text, type text,
              parent_region_id uuid, governorate_id uuid, governorate_code text,
              governorate_name_ar text, governorate_name_en text,
              confidence text, distance_m double precision)
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_pt geometry;
  v_region_id uuid;
  v_level integer;
  v_conf text;
  v_dist double precision;
  v_child_id uuid;
  v_child_dist double precision;
BEGIN
  IF p_lat IS NULL OR p_lon IS NULL
     OR p_lat < -90 OR p_lat > 90 OR p_lon < -180 OR p_lon > 180 THEN
    RETURN QUERY SELECT
      NULL::uuid, NULL::text, NULL::text, NULL::text, NULL::text,
      NULL::uuid, NULL::uuid, NULL::text, NULL::text, NULL::text,
      'INVALID', NULL::double precision;
    RETURN;
  END IF;

  v_pt := ST_SetSRID(ST_MakePoint(p_lon, p_lat), 4326);

  -- (1) point-in-polygon: deepest contained boundary
  SELECT b.region_id, b.level
    INTO v_region_id, v_level
    FROM public.geo_admin_boundaries b
   WHERE ST_Contains(b.geometry, v_pt)
     AND b.level <= GREATEST(p_max_depth, 1)
   ORDER BY b.level DESC, ST_Area(b.geometry) ASC, b.region_id
   LIMIT 1;

  IF v_region_id IS NOT NULL THEN
    v_conf := 'HIGH';
    v_dist := 0;
  ELSE
    -- (3a) nearest unit above village level within tolerance (GPS noise / snapping).
    -- Degree prefilter widened by 1/cos(lat) so it never under-covers east-west, then exact meters.
    SELECT b.region_id, b.level,
           ST_Distance(b.geometry::geography, v_pt::geography)
      INTO v_region_id, v_level, v_dist
      FROM public.geo_admin_boundaries b
     WHERE b.level < 3
       AND ST_DWithin(b.geometry, v_pt, p_tolerance_m / (111320.0 * GREATEST(cos(radians(p_lat)), 0.05)))
       AND ST_DWithin(b.geometry::geography, v_pt::geography, p_tolerance_m)
     ORDER BY ST_Distance(b.geometry::geography, v_pt::geography), b.level DESC, b.region_id
     LIMIT 1;
    IF v_region_id IS NOT NULL THEN
      v_conf := 'MEDIUM';
    ELSE
      -- (3b) nearest governorate centroid fallback (LOW)
      SELECT b.region_id,
             ST_Distance(ST_PointOnSurface(b.geometry)::geography, v_pt::geography)
        INTO v_region_id, v_dist
        FROM public.geo_admin_boundaries b
       WHERE b.level = 1
       ORDER BY ST_Distance(ST_PointOnSurface(b.geometry)::geography, v_pt::geography), b.region_id
       LIMIT 1;
      v_conf := 'LOW';
      v_level := NULL;
    END IF;
  END IF;

  -- (1b) inside a governorate polygon but in a gap between markaz/district polygons: take the
  -- nearest unit of that governorate (children of one governorate only, exact meters, no cap)
  IF v_region_id IS NOT NULL AND v_conf = 'HIGH' AND v_level = 1 AND p_max_depth >= 2 THEN
    SELECT b2.region_id, b2.level,
           ST_Distance(b2.geometry::geography, v_pt::geography)
      INTO v_child_id, v_level, v_child_dist
      FROM public.regions r
      JOIN public.geo_admin_boundaries b2 ON b2.region_id = r.id AND b2.level = 2
     WHERE r.parent_region_id = v_region_id
     ORDER BY ST_Distance(b2.geometry::geography, v_pt::geography), b2.region_id
     LIMIT 1;
    IF v_child_id IS NOT NULL THEN
      v_region_id := v_child_id;
      v_dist := v_child_dist;
      v_conf := 'MEDIUM';
    ELSE
      v_level := 1;
    END IF;
  END IF;

  -- (2) village/area of the unit: nearest polygon, no cap (children of one unit only, so the
  -- exact geography distance is cheap and needs no degree prefilter).
  IF v_region_id IS NOT NULL AND v_conf IN ('HIGH', 'MEDIUM') AND v_level < 3 AND p_max_depth >= 3 THEN
    SELECT b3.region_id,
           ST_Distance(b3.geometry::geography, v_pt::geography)
      INTO v_child_id, v_child_dist
      FROM public.regions r
      JOIN public.geo_admin_boundaries b3 ON b3.region_id = r.id AND b3.level = 3
     WHERE r.parent_region_id = v_region_id
     ORDER BY ST_Distance(b3.geometry::geography, v_pt::geography), b3.region_id
     LIMIT 1;
    IF v_child_id IS NOT NULL THEN
      v_region_id := v_child_id;
      v_dist := v_child_dist;
      v_conf := CASE WHEN v_child_dist <= 2000 THEN 'MEDIUM' ELSE 'APPROX' END;
    END IF;
  END IF;

  -- a polygon shared by several villages cannot tell which one the point is in
  IF v_conf = 'HIGH' AND EXISTS (
       SELECT 1 FROM public.regions r
        WHERE r.id = v_region_id AND r.metadata->>'shared_coordinates' = 'true') THEN
    v_conf := 'APPROX';
  END IF;

  IF v_region_id IS NULL THEN
    RETURN QUERY SELECT
      NULL::uuid, NULL::text, NULL::text, NULL::text, NULL::text,
      NULL::uuid, NULL::uuid, NULL::text, NULL::text, NULL::text,
      'UNVERIFIED', NULL::double precision;
    RETURN;
  END IF;

  -- matched region + governorate ancestor
  RETURN QUERY
  WITH RECURSIVE chain AS (
    SELECT r.id, r.parent_region_id, r.code, r.type, r.name_ar, r.name_en,
           1 AS depth
      FROM public.regions r
     WHERE r.id = v_region_id
    UNION ALL
    SELECT r.id, r.parent_region_id, r.code, r.type, r.name_ar, r.name_en,
           c.depth + 1
      FROM public.regions r
      JOIN chain c ON r.id = c.parent_region_id
     WHERE c.depth < 10
  ),
  gov AS (
    SELECT ch.id, ch.code, ch.name_ar, ch.name_en FROM chain ch
     WHERE ch.type = 'governorate' LIMIT 1
  ),
  country AS (
    SELECT ch.id, ch.code, ch.name_ar, ch.name_en FROM chain ch
     WHERE ch.type = 'country' LIMIT 1
  )
  SELECT ch.id, ch.code, ch.name_ar, ch.name_en, ch.type, ch.parent_region_id,
         COALESCE((SELECT g.id FROM gov g), (SELECT c0.id FROM country c0)),
         COALESCE((SELECT g.code FROM gov g), (SELECT c0.code FROM country c0)),
         COALESCE((SELECT g.name_ar FROM gov g), (SELECT c0.name_ar FROM country c0)),
         COALESCE((SELECT g.name_en FROM gov g), (SELECT c0.name_en FROM country c0)),
         v_conf, v_dist
    FROM chain ch
   WHERE ch.depth = 1;
END;
$function$;

-- SQL callers must never persist an APPROX village (the nearest village can be far away).
CREATE OR REPLACE FUNCTION public._point_region_id(p_lat double precision, p_lon double precision)
RETURNS uuid
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT CASE WHEN g.confidence = 'APPROX' AND g.type IN ('village', 'area')
              THEN g.parent_region_id
              ELSE g.region_id END
    FROM public.geo_region_for_point(p_lat, p_lon, 3) g;
$function$;
