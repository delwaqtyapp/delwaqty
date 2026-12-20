-- Run after 624, 629, 636, 637, 638 and 1293. Synthetic fixtures, rolled back.
-- DISPOSABLE-DATABASE-ONLY.
--
-- 638 priced the year at 960, the number he named on 3 Dec. On 5 Dec he moved it
-- to 840 so a year beats six months, and 1293 carries that. This file runs after
-- every migration, so it asserts the decided number; the assertions themselves
-- are unchanged - active, with its term, at the owner's price.
BEGIN;
DO $$
DECLARE
  v jsonb;
BEGIN
  -- 638a: both plans are on sale, with the owner's price and their term.
  ASSERT (SELECT is_active AND price_egp = 480 AND months = 6
            FROM public.cashier_plans WHERE plan = 'core_semiannual'),
    '638a: core_semiannual must be active at 480 EGP for 6 months';
  ASSERT (SELECT is_active AND price_egp = 840 AND months = 12
            FROM public.cashier_plans WHERE plan = 'core_annual'),
    '638a: core_annual must be active at 840 EGP for 12 months';

  -- 638b: the public catalog offers six plans, both included, at those prices.
  v := public.cashier_plan_catalog();
  ASSERT jsonb_array_length(v->'plans') = 6, '638b: the catalog must offer six plans';
  ASSERT (SELECT (p->>'price_egp')::numeric FROM jsonb_array_elements(v->'plans') p
           WHERE p->>'plan' = 'core_semiannual') = 480, '638b: 6-month price in the catalog';
  ASSERT (SELECT (p->>'price_egp')::numeric FROM jsonb_array_elements(v->'plans') p
           WHERE p->>'plan' = 'core_annual') = 840, '638b: 12-month price in the catalog';

  -- 638c: the guards still hold for every active plan (636 and 637).
  ASSERT NOT EXISTS (SELECT 1 FROM public.cashier_plans
                      WHERE is_active AND price_egp IS NULL),
    '638c: no active plan may be unpriced';
  ASSERT NOT EXISTS (SELECT 1 FROM public.cashier_plans
                      WHERE is_active AND months IS NULL AND plan <> 'core_lifetime'),
    '638c: no active plan may lack a term, lifetime excepted';

  RAISE NOTICE '638 prices: all assertions passed';
END $$;
ROLLBACK;
