-- Rollback of 1028_settlement_cannot_be_deleted.
--
-- Drops the triggers and the function, and gives back the DELETE and TRUNCATE grants the table actually
-- held before this file ran. Those were captured by 1028 in public.migration_grant_snapshots, and this
-- rollback restores exactly those rows. It refuses rather than guessing if the snapshot is missing:
-- reconstructing the grant state from the baseline can hand a principal a privilege it never had in
-- this database, and a rollback that adds privilege is a security regression that appears only when
-- somebody rolls back, which is exactly when nobody is looking.
--
-- Order matters: the triggers come off before the function, or the function would be dropped while a
-- trigger still points at it. PostgreSQL would refuse that drop, so the order is also what makes the
-- rollback able to run at all. The snapshot is checked first, so a refusal leaves the database exactly
-- as it was.

DO $rollback$
DECLARE
  v_row      record;
  v_count    integer := 0;
  v_visible  integer;
  v_restored text := '';
BEGIN
  IF to_regclass('public.platform_settlements') IS NULL THEN
    RAISE NOTICE '1028 rolled back: platform_settlements is absent, nothing to do';
    RETURN;
  END IF;

  -- Three different problems, three different messages. A missing table, a snapshot this role cannot
  -- see, and a snapshot that is present and readable but empty are not the same thing, and a message
  -- that conflates them sends somebody looking for a dropped table that is sitting right there.
  IF to_regclass('public.migration_grant_snapshots') IS NULL THEN
    RAISE EXCEPTION '1028 rollback refused, nothing changed: public.migration_grant_snapshots does not exist, so the grants this file found were never captured. Restoring them from the baseline would be a guess that can add privilege.';
  END IF;
  BEGIN
    SELECT count(*) INTO v_visible FROM public.migration_grant_snapshots
     WHERE migration = '1028' AND object_name = 'public.platform_settlements';
  EXCEPTION WHEN insufficient_privilege THEN
    RAISE EXCEPTION '1028 rollback refused, nothing changed: this role cannot read public.migration_grant_snapshots (%). The table exists and the snapshot is in it; it is protected by RLS with no policy and holds no grant for this role. Run the rollback as a role that bypasses RLS - postgres, supabase_admin or service_role - and it will find the rows. Do not read this as a missing snapshot.', SQLERRM;
  END;
  IF v_visible = 0 THEN
    RAISE EXCEPTION '1028 rollback refused, nothing changed: public.migration_grant_snapshots is readable from here and holds no grant rows for 1028 on public.platform_settlements, so there is nothing to restore. This is not a permissions problem: the snapshot is empty for this migration.';
  END IF;

  DROP TRIGGER IF EXISTS platform_settlements_no_delete ON public.platform_settlements;
  DROP TRIGGER IF EXISTS platform_settlements_no_truncate ON public.platform_settlements;
  DROP FUNCTION IF EXISTS public.platform_settlements_refuse_delete();

  FOR v_row IN SELECT grantee, privilege
                 FROM public.migration_grant_snapshots
                WHERE migration = '1028' AND object_name = 'public.platform_settlements'
                ORDER BY privilege, grantee LOOP
    CONTINUE WHEN v_row.privilege NOT IN ('SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER');
    IF v_row.grantee = 'PUBLIC' THEN
      EXECUTE format('GRANT %s ON TABLE public.platform_settlements TO PUBLIC', v_row.privilege);
    ELSE
      IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = v_row.grantee) THEN
        RAISE NOTICE '1028 rollback: role % no longer exists here, so its % is not restored', v_row.grantee, v_row.privilege;
        CONTINUE;
      END IF;
      EXECUTE format('GRANT %s ON TABLE public.platform_settlements TO %I', v_row.privilege, v_row.grantee);
    END IF;
    v_count := v_count + 1;
    v_restored := v_restored || CASE WHEN v_restored = '' THEN '' ELSE ', ' END || v_row.grantee || ':' || v_row.privilege;
  END LOOP;

  IF v_count = 0 THEN
    RAISE EXCEPTION '1028 rollback: the triggers and function are dropped but no grant row could be restored';
  END IF;

  RAISE NOTICE '1028 rolled back: triggers and function dropped; grants restored to what the table held before this file, from the snapshot: %', v_restored;
END
$rollback$;
