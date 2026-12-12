-- 1353: insurance fails closed, and financial grants are the owner's alone.
--
-- Number: 1353 by the recorded procedure (CONTRIBUTING "Migration numbers",
-- read live on master 4f8b809b): highest on master is 1343; 1344-1352,
-- 1357, 1360-1365, 1367 and 1370 are claimed by open PRs (all 743 open PRs
-- listed 2026-12-12 ~01:50 EET); 1353 is the next free. Provisional until
-- merge, as the procedure states; the merge-time allocator settles it.
--
-- Three confirmed defects from the clean-tester-launch audit:
--
-- 1. INSURANCE MISSING ROW (749/1227). _insurance_enabled() is
--    `SELECT COALESCE(insurance_enabled, false) ... WHERE id = 1`: with no
--    row the SELECT returns no row, so the function returns NULL despite
--    its own comment ("false when the row is missing"). Every
--    `IF NOT public._insurance_enabled()` guard then evaluates NULL and
--    does not fire, so top-ups are allowed while insurance is meant to be
--    off. _merchant_insurance_enabled() (1227) has the same shape. The
--    owner setters UPDATE + write_audit + ok:true with no row-count
--    check: silent success and an audit row for a change that never
--    happened. Fix: COALESCE around the scalar subquery (false when the
--    row is absent), setters refuse SETTINGS_ROW_MISSING before any
--    audit, and the row is re-seeded idempotently (defaults: off,
--    merchant minimum 200, captain minimum 500 - the owner minima).
--
-- 2. CASHIER PAID PLANS (635). cashier_license_issue lets any country
--    admin issue a paid plan. Owner rule: the cashier subscription is
--    paid to the owner and the owner activates the term. Fix: paid plans
--    require _is_owner_uid, refusal PAID_PLANS_REQUIRE_OWNER. The trial
--    path is unchanged (the shop issues its own trial).
--
-- 3. FINANCIAL GRANTS (744 G4 + missing level check). 744 carved the five
--    FINANCIAL_* codes out of the owner-only gate, so a delegated
--    supervisor holding an owner-granted appointment right can grant a
--    financial code. Owner rule: the financial code is given by the
--    owner alone. Fix: restore the 610 owner-only gate for every
--    owner-only code (R1/R5/R6 stay for delegable codes). And
--    grant_admin_permission itself has no explicit level check (885's
--    _assert_may_appoint guards only the appointment wrappers): a
--    non-owner actor is now refused APPOINT_NOT_BELOW when the target's
--    level rank is above the actor's (885 vocabulary). Equal rank stays
--    governed by the supervisor gate: a supervisor granting to their own
--    subordinate at the same nominal level is the existing delegation
--    shape (554 regression), and refusing it would break that road.
--
-- NOT in this file: the tip wallet backend row. Whether a wallet tip is
-- wallet-funded or cash-recorded is a named owner decision; the draft
-- waits for that word and is not smuggled in here.
--
-- Idempotent anchor patches (649/658/676/744 pattern): each patch skips
-- when its end state is already present and raises when its anchor is
-- not found exactly once. No top-level BEGIN/COMMIT.

-- ── 1a. re-seed the settings row (defaults carry 200/500, feature off) ──
INSERT INTO public.insurance_settings (id) VALUES (1) ON CONFLICT (id) DO NOTHING;

-- ── 1b. predicates fail closed on a missing row ──
CREATE OR REPLACE FUNCTION public._insurance_enabled()
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- 1353: false when the row is missing. The COALESCE must wrap the
  -- subquery: inside a no-row SELECT it never runs and NULL leaks out,
  -- and `IF NOT NULL` does not fire.
  SELECT COALESCE((SELECT insurance_enabled FROM public.insurance_settings WHERE id = 1), false);
$function$;
REVOKE ALL ON FUNCTION public._insurance_enabled() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._merchant_insurance_enabled()
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- 1353: same fail-closed shape as _insurance_enabled().
  SELECT COALESCE((SELECT merchant_insurance_enabled FROM public.insurance_settings WHERE id = 1), false);
$function$;
REVOKE ALL ON FUNCTION public._merchant_insurance_enabled() FROM PUBLIC, anon, authenticated;

-- ── 1c. setters refuse loudly when the row is missing, before any audit ──
CREATE OR REPLACE FUNCTION public.owner_set_insurance_enabled(p_enabled boolean, p_reason text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_rows integer;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF p_enabled IS NULL OR char_length(btrim(COALESCE(p_reason, ''))) < 3 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID');
  END IF;
  UPDATE public.insurance_settings SET insurance_enabled = p_enabled,
    updated_by = auth.uid(), updated_at = now() WHERE id = 1;
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  IF v_rows = 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'SETTINGS_ROW_MISSING');
  END IF;
  PERFORM public.write_audit('INSURANCE_TOGGLE', 'insurance_settings', '1',
    jsonb_build_object('enabled', p_enabled, 'reason', public._749_clean_text(p_reason)));
  RETURN jsonb_build_object('ok', true, 'insurance_enabled', p_enabled);
END;
$function$;

CREATE OR REPLACE FUNCTION public.owner_set_insurance_minimums(p_merchant_min numeric, p_captain_min numeric)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_rows integer;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF p_merchant_min IS NULL OR p_merchant_min < 0 OR p_captain_min IS NULL OR p_captain_min < 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID');
  END IF;
  UPDATE public.insurance_settings SET merchant_insurance_minimum = round(p_merchant_min, 2),
    captain_insurance_minimum = round(p_captain_min, 2),
    updated_by = auth.uid(), updated_at = now() WHERE id = 1;
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  IF v_rows = 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'SETTINGS_ROW_MISSING');
  END IF;
  PERFORM public.write_audit('INSURANCE_MINIMUMS', 'insurance_settings', '1',
    jsonb_build_object('merchant_min', p_merchant_min, 'captain_min', p_captain_min));
  RETURN jsonb_build_object('ok', true);
END;
$function$;

-- ── 2. paid cashier plans are the owner's alone (anchor patch on 635) ──
DO $m1353_cashier$
DECLARE
  v_def text;
  v_anchor constant text := $A$    IF NOT public._is_country_admin_uid(auth.uid()) THEN
      RAISE EXCEPTION 'PAID_PLANS_REQUIRE_ADMIN';
    END IF;$A$;
  v_insert constant text := $I$    -- 1353: the subscription is paid to the owner and the owner
    -- activates the term; a country admin is not enough. /* 1353 */
    IF NOT public._is_owner_uid(auth.uid()) THEN
      RAISE EXCEPTION 'PAID_PLANS_REQUIRE_OWNER';
    END IF;$I$;
BEGIN
  IF to_regprocedure('public.cashier_license_issue(uuid,text,integer,boolean)') IS NULL THEN
    RAISE EXCEPTION '1353 aborted: cashier_license_issue missing';
  END IF;
  v_def := pg_get_functiondef(to_regprocedure('public.cashier_license_issue(uuid,text,integer,boolean)'));
  IF position('PAID_PLANS_REQUIRE_OWNER' in v_def) > 0 THEN
    RETURN; -- already applied
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '1353 aborted: paid-plan anchor not found exactly once in cashier_license_issue - reconcile drift before patching';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_insert);
  v_def := pg_get_functiondef(to_regprocedure('public.cashier_license_issue(uuid,text,integer,boolean)'));
  IF position('PAID_PLANS_REQUIRE_OWNER' in v_def) = 0
     OR position('PAID_PLANS_REQUIRE_ADMIN' in v_def) > 0 THEN
    RAISE EXCEPTION '1353 postcheck failed for cashier_license_issue';
  END IF;
END $m1353_cashier$;

-- ── 3a. restore the owner-only gate for FINANCIAL_* (undo 744 G4) ──
DO $m1353_g4$
DECLARE
  v_def text;
  v_anchor constant text := $A$    -- 744 G4: the five finance-admin codes are carved out of the
    -- owner-only gate (D-63: the finance admin is granted via
    -- Settings/appointment, not by code). R1 below is the gate for
    -- them: only a delegate holding an owner-granted appointment
    -- right for the code may grant it. PLATFORM_REVENUE and every
    -- other owner-only code stay refused here. /* 744 G4 */
    IF public._owner_only_permission(p_permission)
       AND NOT public._finance_admin_code(p_permission) THEN
      RAISE EXCEPTION 'forbidden: owner only permission' USING ERRCODE = '42501';
    END IF;$A$;
  v_insert constant text := $I$    -- 1353: the financial code is given by the owner alone; the
    -- 744 G4 carve-out is removed and every owner-only code, the five
    -- FINANCIAL_* included, is refused here for a non-owner. R1/R5/R6
    -- below still govern delegable codes. /* 1353 G4 */
    IF public._owner_only_permission(p_permission) THEN
      RAISE EXCEPTION 'forbidden: owner only permission' USING ERRCODE = '42501';
    END IF;$I$;
BEGIN
  IF to_regprocedure('public.grant_admin_permission(uuid,text,uuid)') IS NULL THEN
    RAISE EXCEPTION '1353 aborted: grant_admin_permission missing';
  END IF;
  v_def := pg_get_functiondef(to_regprocedure('public.grant_admin_permission(uuid,text,uuid)'));
  IF position('/* 1353 G4 */' in v_def) > 0 THEN
    RETURN; -- already applied
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '1353 aborted: 744 G4 anchor not found exactly once in grant_admin_permission - reconcile drift before patching';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_insert);
  v_def := pg_get_functiondef(to_regprocedure('public.grant_admin_permission(uuid,text,uuid)'));
  IF position('/* 1353 G4 */' in v_def) = 0
     OR position('AND NOT public._finance_admin_code(p_permission)' in v_def) > 0 THEN
    RAISE EXCEPTION '1353 postcheck failed for grant_admin_permission (G4)';
  END IF;
END $m1353_g4$;

-- ── 3b. explicit level check inside grant_admin_permission ──
DO $m1353_level$
DECLARE
  v_def text;
  v_anchor constant text := $A$  v_owner := public._is_owner_uid(v_actor);
$A$;
  v_insert constant text := $I$  v_owner := public._is_owner_uid(v_actor);
  -- 1353: appointment is below your level only (885 vocabulary), checked
  -- here where the actor and the target are both known, not only in the
  -- appointment wrappers. /* 1353 LEVEL */
  IF NOT v_owner
     AND public._admin_level_rank(public._admin_level_uid(p_admin_id))
         > public._admin_level_rank(public._admin_level_uid(v_actor)) THEN
    RAISE EXCEPTION 'APPOINT_NOT_BELOW' USING ERRCODE = '42501';
  END IF;
$I$;
BEGIN
  IF to_regprocedure('public.grant_admin_permission(uuid,text,uuid)') IS NULL
     OR to_regprocedure('public._admin_level_rank(text)') IS NULL
     OR to_regprocedure('public._admin_level_uid(uuid)') IS NULL THEN
    RAISE EXCEPTION '1353 aborted: grant_admin_permission or the 885 level helpers are missing';
  END IF;
  v_def := pg_get_functiondef(to_regprocedure('public.grant_admin_permission(uuid,text,uuid)'));
  IF position('/* 1353 LEVEL */' in v_def) > 0 THEN
    RETURN; -- already applied
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '1353 aborted: v_owner anchor not found exactly once in grant_admin_permission - reconcile drift before patching';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_insert);
  v_def := pg_get_functiondef(to_regprocedure('public.grant_admin_permission(uuid,text,uuid)'));
  IF position('/* 1353 LEVEL */' in v_def) = 0 THEN
    RAISE EXCEPTION '1353 postcheck failed for grant_admin_permission (LEVEL)';
  END IF;
END $m1353_level$;

-- ACLs stated explicitly so a fresh apply and a re-apply agree.
REVOKE ALL ON FUNCTION public._insurance_enabled() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._merchant_insurance_enabled() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.grant_admin_permission(uuid, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.grant_admin_permission(uuid, text, uuid) TO authenticated, service_role;
