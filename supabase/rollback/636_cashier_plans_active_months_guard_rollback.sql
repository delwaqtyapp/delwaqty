-- Rollback for 636: drops the CHECK constraint. No data is touched, so
-- anything the constraint was holding back becomes possible again.
ALTER TABLE public.cashier_plans DROP CONSTRAINT IF EXISTS cashier_plans_active_months_required;
