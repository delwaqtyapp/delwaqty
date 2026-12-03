-- 638: the 6- and 12-month plans go on sale at the owner's prices.
--
-- 624 seeded core_semiannual and core_annual active with a NULL price. 637
-- switched them off (an active plan must carry a price) and left them for the
-- owner's decision. He set them on 2026-12-03: 480 EGP for six months, 960 EGP
-- for twelve. This turns both on together with their price and their term, in
-- one statement per plan, so the 636 and 637 constraints hold at every step.
--
-- The catalog returns six sellable plans afterwards. Idempotent: re-running
-- sets the same values.
--
-- Idempotent. No top-level BEGIN/COMMIT.

DO $c$
DECLARE
  v_n int;
BEGIN
  SELECT count(*) INTO v_n FROM public.cashier_plans
   WHERE plan IN ('core_semiannual', 'core_annual');
  IF v_n <> 2 THEN
    RAISE EXCEPTION '638 precondition failed: expected both plans in the catalog, found %', v_n;
  END IF;
END
$c$;

UPDATE public.cashier_plans
   SET price_egp = 480, months = 6, is_active = true
 WHERE plan = 'core_semiannual';

UPDATE public.cashier_plans
   SET price_egp = 960, months = 12, is_active = true
 WHERE plan = 'core_annual';

DO $post$
DECLARE
  v_bad text;
BEGIN
  SELECT string_agg(plan, ', ' ORDER BY plan) INTO v_bad
    FROM public.cashier_plans
   WHERE plan IN ('core_semiannual', 'core_annual')
     AND NOT (is_active AND months IS NOT NULL AND price_egp IS NOT NULL);
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '638 post-check failed: plan not on sale with a term and a price: %', v_bad;
  END IF;
END
$post$;
