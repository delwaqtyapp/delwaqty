-- Rollback for 588 (restores the pre-588 grants/policies; 587 additive objects stay).
DO $$
DECLARE r regprocedure;
BEGIN
  FOR r IN SELECT p.oid::regprocedure FROM pg_proc p
            WHERE p.pronamespace = 'public'::regnamespace
              AND p.proname IN ('search_merchants_ar', 'search_products_ar')
  LOOP
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated', r);
  END LOOP;
  FOR r IN SELECT p.oid::regprocedure FROM pg_proc p
            WHERE p.pronamespace = 'public'::regnamespace
              AND p.proname IN ('_provider_is_owner', '_storage_doc_admin_scope', '_user_verified_badge',
                                'is_admin', 'service_provider_effective_pricing')
  LOOP
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO anon', r);
  END LOOP;
END $$;

DROP POLICY IF EXISTS restaurant_settings_select_authenticated ON public.restaurant_settings;
CREATE POLICY rs_view ON public.restaurant_settings AS PERMISSIVE FOR SELECT TO public USING (true);
CREATE POLICY restaurant_settings_select_public ON public.restaurant_settings AS PERMISSIVE FOR SELECT TO public USING (true);
GRANT SELECT ON public.restaurant_settings TO anon;

DROP POLICY IF EXISTS service_reviews_select_public ON public.service_reviews;
CREATE POLICY service_reviews_select_public ON public.service_reviews AS PERMISSIVE FOR SELECT TO public USING (true);
GRANT SELECT ON public.service_reviews TO anon;
GRANT SELECT ON public.order_items TO anon;
