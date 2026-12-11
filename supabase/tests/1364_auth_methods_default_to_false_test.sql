-- 1364: every auth method defaults to off.
--
--   A  the body              -> no `, true)` fallback and no google:true fallback row
--   B  the flag absent       -> every method false
--   C  one method set        -> that one true, the others still false
--   D  the hook's grant      -> supabase_auth_admin can still execute it
--
-- B is the case production is in today: feature_flags carries auth_methods = {"email": true} and
-- nothing else, so google was reaching the hardcoded true. C is the case that keeps the fix honest:
-- a method someone sets explicitly must still be on.
--
-- The row is updated inside the transaction and rolled back, so nothing outside this file changes.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;

DO $t$
DECLARE
  v_orig jsonb;
  v_res jsonb;
  v_def text;
BEGIN
  SELECT feature_flags INTO v_orig FROM public.platform_settings WHERE id = 'default';

  -- A: the fallbacks are all false.
  v_def := pg_get_functiondef('public.auth_methods()'::regprocedure);
  ASSERT position(', true)' in v_def) = 0,
    '1364 A: auth_methods still carries a true fallback';
  ASSERT position('"google":true' in v_def) = 0,
    '1364 A: the fallback row still allows google';
  ASSERT position('"google":false' in v_def) > 0,
    '1364 A: the fallback row does not deny google';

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

  -- D: the hook runs as supabase_auth_admin.
  ASSERT EXISTS (
    SELECT 1 FROM pg_proc p, aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) a
     WHERE p.oid = 'public.auth_methods()'::regprocedure
       AND a.grantee = (SELECT oid FROM pg_roles WHERE rolname = 'supabase_auth_admin')
       AND a.privilege_type = 'EXECUTE'),
    '1364 D: supabase_auth_admin lost EXECUTE on auth_methods, so every sign-up would be denied';

  UPDATE public.platform_settings SET feature_flags = v_orig WHERE id = 'default';
END $t$;

ROLLBACK;
