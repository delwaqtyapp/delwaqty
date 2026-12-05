-- 831_acl_tightening_rollback.sql
-- Restores the exact grants 831 removed. Re-runnable.
SET lock_timeout = '5s';

GRANT EXECUTE ON FUNCTION public._storage_doc_admin_scope(uuid, text) TO PUBLIC;
GRANT EXECUTE ON FUNCTION public.is_admin(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_supervisor_of(uuid, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public._is_global_admin_uid(uuid) TO authenticated;
