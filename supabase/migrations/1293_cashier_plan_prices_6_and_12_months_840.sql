-- 1293: the six- and twelve-month plans go on sale at the owner's prices, 480 and 840.
--
-- 624 seeded core_semiannual and core_annual with a NULL price. 637 switched both off, because an
-- active plan must carry a price and a term, and left them for the owner's decision. 638 turned both
-- back on at 480 for six months and 960 for twelve - the numbers he first named on Dec 3.
--
-- On 5 Dec he agreed to 840 for the year, so that a year beats six months by more than the arithmetic
-- of two half-years. 638 is not edited: a migration that has run is history, and rewriting it would
-- leave two databases claiming the same file produced different prices. This file states the final
-- ladder for both plans and is the file to trust for the price of either.
--
-- Correct whether or not 638 ran here: each statement SETS the price with the term and the switch in
-- one go, so a row still carrying NULL ends at the price, and a row 638 priced at 960 ends at 840.
-- The 636 and 637 guards hold at every step because is_active is never set ahead of the price.
--
-- A missing row is not filled here. Inserting a plan is a different change from pricing one, and a
-- catalog row created by a price migration is how a plan nobody decided on goes on sale. The
-- precondition names the plans it cannot find and stops.
--
-- Idempotent. No top-level BEGIN/COMMIT.

DO $c$
DECLARE
  v_missing text;
BEGIN
  IF to_regclass('public.cashier_plans') IS NULL THEN
    RAISE EXCEPTION '1293 precondition failed: 624 cashier_plans missing';
  END IF;
  SELECT string_agg(p.plan, ', ' ORDER BY p.plan) INTO v_missing
    FROM (VALUES ('core_semiannual'), ('core_annual')) AS p(plan)
   WHERE NOT EXISTS (SELECT 1 FROM public.cashier_plans c WHERE c.plan = p.plan);
  IF v_missing IS NOT NULL THEN
    RAISE EXCEPTION '1293 precondition failed: plan row absent from the catalog: %', v_missing;
  END IF;
END
$c$;

UPDATE public.cashier_plans
   SET price_egp = 480, months = 6, is_active = true
 WHERE plan = 'core_semiannual';

UPDATE public.cashier_plans
   SET price_egp = 840, months = 12, is_active = true
 WHERE plan = 'core_annual';

-- Post-check, read back from the function every client actually calls rather than from the table.
-- `cashier_plan_catalog()` filters `is_active`, so a plan priced but switched off is invisible to
-- every screen while the table looks right. The ladder is written out in full, all six plans, so
-- this check answers the question that matters - can a buyer see and buy all six - and not only the
-- question this file changed. A plan that is missing from the catalog or is off its price is named.
DO $post$
DECLARE
  v_bad text;
BEGIN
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
  SELECT string_agg(l.plan || ' (' || coalesce(c.price::text, 'absent') || ')', ', ' ORDER BY l.plan)
    INTO v_bad
    FROM ladder l LEFT JOIN cat c USING (plan)
   WHERE c.plan IS NULL
      OR c.price IS DISTINCT FROM l.price
      OR c.months IS DISTINCT FROM l.months;
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '1293 post-check failed: not sellable at its price in cashier_plan_catalog(): %', v_bad;
  END IF;
END
$post$;
