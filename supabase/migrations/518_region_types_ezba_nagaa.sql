-- 518: two new region types, ezba (عزبة) and nagaa (نجع). The app understands them since #243 (master 3ebf033c);
-- APPLY ONLY AFTER that app version is released, because older apps show an unknown type as Country.
-- Order inside this file: (1) widen regions_type_check, (2) admin_upsert_region accepts the types and puts their
-- boundary at level 3, (3) _point_region_id treats them like village/area for the APPROX downgrade,
-- (4) retype by name prefix: 'عزب%' (ezba, incl. run-together forms such as عزبالخليج) and 'نجع%' (nagaa), only rows now typed
-- village or area. Old values go to regions_name_fix_backup (batch 518). Ids, codes, parents and names do not change.
-- Idempotent. No BEGIN/COMMIT: the runner wraps the file.
ALTER TABLE public.regions DROP CONSTRAINT IF EXISTS regions_type_check;
ALTER TABLE public.regions ADD CONSTRAINT regions_type_check CHECK (type = ANY (ARRAY[
  'country','governorate','markaz','district','city','village','new_city','area','ezba','nagaa']::text[]));

CREATE OR REPLACE FUNCTION public.admin_upsert_region(p_id uuid DEFAULT NULL::uuid, p_parent_region_id uuid DEFAULT NULL::uuid, p_type text DEFAULT 'village'::text, p_name_ar text DEFAULT ''::text, p_name_en text DEFAULT NULL::text, p_lat double precision DEFAULT NULL::double precision, p_lon double precision DEFAULT NULL::double precision, p_radius_km double precision DEFAULT 3.0)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_id uuid;
  v_code text;
  v_level integer;
  v_radius_m double precision;
  v_meta jsonb;
BEGIN
  IF NOT public._is_country_admin_uid(auth.uid()) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;

  IF p_type NOT IN (
    'governorate', 'markaz', 'district', 'city', 'village', 'new_city', 'area',
    'ezba', 'nagaa'
  ) THEN
    RAISE EXCEPTION 'INVALID_REGION_TYPE';
  END IF;

  IF btrim(COALESCE(p_name_ar, '')) = '' THEN
    RAISE EXCEPTION 'NAME_AR_REQUIRED';
  END IF;

  v_radius_m := LEAST(GREATEST(COALESCE(p_radius_km, 3.0), 0.3), 50.0) * 1000.0;
  v_meta := jsonb_strip_nulls(jsonb_build_object(
    'lat', p_lat,
    'lon', p_lon,
    'radius_km', COALESCE(p_radius_km, 3.0),
    'source', 'admin_curated'
  ));

  IF p_id IS NOT NULL AND EXISTS (SELECT 1 FROM public.regions WHERE id = p_id) THEN
    v_id := p_id;
    UPDATE public.regions
       SET parent_region_id = COALESCE(p_parent_region_id, parent_region_id),
           type = p_type,
           name_ar = btrim(p_name_ar),
           name_en = NULLIF(btrim(COALESCE(p_name_en, '')), ''),
           metadata = COALESCE(metadata, '{}'::jsonb) || v_meta,
           updated_at = now()
     WHERE id = v_id;
  ELSE
    v_id := COALESCE(p_id, gen_random_uuid());
    v_code := 'EG-CUSTOM-' || substr(replace(v_id::text, '-', ''), 1, 8);
    INSERT INTO public.regions (
      id, code, parent_region_id, country_code, type,
      name_ar, name_en, is_active, metadata
    ) VALUES (
      v_id,
      v_code,
      p_parent_region_id,
      'EG',
      p_type,
      btrim(p_name_ar),
      NULLIF(btrim(COALESCE(p_name_en, '')), ''),
      true,
      v_meta
    );
  END IF;

  IF p_lat IS NOT NULL AND p_lon IS NOT NULL THEN
    v_level := CASE p_type
      WHEN 'governorate' THEN 1
      WHEN 'markaz' THEN 2
      WHEN 'district' THEN 2
      WHEN 'city' THEN 3
      WHEN 'new_city' THEN 3
      WHEN 'village' THEN 3
      WHEN 'ezba' THEN 3
      WHEN 'nagaa' THEN 3
      ELSE 4
    END;

    INSERT INTO public.geo_admin_boundaries (
      region_id, level, geometry, source, source_ref
    ) VALUES (
      v_id,
      v_level,
      ST_Multi(
        ST_Buffer(
          ST_SetSRID(ST_MakePoint(p_lon, p_lat), 4326)::geography,
          v_radius_m
        )::geometry
      ),
      'admin_curated',
      v_id::text
    )
    ON CONFLICT (region_id, source, source_ref) DO UPDATE
      SET level = EXCLUDED.level,
          geometry = EXCLUDED.geometry;
  END IF;

  RETURN jsonb_build_object('ok', true, 'id', v_id);
END;
$function$;

CREATE OR REPLACE FUNCTION public._point_region_id(p_lat double precision, p_lon double precision)
 RETURNS uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT CASE WHEN g.confidence = 'APPROX' AND g.type IN ('village', 'area', 'ezba', 'nagaa')
              THEN g.parent_region_id
              ELSE g.region_id END
    FROM public.geo_region_for_point(p_lat, p_lon, 3) g;
$function$;

INSERT INTO public.regions_name_fix_backup (id, batch, old_name_ar, old_code, old_parent_region_id, old_type, old_metadata)
SELECT r.id, '518', r.name_ar, r.code, r.parent_region_id, r.type, r.metadata
  FROM public.regions r
 WHERE r.type IN ('village', 'area') AND (r.name_ar LIKE 'عزب%' OR r.name_ar LIKE 'نجع%')
   AND NOT EXISTS (SELECT 1 FROM public.regions_name_fix_backup b WHERE b.id = r.id AND b.batch = '518');

UPDATE public.regions
   SET type = CASE WHEN name_ar LIKE 'عزب%' THEN 'ezba' ELSE 'nagaa' END,
       updated_at = now()
 WHERE type IN ('village', 'area') AND (name_ar LIKE 'عزب%' OR name_ar LIKE 'نجع%');
