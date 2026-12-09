-- NNNN_close_unpriced_cashier_plans_test.sql
--
-- WHAT THIS PROVES. Migration NNNN closes the two unpriced cashier plans and
-- drops 'core_custom' from the plan whitelists:
--   A. cashier_plan_catalog() no longer returns core_semiannual or core_annual,
--      and still returns the priced plans (monthly at 100, lifetime at 3999).
--   B. inserting a 'core_custom' plan is rejected in both license tables.
--   C. a valid plan still passes the CHECK (it fails only on the missing user),
--      so the whitelist was narrowed, not broken.
--   D. _cashier_plan_for_months() rejects a month count it does not sell instead
--      of guessing 'core_custom', and still maps the six sold plans.
--
-- WHY THE INSERTS USE DUMMY UUIDS. The CHECK constraint is evaluated during the
-- insert; the foreign key is an AFTER ROW trigger, so a CHECK violation (23514)
-- fires before a foreign-key violation (23503). A valid plan with a dummy user
-- therefore fails with 23503, which is itself the proof the CHECK accepted it.
-- The short_code is given explicitly so the fill-short-code trigger (455) is a
-- no-op. Everything runs in one transaction and rolls back.
--
-- Run after NNNN. NUMBER: placeholder NNNN — same number as the migration.
BEGIN;
SELECT plan(11);

-- A. the catalog hides the two unpriced plans, keeps the priced ones ----------
SELECT ok(NOT EXISTS (
  SELECT 1 FROM jsonb_array_elements(public.cashier_plan_catalog() -> 'plans') p
  WHERE p ->> 'plan' = 'core_semiannual'
), 'catalog does not return core_semiannual');
SELECT ok(NOT EXISTS (
  SELECT 1 FROM jsonb_array_elements(public.cashier_plan_catalog() -> 'plans') p
  WHERE p ->> 'plan' = 'core_annual'
), 'catalog does not return core_annual');
SELECT ok(EXISTS (
  SELECT 1 FROM jsonb_array_elements(public.cashier_plan_catalog() -> 'plans') p
  WHERE p ->> 'plan' = 'core_monthly' AND (p ->> 'price_egp')::numeric = 100
), 'catalog still returns core_monthly at 100');
SELECT ok(EXISTS (
  SELECT 1 FROM jsonb_array_elements(public.cashier_plan_catalog() -> 'plans') p
  WHERE p ->> 'plan' = 'core_lifetime' AND (p ->> 'price_egp')::numeric = 3999
), 'catalog still returns core_lifetime at 3999');

-- B. a core_custom license is rejected in both tables --------------------------
SELECT throws_ok($q$
  INSERT INTO public.cashier_user_licenses (user_id, plan, source)
  VALUES ('00000000-0000-0000-0000-000000000000', 'core_custom', 'owner')
$q$, '23514', 'core_custom rejected in cashier_user_licenses');
SELECT throws_ok($q$
  INSERT INTO public.cashier_licenses (merchant_id, license_key, short_code, plan)
  VALUES ('00000000-0000-0000-0000-000000000000', 'TEST-CORE-CUSTOM-1', 'TEST-CORE-CUSTOM-1', 'core_custom')
$q$, '23514', 'core_custom rejected in cashier_licenses');

-- C. positive control: a valid plan passes the CHECK ----------------------------
SELECT throws_ok($q$
  INSERT INTO public.cashier_user_licenses (user_id, plan, source)
  VALUES ('00000000-0000-0000-0000-000000000000', 'core_monthly', 'owner')
$q$, '23503', 'core_monthly passes the CHECK and fails only on the missing user');

-- D. _cashier_plan_for_months rejects, does not guess ---------------------------
SELECT throws_ok($q$
  SELECT public._cashier_plan_for_months(4)
$q$, 'P0001', '%4 شهر%', 'a 4-month count raises and names the count');
SELECT is(public._cashier_plan_for_months(1), 'core_monthly', '1 month maps to core_monthly');
SELECT is(public._cashier_plan_for_months(6), 'core_semiannual', '6 months maps to core_semiannual');
SELECT is(public._cashier_plan_for_months(NULL), 'core_lifetime', 'NULL maps to core_lifetime');

SELECT * FROM finish();
ROLLBACK;
