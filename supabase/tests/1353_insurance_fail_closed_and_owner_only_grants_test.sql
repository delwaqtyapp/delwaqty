-- 1353: insurance fails closed on a missing settings row, and the
-- financial/cashier gates name the owner.
--
-- The control runs first: the pre-1353 predicate shape is shown to return
-- NULL with the row deleted, in this same transaction, so the false the
-- real predicates return afterwards is a measured difference and not a
-- fixture that could not tell the two apart. Everything rolls back.

BEGIN;

DO $t$
DECLARE
  v_old boolean;
  v_def text;
  v_owner uuid;
  v_result jsonb;
  v_audit_before bigint;
  v_audit_after bigint;
BEGIN
  -- 1. the row exists after 1353 and carries the owner minima by name.
  IF NOT EXISTS (SELECT 1 FROM public.insurance_settings WHERE id = 1) THEN
    RAISE EXCEPTION '1353: insurance_settings row id=1 is missing after the re-seed';
  END IF;

  -- 2. delete the row inside this transaction: the old shape returns
  --    NULL (the control), both real predicates return false, not NULL.
  DELETE FROM public.insurance_settings WHERE id = 1;
  SELECT COALESCE(insurance_enabled, false) INTO v_old
    FROM public.insurance_settings WHERE id = 1;
  IF v_old IS NOT NULL THEN
    RAISE EXCEPTION '1353: control failed - the pre-1353 shape did not return NULL on a missing row (got %), so this file cannot tell the shapes apart', v_old;
  END IF;
  IF public._insurance_enabled() IS DISTINCT FROM false THEN
    RAISE EXCEPTION '1353: _insurance_enabled() is % on a missing row, not false', public._insurance_enabled();
  END IF;
  IF public._merchant_insurance_enabled() IS DISTINCT FROM false THEN
    RAISE EXCEPTION '1353: _merchant_insurance_enabled() is % on a missing row, not false', public._merchant_insurance_enabled();
  END IF;
  -- the guard shape every caller uses must fire, not fall through NULL
  IF NOT public._insurance_enabled() THEN
    NULL; -- fires: correct
  ELSE
    RAISE EXCEPTION '1353: IF NOT _insurance_enabled() did not fire on a missing row';
  END IF;

  -- 3. the owner setter refuses by name and writes no audit for a
  --    change that never happened (skipped by name when this database
  --    has no owner account to act as).
  SELECT id INTO v_owner FROM public.users WHERE role = 'owner' LIMIT 1;
  IF v_owner IS NULL THEN
    RAISE NOTICE '1353: no owner account in this database; setter refusal not exercised here';
  ELSE
    PERFORM set_config('request.jwt.claims',
      json_build_object('sub', v_owner::text, 'role', 'authenticated')::text, true);
    SELECT count(*) INTO v_audit_before FROM public.activity_logs
     WHERE action IN ('INSURANCE_TOGGLE', 'INSURANCE_MINIMUMS');
    v_result := public.owner_set_insurance_enabled(true, '1353 test');
    IF v_result->>'code' IS DISTINCT FROM 'SETTINGS_ROW_MISSING' THEN
      RAISE EXCEPTION '1353: owner_set_insurance_enabled on a missing row answered %, not SETTINGS_ROW_MISSING', v_result;
    END IF;
    v_result := public.owner_set_insurance_minimums(200, 500);
    IF v_result->>'code' IS DISTINCT FROM 'SETTINGS_ROW_MISSING' THEN
      RAISE EXCEPTION '1353: owner_set_insurance_minimums on a missing row answered %, not SETTINGS_ROW_MISSING', v_result;
    END IF;
    SELECT count(*) INTO v_audit_after FROM public.activity_logs
     WHERE action IN ('INSURANCE_TOGGLE', 'INSURANCE_MINIMUMS');
    IF v_audit_after <> v_audit_before THEN
      RAISE EXCEPTION '1353: a refused setter still wrote an audit row (% -> %)', v_audit_before, v_audit_after;
    END IF;
  END IF;

  -- 4. re-seed shape: a fresh row carries merchant 200 / captain 500.
  INSERT INTO public.insurance_settings (id) VALUES (1) ON CONFLICT (id) DO NOTHING;
  IF (SELECT merchant_insurance_minimum FROM public.insurance_settings WHERE id = 1) <> 200 THEN
    RAISE EXCEPTION '1353: merchant minimum default is not 200';
  END IF;
  IF (SELECT captain_insurance_minimum FROM public.insurance_settings WHERE id = 1) <> 500 THEN
    RAISE EXCEPTION '1353: captain minimum default is not 500';
  END IF;

  -- 5. the gates name the owner in the live bodies, after the whole
  --    chain, so a later reinstall that restores a carve-out reds here.
  v_def := pg_get_functiondef('public.cashier_license_issue(uuid,text,integer,boolean)'::regprocedure);
  IF position('PAID_PLANS_REQUIRE_OWNER' in v_def) = 0
     OR position('PAID_PLANS_REQUIRE_ADMIN' in v_def) > 0 THEN
    RAISE EXCEPTION '1353: cashier_license_issue does not carry the owner-only paid-plan gate';
  END IF;
  v_def := pg_get_functiondef('public.grant_admin_permission(uuid,text,uuid)'::regprocedure);
  IF position('AND NOT public._finance_admin_code(p_permission)' in v_def) > 0 THEN
    RAISE EXCEPTION '1353: the 744 G4 FINANCIAL_* carve-out is back in grant_admin_permission';
  END IF;
  IF position('APPOINT_NOT_BELOW' in v_def) = 0 THEN
    RAISE EXCEPTION '1353: grant_admin_permission has no level check (APPOINT_NOT_BELOW absent)';
  END IF;

  -- r19: pin the owner-only gate shape itself, not only the absence of the
  -- old carve-out: a weakened gate (extra AND term) must fail here.
  IF position('/* 1353 G4 */' in v_def) = 0
     OR position('IF public._owner_only_permission(p_permission) THEN' in v_def) = 0 THEN
    RAISE EXCEPTION '1353: owner-only gate shape drifted in grant_admin_permission';
  END IF;
  -- r19: pin the level comparison: strictly-above refused, equal rank left
  -- to the supervisor gate on purpose (1353 header). A silent flip to >=
  -- breaks the documented delegation shape and must fail here.
  IF position('/* 1353 LEVEL */' in v_def) = 0
     OR position('> public._admin_level_rank(public._admin_level_uid(v_actor))' in v_def) = 0
     OR position('>= public._admin_level_rank(public._admin_level_uid(v_actor))' in v_def) > 0 THEN
    RAISE EXCEPTION '1353: level comparison drifted in grant_admin_permission';
  END IF;
  -- r19: the five financial codes are owner-only by classification, not
  -- only by gate text (603: _owner_only_permission = NOT delegable).
  IF EXISTS (
    SELECT 1 FROM unnest(ARRAY[
      'FINANCIAL_VIEW','FINANCIAL_SETTLEMENT_APPROVE','FINANCIAL_TOPUP_APPROVE',
      'FINANCIAL_WALLET_MANAGE','FINANCIAL_COLLECT']) AS c
    WHERE NOT public._owner_only_permission(c)
  ) THEN
    RAISE EXCEPTION '1353: a FINANCIAL_* code is not owner-only';
  END IF;
  -- r19: 885 rank vocabulary the level check depends on. ACL is
  -- service_role only (885), so exercise only when this role may execute;
  -- otherwise say so instead of failing on permission.
  IF has_function_privilege(current_user, 'public._admin_level_rank(text)', 'EXECUTE') THEN
    IF public._admin_level_rank('owner') <> 5
       OR public._admin_level_rank('country') <> 4
       OR public._admin_level_rank('governorate') <> 3
       OR public._admin_level_rank('center') <> 2
       OR public._admin_level_rank('village') <> 1
       OR public._admin_level_rank('none') <> 0
       OR public._admin_level_rank(NULL) <> 0 THEN
      RAISE EXCEPTION '1353: _admin_level_rank vocabulary drifted';
    END IF;
  ELSE
    RAISE NOTICE '1353: rank vocabulary not exercised (no EXECUTE for %)', current_user;
  END IF;

  RAISE NOTICE '1353: insurance fails closed, setters refuse by name with no audit, minima 200/500, owner gates present';
END
$t$;

ROLLBACK;
