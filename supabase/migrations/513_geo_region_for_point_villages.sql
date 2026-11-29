-- 513: geo_region_for_point uses the village/area polygons added by 505-512.
-- Same signature, same output columns, same ACL (CREATE OR REPLACE keeps grants).
--   1) deepest polygon (up to level p_max_depth: 1 governorate, 2 markaz/district, 3 village/area) that contains the point -> HIGH
--   2) a markaz/district/new_city/governorate polygon contains it and p_max_depth >= 3:
--      nearest village/area polygon of THAT unit within 2 km -> MEDIUM (distance returned),
--      otherwise the containing unit itself (HIGH)
--   3) outside every polygon: nearest district-level-or-higher polygon within p_tolerance_m
--      -> MEDIUM, else nearest governorate -> LOW
-- The old 25 km nearest-centroid village guess is gone: it could name a village far away.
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
   ORDER BY b.level DESC
   LIMIT 1;

  IF v_region_id IS NOT NULL THEN
    v_conf := 'HIGH';
    v_dist := 0;

    -- (2) inside a unit above village level: nearest village/area polygon of that unit within 2 km
    IF v_level < 3 AND p_max_depth >= 3 THEN
      SELECT b3.region_id,
             ST_Distance(b3.geometry::geography, v_pt::geography)
        INTO v_child_id, v_child_dist
        FROM public.geo_admin_boundaries b3
        JOIN public.regions r ON r.id = b3.region_id
       WHERE b3.level = 3
         AND r.parent_region_id = v_region_id
         AND ST_DWithin(b3.geometry, v_pt, 2000.0 / 111320.0)
         AND ST_DWithin(b3.geometry::geography, v_pt::geography, 2000.0)
       ORDER BY ST_Distance(b3.geometry::geography, v_pt::geography)
       LIMIT 1;
      IF v_child_id IS NOT NULL THEN
        v_region_id := v_child_id;
        v_dist := v_child_dist;
        v_conf := 'MEDIUM';
      END IF;
    END IF;
  ELSE
    -- (3a) nearest unit above village level within tolerance (GPS noise / snapping)
    SELECT b.region_id,
           ST_Distance(b.geometry::geography, v_pt::geography)
      INTO v_region_id, v_dist
      FROM public.geo_admin_boundaries b
     WHERE b.level < 3
       AND ST_DWithin(b.geometry, v_pt, p_tolerance_m / 111320.0)
     ORDER BY ST_Distance(b.geometry::geography, v_pt::geography)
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
       ORDER BY ST_Distance(ST_PointOnSurface(b.geometry)::geography, v_pt::geography)
       LIMIT 1;
      v_conf := 'LOW';
    END IF;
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
