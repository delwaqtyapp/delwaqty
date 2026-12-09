-- Rollback for 942: drop the unique index that makes the weekly cap an
-- invariant. After this runs the cap is enforced again only by the advisory
-- lock inside create_order, so any other writer can break it silently.
DROP INDEX IF EXISTS public.referral_free_deliveries_one_per_inviter_week;

DO $rb_refweek$
BEGIN
  IF to_regclass('public.referral_free_deliveries_one_per_inviter_week') IS NOT NULL THEN
    RAISE EXCEPTION 'rollback verify: index still present';
  END IF;
END
$rb_refweek$;
