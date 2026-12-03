-- 637: two more catalog guards, and a pre-check that names the rows.
--
-- 636 stopped an active plan from carrying NULL months. Security's review
-- found the two gaps left around it:
--
--   (a) the lifetime plan could silently become a term plan. 636 says "active
--       and NULL months is fine for core_lifetime"; nothing said a lifetime
--       plan must KEEP NULL months, so an UPDATE could give it 12 months and
--       turn every lifetime licence sold afterwards into a 365-day one.
--   (b) an active plan could be sold without a price. price_egp was nullable
--       and nothing tied it to is_active, which is exactly the shape
--       core_semiannual and core_annual had before they were switched off.
--
-- Both are CHECK constraints, so they bind every writer. Inactive rows are
-- unaffected: trial and core_custom stay legal with NULL months and NULL price.
--
-- The pre-check exists because a bare VALIDATE reports only the constraint
-- name. Each rule is checked with a SELECT first, and the exception names the
-- offending plans.
--
-- Idempotent. No top-level BEGIN/COMMIT.

DO $c$
DECLARE
  v_bad text;
BEGIN
  IF to_regclass('public.cashier_plans') IS NULL THEN
    RAISE EXCEPTION '637 precondition failed: 624 cashier_plans missing';
  END IF;

  -- Pre-check: name the rows each new rule would reject.
  SELECT string_agg(plan, ', ' ORDER BY plan) INTO v_bad
    FROM public.cashier_plans
   WHERE plan = 'core_lifetime' AND months IS NOT NULL;
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '637 precondition failed: lifetime plan carries a term: %', v_bad;
  END IF;

  SELECT string_agg(plan, ', ' ORDER BY plan) INTO v_bad
    FROM public.cashier_plans
   WHERE is_active AND price_egp IS NULL;
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '637 precondition failed: active plan without a price: %', v_bad;
  END IF;

  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'cashier_plans_lifetime_months_null') THEN
    ALTER TABLE public.cashier_plans
      ADD CONSTRAINT cashier_plans_lifetime_months_null CHECK (
        plan <> 'core_lifetime' OR months IS NULL) NOT VALID;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'cashier_plans_active_price_required') THEN
    ALTER TABLE public.cashier_plans
      ADD CONSTRAINT cashier_plans_active_price_required CHECK (
        NOT (is_active AND price_egp IS NULL)) NOT VALID;
  END IF;
END
$c$;

-- Separate statements: an existing violation is then reported against the rows.
ALTER TABLE public.cashier_plans VALIDATE CONSTRAINT cashier_plans_lifetime_months_null;
ALTER TABLE public.cashier_plans VALIDATE CONSTRAINT cashier_plans_active_price_required;
