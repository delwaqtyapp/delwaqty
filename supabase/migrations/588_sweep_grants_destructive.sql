-- 588 (destructive half of the 587 sweep): apply ONLY after the combined build
-- (which reads service_reviews_public, see 587) is published and adopted, and on
-- the owner's word. Old builds read service_reviews / restaurant_settings directly.
-- Idempotent. No top-level BEGIN/COMMIT (applier wraps).
-- T2 (spatial_ref_sys) is NOT here: owner is supabase_admin, REVOKE by postgres is a
--    silent no-op (see 470 header).
-- T4 is a SUBSET on purpose: _merchant_is_active, is_merchant_owner, _owns_merchant_row
--    stay anon-executable (anon-visible policies on branches/offers/reviews call them;
--    the customer app has a guest mode, 449 granted them deliberately).
-- _provider_is_owner (provider_documents, service_bookings policies TO public; anon keeps SELECT
--    grants there) and _storage_doc_admin_scope (storage policies) stay anon-executable: revoking
--    would turn anon SELECTs on those tables into errors instead of empty results.
-- is_admin: only the supplied-identity is_admin(uuid) overload is revoked from anon. The zero-arg
--    public.is_admin() stays anon-executable (413 grants it on purpose; many public-role policies call it).

-- T1: SECURITY DEFINER search RPCs return whole merchants/products rows (bypass RLS and the
--     column guards). No client caller. Keep service_role.
DO $$
DECLARE r regprocedure;
BEGIN
  FOR r IN SELECT p.oid::regprocedure FROM pg_proc p
            WHERE p.pronamespace = 'public'::regnamespace
              AND p.proname IN ('search_merchants_ar', 'search_products_ar')
  LOOP
    EXECUTE format('REVOKE EXECUTE ON FUNCTION %s FROM PUBLIC, anon, authenticated', r);
  END LOOP;
END $$;

-- T3a: restaurant_settings read is for signed-in users only (two duplicate open policies today).
DROP POLICY IF EXISTS rs_view ON public.restaurant_settings;
DROP POLICY IF EXISTS restaurant_settings_select_public ON public.restaurant_settings;
DROP POLICY IF EXISTS restaurant_settings_select_authenticated ON public.restaurant_settings;
CREATE POLICY restaurant_settings_select_authenticated ON public.restaurant_settings
  AS PERMISSIVE FOR SELECT TO authenticated USING (true);
REVOKE SELECT ON public.restaurant_settings FROM anon;

-- T3b (destructive half): the open public SELECT on the base table goes away.
DROP POLICY IF EXISTS service_reviews_select_public ON public.service_reviews;
REVOKE SELECT ON public.service_reviews FROM anon;

-- T4 (subset): anon cannot call these. authenticated and service_role keep EXECUTE.
-- Views that call them (service_providers_with_effective_pricing) run as the view owner.
DO $$
DECLARE r regprocedure;
BEGIN
  FOR r IN SELECT p.oid::regprocedure FROM pg_proc p
            WHERE p.pronamespace = 'public'::regnamespace
              AND (p.proname IN ('_user_verified_badge', 'service_provider_effective_pricing')
                   OR (p.proname = 'is_admin' AND p.pronargs = 1))
  LOOP
    EXECUTE format('REVOKE EXECUTE ON FUNCTION %s FROM PUBLIC, anon', r);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated, service_role', r);
  END LOOP;
END $$;

-- guests have no orders; the old anon table grant is unused.
REVOKE SELECT ON public.order_items FROM anon;
