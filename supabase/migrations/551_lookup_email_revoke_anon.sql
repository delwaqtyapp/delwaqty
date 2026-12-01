-- 551: close the email-harvest channel. lookup_email_by_phone(text) and
-- lookup_email_by_username(text) hand an account email to whoever guesses an identifier.
-- The app no longer calls them (no reference in lib/; login goes through the
-- auth-login-identifier edge function with the service role, see its header).
-- ACL only: revoke EXECUTE from PUBLIC and anon, keep authenticated and service_role.
-- Function bodies are untouched.
-- Pre-image ACL (both): {postgres=X/postgres,authenticated=X/postgres,service_role=X/postgres,anon=X/postgres}
-- Pre-image md5: lookup_email_by_phone 094303d1b5065634726f6c062d555526,
--                lookup_email_by_username 9a0287c7eaec5d8b2350d022e0f35155

REVOKE EXECUTE ON FUNCTION public.lookup_email_by_phone(text) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.lookup_email_by_username(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.lookup_email_by_phone(text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.lookup_email_by_username(text) TO authenticated, service_role;

DO $guard$
DECLARE f text;
BEGIN
  FOREACH f IN ARRAY ARRAY['public.lookup_email_by_phone(text)', 'public.lookup_email_by_username(text)'] LOOP
    IF has_function_privilege('anon', f, 'EXECUTE') THEN
      RAISE EXCEPTION 'anon can still execute %', f;
    END IF;
    IF NOT has_function_privilege('authenticated', f, 'EXECUTE')
       OR NOT has_function_privilege('service_role', f, 'EXECUTE') THEN
      RAISE EXCEPTION 'authenticated/service_role lost EXECUTE on %', f;
    END IF;
    IF EXISTS (SELECT 1 FROM pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
                WHERE p.oid = f::regprocedure AND a.grantee = 0) THEN
      RAISE EXCEPTION 'PUBLIC still has EXECUTE on %', f;
    END IF;
  END LOOP;
END
$guard$;
