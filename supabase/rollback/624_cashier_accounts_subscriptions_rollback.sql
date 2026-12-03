-- Rollback of 624 (additive). Removes the new objects; shop-level
-- cashier_licenses rows written by owner activation are kept (they are
-- ordinary licenses). The widened plan CHECK is restored only if no row uses
-- the new plan names.
DROP TRIGGER IF EXISTS cashier_inherit_user_license ON public.merchants;
DROP FUNCTION IF EXISTS public._cashier_inherit_user_license();
DROP FUNCTION IF EXISTS public.cashier_redeem_code(text);
DROP FUNCTION IF EXISTS public.cashier_owner_create_code(integer);
DROP FUNCTION IF EXISTS public.cashier_owner_activate(text, integer);
DROP FUNCTION IF EXISTS public._cashier_grant(uuid, integer, text, uuid);
DROP FUNCTION IF EXISTS public._cashier_new_license_code();
DROP FUNCTION IF EXISTS public._cashier_plan_for_months(integer);
DROP FUNCTION IF EXISTS public.cashier_my_subscription();
DROP FUNCTION IF EXISTS public.cashier_register_account();
DROP FUNCTION IF EXISTS public.cashier_server_time();
DROP FUNCTION IF EXISTS public.cashier_plan_catalog();
DROP TABLE IF EXISTS public.cashier_activation_codes;
DROP TABLE IF EXISTS public.cashier_user_licenses;
DROP TABLE IF EXISTS public.cashier_accounts;
DROP TABLE IF EXISTS public.cashier_public_config;
DROP TABLE IF EXISTS public.cashier_plans;
DO $r$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.cashier_licenses WHERE plan IN ('core_bimonthly','core_custom')) THEN
    ALTER TABLE public.cashier_licenses DROP CONSTRAINT IF EXISTS cashier_licenses_plan_check;
    ALTER TABLE public.cashier_licenses ADD CONSTRAINT cashier_licenses_plan_check
      CHECK (plan IN ('trial','core_monthly','core_quarterly','core_semiannual','core_annual','core_lifetime'));
  END IF;
END $r$;
