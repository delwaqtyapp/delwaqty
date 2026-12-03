-- Run after 624, 629, 636 and 637. Synthetic fixtures, rolled back.
-- 636 covers the active-plan-needs-months rule through UPDATE; this file adds
-- the INSERT path and both 637 rules.
-- DISPOSABLE-DATABASE-ONLY.
BEGIN;
DO $$
DECLARE
  v_raised text;
BEGIN
  -- 637a: both constraints exist and are validated.
  ASSERT (SELECT count(*) FROM pg_constraint
           WHERE conname IN ('cashier_plans_lifetime_months_null','cashier_plans_active_price_required')
             AND conrelid = 'public.cashier_plans'::regclass AND convalidated) = 2,
    '637a: both 637 constraints must exist and be validated';

  -- 637g: the invariant the two guards add up to, whatever the catalog holds.
  -- 637 switched the two seeded unpriced plans off; 638 turned them back on with
  -- prices, so this states the rule rather than one moment of it.
  ASSERT NOT EXISTS (SELECT 1 FROM public.cashier_plans
                      WHERE is_active AND (price_egp IS NULL OR months IS NULL)
                        AND plan <> 'core_lifetime'),
    '637g: no active plan may lack a price or a term, lifetime excepted';

  -- 637b: the lifetime plan cannot be given a term (UPDATE path).
  v_raised := NULL;
  BEGIN
    UPDATE public.cashier_plans SET months = 12 WHERE plan = 'core_lifetime';
  EXCEPTION WHEN check_violation THEN
    v_raised := SQLSTATE;
  END;
  ASSERT v_raised = '23514',
    '637b: giving the lifetime plan a term must be refused, got: ' || COALESCE(v_raised, 'accepted');
  ASSERT (SELECT months FROM public.cashier_plans WHERE plan = 'core_lifetime') IS NULL,
    '637b: the lifetime plan must keep NULL months';

  -- 637c: an active plan cannot be sold without a price (UPDATE path).
  v_raised := NULL;
  BEGIN
    UPDATE public.cashier_plans SET price_egp = NULL WHERE plan = 'core_monthly';
  EXCEPTION WHEN check_violation THEN
    v_raised := SQLSTATE;
  END;
  ASSERT v_raised = '23514',
    '637c: clearing the price of an active plan must be refused, got: ' || COALESCE(v_raised, 'accepted');
  ASSERT (SELECT price_egp FROM public.cashier_plans WHERE plan = 'core_monthly') IS NOT NULL,
    '637c: core_monthly must keep its price';

  -- 637d: the INSERT path refuses the same thing (636 only proved UPDATE).
  -- core_custom is the one catalog plan that is inactive with no term and no
  -- price, so it is removed first and re-inserted with the bad shape; the plan
  -- vocabulary itself is a separate CHECK (cashier_plans_plan_check).
  DELETE FROM public.cashier_plans WHERE plan = 'core_custom';
  v_raised := NULL;
  BEGIN
    INSERT INTO public.cashier_plans(plan, label_ar, months, price_egp, sort_order, is_active)
    VALUES ('core_custom', 'x637', 6, NULL, 99, true);
  EXCEPTION WHEN check_violation THEN
    v_raised := SQLSTATE;
  END;
  ASSERT v_raised = '23514',
    '637d: inserting an active plan without a price must be refused, got: ' || COALESCE(v_raised, 'accepted');
  ASSERT NOT EXISTS (SELECT 1 FROM public.cashier_plans WHERE plan = 'core_custom'),
    '637d: the refused row must not exist';

  -- 637e: the INSERT path also refuses an active plan with no term (636's rule).
  v_raised := NULL;
  BEGIN
    INSERT INTO public.cashier_plans(plan, label_ar, months, price_egp, sort_order, is_active)
    VALUES ('core_custom', 'x637', NULL, 100, 99, true);
  EXCEPTION WHEN check_violation THEN
    v_raised := SQLSTATE;
  END;
  ASSERT v_raised = '23514',
    '637e: inserting an active plan without a term must be refused, got: ' || COALESCE(v_raised, 'accepted');

  -- 637f: a well-formed active plan inserts; an inactive row may carry neither
  -- a term nor a price.
  INSERT INTO public.cashier_plans(plan, label_ar, months, price_egp, sort_order, is_active)
  VALUES ('core_custom', 'x637', 6, 100, 99, true);
  ASSERT (SELECT is_active AND months = 6 AND price_egp = 100 FROM public.cashier_plans WHERE plan = 'core_custom'),
    '637f: a well-formed active plan must insert';
  DELETE FROM public.cashier_plans WHERE plan = 'core_custom';
  INSERT INTO public.cashier_plans(plan, label_ar, months, price_egp, sort_order, is_active)
  VALUES ('core_custom', 'x637', NULL, NULL, 99, false);
  ASSERT (SELECT NOT is_active AND months IS NULL AND price_egp IS NULL FROM public.cashier_plans WHERE plan = 'core_custom'),
    '637f: an inactive plan may carry no term and no price';

  RAISE NOTICE '637 catalog guards: all assertions passed';
END $$;
ROLLBACK;
