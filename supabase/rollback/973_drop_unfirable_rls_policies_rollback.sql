-- Rollback for 973: put back the 30 policies that could never fire.
--
-- READ THIS BEFORE RUNNING IT. This restores dead policies on purpose. After it
-- commits, public.merchants, public.products, public.service_providers,
-- public.delivery_batches, public.reservations, public.service_bookings,
-- public.settlement_requests and the cash/commission/tips/admin tables carry
-- policies that still cannot fire, because the roles they name still hold no
-- privilege for their commands. The pre-973 state is dead weight, not a hole:
-- these policies never granted anybody anything.
--
-- The one real reversal is the last statement. 973 granted SELECT on
-- public.suggestions to authenticated to make "users select own suggestions"
-- live; this takes that grant back, and the owner can no longer read his own
-- suggestions until a grant is written again.
--
-- Every policy body below is verbatim from the catalog dump taken before 973
-- was written (pgTAP job 146082436111, run 47649021902): command, permissive
-- or restrictive, roles, USING and WITH CHECK exactly as pg_get_expr rendered
-- them. Where the dump showed no expression for a clause, the clause is
-- omitted rather than guessed.
--
-- Each recreate is preceded by DROP POLICY IF EXISTS because 973 drops only the
-- policies that were dead in the database it ran against: a policy it found
-- alive was left in place, and this file must be safe to run either way. The
-- drop-and-recreate restores the same definition, so the state after this file
-- is the pre-973 state whether or not 973 touched that row.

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

DROP POLICY IF EXISTS cashier_devices_owner_read ON public.cashier_devices;
CREATE POLICY cashier_devices_owner_read ON public.cashier_devices
  FOR SELECT TO authenticated USING (is_merchant_owner(merchant_id));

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

DROP POLICY IF EXISTS driver_obligations_read_own ON public.driver_obligations;
CREATE POLICY driver_obligations_read_own ON public.driver_obligations
  FOR SELECT TO authenticated USING ((_admin_write_scope(_ops_scope_region(_merchant_region_id(merchant_id))) OR (EXISTS ( SELECT 1
   FROM drivers d
  WHERE ((d.id = driver_obligations.driver_id) AND (d.user_id = auth.uid())))) OR _owns_merchant_row(merchant_id)));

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

DROP POLICY IF EXISTS merchant_staff_read ON public.merchant_staff;
CREATE POLICY merchant_staff_read ON public.merchant_staff
  FOR SELECT TO authenticated USING ((is_merchant_owner(merchant_id) OR (user_id = auth.uid())));

DROP POLICY IF EXISTS "Merchants readable by signed-in users" ON public.merchants;
CREATE POLICY "Merchants readable by signed-in users" ON public.merchants
  FOR SELECT TO public USING (((status = 'active'::text) OR is_merchant_owner(id)));

DROP POLICY IF EXISTS "Products are viewable by everyone" ON public.products;
CREATE POLICY "Products are viewable by everyone" ON public.products
  FOR SELECT TO public USING ((_merchant_is_active(merchant_id) OR is_merchant_owner(merchant_id)));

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
DROP POLICY IF EXISTS "admins select suggestions" ON public.suggestions;
CREATE POLICY "admins select suggestions" ON public.suggestions
  FOR SELECT TO public USING (is_admin());

-- No grant is restored, because 973 changes none. An earlier draft granted
-- table-level SELECT on public.suggestions and this file took it back with a
-- REVOKE; that REVOKE would also have removed 428's ten column-level SELECT
-- grants, which ordinary users need to read their own rows. Neither the grant
-- nor the revoke belongs in this pair of files.
