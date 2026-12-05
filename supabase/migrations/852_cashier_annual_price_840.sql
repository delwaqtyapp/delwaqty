-- 852: the 12-month cashier plan goes from 960 EGP to 840 EGP.
--
-- The owner changed it on 2026-12-05. At 960 the annual plan cost 80 EGP a month,
-- the same as the six-month plan (480 / 6), so it gave no reason to pick it. At
-- 840 it is 70 EGP a month. The six-month plan stays at 480.
--
-- The price lives in one place: cashier_plans.price_egp. The till and the phone
-- app read it from cashier_plan_catalog() and never carry their own copy. 638 set
-- 960 and is not edited (it is applied history); this moves the row and leaves
-- every other column, and every other plan, alone.
--
-- The guard refuses unless the row holds exactly what 638 left, so a price set by
-- hand in the meantime is never overwritten. Idempotent: re-running after it has
-- been applied is a no-op.
-- No top-level BEGIN/COMMIT.

DO $guard$
DECLARE
  v_price numeric;
BEGIN
  SELECT price_egp INTO v_price FROM public.cashier_plans WHERE plan = 'core_annual';
  IF NOT FOUND THEN
    RAISE EXCEPTION '852 precondition failed: core_annual is missing from cashier_plans';
  END IF;
  IF v_price IS DISTINCT FROM 960 AND v_price IS DISTINCT FROM 840 THEN
    RAISE EXCEPTION '852 precondition failed: core_annual holds %, expected 960 (or 840 on a re-run)', v_price;
  END IF;
END
$guard$;

UPDATE public.cashier_plans
   SET price_egp = 840
 WHERE plan = 'core_annual' AND price_egp = 960;

DO $post$
BEGIN
  ASSERT (SELECT price_egp = 840 AND months = 12 AND is_active
            FROM public.cashier_plans WHERE plan = 'core_annual'),
    '852 post: core_annual must be active at 840 EGP for 12 months';
  ASSERT (SELECT price_egp = 480 AND months = 6 AND is_active
            FROM public.cashier_plans WHERE plan = 'core_semiannual'),
    '852 post: core_semiannual must be untouched at 480 EGP';
END
$post$;
