-- 551 pgTAP: email lookup closed to anon (email-harvest channel).
-- STAGING ONLY. Rolls everything back. Asserts ACLs only; bodies untouched.
BEGIN;
DO $$ BEGIN
  ASSERT NOT has_function_privilege('anon', 'public.lookup_email_by_phone(text)', 'EXECUTE'),
    '551: anon must not execute lookup_email_by_phone';
  ASSERT NOT has_function_privilege('anon', 'public.lookup_email_by_username(text)', 'EXECUTE'),
    '551: anon must not execute lookup_email_by_username';
  ASSERT NOT has_function_privilege('public', 'public.lookup_email_by_phone(text)', 'EXECUTE'),
    '551: PUBLIC must not execute lookup_email_by_phone';
  ASSERT has_function_privilege('authenticated', 'public.lookup_email_by_phone(text)', 'EXECUTE'),
    '551: authenticated keeps lookup_email_by_phone (app login flow)';
  ASSERT has_function_privilege('service_role', 'public.lookup_email_by_username(text)', 'EXECUTE'),
    '551: service_role keeps lookup_email_by_username';
END $$;
SELECT 'PASS551: email lookup revoked from anon/PUBLIC' result;
ROLLBACK;
