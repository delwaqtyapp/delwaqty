-- 880_acl_tightening_rollback.sql
-- Restores the exact grants 880 removed. Re-runnable.
SET lock_timeout = '5s';

GRANT EXECUTE ON FUNCTION public._storage_doc_admin_scope(uuid, text) TO PUBLIC;
GRANT EXECUTE ON FUNCTION public.is_admin(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_supervisor_of(uuid, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public._is_global_admin_uid(uuid) TO authenticated;

-- Postcheck: the four grants are back, and the two 880 never touched are still
-- where they were. A successful run and a half-applied run look identical from
-- outside, so the file asserts its own end state instead of leaving it to the
-- operator's eye.
DO $$
BEGIN
  IF NOT has_function_privilege('authenticated', 'public.is_admin(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'ROLLBACK FAILED: authenticated did not get is_admin(uuid) back';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.is_supervisor_of(uuid, uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'ROLLBACK FAILED: authenticated did not get is_supervisor_of back';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public._is_global_admin_uid(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'ROLLBACK FAILED: authenticated did not get _is_global_admin_uid back';
  END IF;
  IF NOT has_function_privilege('anon', 'public._storage_doc_admin_scope(uuid, text)', 'EXECUTE') THEN
    RAISE EXCEPTION 'ROLLBACK FAILED: anon did not get _storage_doc_admin_scope back through PUBLIC';
  END IF;
  IF NOT has_function_privilege('service_role', 'public.is_admin(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'ROLLBACK FAILED: service_role lost is_admin(uuid)';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public._is_country_admin_uid(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'ROLLBACK FAILED: authenticated lost _is_country_admin_uid, which 880 does not touch';
  END IF;
END $$;
