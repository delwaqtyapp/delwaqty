-- 711: add the merchant-suspension RPC the admin app was missing (ADM-004).
--
-- The admin app suspends a shop with a direct table update, which the
-- "merchants admin update" RLS policy refuses (403) whenever the shop's
-- region cannot be resolved — _merchant_region_id resolves geospatially
-- from lat/lon, and a shop with no coordinates has no region. There was
-- no suspension RPC at all, even though the merchants_guard trigger
-- says "status is managed by the admin RPCs". (Suspending a driver
-- works because the drivers policy is a bare _is_active_admin_uid
-- check with no region.)
--
-- This adds admin_set_merchant_status, mirroring
-- admin_update_merchant_delivery_policy (592) exactly in shape:
-- permission-gated, region-scoped, audited via log_admin_action,
-- jsonb result. The gate is MERCHANT_SUSPEND (a real code in the
-- 49-code map, never consulted until now), checked with the region the
-- shop resolves to — mapped through _ops_scope_region, so a shop with
-- no coordinates scopes to the root and only the owner or a
-- country-level admin passes (same "unresolvable = refused" rule as
-- 592). The Dart caller switches to this RPC; the page needs no
-- change (same updateMerchantStatus signature).
--
-- The status is validated against the merchants_status_check values
-- (pending / active / suspended / rejected). NOTE: the UI also sends
-- 'verified' as a merchant status (admin_merchants_page.dart), which
-- is NOT in the constraint — the RPC now raises INVALID_STATUS for it
-- instead of a raw check-constraint violation. Fixing the UI's status
-- list is a follow-up, not part of this patch.
--
-- No BEGIN/COMMIT (from 470).

CREATE OR REPLACE FUNCTION public.admin_set_merchant_status(
  p_merchant_id uuid,
  p_status text,
  p_reason text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_old public.merchants%ROWTYPE;
  v_new public.merchants%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Not authenticated' USING ERRCODE = '28000';
  END IF;
  -- 711: MERCHANT_SUSPEND, region-scoped. A shop with no coordinates
  -- resolves to NULL and _ops_scope_region maps that to the root, which
  -- only the owner and country-level admins cover.
  IF NOT public.admin_has_permission('MERCHANT_SUSPEND',
        public._ops_scope_region(public._merchant_region_id(p_merchant_id))) THEN
    RAISE EXCEPTION 'Not authorized: MERCHANT_SUSPEND has not been granted to you'
      USING ERRCODE = '42501';
  END IF;
  IF p_status NOT IN ('pending', 'active', 'suspended', 'rejected') THEN
    RAISE EXCEPTION 'INVALID_STATUS: %', p_status;
  END IF;

  SELECT * INTO v_old FROM public.merchants WHERE id = p_merchant_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Merchant not found';
  END IF;

  UPDATE public.merchants
     SET status = p_status,
         updated_at = now()
   WHERE id = p_merchant_id
   RETURNING * INTO v_new;

  PERFORM public.log_admin_action(
    'MERCHANT_STATUS_UPDATE', 'merchants', p_merchant_id::text,
    jsonb_build_object('status', v_old.status),
    jsonb_build_object('status', v_new.status),
    NULLIF(btrim(p_reason), ''), NULL);

  RETURN jsonb_build_object('ok', true, 'merchant_id', p_merchant_id,
    'status', v_new.status, 'previous_status', v_old.status);
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_set_merchant_status(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_merchant_status(uuid, text, text) TO authenticated, service_role;
