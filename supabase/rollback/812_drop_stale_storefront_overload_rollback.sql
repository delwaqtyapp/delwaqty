-- Rollback for 812: restore the 11-argument overload of update_my_storefront
-- exactly as 479 left it (same prosrc, same grants).
--
-- A dropped function loses its ACL, and a re-created one grants EXECUTE to
-- PUBLIC by default, so the revoke/grant below are part of the restore, not
-- decoration.
CREATE OR REPLACE FUNCTION public.update_my_storefront(p_name text DEFAULT NULL::text, p_description text DEFAULT NULL::text, p_logo_url text DEFAULT NULL::text, p_cover_url text DEFAULT NULL::text, p_phone text DEFAULT NULL::text, p_address text DEFAULT NULL::text, p_latitude double precision DEFAULT NULL::double precision, p_longitude double precision DEFAULT NULL::double precision, p_delivery_fee numeric DEFAULT NULL::numeric, p_min_order numeric DEFAULT NULL::numeric, p_delivery_time_min integer DEFAULT NULL::integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_merchant uuid;
BEGIN
  v_merchant := public.resolve_my_merchant();
  IF v_merchant IS NULL THEN
    RAISE EXCEPTION 'No merchant store for this account';
  END IF;

  -- 479: the guard trigger only blocks clients (current_user authenticated/anon);
  -- this SECURITY DEFINER function runs as the owner, so enforce the same rule here.
  IF NOT public.is_admin() AND EXISTS (
    SELECT 1 FROM public.merchants m
     WHERE m.id = v_merchant
       AND ((p_delivery_fee IS NOT NULL AND p_delivery_fee IS DISTINCT FROM m.delivery_fee)
         OR (p_min_order IS NOT NULL AND p_min_order IS DISTINCT FROM m.min_order)
         OR (p_delivery_time_min IS NOT NULL AND p_delivery_time_min IS DISTINCT FROM m.delivery_time_min)
         )
  ) THEN
    RAISE EXCEPTION 'delivery_fee, min_order, delivery_time_min and type are managed by the admin RPCs'
      USING ERRCODE = '42501';
  END IF;

  IF p_name IS NOT NULL AND btrim(p_name) = '' THEN
    RAISE EXCEPTION 'Store name cannot be empty';
  END IF;

  -- COALESCE keeps every field optional so the caller can PATCH one
  -- value without resending the whole storefront.
  UPDATE public.merchants
     SET name = COALESCE(NULLIF(btrim(p_name), ''), name),
         description = COALESCE(p_description, description),
         logo_url = COALESCE(p_logo_url, logo_url),
         cover_url = COALESCE(p_cover_url, cover_url),
         phone = COALESCE(p_phone, phone),
         address = COALESCE(p_address, address),
         latitude = COALESCE(p_latitude, latitude),
         longitude = COALESCE(p_longitude, longitude),
         delivery_fee = COALESCE(p_delivery_fee, delivery_fee),
         min_order = COALESCE(p_min_order, min_order),
         delivery_time_min = COALESCE(p_delivery_time_min, delivery_time_min),
         updated_at = now()
   WHERE id = v_merchant;

  -- Return the stored row, not the inputs.
  RETURN (
    SELECT jsonb_build_object(
      'id', m.id, 'name', m.name, 'description', m.description,
      'logo_url', m.logo_url, 'cover_url', m.cover_url,
      'phone', m.phone, 'address', m.address,
      'latitude', m.latitude, 'longitude', m.longitude,
      'delivery_fee', m.delivery_fee, 'min_order', m.min_order,
      'delivery_time_min', m.delivery_time_min
    )
    FROM public.merchants m
    WHERE m.id = v_merchant
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.update_my_storefront(
  text, text, text, text, text, text,
  double precision, double precision, numeric, numeric, integer
) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION public.update_my_storefront(
  text, text, text, text, text, text,
  double precision, double precision, numeric, numeric, integer
) TO authenticated, postgres, service_role;
