-- Rollback for 637: drops both CHECK constraints. No data is touched, so a
-- lifetime plan may carry a term again and an active plan may be sold without
-- a price, exactly as before 637.
ALTER TABLE public.cashier_plans DROP CONSTRAINT IF EXISTS cashier_plans_lifetime_months_null;
ALTER TABLE public.cashier_plans DROP CONSTRAINT IF EXISTS cashier_plans_active_price_required;
