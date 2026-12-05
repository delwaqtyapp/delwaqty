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
-- 749 revoked this from clients; a recreated function gets PUBLIC EXECUTE by
-- default, so the revoke has to be repeated or the rollback hands anon and
-- authenticated a SECURITY DEFINER reader that takes any id and returns that
-- account's, governorate's or platform's percentage.
REVOKE ALL ON FUNCTION public._resolve_commission_rate(text, uuid, uuid) FROM PUBLIC, anon, authenticated;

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

-- ── The POS call sites: put the owner-id call back ─────────────────────────
-- 888 patched pos_create_sale and cashier_sync_push to pass the merchant row
-- instead of its owner's user id, because the resolver can no longer pick a
-- shop for an owner with more than one. Rolling the readers back without
-- rolling these back leaves the till on the three-argument, commission_rates-
-- only resolver: an explicit 0% account rule in commission_rules stops applying
-- at the till while every other path still honours it. Both bodies go back, and
-- the postcheck below proves it.
DO $pos$
DECLARE
  v_sig text;
  v_def text;
  v_n int;
  v_patched constant text := $q$v_rate := public._resolve_commission_rate('merchant', v_merchant.id, NULL);$q$;
  v_orig constant text := $q$v_rate := public.get_commission_rate('merchant', v_merchant.type, v_merchant.owner_user_id);$q$;
BEGIN
  FOREACH v_sig IN ARRAY ARRAY['pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text)',
                               'cashier_sync_push(uuid,jsonb,uuid,text)'] LOOP
    v_def := pg_get_functiondef(('public.'||v_sig)::regprocedure);
    IF position(v_orig in v_def) > 0 THEN
      RAISE NOTICE '888 rollback: % already calls get_commission_rate', v_sig;
      CONTINUE;
    END IF;
    v_n := (length(v_def) - length(replace(v_def, v_patched, ''))) / length(v_patched);
    IF v_n <> 1 THEN
      RAISE EXCEPTION '888 rollback: % has % uses of the 888 commission call, expected exactly 1 (body drifted)', v_sig, v_n;
    END IF;
    EXECUTE replace(v_def, v_patched, v_orig);
    IF position(v_orig in pg_get_functiondef(('public.'||v_sig)::regprocedure)) = 0 THEN
      RAISE EXCEPTION '888 rollback: % still does not call get_commission_rate after the rewrite', v_sig;
    END IF;
  END LOOP;
END $pos$;

-- ── The backfill 888 taught to ask for a level ────────────────────────────
-- 888 patched admin_backfill_missing_commissions to ask the resolution for the
-- level instead of asking the till's reader for a rate. Dropping the resolver
-- without putting that body back leaves an authorised backfill calling a
-- function that no longer exists, so the first person to use the rollback for
-- its purpose finds the backfill broken. A rollback that leaves a live function
-- pointing at a dropped one is worse than no rollback, because it is the thing
-- everyone trusts after a bad deploy.
--
-- The body goes back to the 607 shape: ask get_commission_rate, treat NULL as
-- still missing. 607's classification order is untouched.
DO $backfill$
DECLARE
  v_def text;
  v_a_decl constant text := $q$  v_res jsonb;   -- 888: the resolution, with the level that says whether a rule exists$q$;
  v_a_rate constant text := $q$    -- 888: the backfill acts only on a rule recorded for this merchant. The
    -- platform-wide rate and the stated default are both answers about the
    -- platform, not about this shop, so a sale from before either existed stays
    -- missing instead of being charged after the fact.
    v_res := public._commission_rate_resolution('merchant', v_merchant.id, NULL, v_merchant.owner_user_id, v_merchant.type);
    v_rate := (v_res->>'rate')::numeric;
    IF v_rate IS NULL OR (v_res->>'level') NOT IN
         ('account_rule', 'individual_rate', 'service_category', 'governorate') THEN$q$;
  v_r_rate constant text := $q$    v_rate := public.get_commission_rate('merchant', v_merchant.type, v_merchant.owner_user_id);
    IF v_rate IS NULL THEN$q$;
BEGIN
  IF to_regprocedure('public.admin_backfill_missing_commissions(uuid[])') IS NULL THEN
    RAISE NOTICE '888 rollback: no backfill on this environment';
    RETURN;
  END IF;
  v_def := pg_get_functiondef('public.admin_backfill_missing_commissions(uuid[])'::regprocedure);
  IF position('_commission_rate_resolution' in v_def) = 0 THEN
    RAISE NOTICE '888 rollback: the backfill already asks the till reader';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a_rate, ''))) / length(v_a_rate) <> 1 THEN
    RAISE EXCEPTION '888 rollback: backfill rate anchor not found exactly once (body drifted)';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a_decl, ''))) / length(v_a_decl) <> 1 THEN
    RAISE EXCEPTION '888 rollback: backfill DECLARE anchor not found exactly once (body drifted)';
  END IF;
  EXECUTE replace(replace(v_def, v_a_rate, v_r_rate), v_a_decl, '');
  IF position('_commission_rate_resolution' in
       pg_get_functiondef('public.admin_backfill_missing_commissions(uuid[])'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '888 rollback: the backfill still calls the dropped resolver';
  END IF;
END $backfill$;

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
  -- effective privileges, not just the definition: 749 revoked this from clients
  IF has_function_privilege('anon', 'public._resolve_commission_rate(text,uuid,uuid)', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public._resolve_commission_rate(text,uuid,uuid)', 'EXECUTE') THEN
    v_bad := array_append(v_bad, 'the rolled-back resolver is executable by anon or authenticated');
  END IF;
  -- both POS bodies read commission_rules again
  IF position('public.get_commission_rate(''merchant'', v_merchant.type, v_merchant.owner_user_id)' in
       pg_get_functiondef('public.pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text)'::regprocedure)) = 0 THEN
    v_bad := array_append(v_bad, 'pos_create_sale still bypasses commission_rules after rollback');
  END IF;
  IF position('public.get_commission_rate(''merchant'', v_merchant.type, v_merchant.owner_user_id)' in
       pg_get_functiondef('public.cashier_sync_push(uuid,jsonb,uuid,text)'::regprocedure)) = 0 THEN
    v_bad := array_append(v_bad, 'cashier_sync_push still bypasses commission_rules after rollback');
  END IF;
  -- the backfill asks a reader that still exists
  IF position('_commission_rate_resolution' in
       pg_get_functiondef('public.admin_backfill_missing_commissions(uuid[])'::regprocedure)) > 0 THEN
    v_bad := array_append(v_bad, 'the backfill still calls the dropped resolver');
  END IF;
  IF position('public.get_commission_rate(' in
       pg_get_functiondef('public.admin_backfill_missing_commissions(uuid[])'::regprocedure)) = 0 THEN
    v_bad := array_append(v_bad, 'the backfill does not ask get_commission_rate after the rollback');
  END IF;
  IF array_length(v_bad, 1) > 0 THEN
    RAISE EXCEPTION '888 rollback postcheck: %', array_to_string(v_bad, '; ');
  END IF;
END $check$;
