-- NNNN: Close the two unpriced cashier plans and drop core_custom from the plan whitelists.
--
-- NUMBER: placeholder NNNN. The DB keeper assigns the real number before this lands.
-- Do NOT land with NNNN. 1282 is RESERVED (sale fixture) and must not be used.
--
-- 624 IS APPLIED AND UNCHANGED (byte-identical). This migration is the enforcement.
-- 624 seeded the six plans and the two CHECKs; editing it would change history, not
-- live databases. A fresh install runs the whole chain in order, so this migration
-- reaches new AND existing databases both. The difference: 624 is the seed, this
-- migration is the decision enforced on the rows and constraints that already exist.
--
-- WHAT THIS DOES
--  * cashier_plans: is_active = false for core_semiannual (6 months) and core_annual
--    (12 months). Both have price_egp NULL because the owner has not confirmed the
--    price; a merchant must not be offered a plan nobody priced. The catalog
--    (cashier_plan_catalog, 624:120) already filters WHERE is_active, so closing
--    them here removes them from what any client can see. The four priced plans
--    (100 / 180 / 250 / 3999) are untouched.
--  * cashier_licenses and cashier_user_licenses: the plan CHECKs drop 'core_custom'.
--    A plan slot with no row and no price is a hole in a list that is a whitelist.
--  * _cashier_plan_for_months(): the ELSE 'core_custom' fallback becomes a RAISE.
--    A fallback that guesses cannot produce a plan code no table accepts; the raise
--    names the month count and the plans that are actually sold, so the owner (or
--    support) can act on it. Only 1, 2, 3, 6, 12 months and lifetime (NULL) are
--    offered anywhere: the owner activation buttons are hardcoded to 1/2/3/6/12/NULL
--    and the code-months dropdown offers the same six, so no merchant flow can reach
--    the raise. A direct RPC call with another count (the RPCs accept 1-120) meets
--    the raise instead of a CHECK error that says nothing.
-- Re-runnable. No top-level BEGIN/COMMIT.

-- 1. Close the two unpriced plans --------------------------------------------
UPDATE public.cashier_plans SET is_active = false
 WHERE plan IN ('core_semiannual','core_annual'); -- owner has not confirmed the price

-- 2. Drop core_custom from the cashier_licenses plan CHECK --------------------
ALTER TABLE public.cashier_licenses DROP CONSTRAINT IF EXISTS cashier_licenses_plan_check;
ALTER TABLE public.cashier_licenses ADD CONSTRAINT cashier_licenses_plan_check
  CHECK (plan IN ('trial','core_monthly','core_bimonthly','core_quarterly',
                  'core_semiannual','core_annual','core_lifetime'));

-- 3. Drop core_custom from the cashier_user_licenses plan CHECK ---------------
-- The CHECK is inline in 624 (no explicit name); Postgres names it
-- cashier_user_licenses_plan_check. Drop by lookup so the migration does not
-- depend on the generated name. (624 uses the same pattern for cashier_licenses.)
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
                    'core_semiannual','core_annual','core_lifetime'));
END $p$;

-- 4. _cashier_plan_for_months(): reject, do not guess --------------------------
-- The SQL function cannot RAISE, so it becomes plpgsql. Same signature, same
-- mapping for the six sold plans; any other count raises with a message the
-- owner or support can act on (the count, the plans that are sold, and what to do).
CREATE OR REPLACE FUNCTION public._cashier_plan_for_months(p_months integer)
 RETURNS text
 LANGUAGE plpgsql IMMUTABLE
AS $f$
BEGIN
  IF p_months IS NULL THEN RETURN 'core_lifetime'; END IF;
  IF p_months = 1 THEN RETURN 'core_monthly'; END IF;
  IF p_months = 2 THEN RETURN 'core_bimonthly'; END IF;
  IF p_months = 3 THEN RETURN 'core_quarterly'; END IF;
  IF p_months = 6 THEN RETURN 'core_semiannual'; END IF;
  IF p_months = 12 THEN RETURN 'core_annual'; END IF;
  RAISE EXCEPTION 'اشتراك الكاشير: مدة %s شهر مش من الخطط المتاحة. المتاح: شهر، شهرين، 3 شهور، 6 شهور، 12 شهر، أو مدى الحياة. لو محتاج مدة تانية، كلّم الدعم يضيفها.', p_months;
END;
$f$;
REVOKE ALL ON FUNCTION public._cashier_plan_for_months(integer) FROM PUBLIC, anon, authenticated;
