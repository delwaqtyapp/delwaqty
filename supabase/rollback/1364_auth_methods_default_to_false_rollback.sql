-- Rollback for 1364. Restores BOTH objects this file changed, and says what it does not touch.
--
-- 1. auth_methods() goes back to 467's version verbatim: google defaulting to true, and the
--    UNION ALL fallback row allowing google. Rolling back re-opens that hole deliberately - it is
--    what 1364 closed, and a rollback that closed it differently would be a second change wearing
--    the first one's name.
-- 2. the gate loses the explicit google branch this file added, so a google sign-up is delegated to
--    the legacy guard again exactly as before.
-- 3. _legacy_phone_signup_guard is NOT touched, in either direction: 1364 never changed it, and its
--    hardcoded `if v_provider in ('google')` is what the forward file made unreachable rather than
--    removing. Restoring it would be restoring something that was never changed.
-- 4. 467's test is NOT reverted either, and that is deliberate. Its 1a/1b/2c were replaced because
--    they asserted the permissive default was correct; a rollback that put them back would restore a
--    test asserting the defect, and the next green suite would mean nothing. The client defaults
--    (AuthMethods, the register page's closed-signup card) are code, not schema: they revert with the
--    release that carries them, not with this file.
--
-- No top-level BEGIN/COMMIT: the applier wraps the batch.
CREATE OR REPLACE FUNCTION public.auth_methods()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $$
  SELECT jsonb_build_object(
    'email', COALESCE(CASE WHEN feature_flags #>> '{auth_methods,email}' IN ('true','false') THEN (feature_flags #>> '{auth_methods,email}')::boolean END, false),
    'facebook', COALESCE(CASE WHEN feature_flags #>> '{auth_methods,facebook}' IN ('true','false') THEN (feature_flags #>> '{auth_methods,facebook}')::boolean END, false),
    'google', COALESCE(CASE WHEN feature_flags #>> '{auth_methods,google}' IN ('true','false') THEN (feature_flags #>> '{auth_methods,google}')::boolean END, true))
    FROM public.platform_settings WHERE id = 'default'
  UNION ALL SELECT '{"email":false,"facebook":false,"google":true}'::jsonb
  LIMIT 1;
$$;

DO $rollback1364$
DECLARE
  v_def text;
  v_gate text;
  v_gate_oid oid := 'public.before_user_created_phone_guard(jsonb)'::regprocedure;
  c_google constant text :=
    '  IF v_provider = ''google'' THEN' || chr(10) ||
    '    IF (v_methods ->> ''google'')::boolean THEN' || chr(10) ||
    '      RETURN ''{}''::jsonb;' || chr(10) ||
    '    END IF;' || chr(10) ||
    '    RETURN jsonb_build_object(''error'', jsonb_build_object(' || chr(10) ||
    '      ''message'', ''SIGNUP_PROVIDER_NOT_ALLOWED: this sign-in method is not available.'', ''http_code'', 400));' || chr(10) ||
    '  END IF;' || chr(10) || chr(10);
BEGIN
  v_def := pg_get_functiondef('public.auth_methods()'::regprocedure);
  IF position('"google":true' in v_def) = 0 THEN
    RAISE EXCEPTION '1364 rollback postcheck: the fallback row does not allow google again';
  END IF;
  IF position(', true)' in v_def) = 0 THEN
    RAISE EXCEPTION '1364 rollback postcheck: the per-key google fallback is not true again';
  END IF;

  v_gate := pg_get_functiondef(v_gate_oid);
  IF position(c_google in v_gate) = 0 THEN
    RAISE EXCEPTION '1364 rollback: the gate does not carry the google branch this file added; nothing has been changed by this attempt';
  END IF;
  EXECUTE replace(v_gate, c_google, '');
  v_gate := pg_get_functiondef(v_gate_oid);
  IF position('(v_methods ->> ''google'')::boolean' in v_gate) > 0 THEN
    RAISE EXCEPTION '1364 rollback postcheck: the gate still refuses a google sign-up on auth_methods';
  END IF;
  IF position('_legacy_phone_signup_guard(event)' in v_gate) = 0 THEN
    RAISE EXCEPTION '1364 rollback postcheck: the gate lost its legacy delegation';
  END IF;
  RAISE NOTICE '1364 rollback: auth_methods restored to 467''s version and the gate google branch removed';
END $rollback1364$;
