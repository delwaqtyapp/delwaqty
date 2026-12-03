-- Run after 624, 629 and 636. Synthetic fixtures, rolled back.
-- DISPOSABLE-DATABASE-ONLY.
BEGIN;
DO $$
DECLARE
  v_raised text;
BEGIN
  -- 636a: the constraint is there and validated.
  ASSERT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conname = 'cashier_plans_active_months_required'
                    AND conrelid = 'public.cashier_plans'::regclass
                    AND convalidated),
    '636a: the active-months constraint must exist and be validated';

  -- 636b: an active paid plan cannot lose its term.
  v_raised := NULL;
  BEGIN
    UPDATE public.cashier_plans SET months = NULL WHERE plan = 'core_monthly';
  EXCEPTION WHEN check_violation THEN
    v_raised := SQLSTATE;
  END;
  ASSERT v_raised = '23514',
    '636b: an active plan with NULL months must be refused, got: ' || COALESCE(v_raised, 'accepted');
  ASSERT (SELECT months FROM public.cashier_plans WHERE plan = 'core_monthly') IS NOT NULL,
    '636b: core_monthly must keep its term';

  -- 636c: the lifetime plan is the exception and stays active with NULL months.
  UPDATE public.cashier_plans SET is_active = true WHERE plan = 'core_lifetime';
  ASSERT (SELECT is_active AND months IS NULL FROM public.cashier_plans WHERE plan = 'core_lifetime'),
    '636c: the lifetime plan must stay active with NULL months';

  -- 636d: a plan that is not for sale may carry NULL months.
  UPDATE public.cashier_plans SET is_active = false, months = NULL WHERE plan = 'core_quarterly';
  ASSERT (SELECT NOT is_active AND months IS NULL FROM public.cashier_plans WHERE plan = 'core_quarterly'),
    '636d: an inactive plan with NULL months must be allowed';

  -- 636e: but switching that same row back on is refused.
  v_raised := NULL;
  BEGIN
    UPDATE public.cashier_plans SET is_active = true WHERE plan = 'core_quarterly';
  EXCEPTION WHEN check_violation THEN
    v_raised := SQLSTATE;
  END;
  ASSERT v_raised = '23514',
    '636e: activating a NULL-months plan must be refused, got: ' || COALESCE(v_raised, 'accepted');

  RAISE NOTICE '636 active-months guard: all assertions passed';
END $$;
ROLLBACK;
