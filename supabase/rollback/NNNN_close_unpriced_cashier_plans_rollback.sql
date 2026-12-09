-- Rollback of NNNN: reopen the two unpriced plans, restore core_custom to both
-- plan CHECKs, and restore the _cashier_plan_for_months fallback (624:233).
-- NUMBER: placeholder NNNN — same number as the migration it rolls back; the DB
-- keeper assigns the real number before either lands.

-- 1. Reopen the two unpriced plans.
UPDATE public.cashier_plans SET is_active = true
 WHERE plan IN ('core_semiannual','core_annual');

-- 2. Restore core_custom to the cashier_licenses plan CHECK.
ALTER TABLE public.cashier_licenses DROP CONSTRAINT IF EXISTS cashier_licenses_plan_check;
ALTER TABLE public.cashier_licenses ADD CONSTRAINT cashier_licenses_plan_check
  CHECK (plan IN ('trial','core_monthly','core_bimonthly','core_quarterly',
                  'core_semiannual','core_annual','core_lifetime','core_custom'));

-- 3. Restore core_custom to the cashier_user_licenses plan CHECK.
-- Same lookup pattern as the migration: drop whatever CHECK carries the plan list.
DO $p$
DECLARE v_con text;
BEGIN
  FOR v_con IN
    SELECT c.conname FROM pg_constraint c
     WHERE c.conrelid = 'public.cashier_user_licenses'::regclass
       AND c.contype = 'c'
       AND pg_get_constraintdef(c.oid) ILIKE '%core_monthly%'
  LOOP
    EXECUTE format('ALTER TABLE public.cashier_user_licenses DROP CONSTRAINT %I', v_con);
  END LOOP;
  ALTER TABLE public.cashier_user_licenses ADD CONSTRAINT cashier_user_licenses_plan_check
    CHECK (plan IN ('core_monthly','core_bimonthly','core_quarterly',
                    'core_semiannual','core_annual','core_lifetime','core_custom'));
END $p$;

-- 4. Restore the _cashier_plan_for_months fallback (624:233, byte-identical).
CREATE OR REPLACE FUNCTION public._cashier_plan_for_months(p_months integer)
 RETURNS text
 LANGUAGE sql IMMUTABLE
AS $f$
  SELECT CASE
    WHEN p_months IS NULL THEN 'core_lifetime'
    WHEN p_months = 1 THEN 'core_monthly'
    WHEN p_months = 2 THEN 'core_bimonthly'
    WHEN p_months = 3 THEN 'core_quarterly'
    WHEN p_months = 6 THEN 'core_semiannual'
    WHEN p_months = 12 THEN 'core_annual'
    ELSE 'core_custom' END;
$f$;
REVOKE ALL ON FUNCTION public._cashier_plan_for_months(integer) FROM PUBLIC, anon, authenticated;
