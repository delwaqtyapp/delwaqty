-- 551 pgTAP: email lookup is service_role-only (email-harvest channel).
-- STAGING ONLY. Rolls everything back. Asserts ACLs only; bodies untouched.
--
-- Re-pinned 2026-12-06: this file asserted that authenticated KEEPS EXECUTE on
-- lookup_email_by_phone - "app login flow". That was the hole, not the contract:
-- 551 revoked anon and PUBLIC and left any signed-in account able to turn a
-- guessed phone or username into an account email. 609_platform_review_residuals
-- (item 6) revoked authenticated as well and left service_role only, because the
-- app logs in through the auth-login-identifier edge function, which runs as the
-- service role. The assertions below are that end state: the denial is the
-- contract, and the one grant that remains is the one the login path needs.
-- Measured on production 2026-12-06: anon false, authenticated false,
-- service_role true, for both functions.
BEGIN;
DO $$ BEGIN
  ASSERT NOT has_function_privilege('anon', 'public.lookup_email_by_phone(text)', 'EXECUTE'),
    '551: anon must not execute lookup_email_by_phone';
  ASSERT NOT has_function_privilege('anon', 'public.lookup_email_by_username(text)', 'EXECUTE'),
    '551: anon must not execute lookup_email_by_username';
  ASSERT NOT has_function_privilege('public', 'public.lookup_email_by_phone(text)', 'EXECUTE'),
    '551: PUBLIC must not execute lookup_email_by_phone';
  ASSERT NOT has_function_privilege('public', 'public.lookup_email_by_username(text)', 'EXECUTE'),
    '551: PUBLIC must not execute lookup_email_by_username';
  ASSERT NOT has_function_privilege('authenticated', 'public.lookup_email_by_phone(text)', 'EXECUTE'),
    '551: authenticated must not execute lookup_email_by_phone (609 revoked it)';
  ASSERT NOT has_function_privilege('authenticated', 'public.lookup_email_by_username(text)', 'EXECUTE'),
    '551: authenticated must not execute lookup_email_by_username (609 revoked it)';
  ASSERT has_function_privilege('service_role', 'public.lookup_email_by_phone(text)', 'EXECUTE'),
    '551: service_role keeps lookup_email_by_phone (the login edge function)';
  ASSERT has_function_privilege('service_role', 'public.lookup_email_by_username(text)', 'EXECUTE'),
    '551: service_role keeps lookup_email_by_username (the login edge function)';
END $$;
SELECT 'PASS551: email lookup is service_role-only' result;
ROLLBACK;
