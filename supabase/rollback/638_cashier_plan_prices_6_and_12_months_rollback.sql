-- Rollback for 638: puts the two plans back where 637 left them - inactive,
-- without a price - and leaves their terms (6 and 12 months) as seeded.
UPDATE public.cashier_plans
   SET is_active = false, price_egp = NULL
 WHERE plan IN ('core_semiannual', 'core_annual');
