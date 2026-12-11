-- 1364: every auth method defaults to OFF, so a method appears only when someone said so.
--
-- THE HOLE. public.auth_methods() (467:22) builds its answer from platform_settings.feature_flags
-- and falls back to a hardcoded pair when a key is missing:
--     'email'    ... , false)
--     'facebook' ... , false)
--     'google'   ... , true)
-- plus a UNION ALL fallback row '{"email":false,"facebook":false,"google":true}'.
-- Those are not display defaults. before_user_created reads the same function and gates sign-ups on
-- it, so a `true` fallback is a server-side ALLOW for a provider nobody configured, with only that
-- provider's own project configuration standing behind it.
--
-- IT IS LIVE ON PRODUCTION, NOT LATENT, and that is what moved this from a note to a file.
-- Read at 2026-12-11 10:05 EET: platform_settings.feature_flags for id='default' carries
-- auth_methods = {"email": true} and nothing else. So email is set explicitly, facebook falls
-- through to false, and **google falls through to the hardcoded true** - the effective answer on
-- production today is {"email": true, "google": true, "facebook": false}. Google sign-up is allowed
-- by the hook and is stopped only if the Google provider happens to be disabled in the project's
-- auth settings. On staging the two happened to agree; a project where they agree is exactly the
-- case where nobody notices the default is wrong.
--
-- THE PAIR IS ALSO BACKWARDS FOR THIS PRODUCT. The owner wants email with a confirmation link,
-- phone required, and no WhatsApp verification, and did not ask for Google sign-up. The defaults
-- allow the method nobody asked for and deny the one that was asked for - which is why "the flag is
-- absent" must mean "off" for every method, not "on for Google".
--
-- AND THIS IS A CLOSED-FAMILY TRIAL. Only invited people are meant to get in. A permissive default
-- on the door is the wrong shape for that regardless of what any provider's configuration says
-- today: the default is the thing that decides when a configuration changes.
--
-- WHAT THIS FILE DOES NOT DO. It does not set any method to true, and it does not change
-- production's feature_flags. Turning email on is a deliberate act by someone who means it, and it
-- is one key in one row, not a migration. It also does not touch the grants: auth_methods() is
-- CREATE OR REPLACE'd, so its owner, SECURITY DEFINER flag and EXECUTE grants (anon, authenticated,
-- service_role, supabase_auth_admin at 467:36-37) are preserved, and the postcheck asserts the
-- auth_admin grant is still there because that is the one the hook depends on.
--
-- WHERE THE DEFAULTS ARE WRITTEN DOWN FOR A READER OF THE REGISTER PAGE. lib/features/_shared/auth/
-- auth_flags.dart, whose header now states that every method defaults false on the server and that a
-- client must never treat a missing flag as enabled. The register page reads its switches from there.
--
-- ROLLBACK: supabase/rollback/1364_auth_methods_default_to_false_rollback.sql
-- No top-level BEGIN/COMMIT here; the applier wraps the batch.
CREATE OR REPLACE FUNCTION public.auth_methods()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $$
  SELECT jsonb_build_object(
    'email', COALESCE(CASE WHEN feature_flags #>> '{auth_methods,email}' IN ('true','false') THEN (feature_flags #>> '{auth_methods,email}')::boolean END, false),
    'facebook', COALESCE(CASE WHEN feature_flags #>> '{auth_methods,facebook}' IN ('true','false') THEN (feature_flags #>> '{auth_methods,facebook}')::boolean END, false),
    'google', COALESCE(CASE WHEN feature_flags #>> '{auth_methods,google}' IN ('true','false') THEN (feature_flags #>> '{auth_methods,google}')::boolean END, false))
    FROM public.platform_settings WHERE id = 'default'
  UNION ALL SELECT '{"email":false,"facebook":false,"google":false}'::jsonb
  LIMIT 1;
$$;

DO $check1364$
DECLARE
  v_def text;
  v_res jsonb;
BEGIN
  v_def := pg_get_functiondef('public.auth_methods()'::regprocedure);

  -- No fallback may be `true`, in the per-key defaults or in the fallback row.
  IF position(', true)' in v_def) > 0 THEN
    RAISE EXCEPTION '1364 postcheck: auth_methods still carries a true fallback';
  END IF;
  IF position('"google":true' in v_def) > 0 THEN
    RAISE EXCEPTION '1364 postcheck: the fallback row still allows google';
  END IF;
  IF position('"google":false' in v_def) = 0 THEN
    RAISE EXCEPTION '1364 postcheck: the fallback row does not deny google';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = 'public.auth_methods()'::regprocedure AND prosecdef) THEN
    RAISE EXCEPTION '1364 postcheck: auth_methods lost SECURITY DEFINER';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = 'public.auth_methods()'::regprocedure
                  AND 'search_path=public, pg_temp' = ANY (proconfig)) THEN
    RAISE EXCEPTION '1364 postcheck: auth_methods lost its pinned search_path';
  END IF;
  -- The hook runs as supabase_auth_admin; a replace that dropped that grant would deny every
  -- sign-up rather than allow one.
  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p, aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) a
     WHERE p.oid = 'public.auth_methods()'::regprocedure
       AND a.grantee = (SELECT oid FROM pg_roles WHERE rolname = 'supabase_auth_admin')
       AND a.privilege_type = 'EXECUTE') THEN
    RAISE EXCEPTION '1364 postcheck: supabase_auth_admin can no longer execute auth_methods, so the sign-up hook would deny everyone';
  END IF;

  -- The answer itself, on whatever the row holds now: every key present, and every key a boolean.
  v_res := public.auth_methods();
  IF jsonb_typeof(v_res -> 'email') <> 'boolean'
     OR jsonb_typeof(v_res -> 'facebook') <> 'boolean'
     OR jsonb_typeof(v_res -> 'google') <> 'boolean' THEN
    RAISE EXCEPTION '1364 postcheck: auth_methods did not return three booleans: %', v_res::text;
  END IF;

  RAISE NOTICE '1364: every auth method defaults to off; current answer %', v_res::text;
END $check1364$;
