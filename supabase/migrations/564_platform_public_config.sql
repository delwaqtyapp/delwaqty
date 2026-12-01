-- 564: platform_settings base table readable by admins only; the two values
-- non-admin clients need move to a narrow view.
--
-- Pre-image (baseline): policy "Settings readable by signed-in users"
-- FOR SELECT TO authenticated USING (true): every signed-in user could read
-- the whole row, including whatsapp_otp_number, settlement thresholds,
-- feature_flags, delay-apology amounts and rewards config.
--
-- Client read audit (lib/): non-admin reads of the base table were exactly
--   * require_provider_documents (signup: auth_repository_impl, auth_provider)
--   * discovery_radius_km (customer home: discovery_distance)
-- Both move to platform_public_config in the same bundle. Admin screens
-- (admin_repository.getSettings/updateSettings, chat permissions, sanctions
-- days) keep reading the base table as admins. Server code reads the table
-- inside SECURITY DEFINER functions; A0 refuses to run if a caller-run
-- function, view or policy references it. app_public_config is an owner-run
-- view and is unaffected.
-- Roll-out note: an OLD app build still reading the base table gets an empty
-- result and falls back to its built-in defaults (docs not required, 15 km).
-- Admin write policies are untouched.

DO $$
DECLARE v_bad text;
BEGIN
  IF EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='platform_settings'
              AND policyname='Settings readable by signed-in users' AND cmd='SELECT'
              AND roles='{authenticated}' AND qual='true') THEN
    NULL; -- pre-image
  ELSIF EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='platform_settings'
              AND policyname='platform_settings_select_admin') THEN
    NULL; -- already applied
  ELSE
    RAISE EXCEPTION '564 A0: platform_settings read policy drifted from the pinned pre-image';
  END IF;
  IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid='public.platform_settings'::regclass) THEN
    RAISE EXCEPTION '564 A0: RLS is off on platform_settings';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema='public' AND table_name='platform_settings'
                    AND column_name='discovery_radius_km')
     OR NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema='public' AND table_name='platform_settings'
                    AND column_name='require_provider_documents') THEN
    RAISE EXCEPTION '564 A0: expected platform_settings columns are missing';
  END IF;
  IF to_regprocedure('public.is_admin()') IS NULL THEN
    RAISE EXCEPTION '564 A0: is_admin() missing';
  END IF;
  -- caller-run readers (would break once the table is admin-only)
  SELECT string_agg(p.oid::regprocedure::text, ', ') INTO v_bad
    FROM pg_proc p
   WHERE p.pronamespace = 'public'::regnamespace AND NOT p.prosecdef
     AND p.prolang IN (SELECT oid FROM pg_language WHERE lanname IN ('plpgsql','sql'))
     AND p.prosrc ~* 'platform_settings';
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '564 A0: caller-run functions reference platform_settings: %', v_bad;
  END IF;
  IF EXISTS (SELECT 1 FROM pg_policy p JOIN pg_class c ON c.oid = p.polrelid
              WHERE c.relname <> 'platform_settings'
                AND (coalesce(pg_get_expr(p.polqual, p.polrelid),'') ~* 'platform_settings'
                  OR coalesce(pg_get_expr(p.polwithcheck, p.polrelid),'') ~* 'platform_settings')) THEN
    RAISE EXCEPTION '564 A0: a policy on another table references platform_settings';
  END IF;
  SELECT string_agg(v.relname, ', ') INTO v_bad
    FROM pg_class v JOIN pg_namespace n ON n.oid = v.relnamespace
   WHERE n.nspname = 'public' AND v.relkind IN ('v','m')
     AND v.relname <> 'app_public_config'
     AND pg_get_viewdef(v.oid) ~* 'platform_settings'
     AND (v.relkind = 'm' OR coalesce(v.reloptions::text,'') LIKE '%security_invoker%');
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '564 A0: invoker views reference platform_settings: %', v_bad;
  END IF;
  -- the existing owner-run view must stay owner-run
  IF to_regclass('public.app_public_config') IS NOT NULL
     AND coalesce((SELECT reloptions::text FROM pg_class WHERE oid='public.app_public_config'::regclass),'') LIKE '%security_invoker%' THEN
    RAISE EXCEPTION '564 A0: app_public_config is security_invoker; it would break';
  END IF;
END $$;

CREATE OR REPLACE VIEW public.platform_public_config
WITH (security_barrier = true) AS
SELECT id, require_provider_documents, discovery_radius_km
  FROM public.platform_settings
 WHERE id = 'default';
COMMENT ON VIEW public.platform_public_config IS
  '564: the only platform_settings values non-admin clients read '
  '(signup document rule, discovery radius). Owner-run, row id=default.';
REVOKE ALL ON public.platform_public_config FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.platform_public_config TO anon, authenticated;

DROP POLICY IF EXISTS "Settings readable by signed-in users" ON public.platform_settings;
DROP POLICY IF EXISTS platform_settings_select_admin ON public.platform_settings;
CREATE POLICY platform_settings_select_admin ON public.platform_settings
  FOR SELECT TO authenticated USING (public.is_admin());

DO $$
BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='platform_settings'
                      AND cmd IN ('SELECT','ALL') AND (qual = 'true' OR 'anon' = ANY(roles) OR 'public' = ANY(roles))),
    '564: an open read policy remains on platform_settings';
  ASSERT (SELECT array_agg(attname::text ORDER BY attnum) FROM pg_attribute
           WHERE attrelid='public.platform_public_config'::regclass AND attnum > 0 AND NOT attisdropped)
         = ARRAY['id','require_provider_documents','discovery_radius_km'],
    '564: platform_public_config column set changed';
END $$;
