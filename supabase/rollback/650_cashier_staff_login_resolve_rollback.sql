-- Rollback for 650: drop the staff login resolver.
--
-- ALSO REMOVE the 650 test line from the CI list, in the same change:
--   sed -i '/650_cashier_staff_login_resolve_test/d' .github/workflows/ci.yml
DO $r$
BEGIN
  IF to_regprocedure('public.cashier_staff_login_resolve(uuid, text)') IS NULL THEN
    RAISE EXCEPTION '650 rollback: 650 not applied';
  END IF;
END $r$;

DROP FUNCTION IF EXISTS public.cashier_staff_login_resolve(uuid, text);
DROP INDEX IF EXISTS public.merchant_staff_username_ci_key;
