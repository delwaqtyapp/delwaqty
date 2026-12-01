-- Rollback for 590: restore the pre-590 function bodies and re-activate the retired rows.
-- (Pre-590 set_commission_rate with a future date leaves a gap; restore only if the new one misbehaves.)
-- superseded rows that are still flagged active would collide with the retired ones
UPDATE public.commission_rules SET is_active = false WHERE is_active AND effective_to IS NOT NULL AND effective_to < CURRENT_DATE;
UPDATE public.commission_rules
   SET is_active = true, effective_to = NULL,
       description = NULLIF(btrim(replace(description, ' [590]', '')), ''), updated_at = now()
 WHERE description LIKE '% [590]';
-- pending future rows must go before the old one-active-per-entity index can return
UPDATE public.commission_rules SET is_active = false WHERE is_active AND effective_from > CURRENT_DATE;
-- the old function has no end-date gap handling: rules that were ended for a pending change run on again
UPDATE public.commission_rules SET effective_to = NULL, updated_at = now() WHERE is_active AND effective_to IS NOT NULL AND effective_to >= CURRENT_DATE;
-- keep only the newest active row per entity so the old unique index can be rebuilt
UPDATE public.commission_rules c SET is_active = false
 WHERE c.is_active AND EXISTS (SELECT 1 FROM public.commission_rules n
        WHERE n.is_active AND n.entity_type = c.entity_type AND n.entity_key = c.entity_key
          AND (n.effective_from, n.created_at, n.id) > (c.effective_from, c.created_at, c.id));
DROP INDEX IF EXISTS public.commission_rules_one_active_per_start_idx;
CREATE UNIQUE INDEX IF NOT EXISTS commission_rules_one_active_idx ON public.commission_rules (entity_type, entity_key) WHERE is_active = true;
DROP FUNCTION IF EXISTS public.my_commission_rate(text);
DROP FUNCTION IF EXISTS public.my_order_commission(uuid);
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

  -- 2. service_category
  IF p_service_category IS NOT NULL THEN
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
CREATE OR REPLACE FUNCTION public.set_commission_rate(p_entity_type text, p_entity_key text, p_rate numeric, p_effective_from date DEFAULT CURRENT_DATE, p_description text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_new_id uuid;
  v_current_id uuid;
  v_current_from date;
  v_old_to date;
  v_region uuid;
BEGIN
  IF NOT public.has_permission('PLATFORM_REVENUE', NULL) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF p_entity_type NOT IN ('account', 'account_type', 'service_type', 'service_category') THEN
    RAISE EXCEPTION 'Invalid entity type';
  END IF;
  IF p_entity_key IS NULL OR btrim(p_entity_key) = '' THEN
    RAISE EXCEPTION 'Entity key is required';
  END IF;
  IF p_rate IS NULL OR p_rate < 0 OR p_rate > 100 THEN
    RAISE EXCEPTION 'Rate must be between 0 and 100';
  END IF;

  -- Regional scope: a per-account override may only target a user whose
  -- region is within the caller's authorized scope. Global rules
  -- (account_type/service_type/service_category) are platform-wide.
  IF p_entity_type = 'account' THEN
    SELECT urp.region_id INTO v_region
      FROM public.user_region_preferences urp
     WHERE urp.user_id = p_entity_key::uuid
     LIMIT 1;
    IF v_region IS NOT NULL AND NOT public._region_in_scope(auth.uid(), v_region) THEN
      RAISE EXCEPTION 'Outside authorized region';
    END IF;
  END IF;

  p_effective_from := COALESCE(p_effective_from, CURRENT_DATE);

  SELECT c.id, c.effective_from INTO v_current_id, v_current_from
    FROM public.commission_rules c
   WHERE c.entity_type = p_entity_type
     AND c.entity_key = p_entity_key
     AND c.is_active
   ORDER BY c.effective_from DESC, c.created_at DESC
   LIMIT 1;

  IF v_current_id IS NOT NULL THEN
    v_old_to := GREATEST(v_current_from, p_effective_from);
    UPDATE public.commission_rules
       SET is_active = false,
           effective_to = v_old_to,
           updated_at = now()
     WHERE id = v_current_id;
  END IF;

  INSERT INTO public.commission_rules
    (entity_type, entity_key, rate, currency, effective_from,
     is_active, description, created_by, approved_by)
  VALUES (
    p_entity_type, p_entity_key, p_rate, 'EGP', p_effective_from,
    p_effective_from <= CURRENT_DATE,
    p_description, auth.uid(), auth.uid()
  )
  RETURNING id INTO v_new_id;

  PERFORM public.write_audit(
    'COMMISSION_RATE_CHANGED', 'commission_rules', v_new_id::text,
    jsonb_build_object('entity_type', p_entity_type,
                       'entity_key', p_entity_key,
                       'rate', p_rate,
                       'effective_from', p_effective_from,
                       'description', p_description));

  RETURN v_new_id;
END;
$function$;
