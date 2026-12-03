-- 636: an active paid plan must carry a term. The lifetime plan is the exception.
--
-- cashier_license_issue derives a license's expiry from cashier_plans.months,
-- and NULL months means "never expires". That is right for the lifetime plan
-- and wrong for every other plan: an active plan with NULL months silently
-- sells a perpetual licence. Prod carried exactly that twice - core_semiannual
-- and core_annual were active with a NULL price and a NULL-free months value -
-- until they were switched off by hand.
--
-- The guard is a CHECK constraint, so it holds for any writer, not just this
-- migration: is_active = true is refused when months IS NULL, except for the
-- lifetime plan. Inactive rows are unaffected, which keeps trial and
-- core_custom (both NULL months, both not for sale) legal.
--
-- 'core_lifetime' is named here on purpose: the catalog has no column saying
-- which plan is the perpetual one, and this constraint has to be decidable in
-- a CHECK. If a second perpetual plan ever appears, the honest fix is a column
-- (is_perpetual boolean) and this constraint reading it, not a longer list.
--
-- Idempotent. No top-level BEGIN/COMMIT.

DO $c$
BEGIN
  IF to_regclass('public.cashier_plans') IS NULL THEN
    RAISE EXCEPTION '636 precondition failed: 624 cashier_plans missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'cashier_plans_active_months_required') THEN
    ALTER TABLE public.cashier_plans
      ADD CONSTRAINT cashier_plans_active_months_required CHECK (
        NOT (is_active AND months IS NULL AND plan <> 'core_lifetime')) NOT VALID;
  END IF;
END
$c$;

-- Separate statement so an existing violation is reported against the rows,
-- not swallowed by the guard above. Prod has none after the 629-era flip.
ALTER TABLE public.cashier_plans VALIDATE CONSTRAINT cashier_plans_active_months_required;
