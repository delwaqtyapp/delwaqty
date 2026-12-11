-- Rollback for 1352: restore the pre-unification function bodies verbatim
-- (590 get_commission_rate + set_commission_rate + my_commission_rate, 749
-- _resolve_commission_rate + owner_set_commission_rate, 958
-- _commission_bucket_amount, 533 wallet settings) and deactivate the rules
-- 1352 converted from commission_rates individual/governorate rows and the
-- defaults it seeded into an empty table. The commission_rates rows
-- themselves were never deleted, so the old lookup sees exactly what it saw
-- before. Rates edited in the admin panel while 1352 was live stay in
-- commission_rules; after this rollback the deduction reads
-- commission_rates again, so reconcile the platform, governorate and
-- individual rows by hand if a rate moved in the meantime. The expanded
-- commission_rules_entity_type_check stays expanded: the deactivated
-- governorate rules would violate the old check, and no restored body
-- reads them. No top-level transaction control. Re-runnable.

-- Overrides 1352 re-keyed from uid-only to typed go back to the uid-only
-- key the restored lookup reads, with their original description.
UPDATE public.commission_rules
   SET entity_key = split_part(entity_key, ':', 2),
       description = NULLIF(substring(description FROM length('[1352] typed legacy account override; ') + 1), ''),
       updated_at = now()
 WHERE entity_type = 'account'
   AND description LIKE '[1352] typed legacy account override; %';

UPDATE public.commission_rules
   SET is_active = false, updated_at = now()
 WHERE ((entity_type = 'account'
         AND description LIKE '[1352] converted from commission_rates individual rate%')
     OR (entity_type = 'governorate'
         AND description LIKE '[1352] converted from commission_rates governorate rate%')
     OR (entity_type = 'account_type'
         AND description LIKE '[1352] seeded default%'))
   AND is_active;

-- The governorate-aware 4-argument lookup goes first, then the 590
-- 3-argument body is restored with its 561 grants (service_role only).
DROP FUNCTION IF EXISTS public.get_commission_rate(text, text, uuid, uuid);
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

-- 2. retire the rows nothing reads or that would now be shadowed
REVOKE ALL ON FUNCTION public.get_commission_rate(text, text, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_commission_rate(text, text, uuid) TO service_role;

CREATE OR REPLACE FUNCTION public.set_commission_rate(p_entity_type text, p_entity_key text, p_rate numeric, p_effective_from date DEFAULT CURRENT_DATE, p_description text DEFAULT NULL::text)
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

  -- Regional scope: a per-account override must target a member whose region resolves (merchant store
  -- location, else member region preference, else users.region_id) and lies in the caller's write
  -- scope. A region-scoped admin is refused when the region cannot be resolved; owner and country
  -- admins pass (_admin_write_scope). Global rules are platform-wide.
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

  -- the rule in force today for this entity
  SELECT c.id, c.effective_from, c.rate INTO v_cur_id, v_cur_from, v_cur_rate
    FROM public.commission_rules c
   WHERE c.entity_type = p_entity_type AND c.entity_key = p_entity_key
     AND c.is_active AND c.effective_from <= CURRENT_DATE
     AND (c.effective_to IS NULL OR c.effective_to >= CURRENT_DATE)
   ORDER BY c.effective_from DESC, c.created_at DESC
   LIMIT 1;

  -- a pending future change for this entity is replaced by this one
  UPDATE public.commission_rules
     SET is_active = false, updated_at = now()
   WHERE entity_type = p_entity_type AND entity_key = p_entity_key
     AND is_active AND effective_from > CURRENT_DATE;

  IF v_cur_id IS NOT NULL THEN
    IF v_cur_from >= v_from THEN
      -- same-day edit of a rule that started today: replace it
      UPDATE public.commission_rules
         SET is_active = false, updated_at = now()
       WHERE id = v_cur_id;
    ELSE
      -- the current rule stays active up to the day before the new one starts
      UPDATE public.commission_rules
         SET effective_to = v_from - 1, updated_at = now()
       WHERE id = v_cur_id;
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
    jsonb_build_object('entity_type', p_entity_type,
                       'entity_key', p_entity_key,
                       'old_rate', v_cur_rate,
                       'rate', p_rate,
                       'effective_from', v_from,
                       'description', p_description));
  RETURN v_new_id;
END;
$function$;
REVOKE ALL ON FUNCTION public.set_commission_rate(text, text, numeric, date, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_commission_rate(text, text, numeric, date, text) TO authenticated, service_role;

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
REVOKE ALL ON FUNCTION public._resolve_commission_rate(text, uuid, uuid) FROM PUBLIC, anon, authenticated;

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
REVOKE ALL ON FUNCTION public.my_commission_rate(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.my_commission_rate(text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public._commission_bucket_amount(p_from timestamp with time zone, p_to timestamp with time zone, p_bucket text)
 RETURNS numeric
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_rate numeric;
  v_key text;
BEGIN
  IF p_bucket = 'merchant' THEN
    v_key := 'merchant';
  ELSE
    v_key := 'provider';
  END IF;
  SELECT c.rate INTO v_rate
    FROM public.commission_rules c
   WHERE c.entity_type = 'account_type'
     AND c.entity_key = v_key
     AND c.effective_from <= CURRENT_DATE
     AND (c.effective_to IS NULL OR c.effective_to >= CURRENT_DATE)
   ORDER BY c.effective_from DESC, c.created_at DESC
   LIMIT 1;
  v_rate := COALESCE(v_rate, CASE WHEN p_bucket = 'merchant' THEN 3 ELSE 7 END);
  RETURN (SELECT COALESCE(SUM(pc.commission_amount), 0)
            FROM public.platform_commissions pc
           WHERE pc.commission_rate = v_rate
             AND pc.status <> 'reversed'
             AND pc.created_at >= p_from
             AND pc.created_at <= p_to);
END;
$function$;


CREATE OR REPLACE FUNCTION public.owner_get_wallet_settings()
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  RETURN jsonb_build_object('ok', true,
    'settings', (SELECT to_jsonb(s) - 'id' FROM public.merchant_wallet_settings s WHERE id = 1),
    'limits', COALESCE((SELECT jsonb_agg(jsonb_build_object('region_id', region_id, 'grace_hours', grace_hours, 'debt_cap', debt_cap) ORDER BY region_id NULLS FIRST)
                          FROM public.merchant_wallet_limits), '[]'::jsonb));
END;
$function$;

CREATE OR REPLACE FUNCTION public.owner_update_wallet_settings(p_settings jsonb)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE k text; allowed text[] := ARRAY['merchant_commission_pct','delivery_commission_pct','unlock_buffer','warn_lead_hours','lock_enabled','override_hours'];
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF p_settings IS NULL OR jsonb_typeof(p_settings) <> 'object' THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID'); END IF;
  FOR k IN SELECT jsonb_object_keys(p_settings) LOOP
    IF NOT (k = ANY (allowed)) THEN RETURN jsonb_build_object('ok', false, 'code', 'UNKNOWN_KEY'); END IF;
  END LOOP;
  UPDATE public.merchant_wallet_settings SET
    merchant_commission_pct = COALESCE((p_settings->>'merchant_commission_pct')::numeric, merchant_commission_pct),
    delivery_commission_pct = COALESCE((p_settings->>'delivery_commission_pct')::numeric, delivery_commission_pct),
    unlock_buffer = COALESCE((p_settings->>'unlock_buffer')::numeric, unlock_buffer),
    warn_lead_hours = COALESCE((p_settings->>'warn_lead_hours')::integer, warn_lead_hours),
    lock_enabled = COALESCE((p_settings->>'lock_enabled')::boolean, lock_enabled),
    override_hours = COALESCE((p_settings->>'override_hours')::integer, override_hours),
    updated_by = auth.uid(), updated_at = now()
   WHERE id = 1;
  INSERT INTO public.merchant_wallet_changes (actor_id, area, detail) VALUES (auth.uid(), 'settings', p_settings);
  RETURN jsonb_build_object('ok', true);
END;
$function$;

COMMENT ON TABLE public.commission_rates IS NULL;
