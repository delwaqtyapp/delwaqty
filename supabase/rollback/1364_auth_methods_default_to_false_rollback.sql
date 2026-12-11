-- Rollback for 1364. Restores 467's auth_methods() verbatim - google defaulting to true, and the
-- fallback row allowing google - and asserts the restore landed.
--
-- Rolling back re-opens the hole deliberately: it is what 1364 closed, and a rollback that closed it
-- in a different way would be a second change wearing the first one's name.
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
BEGIN
  v_def := pg_get_functiondef('public.auth_methods()'::regprocedure);
  IF position('"google":true' in v_def) = 0 THEN
    RAISE EXCEPTION '1364 rollback postcheck: the fallback row does not allow google again';
  END IF;
  IF position(', true)' in v_def) = 0 THEN
    RAISE EXCEPTION '1364 rollback postcheck: the per-key google fallback is not true again';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p, aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) a
     WHERE p.oid = 'public.auth_methods()'::regprocedure
       AND a.grantee = (SELECT oid FROM pg_roles WHERE rolname = 'supabase_auth_admin')
       AND a.privilege_type = 'EXECUTE') THEN
    RAISE EXCEPTION '1364 rollback postcheck: supabase_auth_admin can no longer execute auth_methods';
  END IF;
  RAISE NOTICE '1364 rollback: auth_methods restored to 467''s version';
END $rollback1364$;
