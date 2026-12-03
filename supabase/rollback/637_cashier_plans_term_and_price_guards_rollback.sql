-- Rollback for 637: drops both CHECK constraints. The data change 637 made
-- (core_semiannual and core_annual switched off, matching prod) is left in
-- place on purpose: re-activating an unpriced plan is the thing 637 exists to
-- prevent. No other data is touched.
ALTER TABLE public.cashier_plans DROP CONSTRAINT IF EXISTS cashier_plans_lifetime_months_null;
ALTER TABLE public.cashier_plans DROP CONSTRAINT IF EXISTS cashier_plans_active_price_required;
