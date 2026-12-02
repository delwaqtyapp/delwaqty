-- 440 pgTAP: login identifier resolution is service-role only.
-- STAGING ONLY. Rolls everything back.
BEGIN;
DO $$ BEGIN
  ASSERT NOT has_function_privilege('anon', 'public.auth_login_resolve_email(text)', 'EXECUTE'),
    '440: anon must not execute auth_login_resolve_email';
  ASSERT NOT has_function_privilege('authenticated', 'public.auth_login_resolve_email(text)', 'EXECUTE'),
    '440: authenticated must not execute auth_login_resolve_email';
  ASSERT has_function_privilege('service_role', 'public.auth_login_resolve_email(text)', 'EXECUTE'),
    '440: service_role keeps auth_login_resolve_email (edge function only)';
END $$;
SELECT 'PASS440: login resolution is service-role only' result;
ROLLBACK;
