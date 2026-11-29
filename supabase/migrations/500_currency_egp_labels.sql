-- 500: the platform is Egyptian (EGP). Remaining SAR labels: commission_rules (default and 20 rows), the functions that
-- write 'SAR' (set_commission_rate, platform_commission_for_reference, submit_settlement_request) and the defaults of
-- platform_settlements / regional_collections. Currency is a label only (rates are percentages, no conversion exists),
-- so no amounts change. Function bodies are otherwise identical (ACL and config are kept by CREATE OR REPLACE).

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

CREATE OR REPLACE FUNCTION public.platform_commission_for_reference(p_reference_type text, p_reference_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid           uuid := auth.uid();
  v_member_id     uuid;
  v_account_type  text;
  v_category      text;
  v_gross         numeric;
  v_rate          numeric;
  v_commission    numeric;
  v_net           numeric;
BEGIN
  IF v_uid IS NULL THEN
    RETURN NULL;
  END IF;
  IF NOT (public._is_owner_uid(v_uid)
          OR public.has_permission('MEMBER_VIEW', NULL)) THEN
    RETURN NULL;
  END IF;

  IF p_reference_type = 'order' THEN
    SELECT m.owner_user_id, 'merchant', m.type, o.total_amount
      INTO v_member_id, v_account_type, v_category, v_gross
      FROM public.orders o
      JOIN public.merchants m ON m.id = o.merchant_id
     WHERE o.id = p_reference_id;
  ELSIF p_reference_type = 'ride' THEN
    SELECT d.user_id, 'driver', NULL, COALESCE(r.fare, r.base_fare)
      INTO v_member_id, v_account_type, v_category, v_gross
      FROM public.rides r
      JOIN public.drivers d ON d.id = r.driver_id
     WHERE r.id = p_reference_id;
  ELSIF p_reference_type = 'service_booking' THEN
    SELECT sp.user_id, 'provider', sb.category_type,
           COALESCE(sb.final_price, sb.estimated_price)
      INTO v_member_id, v_account_type, v_category, v_gross
      FROM public.service_bookings sb
      JOIN public.service_providers sp ON sp.id = sb.provider_id
     WHERE sb.id = p_reference_id;
  END IF;

  IF v_member_id IS NULL THEN
    RETURN NULL;
  END IF;

  v_gross := COALESCE(v_gross, 0);
  v_rate  := public.get_commission_rate(v_account_type, v_category, v_member_id);
  IF v_rate IS NULL THEN
    RETURN NULL;
  END IF;
  v_commission := public.calculate_commission(v_gross, v_rate);
  v_net        := ROUND(v_gross - v_commission, 2);

  INSERT INTO public.platform_commissions
    (member_id, reference_type, reference_id, gross_amount, commission_rate,
     commission_amount, net_amount, currency, created_by)
  VALUES
    (v_member_id, p_reference_type, p_reference_id, v_gross, v_rate,
     v_commission, v_net, 'EGP', v_uid)
  ON CONFLICT (reference_type, reference_id) DO NOTHING;  -- preserve first snapshot

  RETURN jsonb_build_object(
    'member_id',       v_member_id,
    'reference_type',  p_reference_type,
    'reference_id',    p_reference_id,
    'account_type',    v_account_type,
    'service_category', v_category,
    'gross_amount',    v_gross,
    'commission_rate', v_rate,
    'commission_amount', v_commission,
    'net_amount',      v_net,
    'currency',        'EGP'
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.submit_settlement_request(p_amount numeric, p_payment_method text DEFAULT 'bank_transfer'::text, p_reference text DEFAULT NULL::text, p_proof_path text DEFAULT NULL::text, p_message text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_region uuid;
  v_id uuid;
BEGIN
  IF v_uid IS NULL OR NOT public.is_admin() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT');
  END IF;
  SELECT region_id INTO v_region FROM public.admin_region_assignments
   WHERE admin_id = v_uid LIMIT 1;
  IF v_region IS NULL AND NOT public._is_country_admin_uid(v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;

  INSERT INTO public.platform_settlements
    (admin_id, region_id, amount, currency, payment_method, reference, proof_path, message)
  VALUES
    (v_uid, v_region, p_amount, 'EGP', p_payment_method, p_reference, p_proof_path, p_message)
  RETURNING id INTO v_id;
  -- (reference column uses p_reference; fix below)
  UPDATE public.platform_settlements
     SET reference = p_reference, message = p_message
   WHERE id = v_id;

  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'id', v_id, 'status', 'pending');
END;
$function$;

ALTER TABLE public.commission_rules ALTER COLUMN currency SET DEFAULT 'EGP';
ALTER TABLE public.platform_settlements ALTER COLUMN currency SET DEFAULT 'EGP';
ALTER TABLE public.regional_collections ALTER COLUMN currency SET DEFAULT 'EGP';
UPDATE public.commission_rules SET currency = 'EGP' WHERE currency = 'SAR';
