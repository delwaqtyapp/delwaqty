-- Rollback for 966: put UPDATE back on the view for authenticated.
--
-- READ THIS BEFORE RUNNING IT. After it commits, any authenticated driver can move
-- their own assigned rides through public.deliveries again - accepted -> arrived ->
-- picked_up and cancel - without the handoff code start_trip requires and without the
-- cancellation settlement. That is the pre-966 state, deliberately, and it is a hole.
--
-- The grant restores exactly what 966 removed and nothing else. The pre-966 ACL was
-- measured, not assumed:
--   postgres=arwdDxtm/postgres | service_role=arwdDxtm/postgres |
--   authenticated=rw/postgres | backup=r/postgres
-- so authenticated had SELECT and UPDATE, and only UPDATE is being handed back.
--
-- Idempotent. No top-level BEGIN/COMMIT.

SET LOCAL lock_timeout = '10s';

DO $do$
BEGIN
  IF to_regclass('public.deliveries') IS NULL THEN
    RAISE NOTICE '966 rollback: public.deliveries absent here, nothing to restore';
    RETURN;
  END IF;

  GRANT UPDATE ON public.deliveries TO authenticated;

  IF NOT has_table_privilege('authenticated', 'public.deliveries', 'UPDATE') THEN
    RAISE EXCEPTION '966 rollback: the grant did not take';
  END IF;

  RAISE NOTICE '966 rollback: authenticated UPDATE restored on public.deliveries';
  RAISE WARNING '966 rollback: a driver can bypass the pickup handoff code again. This is the pre-966 state, deliberately.';
END
$do$;
