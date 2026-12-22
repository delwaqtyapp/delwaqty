-- Test for 958. Written to run after the migration, as postgres.
--
--   A  the static ACL: authenticated has no UPDATE, keeps SELECT; service_role keeps
--      UPDATE. Both halves, because a revoke that takes the read path with it is a
--      different bug wearing a fix's clothes.
--   B  the behaviour, not the catalogue: as the authenticated role, an UPDATE on the
--      view is refused; as service_role, the same statement is allowed. The
--      privilege check is the thing being proved, so it is exercised rather than
--      inferred from relacl.
--   C  the trigger is still attached - this file only revokes a privilege, and a
--      test that passes because the trigger vanished would be measuring nothing.
--
-- Note on B: the statement is `... WHERE false`, so no row is touched and no
-- INSTEAD OF trigger fires. What is being proved is the privilege check itself,
-- which PostgreSQL performs on the relation regardless of how many rows match.
--
-- Written, not yet run: there is no pgTAP database in this environment.

-- A: static ACL --------------------------------------------------------------
DO $a$
DECLARE
  v_bad text[] := '{}';
BEGIN
  IF to_regclass('public.deliveries') IS NULL THEN
    RAISE NOTICE 'A: public.deliveries absent here, skipped';
    RETURN;
  END IF;
  IF has_table_privilege('authenticated', 'public.deliveries', 'UPDATE') THEN
    v_bad := v_bad || 'authenticated still has UPDATE';
  END IF;
  IF NOT has_table_privilege('authenticated', 'public.deliveries', 'SELECT') THEN
    v_bad := v_bad || 'authenticated lost SELECT';
  END IF;
  IF NOT has_table_privilege('service_role', 'public.deliveries', 'UPDATE') THEN
    v_bad := v_bad || 'service_role lost UPDATE';
  END IF;
  IF array_length(v_bad, 1) IS NOT NULL THEN
    RAISE EXCEPTION 'A: % ACL defect(s): %', array_length(v_bad, 1), array_to_string(v_bad, ' | ');
  END IF;
  RAISE NOTICE 'A: authenticated UPDATE gone, SELECT kept, service_role UPDATE kept';
END
$a$;

-- B: the behaviour, as the role itself ---------------------------------------
DO $b$
DECLARE
  v_refused boolean := false;
BEGIN
  IF to_regclass('public.deliveries') IS NULL THEN
    RAISE NOTICE 'B: public.deliveries absent here, skipped';
    RETURN;
  END IF;

  BEGIN
    SET LOCAL ROLE authenticated;
    UPDATE public.deliveries SET status = status WHERE false;
    RESET ROLE;
  EXCEPTION WHEN insufficient_privilege THEN
    v_refused := true;
    RESET ROLE;
  END;

  IF NOT v_refused THEN
    RAISE EXCEPTION 'B: authenticated was NOT refused an UPDATE on public.deliveries - the hole is open';
  END IF;

  BEGIN
    SET LOCAL ROLE service_role;
    UPDATE public.deliveries SET status = status WHERE false;
    RESET ROLE;
  EXCEPTION WHEN insufficient_privilege THEN
    RESET ROLE;
    RAISE EXCEPTION 'B: service_role was refused too - the revoke was too wide';
  END;

  RAISE NOTICE 'B: authenticated refused, service_role allowed';
END
$b$;

-- C: the trigger is still there ----------------------------------------------
DO $c$
BEGIN
  IF to_regclass('public.deliveries') IS NULL THEN
    RAISE NOTICE 'C: public.deliveries absent here, skipped';
    RETURN;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgrelid = 'public.deliveries'::regclass
                    AND tgname = 'deliveries_view_update'
                    AND NOT tgisinternal) THEN
    RAISE EXCEPTION 'C: deliveries_view_update is not attached - 958 only revokes a privilege';
  END IF;
  RAISE NOTICE 'C: deliveries_view_update still attached';
END
$c$;
