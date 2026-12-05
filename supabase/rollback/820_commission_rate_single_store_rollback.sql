-- Rollback of 820: restores the commission_rules reader for get_commission_rate, and removes the
-- write guard, the sweep and its schedule. Notifications the sweep already wrote are kept: they
-- record something that was true when written.
DO $cron$
BEGIN
  PERFORM cron.unschedule(jobid) FROM cron.job WHERE jobname = 'commission-rate-guarantee';
END;
$cron$;

DROP TRIGGER IF EXISTS commission_rates_guarantee ON public.commission_rates;
DROP FUNCTION IF EXISTS public._commission_rate_guarantee_check();
DROP FUNCTION IF EXISTS public._commission_rate_guarantee_sweep();

-- the 590 body, verbatim
CREATE OR REPLACE FUNCTION public.get_commission_rate(p_account_type text, p_service_category text DEFAULT NULL::text, p_user_id uuid DEFAULT NULL::uuid)
 RETURNS numeric
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_rate numeric;
BEGIN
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

-- the admin edit path goes back to writing commission_rules, so a rollback leaves a working screen
DROP FUNCTION IF EXISTS public.set_commission_rate(text, text, numeric, date, text);
CREATE FUNCTION public.set_commission_rate(p_entity_type text, p_entity_key text, p_rate numeric, p_effective_from date DEFAULT CURRENT_DATE, p_description text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_new_id uuid;
  v_cur_id uuid;
  v_cur_from date;
  v_cur_rate numeric;
  v_region uuid;
  v_from date;
BEGIN
  IF NOT public.has_permission('PLATFORM_REVENUE', NULL) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF p_entity_type NOT IN ('account', 'account_type', 'service_category') THEN
    RAISE EXCEPTION 'Invalid entity type';
  END IF;
  IF p_entity_key IS NULL OR btrim(p_entity_key) = '' THEN
    RAISE EXCEPTION 'Entity key is required';
  END IF;
  IF p_rate IS NULL OR p_rate < 0 OR p_rate > 50 THEN
    RAISE EXCEPTION 'Rate must be between 0 and 50';
  END IF;
  IF p_entity_type = 'account_type' AND p_entity_key NOT IN ('merchant', 'driver', 'provider', 'customer', 'admin') THEN
    RAISE EXCEPTION 'Invalid account type';
  END IF;
  IF p_entity_type = 'service_category' AND p_entity_key = ANY(ARRAY['accessories','advertising','bakery','butcher','cafe','carwash','clothing','dairy','electronics','fashion','fitness','flowers','food','fruits','furniture','gas','general','grocery','home','juice_shop','marketplace','meat','mobile','other','perfumes','petShop','restaurant','seafood','shoes','spices','supermarket','sweets','vegetables']::text[]) THEN
    RAISE EXCEPTION 'Merchant rates are set on the merchant account type';
  END IF;
  IF p_entity_type = 'account' THEN
    v_region := COALESCE(
      (SELECT public._merchant_region_id(m.id) FROM public.merchants m
        WHERE m.owner_user_id = p_entity_key::uuid ORDER BY m.created_at LIMIT 1),
      public._member_region_id(p_entity_key::uuid),
      (SELECT u.region_id FROM public.users u WHERE u.id = p_entity_key::uuid));
    IF NOT public._admin_write_scope(v_region) THEN
      RAISE EXCEPTION 'Outside authorized region';
    END IF;
  END IF;
  v_from := COALESCE(p_effective_from, CURRENT_DATE);
  IF v_from < CURRENT_DATE THEN
    RAISE EXCEPTION 'Effective date cannot be in the past';
  END IF;
  SELECT c.id, c.effective_from, c.rate INTO v_cur_id, v_cur_from, v_cur_rate
    FROM public.commission_rules c
   WHERE c.entity_type = p_entity_type AND c.entity_key = p_entity_key
     AND c.is_active AND c.effective_from <= CURRENT_DATE
     AND (c.effective_to IS NULL OR c.effective_to >= CURRENT_DATE)
   ORDER BY c.effective_from DESC, c.created_at DESC
   LIMIT 1;
  UPDATE public.commission_rules
     SET is_active = false, updated_at = now()
   WHERE entity_type = p_entity_type AND entity_key = p_entity_key
     AND is_active AND effective_from > CURRENT_DATE;
  IF v_cur_id IS NOT NULL THEN
    IF v_cur_from >= v_from THEN
      UPDATE public.commission_rules SET is_active = false, updated_at = now() WHERE id = v_cur_id;
    ELSE
      UPDATE public.commission_rules SET effective_to = v_from - 1, updated_at = now() WHERE id = v_cur_id;
    END IF;
  END IF;
  INSERT INTO public.commission_rules
    (entity_type, entity_key, rate, currency, effective_from, effective_to,
     is_active, description, created_by, approved_by)
  VALUES (p_entity_type, p_entity_key, p_rate, 'EGP', v_from, NULL,
          true, p_description, auth.uid(), auth.uid())
  RETURNING id INTO v_new_id;
  PERFORM public.write_audit(
    'COMMISSION_RATE_CHANGED', 'commission_rules', v_new_id::text,
    jsonb_build_object('entity_type', p_entity_type, 'entity_key', p_entity_key,
                       'old_rate', v_cur_rate, 'rate', p_rate,
                       'effective_from', v_from, 'description', p_description));
  RETURN v_new_id;
END;
$function$;
REVOKE ALL ON FUNCTION public.set_commission_rate(text, text, numeric, date, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_commission_rate(text, text, numeric, date, text) TO authenticated, service_role;

-- back to the undated store: future-dated rows cannot exist once effective_from is gone, and they
-- would collide on the restored unique key, so they are removed first.
DELETE FROM public.commission_rates WHERE effective_from > CURRENT_DATE;
DROP INDEX IF EXISTS public.commission_rates_scope_entity_from_uidx;
ALTER TABLE public.commission_rates DROP COLUMN IF EXISTS effective_from;
CREATE UNIQUE INDEX IF NOT EXISTS commission_rates_scope_entity_uidx
  ON public.commission_rates (scope, entity_type, (COALESCE(entity_id, '00000000-0000-0000-0000-000000000000'::uuid)));

-- 749's resolver, verbatim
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
REVOKE ALL ON FUNCTION public._resolve_commission_rate(text, uuid, uuid) FROM PUBLIC, anon, authenticated;

-- 749's owner setter, back on the undated conflict key
CREATE OR REPLACE FUNCTION public.owner_set_commission_rate(p_scope text, p_entity_type text, p_entity_id uuid, p_rate_pct numeric, p_reason text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF p_scope NOT IN ('platform', 'governorate', 'individual')
     OR p_entity_type NOT IN ('driver', 'merchant', 'shop', 'service')
     OR p_rate_pct IS NULL OR p_rate_pct NOT BETWEEN 0 AND 50 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID');
  END IF;
  IF p_scope = 'platform' AND p_entity_id IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'PLATFORM_ENTITY_MUST_BE_NULL');
  END IF;
  IF p_scope IN ('governorate', 'individual') AND p_entity_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ENTITY_REQUIRED');
  END IF;
  IF p_scope = 'governorate' AND NOT EXISTS (SELECT 1 FROM public.regions WHERE id = p_entity_id) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_REGION');
  END IF;
  IF p_scope = 'individual' AND p_entity_type = 'driver' AND NOT EXISTS (SELECT 1 FROM public.drivers WHERE id = p_entity_id) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF p_scope = 'individual' AND p_entity_type = 'merchant' AND NOT EXISTS (SELECT 1 FROM public.merchants WHERE id = p_entity_id) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  INSERT INTO public.commission_rates (scope, entity_type, entity_id, rate_pct, set_by, reason)
  VALUES (p_scope, p_entity_type, p_entity_id, round(p_rate_pct, 2), auth.uid(), public._749_clean_text(p_reason))
  ON CONFLICT (scope, entity_type, (COALESCE(entity_id, '00000000-0000-0000-0000-000000000000'::uuid)))
  DO UPDATE SET rate_pct = EXCLUDED.rate_pct, set_by = auth.uid(), set_at = now(), reason = EXCLUDED.reason;
  PERFORM public.write_audit('COMMISSION_RATE_SET', 'commission_rates', COALESCE(p_entity_id::text, p_entity_type),
    jsonb_build_object('scope', p_scope, 'entity_type', p_entity_type, 'rate_pct', p_rate_pct));
  RETURN jsonb_build_object('ok', true);
END;
$function$;

-- baseline's list_commission_rules, verbatim
CREATE OR REPLACE FUNCTION public.list_commission_rules(p_entity_type text DEFAULT NULL::text, p_only_active boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_rules jsonb;
BEGIN
  IF NOT public.has_permission('PLATFORM_REVENUE', NULL) THEN
    RETURN NULL;
  END IF;
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'id', c.id::text,
           'entity_type', c.entity_type,
           'entity_key', c.entity_key,
           'rate', c.rate,
           'currency', c.currency,
           'effective_from', c.effective_from,
           'effective_to', c.effective_to,
           'is_active', c.is_active,
           'description', c.description,
           'created_at', c.created_at,
           'updated_at', c.updated_at)
         ORDER BY c.effective_from DESC, c.created_at DESC),
         '[]'::jsonb)
    INTO v_rules
    FROM public.commission_rules c
   WHERE (p_entity_type IS NULL OR c.entity_type = p_entity_type)
     AND (NOT p_only_active OR c.is_active);
  RETURN jsonb_build_object('rules', v_rules);
END;
$function$;
