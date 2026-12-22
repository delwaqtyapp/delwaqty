-- Run after 471, 624, 627, 629 and 635. Synthetic fixtures, rolled back.
-- 629 seeds the 'trial' catalog row; 635 makes the function not need it. The
-- test deletes that row as the table owner and proves the trial still issues,
-- which is the ordering gap 627 < 629 left open.
-- DISPOSABLE-DATABASE-ONLY.
BEGIN;
DO $$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_m uuid := gen_random_uuid();
  v_m2 uuid := gen_random_uuid();
  r jsonb;
  v_raised text;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (v_owner, 'z635.owner@example.invalid');
  INSERT INTO public.merchants(id, name, owner_user_id, type, status) VALUES
    (v_m,  'z635-shop',  v_owner, 'food', 'active'),
    (v_m2, 'z635-shop2', v_owner, 'food', 'active');
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  PERFORM set_config('request.jwt.claims',
                     json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);

  -- 635a: remove the trial catalog row. As table owner, so RLS and grants do
  -- not matter; rolled back with the rest of the file.
  DELETE FROM public.cashier_plans WHERE plan = 'trial';
  ASSERT NOT EXISTS (SELECT 1 FROM public.cashier_plans WHERE plan = 'trial'),
    '635a: the trial catalog row must be gone for this test to mean anything';

  -- 635b: a trial still issues, with the fixed 30-day term.
  r := public.cashier_license_issue(v_m, 'trial');
  ASSERT (r->>'ok')::boolean, '635b: trial issuance failed without a catalog row: ' || r::text;
  ASSERT r->>'plan' = 'trial', '635b: plan echoed';
  ASSERT abs(extract(epoch FROM ((r->>'expires_at')::timestamptz - now())) - 30 * 86400) < 120,
    '635b: trial term is 30 days';
  ASSERT (SELECT status FROM public.cashier_licenses WHERE id = (r->>'license_id')::uuid) = 'active',
    '635b: a trial is issued active';

  -- 635c: one trial per shop still holds, catalog row or not.
  v_raised := NULL;
  BEGIN
    PERFORM public.cashier_license_issue(v_m, 'trial');
  EXCEPTION WHEN OTHERS THEN
    v_raised := SQLERRM;
  END;
  ASSERT v_raised = 'TRIAL_ALREADY_USED',
    '635c: a second trial must be refused, got: ' || COALESCE(v_raised, 'issued');

  -- 635d: every other plan is still catalog-validated: an unknown plan is refused.
  v_raised := NULL;
  BEGIN
    PERFORM public.cashier_license_issue(v_m, 'bogus_plan');
  EXCEPTION WHEN OTHERS THEN
    v_raised := SQLERRM;
  END;
  ASSERT v_raised = 'Invalid plan bogus_plan',
    '635d: an unknown plan must still be refused as invalid, got: ' || COALESCE(v_raised, 'issued');

  -- 635e: a sellable plan still stops at the owner gate (1353: paid to the
  -- owner, activated by the owner; a country admin is not enough).
  v_raised := NULL;
  BEGIN
    PERFORM public.cashier_license_issue(v_m2, 'core_monthly');
  EXCEPTION WHEN OTHERS THEN
    v_raised := SQLERRM;
  END;
  ASSERT v_raised = 'PAID_PLANS_REQUIRE_OWNER',
    '635e: a paid plan must still need the owner, got: ' || COALESCE(v_raised, 'issued');

  RAISE NOTICE '635 trial independence: all assertions passed';
END $$;
ROLLBACK;
