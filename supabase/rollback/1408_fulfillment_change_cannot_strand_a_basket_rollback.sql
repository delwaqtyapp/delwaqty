-- Rollback for 1408: both fulfillment-type doors go back to the bodies 1408 replaced, and the
-- helper goes with them.
--
-- This is a reversal of two body rewrites plus one dropped function, so it puts back exactly the
-- text 1408 replaced. It is a rollback for a guard, not for a defect: after it runs, an admin can
-- again switch a store to 'shipping' from the merchant dialog while a basket is mid-checkout, and
-- the next store's create_order is refused MIXED_FULFILLMENT after the first store's order has
-- committed. Check for open baskets first if the reason for rolling back is anything but a bad
-- deploy:
--
--   SELECT o.checkout_group_id, min(o.created_at), count(*)
--     FROM public.orders o
--    WHERE o.checkout_group_id IS NOT NULL
--    GROUP BY 1 HAVING min(o.created_at) > now() - interval '30 minutes';
--
-- Order matters: both bodies are restored before the helper is dropped, so nothing that survives
-- names it. The drop refuses rather than leaving a function that resolves to nothing.
--
-- The two pre-images are the applied bodies confirmed against production at master:
-- Restored bodies are text this rollback does NOT author, so their hashes stay literals: combined save a488e13515e329fa0c133c8799fe4fba / 5715 (1014 after 1383's splices), setter
-- 68d11fb9319c27e6bc3a7e233654123f / 1358 (673). A body that is neither what 1408 leaves nor
-- that pre-image is refused rather than overwritten.
--
-- Run as the migration owner (postgres). No top-level BEGIN/COMMIT.

-- --- A0: the bodies this rollback was written against --------------------------------------
-- Structural, not hashed, for the two bodies 1408 WRITES: this rollback's job is to recognise
-- 1408's shape before restoring over it, and a hash of a body another file writes goes stale the
-- moment that file is edited - which is exactly how 1408 came to refuse its own output. What it
-- checks is what makes the body 1408's: the guard and the helper call. The literals further down
-- are for text this rollback restores and does not author, where a hash is the whole point.
DO $pin$
DECLARE
  v_def text;
BEGIN
  v_def := pg_get_functiondef('public.admin_save_merchant_delivery_policy(uuid,text,numeric,numeric,integer,text,text[])'::regprocedure);
  IF position('FULFILLMENT_CHANGE_BLOCKED' in v_def) = 0 OR position('_fulfillment_open_baskets' in v_def) = 0 THEN
    RAISE EXCEPTION '1408 rollback: the combined save does not carry 1408''s guard, so this rollback is not restoring over the body it was written against';
  END IF;
  v_def := pg_get_functiondef('public.admin_set_merchant_fulfillment_type(uuid,text,text)'::regprocedure);
  IF position('FULFILLMENT_CHANGE_BLOCKED' in v_def) = 0 OR position('_fulfillment_open_baskets' in v_def) = 0 THEN
    RAISE EXCEPTION '1408 rollback: the setter does not carry 1408''s guard, so this rollback is not restoring over the body it was written against';
  END IF;
END
$pin$;

-- --- 1. the combined save, verbatim as 1014+1383 leaves it --------------------------------
CREATE OR REPLACE FUNCTION public.admin_save_merchant_delivery_policy(
  p_merchant_id uuid,
  p_fulfillment_type text DEFAULT NULL,
  p_delivery_fee numeric DEFAULT NULL,
  p_min_order numeric DEFAULT NULL,
  p_delivery_time_min integer DEFAULT NULL,
  p_reason text DEFAULT NULL,
  p_clear_fields text[] DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$

DECLARE
  v_old public.merchants%ROWTYPE;
  v_new public.merchants%ROWTYPE;
  v_clear text[] := COALESCE(p_clear_fields, '{}'::text[]);
  v_bad text;
  v_has_policy boolean;
  v_reason text := NULLIF(btrim(p_reason), '');
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Not authenticated' USING ERRCODE = '28000';
  END IF;
  IF NOT public.admin_has_permission('MERCHANT_EDIT') THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;

  -- The clear list is whitelisted by name; anything else is refused rather
  -- than ignored, so a typo cannot look like a successful clear.
  -- COALESCE so a NULL element shows up in the message instead of vanishing
  -- into a NULL aggregate, which would read as "nothing wrong".
  SELECT string_agg(DISTINCT COALESCE(btrim(f), '<null>'), ', '
                    ORDER BY COALESCE(btrim(f), '<null>'))
    INTO v_bad
    FROM unnest(v_clear) AS f
   WHERE f IS NULL
      OR btrim(f) NOT IN ('delivery_fee', 'min_order', 'delivery_time_min');
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'Unknown clear field(s): %', v_bad;
  END IF;
  IF ('delivery_fee' = ANY(v_clear) AND p_delivery_fee IS NOT NULL)
     OR ('min_order' = ANY(v_clear) AND p_min_order IS NOT NULL)
     OR ('delivery_time_min' = ANY(v_clear) AND p_delivery_time_min IS NOT NULL) THEN
    RAISE EXCEPTION 'A field cannot be cleared and set in the same save';
  END IF;

  -- 1383: the type refusal keeps its precedence over the fee refusal
  -- below (the original check further down stays as the same guard).
  IF p_fulfillment_type IS NOT NULL AND p_fulfillment_type NOT IN ('delivery', 'shipping') THEN
    RAISE EXCEPTION 'Invalid fulfillment type';
  END IF;
  -- 1383: the delivery fee is admin-priced (scoped rules / automatic
  -- rate / default), never per-merchant. Setting one here is refused
  -- instead of stored-and-ignored; passing the resolved base price
  -- itself changes nothing (a stale client sending it alongside real
  -- fields still lands those fields).
  IF p_delivery_fee IS NOT NULL AND p_delivery_fee IS DISTINCT FROM public.resolve_base_delivery_fee(p_merchant_id) THEN
    RAISE EXCEPTION 'DELIVERY_FEE_FIXED: the delivery fee is admin-priced (% EGP for this shop) and cannot be set per merchant', public.resolve_base_delivery_fee(p_merchant_id);
  END IF;
  IF 'delivery_fee' = ANY(v_clear) THEN
    RAISE EXCEPTION 'DELIVERY_FEE_FIXED: the delivery fee is admin-priced and cannot be cleared per merchant';
  END IF;
  -- 1383: a delivery-fee parameter no longer counts as a policy change.
  v_has_policy := p_min_order IS NOT NULL
                  OR p_delivery_time_min IS NOT NULL
                  OR cardinality(v_clear) > 0;

  IF p_fulfillment_type IS NULL AND NOT v_has_policy THEN
    RAISE EXCEPTION 'Nothing to change';
  END IF;
  IF p_fulfillment_type IS NOT NULL AND p_fulfillment_type NOT IN ('delivery', 'shipping') THEN
    RAISE EXCEPTION 'Invalid fulfillment type';
  END IF;
  -- 1383: the per-merchant fee bounds are gone with the fee itself;
  -- setting or clearing a fee is refused above, before the
  -- nothing-to-change check (a fee-only call is a refusal, not an
  -- empty change).
  IF p_min_order IS NOT NULL AND (p_min_order < 0 OR p_min_order > 10000) THEN
    RAISE EXCEPTION 'Minimum order must be between 0 and 10000';
  END IF;
  IF p_delivery_time_min IS NOT NULL AND (p_delivery_time_min < 5 OR p_delivery_time_min > 240) THEN
    RAISE EXCEPTION 'Delivery time must be between 5 and 240 minutes';
  END IF;

  SELECT * INTO v_old FROM public.merchants WHERE id = p_merchant_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Merchant not found';
  END IF;
  -- Same shape as the live 592 body after 652/655: write scope AND the row-level
  -- permission for the store's region. 673's type setter had only the scope; the
  -- combined save takes the stricter of the two for both halves.
  IF NOT (public._admin_write_scope(public._merchant_region_id(p_merchant_id))
          AND public.admin_has_row_permission('MERCHANT_EDIT', public._merchant_region_id(p_merchant_id))) THEN
    RAISE EXCEPTION 'Outside authorized region';
  END IF;

  UPDATE public.merchants
     SET fulfillment_type  = COALESCE(p_fulfillment_type, fulfillment_type),
         delivery_fee      = public.resolve_base_delivery_fee(p_merchant_id),
         min_order         = CASE WHEN 'min_order' = ANY(v_clear) THEN NULL
                                  ELSE COALESCE(p_min_order, min_order) END,
         delivery_time_min = CASE WHEN 'delivery_time_min' = ANY(v_clear) THEN NULL
                                  ELSE COALESCE(p_delivery_time_min, delivery_time_min) END,
         updated_at        = now()
   WHERE id = p_merchant_id
   RETURNING * INTO v_new;

  IF p_fulfillment_type IS NOT NULL THEN
    PERFORM public.log_admin_action(
      'MERCHANT_FULFILLMENT_TYPE_UPDATE', 'merchants', p_merchant_id::text,
      jsonb_build_object('fulfillment_type', v_old.fulfillment_type),
      jsonb_build_object('fulfillment_type', v_new.fulfillment_type),
      v_reason, NULL);
  END IF;
  IF v_has_policy THEN
    PERFORM public.log_admin_action(
      'MERCHANT_DELIVERY_POLICY_UPDATE', 'merchants', p_merchant_id::text,
      jsonb_build_object('delivery_fee', v_old.delivery_fee, 'min_order', v_old.min_order, 'delivery_time_min', v_old.delivery_time_min),
      jsonb_build_object('delivery_fee', v_new.delivery_fee, 'min_order', v_new.min_order, 'delivery_time_min', v_new.delivery_time_min),
      v_reason, NULL);
  END IF;

  RETURN jsonb_build_object(
    'fulfillment_type', v_new.fulfillment_type,
    'delivery_fee', v_new.delivery_fee,
    'min_order', v_new.min_order,
    'delivery_time_min', v_new.delivery_time_min);
END;
$function$;
-- --- 2. the setter, verbatim as 673 leaves it ---------------------------------------------
CREATE OR REPLACE FUNCTION public.admin_set_merchant_fulfillment_type(
  p_merchant_id uuid,
  p_fulfillment_type text,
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
  IF NOT public.admin_has_permission('MERCHANT_EDIT') THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF p_fulfillment_type IS NULL
     OR p_fulfillment_type NOT IN ('delivery', 'shipping') THEN
    RAISE EXCEPTION 'Invalid fulfillment type';
  END IF;

  SELECT * INTO v_old FROM public.merchants WHERE id = p_merchant_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Merchant not found';
  END IF;
  -- owner and country admins pass; a region admin needs the store's region in scope
  IF NOT public._admin_write_scope(public._merchant_region_id(p_merchant_id)) THEN
    RAISE EXCEPTION 'Outside authorized region';
  END IF;

  UPDATE public.merchants
     SET fulfillment_type = p_fulfillment_type,
         updated_at       = now()
   WHERE id = p_merchant_id
   RETURNING * INTO v_new;

  PERFORM public.log_admin_action(
    'MERCHANT_FULFILLMENT_TYPE_UPDATE', 'merchants', p_merchant_id::text,
    jsonb_build_object('fulfillment_type', v_old.fulfillment_type),
    jsonb_build_object('fulfillment_type', v_new.fulfillment_type),
    NULLIF(btrim(p_reason), ''), NULL);

  RETURN jsonb_build_object('fulfillment_type', v_new.fulfillment_type);
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_set_merchant_fulfillment_type(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_merchant_fulfillment_type(uuid, text, text) TO authenticated, service_role;
-- --- 3. both restored bodies hash to their pre-images -------------------------------------
DO $check$
DECLARE
  v_md5 text;
  v_len integer;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.admin_save_merchant_delivery_policy(uuid,text,numeric,numeric,integer,text,text[])'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'a488e13515e329fa0c133c8799fe4fba' OR v_len IS DISTINCT FROM 5715 THEN
    RAISE EXCEPTION '1408 rollback: the restored combined save is prosrc md5 % length %, not 1014+1383 (a488e135 / 5715)', v_md5, v_len;
  END IF;
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.admin_set_merchant_fulfillment_type(uuid,text,text)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '68d11fb9319c27e6bc3a7e233654123f' OR v_len IS DISTINCT FROM 1358 THEN
    RAISE EXCEPTION '1408 rollback: the restored setter is prosrc md5 % length %, not 673''s body (68d11fb9 / 1358)', v_md5, v_len;
  END IF;
  IF position('FULFILLMENT_CHANGE_BLOCKED' in pg_get_functiondef('public.admin_set_merchant_fulfillment_type(uuid,text,text)'::regprocedure)) > 0
     OR position('FULFILLMENT_CHANGE_BLOCKED' in pg_get_functiondef('public.admin_save_merchant_delivery_policy(uuid,text,numeric,numeric,integer,text,text[])'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '1408 rollback: a door still carries the 1408 refusal';
  END IF;
END
$check$;

-- --- 4. drop the helper, refusing while anything still names it ---------------------------
DO $drop$
DECLARE
  v_user text;
BEGIN
  SELECT string_agg(p.oid::regprocedure::text, ', ')
    INTO v_user
    FROM pg_proc p
   WHERE p.pronamespace = 'public'::regnamespace
     AND p.oid <> 'public._fulfillment_open_baskets(uuid)'::regprocedure
     AND p.prosrc LIKE '%_fulfillment_open_baskets%';
  IF v_user IS NOT NULL THEN
    RAISE EXCEPTION '1408 rollback: % still call(s) _fulfillment_open_baskets; restore those bodies before dropping it', v_user;
  END IF;
  DROP FUNCTION IF EXISTS public._fulfillment_open_baskets(uuid);
END
$drop$;

NOTIFY pgrst, 'reload schema';
