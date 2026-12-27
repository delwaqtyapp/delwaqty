-- 1420: a signed-in client cannot read public.merchants, and three helpers stop being callable by clients.
--
-- A1, THE MERCHANTS TABLE. The deployed SELECT policy is permissive, `FOR SELECT TO authenticated`,
-- USING (status = 'active' OR owner_user_id = auth.uid() OR public.is_admin()) - not the baseline's
-- USING (true) at 000_baseline.sql:19796, which 232 replaced and which is dead text. So any signed-in
-- user reads every active merchant row, and that table carries owner_user_id, email, phone and
-- settlement_model. RLS is row-level and cannot scope columns, so there is no policy edit that closes
-- this: the table read has to go, and merchants_public - an owner-executed view that omits those
-- columns - stays as the client's read path.
--
-- THE POLICY IS DROPPED AS WELL AS THE GRANT REVOKED. Revoking SELECT alone would leave a permissive
-- policy sitting there, and the next person who grants SELECT for some unrelated reason restores the
-- leak with no change to this file. Dropping it by name is the difference between a fixed state and a
-- fixed system.
--
-- WHAT STAYS. The two restrictive pharmacy policies from 1366 - merchants_no_pharmacy_to_anon and
-- merchants_no_pharmacy_to_customers - are untouched. They narrow reads for pharmacy merchants, they
-- are not the leak, and removing them while removing the leak would take a guard out with it.
--
-- WHY THE CLIENT KEEPS WORKING. No Dart file in lib/ selects public.merchants: there is no
-- .from('merchants') anywhere, the merchant data source binds _tableName = 'merchants_public'
-- (lib/data/datasources/remote/supabase_merchant_data_source.dart:26) and its six queries use it, and the
-- admin order payload's merchants map is nested JSON built by a query whose own comment says the
-- merchants table is not directly selectable. The anon storefront reads through nearby_merchants, which
-- is SECURITY DEFINER, STABLE and reads merchants_public, so it does not depend on the client's grant.
--
-- THE THREE REVOKES. _order_chat_counterpart(uuid) is executable by PUBLIC today and returns the other
-- party's user id for a room; its only callers are four SECURITY DEFINER functions, so the EXECUTE check
-- falls on the owner and a client revoke breaks nothing. _member_region_id(uuid) is executable by
-- authenticated and returns any member's region; every caller in the tree is under
-- supabase/migrations_archive/, which is not applied. financial_permissions keeps INSERT and DELETE for
-- authenticated from the baseline - only anon's were revoked in 448 - and today the only thing stopping a
-- client write is the absence of a write policy. A grant that is inert only until somebody adds a
-- permissive policy is not a fixed system either, so it goes.

REVOKE SELECT ON TABLE public.merchants FROM anon;
REVOKE SELECT ON TABLE public.merchants FROM authenticated;

DROP POLICY IF EXISTS "Merchants readable by signed-in users" ON public.merchants;

REVOKE EXECUTE ON FUNCTION public._order_chat_counterpart(uuid) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public._order_chat_counterpart(uuid) FROM authenticated;

REVOKE EXECUTE ON FUNCTION public._member_region_id(uuid) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public._member_region_id(uuid) FROM authenticated;

REVOKE INSERT, UPDATE, DELETE ON TABLE public.financial_permissions FROM authenticated;
