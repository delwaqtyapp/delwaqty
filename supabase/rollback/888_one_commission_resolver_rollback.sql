-- 888 rollback: restore the two readers 888 merged.
--
-- Puts back 749's commission_rates-only resolver (3 arguments), 590's
-- get_commission_rate (commission_rules only) and 590's my_commission_rate,
-- and drops the resolution function that reports the level. After this the
-- screen and settlement read different tables again, which is the state 888
-- exists to end - it is a rollback, not a fix.

DROP FUNCTION IF EXISTS public._resolve_commission_rate(text, uuid, uuid, uuid, text);
DROP FUNCTION IF EXISTS public._commission_rate_resolution(text, uuid, uuid, uuid, text);

CREATE OR REPLACE FUNCTION public._resolve_commission_rate(p_entity_type text, p_entity_id uuid, p_governorate_id uuid)
 RETURNS numeric LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_rate numeric;
BEGIN
  IF p_entity_id IS NOT NULL THEN
    SELECT rate_pct INTO v_rate FROM public.commission_rates
     WHERE scope = 'individual' AND entity_type = p_entity_type AND entity_id = p_entity_id;
    IF v_rate IS NOT NULL THEN RETURN v_rate; END IF;
  END IF;
  -- Verification finding 4: users.region_id may be any hierarchy level
  -- (governorate/markaz/city/district/area), so the governorate override
  -- lookup normalises it to the governorate ancestor first.
  IF p_governorate_id IS NOT NULL THEN
    SELECT rate_pct INTO v_rate FROM public.commission_rates
     WHERE scope = 'governorate' AND entity_type = p_entity_type
       AND entity_id = public._region_governorate_id(p_governorate_id);
    IF v_rate IS NOT NULL THEN RETURN v_rate; END IF;
  END IF;
  SELECT rate_pct INTO v_rate FROM public.commission_rates
   WHERE scope = 'platform' AND entity_type = p_entity_type AND entity_id IS NULL;
  IF v_rate IS NULL THEN
    RAISE EXCEPTION '749: no platform commission rate for % (seed missing)', p_entity_type;
  END IF;
  RETURN v_rate;
END;
$function$;

CREATE OR REPLACE FUNCTION public.get_commission_rate(p_account_type text, p_service_category text DEFAULT NULL::text, p_user_id uuid DEFAULT NULL::uuid)
 RETURNS numeric
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_rate numeric;
BEGIN
  -- 3. specific account override (highest specificity)
  IF p_user_id IS NOT NULL THEN
    SELECT c.rate INTO v_rate
      FROM public.commission_rules c
     WHERE c.entity_type = 'account'
       AND c.entity_key = p_user_id::text
       AND c.is_active
       AND c.effective_from <= CURRENT_DATE
       AND (c.effective_to IS NULL OR c.effective_to >= CURRENT_DATE)
     ORDER BY c.effective_from DESC, c.created_at DESC
     LIMIT 1;
    IF v_rate IS NOT NULL THEN
      RETURN v_rate;
    END IF;
  END IF;

  -- 2. service_category (590: not for merchants; one merchant rate wins, account override still first)
  IF p_service_category IS NOT NULL AND COALESCE(p_account_type, '') <> 'merchant' THEN
    SELECT c.rate INTO v_rate
      FROM public.commission_rules c
     WHERE c.entity_type = 'service_category'
       AND c.entity_key = p_service_category
       AND c.is_active
       AND c.effective_from <= CURRENT_DATE
       AND (c.effective_to IS NULL OR c.effective_to >= CURRENT_DATE)
     ORDER BY c.effective_from DESC, c.created_at DESC
     LIMIT 1;
    IF v_rate IS NOT NULL THEN
      RETURN v_rate;
    END IF;
  END IF;

  -- 1. account_type default
  SELECT c.rate INTO v_rate
    FROM public.commission_rules c
   WHERE c.entity_type = 'account_type'
     AND c.entity_key = COALESCE(p_account_type, 'customer')
     AND c.is_active
     AND c.effective_from <= CURRENT_DATE
     AND (c.effective_to IS NULL OR c.effective_to >= CURRENT_DATE)
   ORDER BY c.effective_from DESC, c.created_at DESC
   LIMIT 1;
  RETURN v_rate;
END;
$function$;

CREATE OR REPLACE FUNCTION public.my_commission_rate(p_account_type text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_cat text;
  v_ok boolean := false;
  v_rate numeric;
  v_custom boolean;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated' USING ERRCODE = '28000';
  END IF;
  IF p_account_type = 'merchant' THEN
    SELECT m.type INTO v_cat FROM public.merchants m
     WHERE m.owner_user_id = v_uid ORDER BY m.created_at LIMIT 1;
    v_ok := FOUND;
  ELSIF p_account_type = 'driver' THEN
    v_ok := EXISTS (SELECT 1 FROM public.drivers d WHERE d.user_id = v_uid);
  ELSE
    RAISE EXCEPTION 'Invalid account type';
  END IF;
  IF NOT v_ok THEN
    RETURN jsonb_build_object('account_type', p_account_type, 'rate', NULL, 'is_custom', false);
  END IF;
  v_rate := public.get_commission_rate(p_account_type, v_cat, v_uid);
  v_custom := EXISTS (
    SELECT 1 FROM public.commission_rules c
     WHERE c.entity_type = 'account' AND c.entity_key = v_uid::text AND c.is_active
       AND c.effective_from <= CURRENT_DATE AND (c.effective_to IS NULL OR c.effective_to >= CURRENT_DATE));
  RETURN jsonb_build_object('account_type', p_account_type, 'rate', COALESCE(v_rate, 0), 'is_custom', v_custom);
END;
$function$;

DO $check$
DECLARE
  v_bad text[] := ARRAY[]::text[];
BEGIN
  IF position('commission_rules' in pg_get_functiondef('public._resolve_commission_rate(text,uuid,uuid)'::regprocedure)) > 0 THEN
    v_bad := array_append(v_bad, 'the resolver still reads commission_rules');
  END IF;
  IF position('_resolve_commission_rate' in pg_get_functiondef('public.get_commission_rate(text,text,uuid)'::regprocedure)) > 0 THEN
    v_bad := array_append(v_bad, 'get_commission_rate still delegates');
  END IF;
  IF to_regprocedure('public._commission_rate_resolution(text,uuid,uuid,uuid,text)') IS NOT NULL THEN
    v_bad := array_append(v_bad, 'the resolution function still exists');
  END IF;
  IF array_length(v_bad, 1) > 0 THEN
    RAISE EXCEPTION '888 rollback postcheck: %', array_to_string(v_bad, '; ');
  END IF;
END $check$;
