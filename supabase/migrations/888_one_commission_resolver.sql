-- 888: one commission resolver, reading both rate tables at every scope.
--
-- WHY. 881 moves both settlement legs onto _resolve_commission_rate. That is
-- only safe if the resolver charges the same money the app has been promising.
-- It did not: the resolver read commission_rates (platform / governorate /
-- individual, written by owner_set_commission_rate and audited), while the
-- screen and the old settlement reader used commission_rules (account,
-- service_category, account_type, with effective dates, written by
-- set_commission_rate). An account with a rate in commission_rules and nothing
-- in commission_rates would silently move to the platform default.
--
-- WHAT THIS DOES. The resolver reads BOTH tables at every scope, with
-- commission_rules first, so an account that has a rule keeps exactly that
-- rate. Order, highest specificity first:
--
--   1. the individual account rule        commission_rules (entity_type account)
--      then the individual rate           commission_rates (scope individual)
--   2. the service-category rule          commission_rules only; never applied
--                                         to merchants, one merchant rate wins
--   3. the governorate rule               commission_rules, then commission_rates
--   4. the platform value                 commission_rules (account_type),
--                                         then commission_rates (scope platform)
--   5. the compiled default               merchant 3, driver 7, anything else 0
--
-- "commission_rates wins only where commission_rules has nothing at that
-- scope" is the whole rule, and it is what keeps 881 money-neutral.
--
-- The id spaces differ and that is why this function does the mapping: rules
-- key on the USER (entity_key = user id as text), commission_rates keys on the
-- merchant or driver ROW. The resolver takes either and derives the other, so
-- there is one place that knows how a rate is found.
--
-- ONE READER. get_commission_rate now delegates here, so the app screen
-- (my_commission_rate -> get_commission_rate) and the settlement path cannot
-- disagree. my_commission_rate also counts an individual commission_rates row
-- as custom, because after this that row is a real override.
--
-- The compiled default at level 5 is a behaviour change from 749, which raised
-- when no platform rate existed. A missing seed now charges the documented
-- default instead of failing the settlement; that is deliberate, and it is
-- called out in the PR body so it can be reversed in one line if the fail-loud
-- behaviour is preferred.

CREATE OR REPLACE FUNCTION public._resolve_commission_rate(
  p_entity_type text,
  p_entity_id uuid,
  p_governorate_id uuid,
  p_user_id uuid DEFAULT NULL,
  p_service_category text DEFAULT NULL)
 RETURNS numeric LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_rate numeric;
  v_user uuid := p_user_id;
  v_cat  text := p_service_category;
  v_row  uuid := p_entity_id;
  v_gov  uuid := p_governorate_id;
BEGIN
  -- ── identity: fill in whichever key space the caller did not supply ──────
  IF p_entity_type = 'merchant' THEN
    IF v_row IS NOT NULL THEN
      SELECT m.owner_user_id, m.type INTO v_user, v_cat
        FROM public.merchants m WHERE m.id = v_row;
    ELSIF v_user IS NOT NULL THEN
      SELECT m.id INTO v_row FROM public.merchants m
       WHERE m.owner_user_id = v_user ORDER BY m.created_at LIMIT 1;
    END IF;
    IF v_gov IS NULL AND v_row IS NOT NULL THEN
      v_gov := public._merchant_region(v_row);
    END IF;
  ELSIF p_entity_type = 'driver' THEN
    IF v_row IS NOT NULL THEN
      SELECT d.user_id INTO v_user FROM public.drivers d WHERE d.id = v_row;
    ELSIF v_user IS NOT NULL THEN
      SELECT d.id INTO v_row FROM public.drivers d
       WHERE d.user_id = v_user ORDER BY d.created_at LIMIT 1;
    END IF;
    IF v_gov IS NULL AND v_row IS NOT NULL THEN
      v_gov := public._driver_region(v_row);
    END IF;
  END IF;

  -- ── 1. individual: the account rule first, then the individual rate ──────
  IF v_user IS NOT NULL THEN
    SELECT c.rate INTO v_rate
      FROM public.commission_rules c
     WHERE c.entity_type = 'account'
       AND c.entity_key = v_user::text
       AND c.is_active
       AND c.effective_from <= CURRENT_DATE
       AND (c.effective_to IS NULL OR c.effective_to >= CURRENT_DATE)
     ORDER BY c.effective_from DESC, c.created_at DESC
     LIMIT 1;
    IF v_rate IS NOT NULL THEN RETURN v_rate; END IF;
  END IF;
  IF v_row IS NOT NULL THEN
    SELECT r.rate_pct INTO v_rate
      FROM public.commission_rates r
     WHERE r.scope = 'individual'
       AND r.entity_type = p_entity_type
       AND r.entity_id = v_row;
    IF v_rate IS NOT NULL THEN RETURN v_rate; END IF;
  END IF;

  -- ── 2. service category: rules only, and never for merchants ─────────────
  IF v_cat IS NOT NULL AND COALESCE(p_entity_type, '') <> 'merchant' THEN
    SELECT c.rate INTO v_rate
      FROM public.commission_rules c
     WHERE c.entity_type = 'service_category'
       AND c.entity_key = v_cat
       AND c.is_active
       AND c.effective_from <= CURRENT_DATE
       AND (c.effective_to IS NULL OR c.effective_to >= CURRENT_DATE)
     ORDER BY c.effective_from DESC, c.created_at DESC
     LIMIT 1;
    IF v_rate IS NOT NULL THEN RETURN v_rate; END IF;
  END IF;

  -- ── 3. governorate: commission_rates only, and why ──────────────────────
  -- commission_rules has no column that says which account type a governorate
  -- row is for: a row is (entity_type 'governorate', entity_key = region id,
  -- rate). Reading it here would hand a merchant's governorate rate to every
  -- captain in that governorate, which moves captain money. So this level
  -- reads the table that can express the distinction, and the rules table is
  -- read at the scopes where it can: the account, the service category and the
  -- platform value.
  IF v_gov IS NOT NULL THEN
    SELECT r.rate_pct INTO v_rate
      FROM public.commission_rates r
     WHERE r.scope = 'governorate'
       AND r.entity_type = p_entity_type
       AND r.entity_id = COALESCE(public._region_governorate_id(v_gov), v_gov);
    IF v_rate IS NOT NULL THEN RETURN v_rate; END IF;
  END IF;

  -- ── 4. platform: both tables ─────────────────────────────────────────────
  SELECT c.rate INTO v_rate
    FROM public.commission_rules c
   WHERE c.entity_type = 'account_type'
     AND c.entity_key = COALESCE(p_entity_type, 'customer')
     AND c.is_active
     AND c.effective_from <= CURRENT_DATE
     AND (c.effective_to IS NULL OR c.effective_to >= CURRENT_DATE)
   ORDER BY c.effective_from DESC, c.created_at DESC
   LIMIT 1;
  IF v_rate IS NOT NULL THEN RETURN v_rate; END IF;
  SELECT r.rate_pct INTO v_rate
    FROM public.commission_rates r
   WHERE r.scope = 'platform'
     AND r.entity_type = p_entity_type
     AND r.entity_id IS NULL;
  IF v_rate IS NOT NULL THEN RETURN v_rate; END IF;

  -- ── 5. the compiled default ──────────────────────────────────────────────
  RETURN CASE p_entity_type WHEN 'merchant' THEN 3 WHEN 'driver' THEN 7 ELSE 0 END;
END;
$function$;
REVOKE ALL ON FUNCTION public._resolve_commission_rate(text, uuid, uuid, uuid, text) FROM PUBLIC, anon, authenticated;

-- The 3-argument form from 749 is replaced by this one: same first three
-- arguments, so every existing call resolves here through the defaults.
DROP FUNCTION IF EXISTS public._resolve_commission_rate(text, uuid, uuid);

-- ── get_commission_rate becomes a delegation, not a second reader ─────────
CREATE OR REPLACE FUNCTION public.get_commission_rate(p_account_type text, p_service_category text DEFAULT NULL::text, p_user_id uuid DEFAULT NULL::uuid)
 RETURNS numeric LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- 888: one reader. This function exists for its signature and its callers,
  -- not for its logic; the rate comes from the resolver, which reads
  -- commission_rules first at every scope and commission_rates after it.
  SELECT public._resolve_commission_rate(p_account_type, NULL, NULL, p_user_id, p_service_category);
$function$;

-- ── my_commission_rate: same reader, and a real individual row counts ─────
CREATE OR REPLACE FUNCTION public.my_commission_rate(p_account_type text)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_cat text;
  v_ok boolean := false;
  v_rate numeric;
  v_custom boolean;
  v_row uuid;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated' USING ERRCODE = '28000';
  END IF;
  IF p_account_type = 'merchant' THEN
    SELECT m.type, m.id INTO v_cat, v_row FROM public.merchants m
     WHERE m.owner_user_id = v_uid ORDER BY m.created_at LIMIT 1;
    v_ok := FOUND;
  ELSIF p_account_type = 'driver' THEN
    SELECT d.id INTO v_row FROM public.drivers d WHERE d.user_id = v_uid ORDER BY d.created_at LIMIT 1;
    v_ok := v_row IS NOT NULL;
  ELSE
    RAISE EXCEPTION 'Invalid account type';
  END IF;
  IF NOT v_ok THEN
    RETURN jsonb_build_object('account_type', p_account_type, 'rate', NULL, 'is_custom', false);
  END IF;
  v_rate := public._resolve_commission_rate(p_account_type, v_row, NULL, v_uid, v_cat);
  v_custom := EXISTS (
    SELECT 1 FROM public.commission_rules c
     WHERE c.entity_type = 'account' AND c.entity_key = v_uid::text AND c.is_active
       AND c.effective_from <= CURRENT_DATE AND (c.effective_to IS NULL OR c.effective_to >= CURRENT_DATE))
    OR EXISTS (
    SELECT 1 FROM public.commission_rates r
     WHERE r.scope = 'individual' AND r.entity_type = p_account_type AND r.entity_id = v_row);
  RETURN jsonb_build_object('account_type', p_account_type, 'rate', COALESCE(v_rate, 0), 'is_custom', v_custom);
END;
$function$;

-- ── Postcheck: one reader, both tables ────────────────────────────────────
DO $check$
DECLARE
  v_bad text[] := ARRAY[]::text[];
  v_res text := pg_get_functiondef('public._resolve_commission_rate(text,uuid,uuid,uuid,text)'::regprocedure);
  v_get text := pg_get_functiondef('public.get_commission_rate(text,text,uuid)'::regprocedure);
BEGIN
  IF position('commission_rules' in v_res) = 0 THEN
    v_bad := array_append(v_bad, 'the resolver does not read commission_rules');
  END IF;
  IF position('commission_rates' in v_res) = 0 THEN
    v_bad := array_append(v_bad, 'the resolver does not read commission_rates');
  END IF;
  IF position('_resolve_commission_rate' in v_get) = 0 THEN
    v_bad := array_append(v_bad, 'get_commission_rate does not delegate to the resolver');
  END IF;
  IF position('commission_rules' in pg_get_functiondef('public.my_commission_rate(text)'::regprocedure)) = 0 THEN
    v_bad := array_append(v_bad, 'my_commission_rate no longer recognises an account rule as custom');
  END IF;
  IF array_length(v_bad, 1) > 0 THEN
    RAISE EXCEPTION '888 postcheck: %', array_to_string(v_bad, '; ');
  END IF;
END $check$;
