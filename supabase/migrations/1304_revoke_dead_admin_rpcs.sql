-- 1304: `admin_apply_role_template` and `create_admin_account` stop being
-- reachable from `authenticated`.
--
-- WHY. Both are SECURITY DEFINER functions granted to `authenticated` and both
-- write something only a definer path should reach:
--
--   * `admin_apply_role_template(uuid, text, text)` guards on
--     `_is_owner_uid(auth.uid()) OR has_permission('ADMIN_ROLE_ASSIGN', NULL)`.
--     `has_permission` counts the default matrix (651:127), and ADMIN_ROLE_ASSIGN
--     is in the default list every active admin gets (651:34) - while
--     `_admin_exec_role` deliberately requires an explicit grant row for the
--     same permission name ("the explicit grant is the only source; the default
--     matrix does not count", 658:143). So any active admin with one region
--     assignment could rewrite any user's `users.role_key`, including their own,
--     with no supervisor check and no row scope. Two functions, one permission
--     name, two authorities; this removes the one nobody calls.
--   * `create_admin_account(uuid, uuid, uuid, text)` is a one-line wrapper over
--     `_admin_exec_create`, which 658:251-252 already revoked from
--     `authenticated`. The wrapper left the same door open one level up.
--
-- CALL SITES, checked across `lib/`, `pos/` and `web/` at 30817523: neither
-- function is called anywhere in the app. The only mentions outside
-- `supabase/` are `SESSION_STATUS.md:858` (which records
-- `admin_apply_role_template` as a kept RPC) and
-- `docs/security/advisors-2026-11-26-security.json`. That is the whole argument
-- for a revoke rather than a guard fix: there is no screen to move, and dead
-- surface that writes `users.role_key` should not be reachable at all.
--
-- WHAT THIS CHANGES. The owner's own client loses both calls as well, because
-- the owner's session is `authenticated` like any other. Nothing in the tree
-- calls them, so nothing breaks today; if an admin screen ever needs to apply a
-- role template, that is a new RPC with the explicit-grant check
-- `_admin_exec_role` uses, not a re-grant of this one.
--
-- Grants are the control here, not policies: these are functions, so there is
-- no row to scope. `postgres` and `service_role` keep EXECUTE.
--
-- THE GUARDS STAY. Both bodies keep the check that was in front of them before
-- this file, and the test exercises each one by restoring EXECUTE inside its own
-- transaction. The grant is the door; the guard is what a re-grant would find
-- behind it, and a guard that no test can reach is not a control.
--
-- Rollback: supabase/rollback/1304_revoke_dead_admin_rpcs_rollback.sql
-- Security reviewer GO is required before this is applied to prod.

DO $gate$
DECLARE
  v_missing text[] := '{}';
BEGIN
  IF to_regprocedure('public.admin_apply_role_template(uuid,text,text)') IS NULL THEN
    v_missing := v_missing || 'admin_apply_role_template(uuid,text,text) is missing';
  END IF;
  IF to_regprocedure('public.create_admin_account(uuid,uuid,uuid,text)') IS NULL THEN
    v_missing := v_missing || 'create_admin_account(uuid,uuid,uuid,text) is missing';
  END IF;
  IF array_length(v_missing, 1) IS NOT NULL THEN
    RAISE EXCEPTION '1304 abort: %', array_to_string(v_missing, '; ');
  END IF;
END
$gate$;

REVOKE ALL ON FUNCTION public.admin_apply_role_template(uuid, text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.admin_apply_role_template(uuid, text, text) TO service_role;

REVOKE ALL ON FUNCTION public.create_admin_account(uuid, uuid, uuid, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.create_admin_account(uuid, uuid, uuid, text) TO service_role;

DO $post$
DECLARE
  v_still text[] := '{}';
BEGIN
  IF has_function_privilege('authenticated', 'public.admin_apply_role_template(uuid,text,text)', 'EXECUTE') THEN
    v_still := v_still || 'authenticated can still execute admin_apply_role_template';
  END IF;
  IF has_function_privilege('anon', 'public.admin_apply_role_template(uuid,text,text)', 'EXECUTE') THEN
    v_still := v_still || 'anon can still execute admin_apply_role_template';
  END IF;
  IF has_function_privilege('authenticated', 'public.create_admin_account(uuid,uuid,uuid,text)', 'EXECUTE') THEN
    v_still := v_still || 'authenticated can still execute create_admin_account';
  END IF;
  IF has_function_privilege('anon', 'public.create_admin_account(uuid,uuid,uuid,text)', 'EXECUTE') THEN
    v_still := v_still || 'anon can still execute create_admin_account';
  END IF;
  IF NOT has_function_privilege('service_role', 'public.admin_apply_role_template(uuid,text,text)', 'EXECUTE') THEN
    v_still := v_still || 'service_role lost admin_apply_role_template';
  END IF;
  IF NOT has_function_privilege('service_role', 'public.create_admin_account(uuid,uuid,uuid,text)', 'EXECUTE') THEN
    v_still := v_still || 'service_role lost create_admin_account';
  END IF;
  IF array_length(v_still, 1) IS NOT NULL THEN
    RAISE EXCEPTION '1304 postcheck: %', array_to_string(v_still, '; ');
  END IF;
END
$post$;

