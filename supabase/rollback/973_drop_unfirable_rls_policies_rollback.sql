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

CREATE POLICY "admin_management owner delete" ON public.admin_management
  FOR DELETE TO public USING (_is_owner_uid(auth.uid()));
CREATE POLICY "admin_management owner insert" ON public.admin_management
  FOR INSERT TO public WITH CHECK (_is_owner_uid(auth.uid()));
CREATE POLICY "admin_management owner update" ON public.admin_management
  FOR UPDATE TO public USING (_is_owner_uid(auth.uid())) WITH CHECK (_is_owner_uid(auth.uid()));

CREATE POLICY "admin_permission_grants owner delete" ON public.admin_permission_grants
  FOR DELETE TO public USING (_is_owner_uid(auth.uid()));
CREATE POLICY "admin_permission_grants owner insert" ON public.admin_permission_grants
  FOR INSERT TO public WITH CHECK (_is_owner_uid(auth.uid()));
CREATE POLICY "admin_permission_grants owner update" ON public.admin_permission_grants
  FOR UPDATE TO public USING (_is_owner_uid(auth.uid())) WITH CHECK (_is_owner_uid(auth.uid()));

CREATE POLICY "admin_region_assignments owner delete" ON public.admin_region_assignments
  FOR DELETE TO public USING (_is_owner_uid(auth.uid()));
CREATE POLICY "admin_region_assignments owner insert" ON public.admin_region_assignments
  FOR INSERT TO public WITH CHECK (_is_owner_uid(auth.uid()));
CREATE POLICY "admin_region_assignments owner update" ON public.admin_region_assignments
  FOR UPDATE TO public USING (_is_owner_uid(auth.uid())) WITH CHECK (_is_owner_uid(auth.uid()));

CREATE POLICY cashier_devices_owner_read ON public.cashier_devices
  FOR SELECT TO authenticated USING (is_merchant_owner(merchant_id));

CREATE POLICY delivery_batches_read_driver ON public.delivery_batches
  FOR SELECT TO public USING ((EXISTS ( SELECT 1
   FROM drivers d
  WHERE ((d.id = delivery_batches.driver_id) AND (d.user_id = auth.uid())))));

CREATE POLICY delivery_batches_read_merchant ON public.delivery_batches
  FOR SELECT TO public USING ((EXISTS ( SELECT 1
   FROM merchants m
  WHERE ((m.id = delivery_batches.merchant_id) AND (m.owner_user_id = auth.uid())))));

CREATE POLICY driver_commission_read_own ON public.driver_commission_accounts
  FOR SELECT TO public USING ((EXISTS ( SELECT 1
   FROM drivers d
  WHERE ((d.id = driver_commission_accounts.driver_id) AND (d.user_id = auth.uid())))));

CREATE POLICY driver_commission_ledger_read_own ON public.driver_commission_ledger
  FOR SELECT TO public USING ((EXISTS ( SELECT 1
   FROM drivers d
  WHERE ((d.id = driver_commission_ledger.driver_id) AND (d.user_id = auth.uid())))));

CREATE POLICY driver_obligations_read_own ON public.driver_obligations
  FOR SELECT TO authenticated USING ((_admin_write_scope(_ops_scope_region(_merchant_region_id(merchant_id))) OR (EXISTS ( SELECT 1
   FROM drivers d
  WHERE ((d.id = driver_obligations.driver_id) AND (d.user_id = auth.uid())))) OR _owns_merchant_row(merchant_id)));

CREATE POLICY driver_tips_read_own ON public.driver_tips_ledger
  FOR SELECT TO public USING ((EXISTS ( SELECT 1
   FROM drivers d
  WHERE ((d.id = driver_tips_ledger.driver_id) AND (d.user_id = auth.uid())))));

CREATE POLICY merchant_cash_balances_read_own ON public.merchant_cash_balances
  FOR SELECT TO public USING ((EXISTS ( SELECT 1
   FROM merchants m
  WHERE ((m.id = merchant_cash_balances.merchant_id) AND (m.owner_user_id = auth.uid())))));

CREATE POLICY merchant_cash_ledger_read_own ON public.merchant_cash_ledger
  FOR SELECT TO public USING ((EXISTS ( SELECT 1
   FROM merchants m
  WHERE ((m.id = merchant_cash_ledger.merchant_id) AND (m.owner_user_id = auth.uid())))));

CREATE POLICY merchant_cash_payout_requests_read_own ON public.merchant_cash_payout_requests
  FOR SELECT TO public USING ((EXISTS ( SELECT 1
   FROM merchants m
  WHERE ((m.id = merchant_cash_payout_requests.merchant_id) AND (m.owner_user_id = auth.uid())))));

CREATE POLICY merchant_staff_read ON public.merchant_staff
  FOR SELECT TO authenticated USING ((is_merchant_owner(merchant_id) OR (user_id = auth.uid())));

CREATE POLICY "Merchants readable by signed-in users" ON public.merchants
  FOR SELECT TO public USING (((status = 'active'::text) OR is_merchant_owner(id)));

CREATE POLICY "Products are viewable by everyone" ON public.products
  FOR SELECT TO public USING ((_merchant_is_active(merchant_id) OR is_merchant_owner(merchant_id)));

CREATE POLICY res_user_create ON public.reservations
  FOR INSERT TO public WITH CHECK ((auth.uid() = user_id));
CREATE POLICY reservations_insert_own ON public.reservations
  FOR INSERT TO public WITH CHECK ((auth.uid() = user_id));

CREATE POLICY "Users can create own bookings" ON public.service_bookings
  FOR INSERT TO public WITH CHECK ((auth.uid() = user_id));

CREATE POLICY "Public can view available providers" ON public.service_providers
  FOR SELECT TO public USING ((is_available = true));
CREATE POLICY service_providers_select_own ON public.service_providers
  FOR SELECT TO authenticated USING ((user_id = auth.uid()));

CREATE POLICY settlement_requests_read_own ON public.settlement_requests
  FOR SELECT TO public USING ((((requester_type = 'driver'::text) AND (EXISTS ( SELECT 1
   FROM drivers d
  WHERE ((d.id = settlement_requests.requester_id) AND (d.user_id = auth.uid()))))) OR ((requester_type = 'merchant'::text) AND (EXISTS ( SELECT 1
   FROM merchants m
  WHERE ((m.id = settlement_requests.requester_id) AND (m.owner_user_id = auth.uid())))))));

CREATE POLICY "admins insert suggestions" ON public.suggestions
  FOR INSERT TO public WITH CHECK (is_admin());
CREATE POLICY "admins select suggestions" ON public.suggestions
  FOR SELECT TO public USING (is_admin());

-- The one live change 973 made, reversed.
REVOKE SELECT ON public.suggestions FROM authenticated;
