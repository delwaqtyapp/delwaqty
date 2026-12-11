-- Rollback for 1353: restore the pre-1353 bodies and gates.
--
-- Restoring this re-opens the three defects 1353 closed (NULL insurance
-- predicate on a missing row, country-admin paid cashier plans, delegated
-- FINANCIAL_* grants). It exists so the change can be undone by name, not
-- because the old state is wanted. The re-seeded insurance_settings row
-- is left in place: deleting it would re-arm the NULL defect on purpose.
--
-- Anchor patches reverse 1353's own inserts and raise when the anchor is
-- not found exactly once, so a later change that patched these bodies is
-- never silently un-applied. No top-level BEGIN/COMMIT.

CREATE OR REPLACE FUNCTION public._insurance_enabled()
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT COALESCE(insurance_enabled, false) FROM public.insurance_settings WHERE id = 1;
$function$;
REVOKE ALL ON FUNCTION public._insurance_enabled() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._merchant_insurance_enabled()
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT COALESCE(merchant_insurance_enabled, false) FROM public.insurance_settings WHERE id = 1;
$function$;
REVOKE ALL ON FUNCTION public._merchant_insurance_enabled() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.owner_set_insurance_enabled(p_enabled boolean, p_reason text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF p_enabled IS NULL OR char_length(btrim(COALESCE(p_reason, ''))) < 3 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID');
  END IF;
  UPDATE public.insurance_settings SET insurance_enabled = p_enabled,
    updated_by = auth.uid(), updated_at = now() WHERE id = 1;
  PERFORM public.write_audit('INSURANCE_TOGGLE', 'insurance_settings', '1',
    jsonb_build_object('enabled', p_enabled, 'reason', public._749_clean_text(p_reason)));
  RETURN jsonb_build_object('ok', true, 'insurance_enabled', p_enabled);
END;
$function$;

CREATE OR REPLACE FUNCTION public.owner_set_insurance_minimums(p_merchant_min numeric, p_captain_min numeric)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF p_merchant_min IS NULL OR p_merchant_min < 0 OR p_captain_min IS NULL OR p_captain_min < 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID');
  END IF;
  UPDATE public.insurance_settings SET merchant_insurance_minimum = round(p_merchant_min, 2),
    captain_insurance_minimum = round(p_captain_min, 2),
    updated_by = auth.uid(), updated_at = now() WHERE id = 1;
  PERFORM public.write_audit('INSURANCE_MINIMUMS', 'insurance_settings', '1',
    jsonb_build_object('merchant_min', p_merchant_min, 'captain_min', p_captain_min));
  RETURN jsonb_build_object('ok', true);
END;
$function$;

DO $r1353_cashier$
DECLARE
  v_def text;
  v_anchor constant text := $A$    -- 1353: the subscription is paid to the owner and the owner
    -- activates the term; a country admin is not enough. /* 1353 */
    IF NOT public._is_owner_uid(auth.uid()) THEN
      RAISE EXCEPTION 'PAID_PLANS_REQUIRE_OWNER';
    END IF;$A$;
  v_insert constant text := $I$    IF NOT public._is_country_admin_uid(auth.uid()) THEN
      RAISE EXCEPTION 'PAID_PLANS_REQUIRE_ADMIN';
    END IF;$I$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.cashier_license_issue(uuid,text,integer,boolean)'));
  IF position('PAID_PLANS_REQUIRE_OWNER' in v_def) = 0 THEN
    RAISE NOTICE '1353 rollback: cashier owner gate not present; nothing to roll back there';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '1353 rollback aborted: 1353 cashier anchor not found exactly once - a later change owns this body';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_insert);
END $r1353_cashier$;

DO $r1353_grant$
DECLARE
  v_def text;
  v_g4_anchor constant text := $A$    -- 1353: the financial code is given by the owner alone; the
    -- 744 G4 carve-out is removed and every owner-only code, the five
    -- FINANCIAL_* included, is refused here for a non-owner. R1/R5/R6
    -- below still govern delegable codes. /* 1353 G4 */
    IF public._owner_only_permission(p_permission) THEN
      RAISE EXCEPTION 'forbidden: owner only permission' USING ERRCODE = '42501';
    END IF;$A$;
  v_g4_insert constant text := $I$    -- 744 G4: the five finance-admin codes are carved out of the
    -- owner-only gate (D-63: the finance admin is granted via
    -- Settings/appointment, not by code). R1 below is the gate for
    -- them: only a delegate holding an owner-granted appointment
    -- right for the code may grant it. PLATFORM_REVENUE and every
    -- other owner-only code stay refused here. /* 744 G4 */
    IF public._owner_only_permission(p_permission)
       AND NOT public._finance_admin_code(p_permission) THEN
      RAISE EXCEPTION 'forbidden: owner only permission' USING ERRCODE = '42501';
    END IF;$I$;
  v_level_anchor constant text := $A$  -- 1353: appointment is below your level only (885 vocabulary), checked
  -- here where the actor and the target are both known, not only in the
  -- appointment wrappers. /* 1353 LEVEL */
  IF NOT v_owner
     AND public._admin_level_rank(public._admin_level_uid(p_admin_id))
         >= public._admin_level_rank(public._admin_level_uid(v_actor)) THEN
    RAISE EXCEPTION 'APPOINT_NOT_BELOW' USING ERRCODE = '42501';
  END IF;
$A$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.grant_admin_permission(uuid,text,uuid)'));
  IF position('/* 1353 G4 */' in v_def) = 0 AND position('/* 1353 LEVEL */' in v_def) = 0 THEN
    RAISE NOTICE '1353 rollback: grant gates not present; nothing to roll back there';
    RETURN;
  END IF;
  IF position('/* 1353 LEVEL */' in v_def) > 0 THEN
    IF (length(v_def) - length(replace(v_def, v_level_anchor, ''))) / length(v_level_anchor) <> 1 THEN
      RAISE EXCEPTION '1353 rollback aborted: 1353 LEVEL anchor not found exactly once - a later change owns this body';
    END IF;
    v_def := replace(v_def, v_level_anchor, '');
  END IF;
  IF position('/* 1353 G4 */' in v_def) > 0 THEN
    IF (length(v_def) - length(replace(v_def, v_g4_anchor, ''))) / length(v_g4_anchor) <> 1 THEN
      RAISE EXCEPTION '1353 rollback aborted: 1353 G4 anchor not found exactly once - a later change owns this body';
    END IF;
    v_def := replace(v_def, v_g4_anchor, v_g4_insert);
  END IF;
  EXECUTE v_def;
END $r1353_grant$;
