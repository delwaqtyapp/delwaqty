-- 964: the checkout total guard becomes mandatory. This is the contract step of
-- 960's expand-migrate-contract.
--
-- 960 added p_expected_total with DEFAULT NULL so a client still sending twelve
-- arguments kept working during the rollout. This migration removes the default,
-- so from here a checkout that does not send the total it showed the customer
-- cannot place an order at all, instead of silently skipping the check.
--
-- WHEN THIS MAY BE RELEASED. Only after the app build that sends p_expected_total
-- is in users' hands. The window closes on that release, not on any measurement:
-- the function cannot record who called it without the parameter (pg_stat_user_functions
-- counts calls, not argument shapes, and a NOTICE is gone once emitted), so there
-- is no observation that would tell us the window is over. Release date:
-- RELEASE_DATE_UNSET, set by the release itself.
--
-- IT CANNOT APPLY BEFORE 960. If the thirteen-argument function is absent, this
-- refuses with a message saying so rather than creating a second signature.
--
-- The signature does not change here, so this is a CREATE OR REPLACE: owner and
-- grants are untouched.
-- Rollback: supabase/rollback/964_checkout_total_required_rollback.sql restores the
-- default.

DO $apply_964$
DECLARE
  v_oid oid := to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text,numeric)');
  v_def text;
  v_new text;
  v_defaulted text := 'p_expected_total numeric DEFAULT NULL::numeric)';
  v_required text := 'p_expected_total numeric)';
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '964: the thirteen-argument create_order is missing - 960 must land first';
  END IF;
  v_def := pg_get_functiondef(v_oid);
  IF (length(v_def) - length(replace(v_def, v_defaulted, ''))) / length(v_defaulted) = 0 THEN
    IF position(v_required in v_def) > 0 THEN
      RAISE NOTICE '964: already applied';
      RETURN;
    END IF;
    RAISE EXCEPTION '964: p_expected_total carries no default and is not required either - review by hand';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_defaulted, ''))) / length(v_defaulted) <> 1 THEN
    RAISE EXCEPTION '964: the defaulted parameter appears more than once - refusing to guess';
  END IF;
  v_new := replace(v_def, v_defaulted, v_required);
  EXECUTE v_new;
  IF (SELECT pg_get_function_arguments(v_oid)) LIKE '%p_expected_total numeric DEFAULT%' THEN
    RAISE EXCEPTION '964 postcheck: p_expected_total still carries a default';
  END IF;
  IF (SELECT pg_get_function_arguments(v_oid)) NOT LIKE '%p_expected_total numeric%' THEN
    RAISE EXCEPTION '964 postcheck: p_expected_total is not in the argument list at all';
  END IF;
END
$apply_964$;
