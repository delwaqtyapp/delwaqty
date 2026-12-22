-- 1014: admin_save_merchant_delivery_policy can clear a field, not only set one.
-- Migration number assigned by Main; this file is cut with a placeholder.
--
-- Problem 969 left: every numeric parameter is optional and the body writes
-- COALESCE(p_x, x), so NULL means "leave unchanged" and there is no way at all
-- to remove a value. The dialog prefills the three fields from the merchant row
-- and drops a blank one from the request, so an admin who clears the minimum
-- order and also changes the fee commits the fee, leaves the old minimum in
-- place, and the screen says the whole policy was saved. All three columns are
-- nullable (delivery_fee numeric(10,2) DEFAULT 0, min_order numeric(10,2)
-- DEFAULT 0, delivery_time_min integer DEFAULT 30 in 000_baseline.sql), so NULL
-- is a legal state and the money paths already treat it as 0 or as no minimum:
-- 403/415/523/526/673 read coalesce(v_merchant.delivery_fee, 0) and 613/632
-- read GREATEST(COALESCE(v_order.delivery_fee, v_merchant.delivery_fee, 20), 15).
--
-- The fix is one new parameter, p_clear_fields text[], an explicit list of the
-- fields to set to NULL. An explicit list cannot be confused with an absent key
-- the way a null can, and the server whitelists the names it accepts. A field
-- that is both cleared and given a value in the same call is refused rather
-- than silently ordered one way or the other.
--
-- The 6-arg signature is DROPPED and the 7-arg one takes over: one function, so
-- no PostgREST overload ambiguity, the same rule 673 followed when create_order
-- went from 9 to 10 arguments. Every call site passes named arguments and
-- matches through the default. The 969 test's two has_function_privilege
-- assertions name the old signature, so they are updated in the same change,
-- because that signature no longer exists.
--
-- Gates are unchanged from 969 and are not re-derived here: login, the
-- MERCHANT_EDIT permission, the write scope AND the row-level permission for
-- the store's region, bounds, audit rows. merchants_guard_sensitive_fields is
-- NOT touched: it refuses only when current_user is authenticated/anon and not
-- is_admin(), and a SECURITY DEFINER function runs as the owner.
--
-- Rollback: supabase/rollback/1014_admin_clear_merchant_delivery_policy_fields_rollback.sql
-- Roll A back before rolling 969 back: this migration owns the 7-arg signature.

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

  v_has_policy := p_delivery_fee IS NOT NULL
                  OR p_min_order IS NOT NULL
                  OR p_delivery_time_min IS NOT NULL
                  OR cardinality(v_clear) > 0;

  IF p_fulfillment_type IS NULL AND NOT v_has_policy THEN
    RAISE EXCEPTION 'Nothing to change';
  END IF;
  IF p_fulfillment_type IS NOT NULL AND p_fulfillment_type NOT IN ('delivery', 'shipping') THEN
    RAISE EXCEPTION 'Invalid fulfillment type';
  END IF;
  IF p_delivery_fee IS NOT NULL AND (p_delivery_fee < 0 OR p_delivery_fee > 500) THEN
    RAISE EXCEPTION 'Delivery fee must be between 0 and 500';
  END IF;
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
         delivery_fee      = CASE WHEN 'delivery_fee' = ANY(v_clear) THEN NULL
                                  ELSE COALESCE(p_delivery_fee, delivery_fee) END,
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

-- One function, not two: the old signature would otherwise resolve alongside
-- the new one and a named-argument call that omits p_clear_fields would have
-- two candidates.
DROP FUNCTION IF EXISTS public.admin_save_merchant_delivery_policy(uuid, text, numeric, numeric, integer, text);

REVOKE ALL ON FUNCTION public.admin_save_merchant_delivery_policy(uuid, text, numeric, numeric, integer, text, text[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_save_merchant_delivery_policy(uuid, text, numeric, numeric, integer, text, text[]) TO authenticated, service_role;

-- Verify, in the same transaction: one signature only, and the clear path is
-- reachable by authenticated.
DO $v_nnn$
BEGIN
  IF to_regprocedure('public.admin_save_merchant_delivery_policy(uuid,text,numeric,numeric,integer,text)') IS NOT NULL THEN
    RAISE EXCEPTION '1014 abort: the 6-arg signature survived the drop';
  END IF;
  IF to_regprocedure('public.admin_save_merchant_delivery_policy(uuid,text,numeric,numeric,integer,text,text[])') IS NULL THEN
    RAISE EXCEPTION '1014 abort: the 7-arg signature is missing';
  END IF;
  IF has_function_privilege('anon', 'public.admin_save_merchant_delivery_policy(uuid,text,numeric,numeric,integer,text,text[])', 'EXECUTE') THEN
    RAISE EXCEPTION '1014 abort: anon can execute the 7-arg signature';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.admin_save_merchant_delivery_policy(uuid,text,numeric,numeric,integer,text,text[])', 'EXECUTE') THEN
    RAISE EXCEPTION '1014 abort: authenticated cannot execute the 7-arg signature';
  END IF;
END
$v_nnn$;
