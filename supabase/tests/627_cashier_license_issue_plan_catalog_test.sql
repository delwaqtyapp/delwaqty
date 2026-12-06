-- Run after 471, 624, 627 and 629. Synthetic fixtures, rolled back.
-- 629 matters even though it sorts after 627: it seeds the 'trial' and
-- 'core_custom' catalog rows (624 seeds only the sellable plans), and 627e/627f
-- and 627c depend on those rows. Nothing in 627 needs them at apply time - the
-- function reads the catalog per call - but the test does.
-- 627g/627h cover the admin path: the gate proves the plan, and the issued
-- row carries the term the catalog says (60 days for a 2-month plan, NULL
-- expiry for the NULL-months lifetime plan).
-- DISPOSABLE-DATABASE-ONLY.
BEGIN;
DO $$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_m uuid := gen_random_uuid();
  v_m2 uuid := gen_random_uuid();
  r jsonb;
  p text;
  v_raised text;
  v_admin uuid := gen_random_uuid();
  v_root uuid;
  v_lic uuid;
  v_exp timestamptz;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (v_owner, 'z627.owner@example.invalid');
  INSERT INTO public.merchants(id, name, owner_user_id, type, status,latitude,longitude) VALUES
    (v_m,  'z627-shop',  v_owner, 'food', 'active',30.0444,31.2357),
    (v_m2, 'z627-shop2', v_owner, 'food', 'active',30.0444,31.2357);
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  PERFORM set_config('request.jwt.claims',
                     json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);

  -- 627a: the drift this migration fixes. core_bimonthly is a plan the catalog
  -- sells; before 627 the function answered "Invalid plan core_bimonthly".
  BEGIN
    PERFORM public.cashier_license_issue(v_m, 'core_bimonthly');
    ASSERT false, '627a: a paid plan must not be issued without a country admin';
  EXCEPTION WHEN OTHERS THEN
    v_raised := SQLERRM;
  END;
  ASSERT v_raised = 'PAID_PLANS_REQUIRE_ADMIN',
    '627a: core_bimonthly must pass the plan check and stop at the admin gate, got: ' || v_raised;

  -- 627b: every plan the catalog currently sells passes the vocabulary check.
  -- A plan added to the catalog later is covered by this loop, which is the
  -- point of reading the catalog instead of a list in the function.
  FOR p IN SELECT plan FROM public.cashier_plans WHERE is_active AND plan <> 'trial' ORDER BY plan LOOP
    v_raised := NULL;
    BEGIN
      PERFORM public.cashier_license_issue(v_m, p);
    EXCEPTION WHEN OTHERS THEN
      v_raised := SQLERRM;
    END;
    ASSERT v_raised = 'PAID_PLANS_REQUIRE_ADMIN',
      '627b: catalog plan ' || p || ' was not accepted by the plan check: ' || COALESCE(v_raised, 'issued');
  END LOOP;

  -- 627c: a catalog row that is not on sale is refused, and says so.
  v_raised := NULL;
  BEGIN
    PERFORM public.cashier_license_issue(v_m, 'core_custom');
  EXCEPTION WHEN OTHERS THEN
    v_raised := SQLERRM;
  END;
  ASSERT v_raised = 'PLAN_NOT_AVAILABLE:core_custom',
    '627c: an inactive catalog plan must be refused as not available, got: ' || COALESCE(v_raised, 'issued');

  -- 627d: a plan the catalog does not know is still refused.
  v_raised := NULL;
  BEGIN
    PERFORM public.cashier_license_issue(v_m, 'bogus_plan');
  EXCEPTION WHEN OTHERS THEN
    v_raised := SQLERRM;
  END;
  ASSERT v_raised = 'Invalid plan bogus_plan',
    '627d: an unknown plan must be refused as invalid, got: ' || COALESCE(v_raised, 'issued');

  -- 627e: the positive path still works end to end for trial (no admin gate).
  r := public.cashier_license_issue(v_m, 'trial');
  ASSERT (r->>'ok')::boolean, '627e: trial issuance failed: ' || r::text;
  ASSERT r->>'plan' = 'trial', '627e: plan echoed';
  ASSERT (r->>'short_code') ~ '^[0-9]{12}$', '627e: short code shape';
  ASSERT abs(extract(epoch FROM ((r->>'expires_at')::timestamptz - now())) - 30 * 86400) < 120,
    '627e: trial term is 30 days';

  -- 627f: one trial per shop, unchanged.
  v_raised := NULL;
  BEGIN
    PERFORM public.cashier_license_issue(v_m2, 'trial');
    PERFORM public.cashier_license_issue(v_m2, 'trial');
  EXCEPTION WHEN OTHERS THEN
    v_raised := SQLERRM;
  END;
  ASSERT v_raised = 'TRIAL_ALREADY_USED',
    '627f: a second trial must be refused, got: ' || COALESCE(v_raised, 'issued');

  -- ── admin path ────────────────────────────────────────────────────────
  -- A country admin: active admin_management row plus a descendants assignment
  -- on the root region. That is what the paid-plan gate asks for.
  SELECT id INTO v_root FROM public.regions
   WHERE parent_region_id IS NULL ORDER BY created_at LIMIT 1;
  IF v_root IS NULL THEN RAISE EXCEPTION '627g: no root region'; END IF;
  INSERT INTO auth.users(id, email) VALUES (v_admin, 'z627.admin@example.invalid');
  UPDATE public.users SET role = 'admin' WHERE id = v_admin;
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active)
  VALUES (v_admin, v_owner, true);
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope)
  VALUES (v_admin, v_root, 'descendants');
  PERFORM set_config('request.jwt.claim.sub', v_admin::text, true);
  PERFORM set_config('request.jwt.claims',
                     json_build_object('sub', v_admin, 'role', 'authenticated')::text, true);

  -- 627g: the admin path issues a catalog plan, and the term comes from the
  -- catalog's months (2 * 30 = 60 days), not from a default or a plan list.
  r := public.cashier_license_issue(v_m, 'core_bimonthly');
  ASSERT (r->>'ok')::boolean, '627g: admin issuance failed: ' || r::text;
  ASSERT r->>'plan' = 'core_bimonthly', '627g: plan echoed';
  ASSERT (r->>'expires_at') IS NOT NULL, '627g: no expiry returned: ' || r::text;
  v_lic := (r->>'license_id')::uuid;
  SELECT expires_at INTO v_exp FROM public.cashier_licenses WHERE id = v_lic;
  ASSERT v_exp IS NOT NULL, '627g: stored row has no expiry';
  ASSERT abs(extract(epoch FROM (v_exp - now())) - 60 * 86400) < 120,
    '627g: a 2-month plan must carry a 60-day term, got: '
      || round(extract(epoch FROM (v_exp - now())) / 86400.0) || ' days';

  -- 627h: the NULL-months plan is a lifetime licence, so it expires never.
  r := public.cashier_license_issue(v_m2, 'core_lifetime');
  ASSERT (r->>'ok')::boolean, '627h: lifetime issuance failed: ' || r::text;
  ASSERT (r->>'expires_at') IS NULL, '627h: lifetime must not expire: ' || r::text;
  v_lic := (r->>'license_id')::uuid;
  SELECT expires_at INTO v_exp FROM public.cashier_licenses WHERE id = v_lic;
  ASSERT v_exp IS NULL, '627h: stored lifetime row must have a NULL expiry, got ' || v_exp::text;

  RAISE NOTICE '627 plan catalog vocabulary: all assertions passed';
END $$;
ROLLBACK;
