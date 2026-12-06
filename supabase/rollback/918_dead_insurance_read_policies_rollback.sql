-- Rollback of 918: restore the five read-own insurance policies 749 created.
--
-- Read this before running it. These policies cannot fire: 749 revoked SELECT
-- on all five tables from authenticated and no migration has granted it back.
-- Restoring them restores the false statement, not a capability. Run it only to
-- put the schema back in its exact pre-918 shape, for example to compare a
-- baseline. It deliberately does not grant anything - a grant is a decision for
-- the owner lane, and a rollback that quietly made these live would be that
-- decision taken by a rollback.
--
-- The bodies are copied verbatim from 749:1351-1359 and 749:2652-2657.

DROP POLICY IF EXISTS driver_insurance_account_read_own ON public.driver_insurance_accounts;
CREATE POLICY driver_insurance_account_read_own ON public.driver_insurance_accounts
  FOR SELECT USING (EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = driver_id AND d.user_id = auth.uid()));
DROP POLICY IF EXISTS driver_insurance_ledger_read_own ON public.driver_insurance_ledger;
CREATE POLICY driver_insurance_ledger_read_own ON public.driver_insurance_ledger
  FOR SELECT USING (EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = driver_id AND d.user_id = auth.uid()));
DROP POLICY IF EXISTS driver_insurance_reservations_read_own ON public.driver_insurance_reservations;
CREATE POLICY driver_insurance_reservations_read_own ON public.driver_insurance_reservations
  FOR SELECT USING (EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = driver_id AND d.user_id = auth.uid()));
DROP POLICY IF EXISTS merchant_insurance_account_read_own ON public.merchant_insurance_accounts;
CREATE POLICY merchant_insurance_account_read_own ON public.merchant_insurance_accounts
  FOR SELECT USING (EXISTS (SELECT 1 FROM public.merchants m WHERE m.id = merchant_id AND m.owner_user_id = auth.uid()));
DROP POLICY IF EXISTS merchant_insurance_ledger_read_own ON public.merchant_insurance_ledger;
CREATE POLICY merchant_insurance_ledger_read_own ON public.merchant_insurance_ledger
  FOR SELECT USING (EXISTS (SELECT 1 FROM public.merchants m WHERE m.id = merchant_id AND m.owner_user_id = auth.uid()));

-- Postcheck: all five are back, and none of them is live (authenticated still
-- has no SELECT), so the rollback cannot be mistaken for a grant.
DO $$
DECLARE n int; v_live text;
BEGIN
  SELECT count(*) INTO n FROM pg_policies
   WHERE schemaname = 'public'
     AND policyname IN ('driver_insurance_account_read_own','driver_insurance_ledger_read_own',
                        'driver_insurance_reservations_read_own','merchant_insurance_account_read_own',
                        'merchant_insurance_ledger_read_own');
  IF n <> 5 THEN
    RAISE EXCEPTION 'rollback of 918: expected 5 policies back, found %', n;
  END IF;
  SELECT string_agg(t, ', ' ORDER BY t) INTO v_live
    FROM unnest(ARRAY['driver_insurance_accounts','driver_insurance_ledger',
                      'driver_insurance_reservations','merchant_insurance_accounts',
                      'merchant_insurance_ledger']) t
   WHERE has_table_privilege('authenticated', 'public.' || t, 'SELECT');
  IF v_live IS NOT NULL THEN
    RAISE EXCEPTION 'rollback of 918: authenticated can read %, which this rollback did not do and must not have done', v_live;
  END IF;
END $$;
