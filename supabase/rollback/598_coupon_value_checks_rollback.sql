-- Rollback 598: drop the value CHECK (the pre-598 state had only the discount_type CHECK).
ALTER TABLE public.coupons DROP CONSTRAINT IF EXISTS coupons_value_check;
