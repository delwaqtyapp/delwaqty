-- Rollback for 538_cashier_entitlements.sql
-- Run in the applier's transaction.
--
-- OPERATOR STEP, not done by this file: delete the 629 line from
-- .github/workflows/ci.yml (-f supabase/tests/538_cashier_entitlements_test.sql).
--
-- Drops the RPCs and the extras table, the two non-sale catalog rows 629 added,
-- and the three limit columns on cashier_plans (624's own rows keep their
-- price/term columns). The plan check goes back to 624's list.
BEGIN;

DROP FUNCTION IF EXISTS public.cashier_my_entitlements(uuid, uuid, text);
DROP FUNCTION IF EXISTS public._cashier_assert_room(uuid, text);
DROP FUNCTION IF EXISTS public._cashier_usage(uuid);
DROP FUNCTION IF EXISTS public._cashier_limits(uuid);

DROP TABLE IF EXISTS public.cashier_entitlements;

DELETE FROM public.cashier_plans WHERE plan IN ('trial', 'core_custom');

ALTER TABLE public.cashier_plans DROP CONSTRAINT IF EXISTS cashier_plans_limits_nonneg;
ALTER TABLE public.cashier_plans DROP COLUMN IF EXISTS max_devices;
ALTER TABLE public.cashier_plans DROP COLUMN IF EXISTS max_staff;
ALTER TABLE public.cashier_plans DROP COLUMN IF EXISTS max_branches;

DO $p$
DECLARE v_con text;
BEGIN
  FOR v_con IN
    SELECT c.conname FROM pg_constraint c
     WHERE c.conrelid = 'public.cashier_plans'::regclass
       AND c.contype = 'c'
       AND pg_get_constraintdef(c.oid) ILIKE '%core_monthly%'
  LOOP
    EXECUTE format('ALTER TABLE public.cashier_plans DROP CONSTRAINT %I', v_con);
  END LOOP;
  ALTER TABLE public.cashier_plans ADD CONSTRAINT cashier_plans_plan_check
    CHECK (plan IN ('core_monthly','core_bimonthly','core_quarterly',
                    'core_semiannual','core_annual','core_lifetime'));
END $p$;

DELETE FROM public.cashier_policy_pins WHERE table_name = 'cashier_entitlements';

COMMIT;
