-- Rollback of 1028_settlement_cannot_be_deleted.
--
-- Drops the triggers and the function, gives back the DELETE and TRUNCATE grants the table actually held
-- before this file ran, and then consumes the snapshot it restored from.
--
-- THE SNAPSHOT IS VERIFIED BEFORE ANYTHING IS TOUCHED
--   The rows were captured by 1028 in public.migration_grant_snapshots, with a digest of exactly those
--   rows in public.migration_grant_snapshot_digests. This rollback recomputes the digest and refuses on a
--   mismatch. The snapshot is the source a restore replays from, so a row edited after capture chooses
--   what a later restore grants, and "restore whatever is in the table" is not the same claim as
--   "restore what was captured". A snapshot this migration did not write is not evidence of anything.
--
-- IT REFUSES RATHER THAN GUESSING, AND SAYS WHICH PROBLEM IT HIT
--   Reconstructing the grant state from the baseline can hand a principal a privilege it never had in
--   this database, and it would do that only when somebody is rolling back, which is exactly when nobody
--   is looking. A missing table, a snapshot this role cannot read, an empty snapshot, a snapshot with no
--   digest and a snapshot whose digest no longer matches are five different problems, and a message that
--   conflates them sends somebody looking for a dropped table that is sitting in front of them.
--
-- THE SNAPSHOT IS CONSUMED, NOT LEFT BEHIND
--   The rows are deleted after the restore, so a later apply captures the state that exists then instead
--   of replaying a picture this rollback has already used. That is the other half of capture-if-absent:
--   together they mean an apply never overwrites a true before-picture, and a rollback never hands back a
--   privilege that was revoked after the capture.
--
-- ORDER
--   Verify, then drop the triggers before the function - or PostgreSQL refuses the drop because a trigger
--   still points at it - then restore, then consume. All of it in one transaction, so a refusal at any
--   point leaves the database exactly as it was.
--
-- GRANT OPTION IS RESTORED WITH THE PRIVILEGE
--   A privilege captured with GRANT OPTION is granted back with it. A restore that drops the option is a
--   narrowing dressed as a restore, and it would look like success in the log.
--
-- THERE IS NO LIST OF RESTORABLE PRIVILEGES HERE
--   The restore grants back whatever the capture recorded. A fixed list in this file beside a capture
--   that records more is two lists that drift, and the drift shows up as a rollback refusing on a
--   snapshot it wrote itself. The shape check on the name is there to keep a tampered string away from
--   EXECUTE, not to decide which privileges count.

DO $rollback$
DECLARE
  v_row        record;
  v_count      integer := 0;
  v_visible    integer;
  v_rows_now   integer;
  v_recorded   integer;
  v_digest     text;
  v_digest_now text;
  v_acl_null   boolean := false;
  v_restored   text := '';
  v_skipped    text := '';
BEGIN
  IF to_regclass('public.platform_settlements') IS NULL THEN
    RAISE NOTICE '1028 rolled back: platform_settlements is absent, nothing to do';
    RETURN;
  END IF;

  IF to_regclass('public.migration_grant_snapshots') IS NULL THEN
    RAISE EXCEPTION '1028 rollback refused, nothing changed: public.migration_grant_snapshots does not exist, so the grants this file found were never captured. Restoring them from the baseline would be a guess that can add privilege.';
  END IF;
  IF to_regclass('public.migration_grant_snapshot_digests') IS NULL THEN
    RAISE EXCEPTION '1028 rollback refused, nothing changed: public.migration_grant_snapshot_digests does not exist, so the snapshot cannot be checked against what was captured. A snapshot nobody can check is not evidence of what the table held, and restoring from it would grant whatever the rows say now.';
  END IF;

  BEGIN
    SELECT count(*) INTO v_visible FROM public.migration_grant_snapshots
     WHERE migration = '1028' AND object_name = 'public.platform_settlements';
  EXCEPTION WHEN insufficient_privilege THEN
    RAISE EXCEPTION '1028 rollback refused, nothing changed: this role cannot read public.migration_grant_snapshots (%). The table exists and the snapshot is in it; it is protected by RLS with no policy and holds no grant for this role. Run the rollback as a role that bypasses RLS - postgres, supabase_admin or service_role - and it will find the rows. Do not read this as a missing snapshot.', SQLERRM;
  END;

  -- What the rows say now, in the order and shape the capture used.
  SELECT count(*),
         md5(COALESCE(string_agg(grantee || ':' || privilege || ':' || is_grantable::text, ','
                                 ORDER BY grantee, privilege, is_grantable), ''))
    INTO v_rows_now, v_digest_now
    FROM public.migration_grant_snapshots
   WHERE migration = '1028' AND object_name = 'public.platform_settlements';

  BEGIN
    SELECT row_count, digest, acl_was_null INTO v_recorded, v_digest, v_acl_null
      FROM public.migration_grant_snapshot_digests
     WHERE migration = '1028' AND object_name = 'public.platform_settlements';
  EXCEPTION WHEN insufficient_privilege THEN
    RAISE EXCEPTION '1028 rollback refused, nothing changed: this role cannot read public.migration_grant_snapshot_digests (%), so the snapshot cannot be checked against the digest the capture wrote. Run the rollback as a role that bypasses RLS - postgres, supabase_admin or service_role.', SQLERRM;
  END;
  IF v_digest IS NULL THEN
    RAISE EXCEPTION '1028 rollback refused, nothing changed: no digest was recorded for 1028 on public.platform_settlements, so the snapshot cannot be shown to be the one the migration wrote. This is a snapshot from before the digest existed, or one whose digest row was removed; either way there is nothing here that says the rows are the captured ones.';
  END IF;
  IF v_rows_now <> v_recorded OR v_digest_now IS DISTINCT FROM v_digest THEN
    RAISE EXCEPTION '1028 rollback refused, nothing changed: the snapshot has changed since it was captured (% row(s) now, % recorded; digest % now, % recorded). Restoring from it would grant whatever the edited rows say rather than what the table held before this file ran. Decide the grants by hand against the live table, and record why.', v_rows_now, v_recorded, v_digest_now, v_digest;
  END IF;

  -- The flag and the rows have to agree. A snapshot that says "no explicit ACL" and holds rows, or one
  -- that says the table had grants and holds none, is a snapshot somebody has been in, and the digest
  -- check above only catches edits that change the rows. These two catch the flag being set on its own.
  IF v_acl_null AND v_rows_now <> 0 THEN
    RAISE EXCEPTION '1028 rollback refused, nothing changed: the capture recorded that public.platform_settlements had no explicit ACL, and the snapshot holds % row(s) for it. Those cannot both be true, so this is not the snapshot the migration wrote.', v_rows_now;
  END IF;
  IF NOT v_acl_null AND v_rows_now = 0 THEN
    RAISE EXCEPTION '1028 rollback refused, nothing changed: the capture recorded an explicit ACL on public.platform_settlements and the snapshot holds no rows for it, so there is nothing to restore. A table with no grants at all is recorded with the flag set, so this snapshot is missing rows rather than describing a table with none.';
  END IF;

  DROP TRIGGER IF EXISTS platform_settlements_no_delete ON public.platform_settlements;
  DROP TRIGGER IF EXISTS platform_settlements_no_truncate ON public.platform_settlements;
  DROP FUNCTION IF EXISTS public.platform_settlements_refuse_delete();

  IF v_acl_null THEN
    -- Nothing to give back: the table had no explicit ACL before this file ran, and this file only
    -- revoked privileges nobody held explicitly, so it still has none. Saying so is the point - an
    -- operator reading this log needs to know the restore was a no-op because there was nothing, not
    -- because something was skipped.
    RAISE NOTICE '1028 rollback: public.platform_settlements had no explicit ACL before this file ran, so there is nothing to restore and nothing is granted back. Its relacl stays as the apply left it, which is the owner''s own default entry that the REVOKE materialised, not an ACL this rollback wrote';
  ELSE
  FOR v_row IN SELECT grantee, privilege, is_grantable
                 FROM public.migration_grant_snapshots
                WHERE migration = '1028' AND object_name = 'public.platform_settlements'
                ORDER BY privilege, grantee LOOP
    IF v_row.privilege !~ '^[A-Z][A-Z ]*$' THEN
      RAISE EXCEPTION '1028 rollback refused: the snapshot holds a privilege name that is not a privilege keyword (%), so the row did not come from aclexplode() and nothing was restored.', v_row.privilege;
    END IF;
    IF v_row.grantee = 'PUBLIC' THEN
      EXECUTE format('GRANT %s ON TABLE public.platform_settlements TO PUBLIC%s',
                     v_row.privilege, CASE WHEN v_row.is_grantable THEN ' WITH GRANT OPTION' ELSE '' END);
    ELSE
      IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = v_row.grantee) THEN
        v_skipped := v_skipped || CASE WHEN v_skipped = '' THEN '' ELSE ', ' END || v_row.grantee || ':' || v_row.privilege;
        CONTINUE;
      END IF;
      EXECUTE format('GRANT %s ON TABLE public.platform_settlements TO %I%s',
                     v_row.privilege, v_row.grantee,
                     CASE WHEN v_row.is_grantable THEN ' WITH GRANT OPTION' ELSE '' END);
    END IF;
    v_count := v_count + 1;
    v_restored := v_restored || CASE WHEN v_restored = '' THEN '' ELSE ', ' END || v_row.grantee || ':' || v_row.privilege
                  || CASE WHEN v_row.is_grantable THEN ' (with grant option)' ELSE '' END;
  END LOOP;

  IF v_count = 0 THEN
    RAISE EXCEPTION '1028 rollback: the triggers and function are dropped but no grant row could be restored (% row(s) in the snapshot, none of them restorable here)', v_visible;
  END IF;
  END IF;

  DELETE FROM public.migration_grant_snapshots
   WHERE migration = '1028' AND object_name = 'public.platform_settlements';
  DELETE FROM public.migration_grant_snapshot_digests
   WHERE migration = '1028' AND object_name = 'public.platform_settlements';

  RAISE NOTICE '1028 rolled back: triggers and function dropped; %. The snapshot is consumed, so an apply from here captures the state that exists then.%',
    CASE WHEN v_acl_null THEN 'the table had no explicit ACL before this file and has none now'
         ELSE 'grants restored from the snapshot: ' || v_restored END,
    CASE WHEN v_skipped = '' THEN '' ELSE ' Not restored because the role no longer exists here: ' || v_skipped || '.' END;
END
$rollback$;
