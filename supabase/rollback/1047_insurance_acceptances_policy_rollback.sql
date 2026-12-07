-- 1047 rollback: put order_insurance_acceptances_read back to 853's predicate.
--
-- Read this before running it. 853's predicate reads public.merchants.owner_user_id as
-- the invoking role, and 556 left authenticated with the id column only, so restoring it
-- re-introduces the defect 1047 fixes: every authenticated non-merchant who reads
-- order_insurance_acceptances gets "42501: permission denied for table merchants"
-- instead of no rows. This file exists to undo a failed apply, not to be a safe state.
-- If 1047 has to come out, the policy should be replaced with something that does not
-- read merchants as the caller, not with this.
DROP POLICY IF EXISTS order_insurance_acceptances_read ON public.order_insurance_acceptances;
CREATE POLICY order_insurance_acceptances_read ON public.order_insurance_acceptances
  FOR SELECT USING (
    EXISTS (SELECT 1 FROM public.merchants m WHERE m.id = merchant_id AND m.owner_user_id = auth.uid())
    OR EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = driver_id AND d.user_id = auth.uid()));

DROP FUNCTION IF EXISTS public._order_insurance_acceptances_precheck_1047();
