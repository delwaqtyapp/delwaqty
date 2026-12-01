-- 590: commission rates are one editable set in the admin panel, and every reader uses it.
-- Idempotent where noted. No top-level BEGIN/COMMIT (applier wraps).
--
-- What this changes
--  1. get_commission_rate: merchants ignore service_category rows, so the single account_type 'merchant'
--     row (admin box) wins for every merchant type. A per-account override still wins first.
--  2. The dead rows are retired (is_active=false, marker '[590]' in description): all service_type rows
--     (nothing ever read them) and every merchant-type category row (all merchants.type values except the home-service ones providers use, plus marketplace). The migration
--     aborts if one of those category rates differs from the merchant default, so no rate changes silently.
--  0. unique index on (entity_type, entity_key, effective_from) where active, so a scheduled change can coexist.
--  3. set_commission_rate: bounds 0-50, entity types account / account_type / service_category only, no
--     past effective dates, merchant categories refused. A future effective_from now keeps the current
--     rule active until the day before (the old code deactivated it at once, which made get_commission_rate
--     return NULL = 0% commission until the new row started, and the new future row was never activated).
--     Past orders keep their rate: platform_commissions stores rate and amount per settled order.
--  4. my_commission_rate(p_account_type) and my_order_commission(p_order_id): read-only, own data only.
-- Preconditions pin the live bodies (md5 of prosrc), so a drifted function aborts the migration.
DO $a0$
BEGIN
  IF (SELECT md5(prosrc) FROM pg_proc WHERE oid = 'public.get_commission_rate(text,text,uuid)'::regprocedure) <> '7e6e610995b96604ca2e9bd3b8ca4297' THEN
    RAISE EXCEPTION '590 A0: get_commission_rate changed since review';
  END IF;
  IF (SELECT md5(prosrc) FROM pg_proc WHERE oid = 'public.set_commission_rate(text,text,numeric,date,text)'::regprocedure) <> '9f149a5f92d96f2a5d2c758a65a3afaf' THEN
    RAISE EXCEPTION '590 A0: set_commission_rate changed since review';
  END IF;
  -- settlement falls back to 0% when a rate is missing: both defaults must exist today (skipped on an empty table, i.e. a fresh CI database)
  IF EXISTS (SELECT 1 FROM public.commission_rules) AND (NOT EXISTS (SELECT 1 FROM public.commission_rules c WHERE c.entity_type='account_type' AND c.entity_key='merchant'
       AND c.is_active AND c.effective_from <= CURRENT_DATE AND (c.effective_to IS NULL OR c.effective_to >= CURRENT_DATE))
     OR NOT EXISTS (SELECT 1 FROM public.commission_rules c WHERE c.entity_type='account_type' AND c.entity_key='driver'
       AND c.is_active AND c.effective_from <= CURRENT_DATE AND (c.effective_to IS NULL OR c.effective_to >= CURRENT_DATE))) THEN
    RAISE EXCEPTION '590 A0: no active merchant or driver account_type commission rule';
  END IF;
  -- the rows we retire must equal the merchant default today
  IF EXISTS (
    SELECT 1 FROM public.commission_rules c
     WHERE c.entity_type = 'service_category' AND c.entity_key = ANY(ARRAY['accessories','advertising','bakery','butcher','cafe','carwash','clothing','dairy','electronics','fashion','fitness','flowers','food','fruits','furniture','gas','general','grocery','home','juice_shop','marketplace','meat','mobile','other','perfumes','petShop','restaurant','seafood','shoes','spices','supermarket','sweets','vegetables']::text[])
       AND c.is_active AND c.effective_from <= CURRENT_DATE AND (c.effective_to IS NULL OR c.effective_to >= CURRENT_DATE)
       AND c.rate IS DISTINCT FROM (
         SELECT m.rate FROM public.commission_rules m
          WHERE m.entity_type = 'account_type' AND m.entity_key = 'merchant' AND m.is_active
            AND m.effective_from <= CURRENT_DATE AND (m.effective_to IS NULL OR m.effective_to >= CURRENT_DATE)
          ORDER BY m.effective_from DESC, m.created_at DESC LIMIT 1)
  ) THEN
    RAISE EXCEPTION '590 A0: a merchant category rate differs from the merchant default; decide before consolidating';
  END IF;
END $a0$;

-- 0. one active row per entity AND start date (was: one active row per entity). A scheduled change
--    needs the current rule and the pending one active at once; get_commission_rate already picks by date.
DROP INDEX IF EXISTS public.commission_rules_one_active_idx;
CREATE UNIQUE INDEX IF NOT EXISTS commission_rules_one_active_per_start_idx
  ON public.commission_rules (entity_type, entity_key, effective_from) WHERE is_active;

-- 1. merchants use one rate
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
UPDATE public.commission_rules
   SET is_active = false,
       effective_to = CASE WHEN effective_from > CURRENT_DATE THEN effective_to
                           ELSE LEAST(COALESCE(effective_to, CURRENT_DATE), CURRENT_DATE) END,
       description = COALESCE(description, '') || ' [590]',
       updated_at = now()
 WHERE is_active
   AND (entity_type = 'service_type'
        OR (entity_type = 'service_category' AND entity_key = ANY(ARRAY['accessories','advertising','bakery','butcher','cafe','carwash','clothing','dairy','electronics','fashion','fitness','flowers','food','fruits','furniture','gas','general','grocery','home','juice_shop','marketplace','meat','mobile','other','perfumes','petShop','restaurant','seafood','shoes','spices','supermarket','sweets','vegetables']::text[])));

-- 3. the admin edit RPC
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

-- 4a. the caller's own current rate (merchant or driver), for the app screens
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

-- 4b. what was actually deducted on one of the caller's own settled orders
CREATE OR REPLACE FUNCTION public.my_order_commission(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated' USING ERRCODE = '28000';
  END IF;
  RETURN COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
             'role', CASE pc.reference_type WHEN 'order' THEN 'merchant' ELSE 'driver' END,
             'gross', pc.gross_amount, 'rate', pc.commission_rate,
             'commission', pc.commission_amount, 'net', pc.net_amount, 'currency', pc.currency)
           ORDER BY pc.reference_type)
      FROM public.platform_commissions pc
     WHERE pc.reference_id = p_order_id
       AND pc.member_id = v_uid
       AND pc.reference_type IN ('order', 'order_driver')), '[]'::jsonb);
END;
$function$;
REVOKE ALL ON FUNCTION public.my_order_commission(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.my_order_commission(uuid) TO authenticated, service_role;
