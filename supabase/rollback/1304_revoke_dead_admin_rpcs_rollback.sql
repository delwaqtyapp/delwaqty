-- Rollback for 1304: give `authenticated` EXECUTE back on both functions.
--
-- This reopens the loose path on purpose - `admin_apply_role_template` under a
-- guard that counts the default matrix, and the wrapper over
-- `_admin_exec_create` - because a rollback restores the pre-state. Re-applying
-- 1304 is the way back.
--
-- Pre-state (baseline 23830-23832 and 534:266-267): EXECUTE to authenticated,
-- postgres and service_role, with PUBLIC and anon revoked.

BEGIN;

GRANT EXECUTE ON FUNCTION public.admin_apply_role_template(uuid, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.create_admin_account(uuid, uuid, uuid, text) TO authenticated;

DO $post$
DECLARE
  v_missing text[] := '{}';
BEGIN
  IF NOT has_function_privilege('authenticated', 'public.admin_apply_role_template(uuid,text,text)', 'EXECUTE') THEN
    v_missing := v_missing || 'authenticated did not get admin_apply_role_template back';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.create_admin_account(uuid,uuid,uuid,text)', 'EXECUTE') THEN
    v_missing := v_missing || 'authenticated did not get create_admin_account back';
  END IF;
  IF array_length(v_missing, 1) IS NOT NULL THEN
    RAISE EXCEPTION '1304 rollback postcheck: %', array_to_string(v_missing, '; ');
  END IF;
END
$post$;

COMMIT;
