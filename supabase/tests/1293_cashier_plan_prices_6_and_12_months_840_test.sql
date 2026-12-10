-- 1293: all six cashier plans are on sale at the owner's ladder.
--
-- The defect this proves: six and twelve months were seeded with a NULL price and switched off, and
-- the year was priced at 960 before he changed it to 840. A buyer could not see or buy either plan.
--
-- The question is not "did the two UPDATEs run". It is "can a buyer see and buy all six", and the
-- only path a buyer reads is cashier_plan_catalog(), which filters is_active. So the ladder is
-- asserted through that function, not off the table, and a plan that is priced but switched off
-- fails here.
--
-- Everything rolls back.
BEGIN;

DO $$
DECLARE
  v_bad text;
  v_n int;
BEGIN
  -- 1. all six rows exist, and all six are on sale
  WITH ladder(plan) AS (VALUES
         ('core_monthly'), ('core_bimonthly'), ('core_quarterly'),
         ('core_semiannual'), ('core_annual'), ('core_lifetime'))
  SELECT string_agg(l.plan, ', ' ORDER BY l.plan) INTO v_bad
    FROM ladder l
    LEFT JOIN public.cashier_plans c USING (plan)
   WHERE c.plan IS NULL OR NOT c.is_active;
  ASSERT v_bad IS NULL, 'plan absent or off sale: ' || v_bad;

  -- 2. the ladder, read out of the function the app calls
  WITH ladder(plan, months, price) AS (VALUES
         ('core_monthly',     1,    100::numeric),
         ('core_bimonthly',   2,    180::numeric),
         ('core_quarterly',   3,    250::numeric),
         ('core_semiannual',  6,    480::numeric),
         ('core_annual',     12,    840::numeric),
         ('core_lifetime',   NULL::int, 3999::numeric)),
       cat AS (
         SELECT e->>'plan' AS plan,
                (e->>'months')::int AS months,
                (e->>'price_egp')::numeric AS price
           FROM jsonb_array_elements(public.cashier_plan_catalog()->'plans') AS e)
  SELECT string_agg(l.plan || '=' || coalesce(c.price::text, 'absent'), ', ' ORDER BY l.plan) INTO v_bad
    FROM ladder l LEFT JOIN cat c USING (plan)
   WHERE c.plan IS NULL
      OR c.price IS DISTINCT FROM l.price
      OR c.months IS DISTINCT FROM l.months;
  ASSERT v_bad IS NULL, 'catalog not at the ladder: ' || v_bad;

  -- 3. the catalog carries exactly six plans: a seventh would be a plan nobody decided on
  SELECT count(*) INTO v_n FROM jsonb_array_elements(public.cashier_plan_catalog()->'plans');
  ASSERT v_n = 6, 'the catalog returns ' || v_n || ' plans, not 6';

  -- 4. the guard that keeps this from happening again: an active plan cannot lose its price.
  --    Without this, the next UPDATE that nulls a price passes every assertion above until a buyer
  --    opens the screen and finds "السعر قريبا" where a number belongs.
  BEGIN
    UPDATE public.cashier_plans SET price_egp = NULL WHERE plan = 'core_annual';
    RAISE EXCEPTION 'an active plan was allowed to drop its price';
  EXCEPTION WHEN check_violation THEN
    NULL;  -- the 637 guard fired, which is the point
  END;
END $$;

ROLLBACK;
