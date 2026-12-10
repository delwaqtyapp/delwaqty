-- 918 — drop five insurance read-own policies that can never fire.
--
-- 749 (749_settlement_fix.sql, ADR-170, owner-approved 01:35 EET 2026-12-05)
-- revoked every privilege on the captain and merchant insurance tables from
-- PUBLIC, anon and authenticated in two FOREACH loops:
--
--   captain  749:1343-1347  driver_insurance_accounts, driver_insurance_ledger,
--                           driver_insurance_reservations, driver_insurance_topups,
--                           driver_insurance_withdrawals
--   merchant 749:2646-2650  merchant_insurance_accounts, merchant_insurance_ledger,
--                           merchant_insurance_topups, merchant_insurance_withdrawals
--
-- and then wrote read-own SELECT policies for the captain on three of them and
-- for the merchant on two, under the comment "The captain reads his own
-- insurance rows (accounts, ledger, reservations, top-ups, withdrawals); the
-- owner/admin reads all via SECURITY DEFINER RPCs." The five policies:
--
--   driver_insurance_account_read_own       749:1351-1353
--   driver_insurance_ledger_read_own        749:1354-1356
--   driver_insurance_reservations_read_own  749:1357-1359
--   merchant_insurance_account_read_own     749:2652-2654
--   merchant_insurance_ledger_read_own      749:2655-2657
--
-- No GRANT SELECT to authenticated was ever written for any of those tables,
-- in 749 or in any migration after it, so none of the five has ever fired: in
-- Postgres a policy grants nothing without the table privilege behind it. The
-- comment is worse than out of date. It claims five readable tables; three
-- carry a dead policy and two, the top-up and withdrawal tables, have no
-- policy at all. A reader who trusts it believes in a capability that has
-- never existed.
--
-- The need it describes is already met properly. The captain reads his balance
-- and ledger through public.driver_insurance_overview() and the merchant
-- through public.merchant_insurance_overview(uuid), both SECURITY DEFINER and
-- granted to authenticated (853:291-338, 853:340-390), and the app calls
-- exactly those (lib/features/insurance/data/insurance_api.dart). The policies
-- are redundant intent, not a missing privilege.
--
-- Why this refuses rather than simply dropping: the drop is correct only while
-- the policies are dead. If anyone ever grants SELECT on one of these tables,
-- the policy becomes live and dropping it would take a real capability away
-- from real users. A cleanup that fires blind in that world is a migration that
-- removes something. So this one checks first and refuses loudly the day that
-- grant appears; that decision belongs to the owner lane, not to a cleanup.
--
-- No privilege changes here. Rollback:
-- supabase/rollback/918_dead_insurance_read_policies_rollback.sql recreates the
-- five policies verbatim from 749.

DO $$
DECLARE v_live text;
BEGIN
  SELECT string_agg(t, ', ' ORDER BY t) INTO v_live
    FROM unnest(ARRAY['driver_insurance_accounts','driver_insurance_ledger',
                      'driver_insurance_reservations',
                      'merchant_insurance_accounts','merchant_insurance_ledger']) t
   WHERE has_table_privilege('authenticated', 'public.' || t, 'SELECT');
  IF v_live IS NOT NULL THEN
    RAISE EXCEPTION '918 refuses: authenticated can SELECT %, so its read-own policy is live and dropping it would remove a capability. That is an owner decision, not a cleanup.', v_live;
  END IF;
END $$;

DROP POLICY IF EXISTS driver_insurance_account_read_own      ON public.driver_insurance_accounts;
DROP POLICY IF EXISTS driver_insurance_ledger_read_own       ON public.driver_insurance_ledger;
DROP POLICY IF EXISTS driver_insurance_reservations_read_own ON public.driver_insurance_reservations;
DROP POLICY IF EXISTS merchant_insurance_account_read_own    ON public.merchant_insurance_accounts;
DROP POLICY IF EXISTS merchant_insurance_ledger_read_own     ON public.merchant_insurance_ledger;

-- Postcheck: the five are gone and every table in the two revoke loops still
-- has RLS on. Nothing else about them is touched, so this asserts the state the
-- migration claims to leave instead of trusting the DROPs above.
DO $$
DECLARE n int; rls_off text;
BEGIN
  SELECT count(*) INTO n FROM pg_policies
   WHERE schemaname = 'public'
     AND policyname IN ('driver_insurance_account_read_own','driver_insurance_ledger_read_own',
                        'driver_insurance_reservations_read_own','merchant_insurance_account_read_own',
                        'merchant_insurance_ledger_read_own');
  IF n <> 0 THEN
    RAISE EXCEPTION '918: % read-own polic(ies) survived the drop', n;
  END IF;
  SELECT string_agg(c.relname, ', ' ORDER BY c.relname) INTO rls_off
    FROM pg_class c JOIN pg_namespace ns ON ns.oid = c.relnamespace
   WHERE ns.nspname = 'public'
     AND c.relname IN ('driver_insurance_accounts','driver_insurance_ledger',
                       'driver_insurance_reservations','driver_insurance_topups',
                       'driver_insurance_withdrawals','merchant_insurance_accounts',
                       'merchant_insurance_ledger','merchant_insurance_topups',
                       'merchant_insurance_withdrawals')
     AND NOT c.relrowsecurity;
  IF rls_off IS NOT NULL THEN
    RAISE EXCEPTION '918: RLS is off on %, which the 749 revoke loops turned on', rls_off;
  END IF;
END $$;
