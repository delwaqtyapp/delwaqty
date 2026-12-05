-- Rollback for 841: the 12-month plan goes back to 960 EGP. Refuses unless the
-- row holds 840, so a price set by hand since is never overwritten.
BEGIN;
DO $guard$
BEGIN
  ASSERT (SELECT price_egp FROM public.cashier_plans WHERE plan = 'core_annual') = 840,
    '841 rollback: core_annual does not hold 840; the price was changed since 841';
END
$guard$;
UPDATE public.cashier_plans SET price_egp = 960 WHERE plan = 'core_annual' AND price_egp = 840;
DO $post$
BEGIN
  ASSERT (SELECT price_egp FROM public.cashier_plans WHERE plan = 'core_annual') = 960,
    '841 rollback post: core_annual must be back at 960';
END
$post$;
COMMIT;
