-- Rollback for 973: put back the 24 policies that could never fire.
--
-- READ THIS BEFORE RUNNING IT. This restores dead policies on purpose. After it
-- commits, public.delivery_batches, public.reservations, public.service_bookings,
-- public.service_providers, public.settlement_requests, the admin tables and the
-- cash/commission/tips tables carry policies that still cannot fire, because
-- the roles they name still hold no privilege for their commands. The pre-973 state is dead weight, not a hole:
-- these policies never granted anybody anything.
--
-- Every policy body below is verbatim from the catalog dump taken before 973
-- was written (pgTAP job 146082436111, run 47649021902): command, permissive
-- or restrictive, roles, USING and WITH CHECK exactly as pg_get_expr rendered
-- them. Where the dump showed no expression for a clause, the clause is
-- omitted rather than guessed.
--
--
-- WHAT THIS FILE DOES, AND WHAT IT DOES NOT. 24 DROP POLICY IF EXISTS followed
-- by 24 CREATE POLICY, and nothing else. It changes no privilege: there is no
-- GRANT and no REVOKE in it, and it must not grow one. In particular it does
-- not grant SELECT on public.suggestions, and it does not take one back: 973
-- never granted or revoked anything on that table, and table-level SELECT stays
-- absent, which is what keeps admin_notes, reviewed_at, reviewed_by and
-- linked_url out of an owner's reach. The last statement in this file is a
-- CREATE POLICY. If a later edit leaves a grant at the end, that edit is wrong.
--
-- Each recreate is preceded by DROP POLICY IF EXISTS so the file can be re-run
-- against a database where the policy is already back.

DROP POLICY IF EXISTS "admin_management owner delete" ON public.admin_management;
CREATE POLICY "admin_management owner delete" ON public.admin_management
  FOR DELETE TO public USING (_is_owner_uid(auth.uid()));

DROP POLICY IF EXISTS "admin_management owner insert" ON public.admin_management;
CREATE POLICY "admin_management owner insert" ON public.admin_management
  FOR INSERT TO public WITH CHECK (_is_owner_uid(auth.uid()));

DROP POLICY IF EXISTS "admin_management owner update" ON public.admin_management;
CREATE POLICY "admin_management owner update" ON public.admin_management
  FOR UPDATE TO public USING (_is_owner_uid(auth.uid())) WITH CHECK (_is_owner_uid(auth.uid()));

DROP POLICY IF EXISTS "admin_permission_grants owner delete" ON public.admin_permission_grants;
CREATE POLICY "admin_permission_grants owner delete" ON public.admin_permission_grants
  FOR DELETE TO public USING (_is_owner_uid(auth.uid()));

DROP POLICY IF EXISTS "admin_permission_grants owner insert" ON public.admin_permission_grants;
CREATE POLICY "admin_permission_grants owner insert" ON public.admin_permission_grants
  FOR INSERT TO public WITH CHECK (_is_owner_uid(auth.uid()));

DROP POLICY IF EXISTS "admin_permission_grants owner update" ON public.admin_permission_grants;
CREATE POLICY "admin_permission_grants owner update" ON public.admin_permission_grants
  FOR UPDATE TO public USING (_is_owner_uid(auth.uid())) WITH CHECK (_is_owner_uid(auth.uid()));

DROP POLICY IF EXISTS "admin_region_assignments owner delete" ON public.admin_region_assignments;
CREATE POLICY "admin_region_assignments owner delete" ON public.admin_region_assignments
  FOR DELETE TO public USING (_is_owner_uid(auth.uid()));

DROP POLICY IF EXISTS "admin_region_assignments owner insert" ON public.admin_region_assignments;
CREATE POLICY "admin_region_assignments owner insert" ON public.admin_region_assignments
  FOR INSERT TO public WITH CHECK (_is_owner_uid(auth.uid()));

DROP POLICY IF EXISTS "admin_region_assignments owner update" ON public.admin_region_assignments;
CREATE POLICY "admin_region_assignments owner update" ON public.admin_region_assignments
  FOR UPDATE TO public USING (_is_owner_uid(auth.uid())) WITH CHECK (_is_owner_uid(auth.uid()));

DROP POLICY IF EXISTS delivery_batches_read_driver ON public.delivery_batches;
CREATE POLICY delivery_batches_read_driver ON public.delivery_batches
  FOR SELECT TO public USING ((EXISTS ( SELECT 1
   FROM drivers d
  WHERE ((d.id = delivery_batches.driver_id) AND (d.user_id = auth.uid())))));

DROP POLICY IF EXISTS delivery_batches_read_merchant ON public.delivery_batches;
CREATE POLICY delivery_batches_read_merchant ON public.delivery_batches
  FOR SELECT TO public USING ((EXISTS ( SELECT 1
   FROM merchants m
  WHERE ((m.id = delivery_batches.merchant_id) AND (m.owner_user_id = auth.uid())))));

DROP POLICY IF EXISTS driver_commission_read_own ON public.driver_commission_accounts;
CREATE POLICY driver_commission_read_own ON public.driver_commission_accounts
  FOR SELECT TO public USING ((EXISTS ( SELECT 1
   FROM drivers d
  WHERE ((d.id = driver_commission_accounts.driver_id) AND (d.user_id = auth.uid())))));

DROP POLICY IF EXISTS driver_commission_ledger_read_own ON public.driver_commission_ledger;
CREATE POLICY driver_commission_ledger_read_own ON public.driver_commission_ledger
  FOR SELECT TO public USING ((EXISTS ( SELECT 1
   FROM drivers d
  WHERE ((d.id = driver_commission_ledger.driver_id) AND (d.user_id = auth.uid())))));

DROP POLICY IF EXISTS driver_tips_read_own ON public.driver_tips_ledger;
CREATE POLICY driver_tips_read_own ON public.driver_tips_ledger
  FOR SELECT TO public USING ((EXISTS ( SELECT 1
   FROM drivers d
  WHERE ((d.id = driver_tips_ledger.driver_id) AND (d.user_id = auth.uid())))));

DROP POLICY IF EXISTS merchant_cash_balances_read_own ON public.merchant_cash_balances;
CREATE POLICY merchant_cash_balances_read_own ON public.merchant_cash_balances
  FOR SELECT TO public USING ((EXISTS ( SELECT 1
   FROM merchants m
  WHERE ((m.id = merchant_cash_balances.merchant_id) AND (m.owner_user_id = auth.uid())))));

DROP POLICY IF EXISTS merchant_cash_ledger_read_own ON public.merchant_cash_ledger;
CREATE POLICY merchant_cash_ledger_read_own ON public.merchant_cash_ledger
  FOR SELECT TO public USING ((EXISTS ( SELECT 1
   FROM merchants m
  WHERE ((m.id = merchant_cash_ledger.merchant_id) AND (m.owner_user_id = auth.uid())))));

DROP POLICY IF EXISTS merchant_cash_payout_requests_read_own ON public.merchant_cash_payout_requests;
CREATE POLICY merchant_cash_payout_requests_read_own ON public.merchant_cash_payout_requests
  FOR SELECT TO public USING ((EXISTS ( SELECT 1
   FROM merchants m
  WHERE ((m.id = merchant_cash_payout_requests.merchant_id) AND (m.owner_user_id = auth.uid())))));

DROP POLICY IF EXISTS res_user_create ON public.reservations;
CREATE POLICY res_user_create ON public.reservations
  FOR INSERT TO public WITH CHECK ((auth.uid() = user_id));

DROP POLICY IF EXISTS reservations_insert_own ON public.reservations;
CREATE POLICY reservations_insert_own ON public.reservations
  FOR INSERT TO public WITH CHECK ((auth.uid() = user_id));

DROP POLICY IF EXISTS "Users can create own bookings" ON public.service_bookings;
CREATE POLICY "Users can create own bookings" ON public.service_bookings
  FOR INSERT TO public WITH CHECK ((auth.uid() = user_id));

DROP POLICY IF EXISTS "Public can view available providers" ON public.service_providers;
CREATE POLICY "Public can view available providers" ON public.service_providers
  FOR SELECT TO public USING ((is_available = true));

DROP POLICY IF EXISTS service_providers_select_own ON public.service_providers;
CREATE POLICY service_providers_select_own ON public.service_providers
  FOR SELECT TO authenticated USING ((user_id = auth.uid()));

DROP POLICY IF EXISTS settlement_requests_read_own ON public.settlement_requests;
CREATE POLICY settlement_requests_read_own ON public.settlement_requests
  FOR SELECT TO public USING ((((requester_type = 'driver'::text) AND (EXISTS ( SELECT 1
   FROM drivers d
  WHERE ((d.id = settlement_requests.requester_id) AND (d.user_id = auth.uid()))))) OR ((requester_type = 'merchant'::text) AND (EXISTS ( SELECT 1
   FROM merchants m
  WHERE ((m.id = settlement_requests.requester_id) AND (m.owner_user_id = auth.uid())))))));

DROP POLICY IF EXISTS "admins insert suggestions" ON public.suggestions;
CREATE POLICY "admins insert suggestions" ON public.suggestions
  FOR INSERT TO public WITH CHECK (is_admin());
