-- Rollback for 513: restores the prod pre-images of geo_region_for_point and _point_region_id (captured 2026-11-30 before 513).
-- No BEGIN/COMMIT.
CREATE OR REPLACE FUNCTION public.geo_region_for_point(p_lat double precision, p_lon double precision, p_max_depth integer DEFAULT 2, p_tolerance_m double precision DEFAULT 25000)
 RETURNS TABLE(region_id uuid, code text, name_ar text, name_en text, type text, parent_region_id uuid, governorate_id uuid, governorate_code text, governorate_name_ar text, governorate_name_en text, confidence text, distance_m double precision)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_pt geometry;
  v_region_id uuid;
  v_region_type text;
  v_conf text;
  v_dist double precision;
  v_child_id uuid;
  v_child_dist double precision;
  v_child_type text;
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
  SELECT b.region_id
    INTO v_region_id
    FROM public.geo_admin_boundaries b
   WHERE ST_Contains(b.geometry, v_pt)
   ORDER BY b.level DESC
   LIMIT 1;

  IF v_region_id IS NOT NULL THEN
    v_conf := 'HIGH';
    v_dist := 0;
  ELSE
    -- (2) nearest boundary within tolerance (GPS noise / snapping).
    -- geometry bbox prefilter in degrees (m/111320), exact order in meters.
    SELECT b.region_id,
           ST_Distance(b.geometry::geography, v_pt::geography)
      INTO v_region_id, v_dist
      FROM public.geo_admin_boundaries b
     WHERE ST_DWithin(b.geometry, v_pt, p_tolerance_m / 111320.0)
     ORDER BY ST_Distance(b.geometry::geography, v_pt::geography)
     LIMIT 1;
    IF v_region_id IS NOT NULL THEN
      v_conf := 'MEDIUM';
    ELSE
      -- (3) nearest governorate centroid fallback (Option E, LOW)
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

  SELECT r.type INTO v_region_type
    FROM public.regions r
   WHERE r.id = v_region_id;

  -- (4) centroid refinement to child granularity (optional, HIGH/MEDIUM only)
  IF p_max_depth >= 3
     AND v_conf IN ('HIGH','MEDIUM')
     AND v_region_type IN ('governorate','markaz','district','new_city') THEN
    SELECT r.id, r.type,
           ST_Distance(
             ST_SetSRID(
               ST_MakePoint(
                 (r.metadata->>'lon')::double precision,
                 (r.metadata->>'lat')::double precision), 4326)::geography,
             v_pt::geography)
      INTO v_child_id, v_child_type, v_child_dist
      FROM public.regions r
     WHERE r.parent_region_id = v_region_id
       AND r.type IN ('markaz','district','city','village','new_city','area')
       AND r.metadata->>'lat' IS NOT NULL
       AND r.metadata->>'lon' IS NOT NULL
     ORDER BY ST_Distance(
       ST_SetSRID(
         ST_MakePoint(
           (r.metadata->>'lon')::double precision,
           (r.metadata->>'lat')::double precision), 4326)::geography,
       v_pt::geography)
     LIMIT 1;

    IF v_child_id IS NOT NULL
       AND v_child_dist IS NOT NULL
       AND v_child_dist <= p_tolerance_m THEN
      v_region_id := v_child_id;
      v_region_type := v_child_type;
      v_dist := v_child_dist;
    END IF;
  END IF;

  -- (5) matched region + governorate ancestor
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
$function$
;

CREATE OR REPLACE FUNCTION public._point_region_id(p_lat double precision, p_lon double precision)
 RETURNS uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT (public.geo_region_for_point(p_lat, p_lon, 3)).region_id;
$function$
;
