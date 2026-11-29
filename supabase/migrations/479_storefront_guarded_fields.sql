-- 479: close the update_my_storefront guard bypass.
-- merchants_guard_sensitive_fields only blocks when current_user is authenticated/anon,
-- but update_my_storefront is SECURITY DEFINER, so a merchant could change delivery_fee,
-- min_order, delivery_time_min and type of their own store through it. Both overloads now
-- reject a CHANGED value of those fields unless the caller is an admin. A resend of the
-- current value (what the merchant app does on save) still works.
-- NO top-level BEGIN/COMMIT: the applier owns the transaction.
DO $a0$
BEGIN
  IF (SELECT md5(prosrc) FROM pg_proc WHERE oid = 'public.update_my_storefront(text,text,text,text,text,text,double precision,double precision,numeric,numeric,integer)'::regprocedure) <> '1bd698f5c0683016472104db931b4fbe' THEN RAISE EXCEPTION '479: pre-image changed for 11-arg update_my_storefront'; END IF;
  IF (SELECT md5(prosrc) FROM pg_proc WHERE oid = 'public.update_my_storefront(text,text,text,text,text,text,double precision,double precision,numeric,numeric,integer,boolean,text)'::regprocedure) <> '9ffff4c58de690b9de5a0637563d6e0d' THEN RAISE EXCEPTION '479: pre-image changed for 13-arg update_my_storefront'; END IF;
END $a0$;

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

CREATE OR REPLACE FUNCTION public.update_my_storefront(p_name text DEFAULT NULL::text, p_description text DEFAULT NULL::text, p_logo_url text DEFAULT NULL::text, p_cover_url text DEFAULT NULL::text, p_phone text DEFAULT NULL::text, p_address text DEFAULT NULL::text, p_latitude double precision DEFAULT NULL::double precision, p_longitude double precision DEFAULT NULL::double precision, p_delivery_fee numeric DEFAULT NULL::numeric, p_min_order numeric DEFAULT NULL::numeric, p_delivery_time_min integer DEFAULT NULL::integer, p_is_open boolean DEFAULT NULL::boolean, p_type text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_merchant uuid;
BEGIN
  v_merchant := public.resolve_my_merchant();
  IF v_merchant IS NULL THEN
    RAISE EXCEPTION 'No merchant record found for caller';
  END IF;

  -- 479: the guard trigger only blocks clients (current_user authenticated/anon);
  -- this SECURITY DEFINER function runs as the owner, so enforce the same rule here.
  IF NOT public.is_admin() AND EXISTS (
    SELECT 1 FROM public.merchants m
     WHERE m.id = v_merchant
       AND ((p_delivery_fee IS NOT NULL AND p_delivery_fee IS DISTINCT FROM m.delivery_fee)
         OR (p_min_order IS NOT NULL AND p_min_order IS DISTINCT FROM m.min_order)
         OR (p_delivery_time_min IS NOT NULL AND p_delivery_time_min IS DISTINCT FROM m.delivery_time_min)
         OR (p_type IS NOT NULL AND btrim(p_type) <> '' AND btrim(p_type) IS DISTINCT FROM m.type))
  ) THEN
    RAISE EXCEPTION 'delivery_fee, min_order, delivery_time_min and type are managed by the admin RPCs'
      USING ERRCODE = '42501';
  END IF;

  IF p_name IS NOT NULL AND length(btrim(p_name)) = 0 THEN
    RAISE EXCEPTION 'Merchant name cannot be empty';
  END IF;

  UPDATE public.merchants
     SET name              = COALESCE(NULLIF(btrim(p_name), ''), name),
         description       = COALESCE(p_description, description),
         logo_url          = COALESCE(p_logo_url, logo_url),
         cover_url         = COALESCE(p_cover_url, cover_url),
         phone             = COALESCE(p_phone, phone),
         address           = COALESCE(p_address, address),
         latitude          = COALESCE(p_latitude, latitude),
         longitude         = COALESCE(p_longitude, longitude),
         delivery_fee      = COALESCE(p_delivery_fee, delivery_fee),
         min_order         = COALESCE(p_min_order, min_order),
         delivery_time_min = COALESCE(p_delivery_time_min, delivery_time_min),
         is_open           = COALESCE(p_is_open, is_open),
         type              = COALESCE(NULLIF(btrim(p_type), ''), type),
         updated_at        = now()
   WHERE id = v_merchant;

  RETURN v_merchant;
END;
$function$;

