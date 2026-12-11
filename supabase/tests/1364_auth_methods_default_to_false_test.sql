-- 1364: every auth method defaults to off, AND the sign-up gate enforces it.
--
--   A  the body              -> no `, true)` fallback and no google:true fallback row
--   B  the flag absent       -> auth_methods() says every method false
--   C  one method set        -> that one true, the others still false
--   D  THE GATE, google      -> before_user_created_phone_guard REFUSES a google sign-up when
--                               auth_methods->google is false, and admits it when true
--   E  the closure           -> in the composed gate, the google branch comes before the
--                               delegation to _legacy_phone_signup_guard, so a google event can
--                               no longer reach that function's hardcoded allow-list
--   F  the grants            -> supabase_auth_admin can still execute both functions
--
-- D IS A MUTANT TEST AND THAT IS THE POINT. Before 1364 a google event was delegated to
-- _legacy_phone_signup_guard, which returns '{}' unconditionally for google, so D's refusal
-- assertion fails unless the explicit branch exists. Remove the google branch from the gate and D
-- goes red; that is the difference between a test that exercises the permission and one that passes
-- because the legacy path was never reached.
--
-- The row is updated inside the transaction and rolled back, so nothing outside this file changes.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;

DO $t$
DECLARE
  v_orig jsonb;
  v_res jsonb;
  v_def text;
  v_gate text;
  v_event jsonb := '{"user":{"app_metadata":{"provider":"google"},"email":"zz1364@example.invalid"}}'::jsonb;
BEGIN
  SELECT feature_flags INTO v_orig FROM public.platform_settings WHERE id = 'default';

  -- A: the fallbacks are all false.
  v_def := pg_get_functiondef('public.auth_methods()'::regprocedure);
  ASSERT position(', true)' in v_def) = 0,
    '1364 A: auth_methods still carries a true fallback';
  ASSERT position('"google":true' in v_def) = 0,
    '1364 A: the fallback row still allows google';

  -- B: with the key absent entirely, nothing is allowed.
  UPDATE public.platform_settings
     SET feature_flags = COALESCE(feature_flags, '{}'::jsonb) - 'auth_methods'
   WHERE id = 'default';
  v_res := public.auth_methods();
  ASSERT (v_res ->> 'email')::boolean IS FALSE
     AND (v_res ->> 'facebook')::boolean IS FALSE
     AND (v_res ->> 'google')::boolean IS FALSE,
    format('1364 B: with no auth_methods configured the answer is %s, and every method must be false', v_res::text);

  -- C: a method someone set explicitly is still on, and the unset ones stay off.
  UPDATE public.platform_settings
     SET feature_flags = jsonb_set(COALESCE(feature_flags, '{}'::jsonb), '{auth_methods}', '{"email": true}'::jsonb, true)
   WHERE id = 'default';
  v_res := public.auth_methods();
  ASSERT (v_res ->> 'email')::boolean IS TRUE,
    format('1364 C: an explicitly enabled method is off: %s', v_res::text);
  ASSERT (v_res ->> 'google')::boolean IS FALSE,
    format('1364 C: an unconfigured method is on: %s', v_res::text);

  -- D: the gate itself. Google is off, so a google sign-up must be refused - not admitted by the
  -- legacy allow-list it used to fall through to.
  v_res := public.before_user_created_phone_guard(v_event);
  ASSERT v_res ? 'error',
    format('1364 D: the gate admitted a google sign-up while auth_methods says google is off: %s', v_res::text);
  ASSERT (v_res -> 'error' ->> 'message') LIKE 'SIGNUP_PROVIDER_NOT_ALLOWED%',
    format('1364 D: the gate refused a google sign-up for the wrong reason: %s', v_res::text);

  -- ... and admitted when someone turns it on.
  UPDATE public.platform_settings
     SET feature_flags = jsonb_set(COALESCE(feature_flags, '{}'::jsonb), '{auth_methods}', '{"google": true}'::jsonb, true)
   WHERE id = 'default';
  v_res := public.before_user_created_phone_guard(v_event);
  ASSERT v_res = '{}'::jsonb,
    format('1364 D: the gate refused a google sign-up that auth_methods allows: %s', v_res::text);

  -- E: the closure, by position in the composed body.
  v_gate := pg_get_functiondef('public.before_user_created_phone_guard(jsonb)'::regprocedure);
  ASSERT position('v_provider = ''google''' in v_gate) > 0,
    '1364 E: the gate has no google branch';
  ASSERT position('v_provider = ''google''' in v_gate) < position('_legacy_phone_signup_guard(event)' in v_gate),
    '1364 E: the gate reaches the legacy allow-list before the google branch';

  -- F: the hook runs as supabase_auth_admin.
  ASSERT EXISTS (
    SELECT 1 FROM pg_proc p, aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) a
     WHERE p.oid = 'public.auth_methods()'::regprocedure
       AND a.grantee = (SELECT oid FROM pg_roles WHERE rolname = 'supabase_auth_admin')
       AND a.privilege_type = 'EXECUTE'),
    '1364 F: supabase_auth_admin lost EXECUTE on auth_methods';
  ASSERT EXISTS (
    SELECT 1 FROM pg_proc p, aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) a
     WHERE p.oid = 'public.before_user_created_phone_guard(jsonb)'::regprocedure
       AND a.grantee = (SELECT oid FROM pg_roles WHERE rolname = 'supabase_auth_admin')
       AND a.privilege_type = 'EXECUTE'),
    '1364 F: supabase_auth_admin lost EXECUTE on the gate';

  UPDATE public.platform_settings SET feature_flags = v_orig WHERE id = 'default';
END $t$;

ROLLBACK;
