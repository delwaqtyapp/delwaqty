-- 957: update_my_provider_profile. Migration number assigned by Main.
-- Own-profile write path for providers. 556 removed authenticated SELECT on
-- service_providers, so a direct UPDATE ... WHERE fails with 42501 and no
-- client code writes the table. This definer RPC is the one supported path.
--
-- Editable: name, description, profile_image_url, city, latitude, longitude, tags.
-- Partial update: a NULL argument leaves the column alone.
-- Untouched: id, user_id, category_type, is_verified, rating, rating_count,
-- hourly_rate, fixed_price_*, is_available (409 trigger also locks most of these).
-- Not included (separate item): phone and contact details.
--
-- Dispatch: a provider's region comes from latitude/longitude through
-- _provider_region_id -> _point_region_id. Moving into another region (or into
-- or out of no region) changes admin scope and dispatch, so it is refused with
-- REGION_CHANGE_NEEDS_ADMIN. Moves inside the same region are allowed.
DO $pre957$
BEGIN
  IF to_regprocedure('public._point_region_id(double precision,double precision)') IS NULL THEN
    RAISE EXCEPTION '957 precondition: _point_region_id missing';
  END IF;
  IF (SELECT count(*) FROM information_schema.columns
       WHERE table_schema='public' AND table_name='service_providers'
         AND column_name IN ('name','description','profile_image_url','city','latitude','longitude','tags','updated_at','user_id')) <> 9 THEN
    RAISE EXCEPTION '957 precondition: service_providers columns missing';
  END IF;
END
$pre957$;

CREATE OR REPLACE FUNCTION public.update_my_provider_profile(
  p_name text DEFAULT NULL,
  p_description text DEFAULT NULL,
  p_profile_image_url text DEFAULT NULL,
  p_city text DEFAULT NULL,
  p_latitude double precision DEFAULT NULL,
  p_longitude double precision DEFAULT NULL,
  p_tags text[] DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_row public.service_providers%ROWTYPE;
  v_name text := btrim(p_name);
  v_lat double precision;
  v_lon double precision;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;

  SELECT * INTO v_row FROM public.service_providers
   WHERE user_id = v_uid ORDER BY created_at LIMIT 1 FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_PROVIDER_PROFILE');
  END IF;

  IF p_name IS NOT NULL AND (v_name = '' OR char_length(v_name) > 120) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_NAME');
  END IF;
  IF p_description IS NOT NULL AND char_length(p_description) > 2000 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_DESCRIPTION');
  END IF;
  IF p_profile_image_url IS NOT NULL AND char_length(p_profile_image_url) > 2048 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_IMAGE_URL');
  END IF;
  IF p_city IS NOT NULL AND char_length(btrim(p_city)) > 120 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_CITY');
  END IF;
  IF p_tags IS NOT NULL AND coalesce(cardinality(p_tags), 0) > 30 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_TAGS');
  END IF;
  IF (p_latitude IS NULL) <> (p_longitude IS NULL) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_LOCATION');
  END IF;
  IF p_latitude IS NOT NULL AND (p_latitude NOT BETWEEN -90 AND 90
      OR p_longitude NOT BETWEEN -180 AND 180
      OR p_latitude = 'NaN'::float8 OR p_longitude = 'NaN'::float8) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_LOCATION');
  END IF;

  v_lat := coalesce(p_latitude, v_row.latitude);
  v_lon := coalesce(p_longitude, v_row.longitude);

  IF p_latitude IS NOT NULL
     AND public._point_region_id(v_lat, v_lon)
         IS DISTINCT FROM public._point_region_id(v_row.latitude, v_row.longitude) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REGION_CHANGE_NEEDS_ADMIN');
  END IF;

  UPDATE public.service_providers
     SET name = coalesce(v_name, name),
         description = coalesce(p_description, description),
         profile_image_url = coalesce(p_profile_image_url, profile_image_url),
         city = coalesce(nullif(btrim(p_city), ''), city),
         latitude = v_lat,
         longitude = v_lon,
         tags = coalesce(p_tags, tags),
         updated_at = now()
   WHERE id = v_row.id;

  RETURN jsonb_build_object('ok', true, 'provider_id', v_row.id);
END;
$function$;

REVOKE ALL ON FUNCTION public.update_my_provider_profile(text,text,text,text,double precision,double precision,text[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_my_provider_profile(text,text,text,text,double precision,double precision,text[]) TO authenticated;
