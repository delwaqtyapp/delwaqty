-- 1047_order_insurance_acceptances_read_owns_helper.sql
-- order_insurance_acceptances_read reads public.merchants with the invoking role's
-- privileges, so it raises for every non-merchant who reads the table.
--
-- 853:460-463 created the policy with an inline subquery:
--     EXISTS (SELECT 1 FROM public.merchants m
--              WHERE m.id = merchant_id AND m.owner_user_id = auth.uid())
-- and 853:464 then granted SELECT on the table to authenticated. 556 revoked table
-- SELECT on public.merchants and granted only the id column back (556:352, 556:357),
-- so owner_user_id is not readable by authenticated at all. A policy expression runs
-- as the invoking role, so that subquery does not return false: it raises
-- "42501: permission denied for table merchants". Measured on staging by the main
-- thread with a plain authenticated customer and a table holding zero rows - the
-- column privilege is checked when the statement is planned, so the row count never
-- enters into it.
--
-- The merchants half becomes public._owns_merchant_row(merchant_id): the SECURITY
-- DEFINER helper 449:255 defines, with the same predicate evaluated as its owner, which
-- 556 deliberately left alone and which 449:270 grants to anon, authenticated and
-- service_role. It is the helper the orders policy already uses for the same question.
--
-- THE DRIVERS HALF IS LEFT ALONE, and the reason is a measurement rather than a shrug.
-- public.drivers still has table SELECT for authenticated (000_baseline:21170) and RLS
-- that lets a driver see their own row ("Drivers can view own profile",
-- 000_baseline:19758). The inline EXISTS over drivers therefore returns false for
-- everyone else instead of raising, so it is not this defect. Replacing it would need a
-- helper that does not exist in the tree, and would change who can read these rows -
-- a different question from the one this file answers.
--
-- NOT CHANGED HERE, so it is not mistaken for approval: the policy has no TO clause and
-- is therefore PUBLIC, while the table grants SELECT only to authenticated. anon cannot
-- read the table, so nothing is exposed today; narrowing it to TO authenticated is a
-- separate change with its own risk of missing a caller.
--
-- Insurance is switched off, so this is not costing anyone today. It is cheap now and
-- expensive the day the switch goes on.

-- WHAT THIS FILE RE-EMITS: NO FUNCTION. It replaces one policy and creates one precheck,
-- and that is the whole of it. The list below is the proof rather than an assurance:
--   CREATE OR REPLACE FUNCTION public._order_insurance_acceptances_precheck_1047()  <- new
--   DROP POLICY / CREATE POLICY order_insurance_acceptances_read                    <- replaced
-- No function body from 853 is copied here, so nothing 1024 fixes can be lost by applying
-- this file after it.
--
-- THE 1024 RELATIONSHIP, because 1047 sorts above it and the keeper asked. 1024
-- (refund_cap_is_what_is_left_of_the_invoice) re-emits four functions:
-- refundable_remaining (new in 1024), admin_review_refund, _finalize_order_cancel, and
-- admin_settle_customer_refund_from_merchant_insurance. The last one is the insurance
-- settle, and it is 749_settlement_fix.sql's body (also present in 000_baseline), not
-- 853's: 853 defines _platform_feature_holdings, _platform_feature_log_append_only,
-- _trg_feature_to_insurance_settings, _trg_insurance_settings_to_feature,
-- _trg_insurance_topup_needs_feature, _trg_platform_feature_audit, admin_insurance_queue,
-- driver_insurance_overview, get_platform_features, merchant_accept_order_shortfall,
-- merchant_insurance_overview, order_insurance_cover, platform_feature_enabled and
-- set_platform_feature, and none of those is a function this file touches or re-emits.
-- Measured by grepping every file in supabase/migrations, not from memory.
--
-- So 1047 and 1024 share no object: 1047 cannot drop 1024's refundable_remaining bound,
-- and 1024 cannot restore the predicate this file removes. THE RULE STILL BINDS FORWARD: if
-- this file ever grows a re-emit of admin_settle_customer_refund_from_merchant_insurance or
-- of anything else 1024 rewrites, it has to be built on 1024's body, not on 749's or 853's.
-- A migration numbered above another one silently reverts it otherwise, and nobody finds
-- out until a merchant is over-refunded.
--
-- Preflight. Two states have to be distinguishable: the policy this file replaces, and
-- a policy somebody already fixed or renamed out from under it. The check is a function
-- rather than a DO block so the test can drive both, the way 1004's preflight is.
CREATE OR REPLACE FUNCTION public._order_insurance_acceptances_precheck_1047()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $pf$
DECLARE
  v_qual text;
BEGIN
  SELECT qual INTO v_qual
    FROM pg_policies
   WHERE schemaname = 'public'
     AND tablename = 'order_insurance_acceptances'
     AND policyname = 'order_insurance_acceptances_read';

  IF v_qual IS NULL THEN
    RAISE EXCEPTION '1047: order_insurance_acceptances_read is missing, so there is no broken predicate to replace';
  END IF;

  IF v_qual NOT LIKE '%public.merchants%' THEN
    RAISE EXCEPTION '1047: the policy no longer reads public.merchants, so this file would be replacing a shape that is not there: %', v_qual;
  END IF;

  IF v_qual LIKE '%_owns_merchant_row%' THEN
    RAISE EXCEPTION '1047: the policy already uses _owns_merchant_row; nothing to do';
  END IF;
END;
$pf$;

REVOKE ALL ON FUNCTION public._order_insurance_acceptances_precheck_1047() FROM PUBLIC;

SELECT public._order_insurance_acceptances_precheck_1047();

DROP POLICY IF EXISTS order_insurance_acceptances_read ON public.order_insurance_acceptances;
CREATE POLICY order_insurance_acceptances_read ON public.order_insurance_acceptances
  FOR SELECT USING (
    public._owns_merchant_row(merchant_id)
    OR EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = driver_id AND d.user_id = auth.uid()));

-- Postcheck, in the same file: the shape that raises is gone, and the helper is in.
DO $post$
DECLARE
  v_qual text;
BEGIN
  SELECT qual INTO v_qual
    FROM pg_policies
   WHERE schemaname = 'public'
     AND tablename = 'order_insurance_acceptances'
     AND policyname = 'order_insurance_acceptances_read';

  IF v_qual IS NULL THEN
    RAISE EXCEPTION '1047: postcheck found no order_insurance_acceptances_read after the replace';
  END IF;
  IF v_qual LIKE '%public.merchants%' THEN
    RAISE EXCEPTION '1047: postcheck still sees public.merchants in the policy: %', v_qual;
  END IF;
  IF v_qual NOT LIKE '%_owns_merchant_row%' THEN
    RAISE EXCEPTION '1047: postcheck does not see _owns_merchant_row in the policy: %', v_qual;
  END IF;
END;
$post$;
