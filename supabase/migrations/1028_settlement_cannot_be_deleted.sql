-- 1028_settlement_cannot_be_deleted.sql
--
-- WHAT THIS IS
--   public.platform_settlements is the record of money that moved. Nothing in the schema deletes from
--   it, and nothing refused a delete either. This file makes an accident a decision: a BEFORE DELETE
--   row trigger and a BEFORE TRUNCATE statement trigger raise by name, and DELETE and TRUNCATE are
--   revoked from the authenticated role.
--
-- MEASURED BEFORE WRITING, PRODUCTION READ-ONLY AT 07:57 UTC
--   postgres, service_role and supabase_admin hold DELETE and TRUNCATE on the table with BYPASSRLS.
--   authenticated holds DELETE and TRUNCATE too, with no DELETE policy on the table, so its delete
--   removes nothing today by accident of RLS rather than by intent. No function in the schema deletes
--   from the table; three update it. platform_settlements holds 0 rows, so nothing is being protected
--   today and everything will be once the finalizer runs.
--
-- THE GRANT STATE THIS FILE LEAVES, STATED AS A KNOWN STATE RATHER THAN CLOSED
--   DELETE and TRUNCATE are revoked from authenticated only. They are NOT revoked from service_role,
--   postgres or supabase_admin, and that is deliberate: those roles are the ones an operator uses
--   when a delete is genuinely the decision, and taking the privilege from them would make the
--   trigger the only way to say no, when what is wanted is that saying yes costs an explicit act.
--   BYPASSRLS does not bypass a trigger, so the trigger covers them: a delete by any of those roles
--   still raises unless someone deliberately disables the trigger first, and disabling a trigger is
--   recorded in the catalog and in the WAL rather than being an invisible DELETE.
--   That last sentence was true of DISABLE TRIGGER and false of session_replication_role = replica,
--   which bypassed a trigger in the default state with no catalog change and no WAL record of a
--   disable. Both triggers are therefore ENABLE ALWAYS: they fire in replica mode too, so the guard is
--   a property of the table rather than of the session's role. The trade-off is stated because it has
--   a victim: a logical-replication subscriber applying a DELETE or a TRUNCATE to this table is
--   refused as well, and its apply worker stops on it. That is the intent - a replicated deletion of a
--   settlement is still a deletion - but a subscriber has to be told before it is set up, not after it
--   stops.
--
-- WHY A TRIGGER AND NOT A RULE OR A POLICY
--   A rule rewrites the statement; a policy governs rows for a role and does nothing for a role that
--   bypasses RLS. A trigger fires for every role and every path, including a TRUNCATE, which no row
--   policy and no foreign key can stop. 1027's foreign key refuses a delete that would orphan a
--   commission row; this file refuses every delete, including one that would orphan nothing, because
--   an empty settlement is still a record of money that moved.
--
-- REFUSING THE UNREFERENCED DELETE IS A POLICY, NOT A CONSTRAINT
--   1027's foreign key already refuses a delete that commission rows reference. What the trigger adds
--   on top of that is two things: a TRUNCATE, which no foreign key and no row policy can stop, and the
--   delete of a settlement nothing references. That second one is a policy decision and this header
--   says so plainly: platform_settlements is the record of money that moved, a delete is never the
--   right instrument for correcting a money record even when nothing points at the row, and the right
--   instrument is an adjusting entry. Anyone later tempted to relax the trigger to allow the
--   unreferenced case should read that sentence first: the case is not an oversight, it is the case
--   the trigger exists for once the foreign key has done its part.
--
-- WHY THE MESSAGE PRINTS THE BYPASS, WHICH LOOKS WRONG AND IS NOT
--   The refusal hands the operator the exact ALTER TABLE ... DISABLE TRIGGER statement, which reads
--   like publishing the way around the guard. It is not: disabling a trigger requires ownership of the
--   table, and anyone who owns the table can already drop the trigger, so the message tells nobody
--   anything they could not already do. What it changes is whether an operator who is entitled to fix
--   a mistake can find out how. The alternative is an operator who either leaves a bad row in place
--   forever or works out a harder way to remove it, and a guard that hides its own escape hatch does
--   not become stronger, it only makes the honest path harder than the dishonest one.
--
-- THE SNAPSHOT TABLE IS NOT READABLE FROM A SESSION
--   public.migration_grant_snapshots holds the privilege history of a table, so it is created with RLS
--   enabled and no policy, and its grants revoked from PUBLIC, anon and authenticated in the same
--   statement that creates it. RLS with no policy denies every role that does not bypass it; the
--   migration runner and service_role bypass it, which is what the rollback needs. Nothing in the app
--   reads it and nothing should: a table that starts life readable and is tightened later has a window
--   where nobody knows it was readable.
--
-- THE OVERRIDE IS A TRANSACTION, NOT A STATEMENT
--   The message hands the operator a complete transaction - BEGIN, disable, act, enable, COMMIT - and
--   not the bare DISABLE TRIGGER statement it used to print. A bare disable is a guard left down until
--   somebody remembers to put it back, and if their session ends first it stays down: the repair path
--   would then be a way to turn off the thing this file builds, which is worse than no repair path. In
--   a transaction the disable is never committed without its enable, and a failure in the statement
--   between them rolls the disable back with it. Only the delete trigger is disabled for a delete; the
--   truncate guard is untouched, and both are enabled at COMMIT.
--
-- THE ROLLBACK NEEDS A ROLE THAT BYPASSES RLS, AND SAYS SO
--   Because the snapshot table has RLS on with no policy, a rollback run by a role that does not
--   bypass RLS cannot read it and will refuse. That is deliberate and it is not the same problem as a
--   missing snapshot: the table is there, the rows are there, and the role cannot see them. postgres
--   (superuser), supabase_admin and service_role bypass RLS and can run it; a plain session role
--   cannot. The rollback separates the three cases in its messages - table absent, table unreadable
--   from here, table readable but empty - so a failure never sends an operator looking for a dropped
--   table that is sitting in front of them.
--
-- THE SNAPSHOT IS CONSUMED, SO A LATER APPLY CAPTURES THE STATE THAT EXISTS THEN
--   Capture happens only when no snapshot exists for this migration, and the rollback deletes the
--   snapshot after it has restored from it. That pair is what makes a second apply honest in both
--   directions. An apply on top of an applied 1028 leaves the true before-picture alone instead of
--   overwriting it with the post-migration state. An apply after a rollback captures fresh, because the
--   picture it would otherwise replay is the one the rollback has already used. Without the delete, a
--   rollback run after a re-apply would hand back privileges the owner revoked in between, and undoing a
--   revocation is the one thing a privilege restore must never do quietly.
--
-- THE SNAPSHOT IS HASHED AT CAPTURE AND VERIFIED AT RESTORE
--   The snapshot table is the source a rollback replays from, so anything that can write it chooses what
--   a later restore grants. The capture records a digest of exactly the rows it wrote - grantee,
--   privilege, and whether the privilege carried GRANT OPTION, in a fixed order - in
--   public.migration_grant_snapshot_digests, and the rollback recomputes it before it touches anything
--   and refuses on a mismatch. That turns "restore whatever is in the table" into "restore what was
--   captured". GRANT OPTION is part of both: a restore that drops the option is not a restore, it is a
--   narrowing, and it would look like success.
--
-- THERE IS NO LIST OF RESTORABLE PRIVILEGES, ON PURPOSE
--   The capture takes whatever aclexplode() returns and the restore grants back exactly that. A fixed
--   list in one file next to a filter in another is two lists that drift: PostgreSQL 17 added MAINTAIN,
--   and a capture that records it beside a restore that skips it leaves the snapshot holding a privilege
--   it cannot give back, which is a rollback that refuses on a snapshot it wrote itself. The only check
--   on the name at restore is a shape check, and that exists to stop a tampered string reaching EXECUTE,
--   not to decide which privileges count.
--
-- A TABLE WITH NO EXPLICIT ACL IS RECORDED AS HAVING NONE, NOT AS HAVING THE DEFAULT ONE
--   aclexplode() over a NULL relacl returns no rows, and an empty snapshot used to be a rollback that
--   refuses to run - on a table the migration had just guarded. The capture therefore records only the
--   explicit entries, and the digest row says whether there were any. A rollback that finds the flag set
--   restores nothing, because there is nothing to give back, and says so rather than inventing a default
--   ACL to hand over. It does not put relacl back to NULL and does not claim to: any REVOKE materialises
--   the default ACL on a table that had none, so the apply is what turns NULL into the owner's own
--   default entry, and no rollback undoes that without writing the catalog directly. That difference is
--   the apply's, it is the same for every REVOKE in this tree, and it is not a privilege change: the
--   entry it leaves is the one the owner already had by owning the table.
--
-- THE GRANTS ARE SNAPSHOTTED, SO THE ROLLBACK RESTORES WHAT IT FOUND
--   Before revoking anything this file records the table's current grants in
--   public.migration_grant_snapshots under migration '1028'. The rollback reads that snapshot and
--   refuses if it is absent. The alternative - reconstructing the grant state from the baseline - can
--   hand a principal a privilege it never had here, and it would do that only on a rollback, which is
--   exactly when nobody is looking.
--
-- WHAT THE OPERATOR IS TOLD
--   The message names the settlement, says that settlements are records of money that moved, and says
--   what to do instead: correct the record with an adjusting row rather than removing it, and if the
--   row genuinely must go, disable the trigger deliberately in a session that records the reason. A
--   refusal that says only that it refused leaves the operator to guess, and on a delete the guess is
--   usually to look for another way.

CREATE OR REPLACE FUNCTION public.platform_settlements_refuse_delete()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_id          text;
  v_commissions bigint := 0;
  v_collections bigint := 0;
  v_refs        bigint := 0;
BEGIN
  IF TG_OP = 'TRUNCATE' THEN
    RAISE EXCEPTION 'platform_settlements cannot be truncated: it is the record of money that moved, and a truncate would remove every settlement at once, referenced or not. Nothing in this schema truncates it. If this is a deliberate reset of a database nobody depends on, do it as one transaction so the guard cannot be left down: BEGIN; ALTER TABLE public.platform_settlements DISABLE TRIGGER platform_settlements_no_truncate; TRUNCATE public.platform_settlements CASCADE; ALTER TABLE public.platform_settlements ENABLE TRIGGER platform_settlements_no_truncate; COMMIT;'
      USING ERRCODE = 'restrict_violation';
  END IF;

  v_id := COALESCE(OLD.id::text, 'unknown');

  -- What actually points at this settlement decides which situation the operator is in, and the two
  -- have different remedies. Counting here rather than assuming: a refusal that tells an operator to
  -- fix references when there are none sends them looking for a problem that does not exist.
  IF to_regclass('public.platform_commissions') IS NOT NULL THEN
    EXECUTE 'SELECT count(*) FROM public.platform_commissions WHERE settlement_id = $1' INTO v_commissions USING OLD.id;
  END IF;
  IF to_regclass('public.regional_collections') IS NOT NULL THEN
    EXECUTE 'SELECT count(*) FROM public.regional_collections WHERE settlement_id = $1' INTO v_collections USING OLD.id;
  END IF;
  v_refs := v_commissions + v_collections;

  IF v_refs > 0 THEN
    RAISE EXCEPTION 'settlement % cannot be deleted: % commission row(s) and % collection row(s) name it as the settlement that paid them, and deleting it would leave those rows pointing at nothing. Correct those rows with an adjusting entry rather than removing the settlement. If the settlement genuinely must go, resolve those rows first, then do it as one transaction so the guard cannot be left down: BEGIN; ALTER TABLE public.platform_settlements DISABLE TRIGGER platform_settlements_no_delete; DELETE FROM public.platform_settlements WHERE id = ''%''; ALTER TABLE public.platform_settlements ENABLE TRIGGER platform_settlements_no_delete; COMMIT;',
      v_id, v_commissions, v_collections, v_id
      USING ERRCODE = 'restrict_violation';
  END IF;

  RAISE EXCEPTION 'settlement % cannot be deleted. Nothing references it, so nothing depends on it: this refusal is a policy and not a constraint. platform_settlements is the record of money that moved, and a delete is never the right instrument for correcting a money record, even one nothing points at; the right instrument is an adjusting entry. If you have decided this row should never have existed, do it as one transaction so the guard cannot be left down: BEGIN; ALTER TABLE public.platform_settlements DISABLE TRIGGER platform_settlements_no_delete; DELETE FROM public.platform_settlements WHERE id = ''%''; ALTER TABLE public.platform_settlements ENABLE TRIGGER platform_settlements_no_delete; COMMIT;',
    v_id, v_id
    USING ERRCODE = 'restrict_violation';
END;
$function$;

REVOKE ALL ON FUNCTION public.platform_settlements_refuse_delete() FROM PUBLIC;
DO $revoke_fn$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
    EXECUTE 'REVOKE ALL ON FUNCTION public.platform_settlements_refuse_delete() FROM anon';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
    EXECUTE 'REVOKE ALL ON FUNCTION public.platform_settlements_refuse_delete() FROM authenticated';
  END IF;
END
$revoke_fn$;

DO $triggers$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgname = 'platform_settlements_no_delete'
                    AND tgrelid = 'public.platform_settlements'::regclass) THEN
    CREATE TRIGGER platform_settlements_no_delete
      BEFORE DELETE ON public.platform_settlements
      FOR EACH ROW EXECUTE FUNCTION public.platform_settlements_refuse_delete();
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgname = 'platform_settlements_no_truncate'
                    AND tgrelid = 'public.platform_settlements'::regclass) THEN
    CREATE TRIGGER platform_settlements_no_truncate
      BEFORE TRUNCATE ON public.platform_settlements
      FOR EACH STATEMENT EXECUTE FUNCTION public.platform_settlements_refuse_delete();
  END IF;

  -- Unconditional, so a re-run also upgrades a trigger an earlier apply left in the default state.
  -- ENABLE ALWAYS is what keeps these firing under session_replication_role = replica.
  ALTER TABLE public.platform_settlements ENABLE ALWAYS TRIGGER platform_settlements_no_delete;
  ALTER TABLE public.platform_settlements ENABLE ALWAYS TRIGGER platform_settlements_no_truncate;
END
$triggers$;


-- The grants this file is about to change are recorded before it changes them. The rollback reads this
-- snapshot and refuses to guess if it is missing: a rollback that reconstructs the grant state from
-- the baseline can hand a principal a privilege it never had in this database, and it would do that
-- only when somebody is rolling back, which is when nobody is checking.
DO $snapshot$
BEGIN
  CREATE TABLE IF NOT EXISTS public.migration_grant_snapshots (
    id           bigserial PRIMARY KEY,
    object_name  text NOT NULL,
    migration    text NOT NULL,
    grantee      text NOT NULL,
    privilege    text NOT NULL,
    is_grantable boolean NOT NULL DEFAULT false,
    captured_at  timestamptz NOT NULL DEFAULT now()
  );
  -- The column is added rather than assumed: an earlier shape of this table exists wherever an earlier
  -- version of this file ran, and a snapshot that does not say whether a privilege carried GRANT OPTION
  -- cannot restore it.
  ALTER TABLE public.migration_grant_snapshots
    ADD COLUMN IF NOT EXISTS is_grantable boolean NOT NULL DEFAULT false;

  CREATE TABLE IF NOT EXISTS public.migration_grant_snapshot_digests (
    id           bigserial PRIMARY KEY,
    object_name  text NOT NULL,
    migration    text NOT NULL,
    row_count    integer NOT NULL,
    digest       text NOT NULL,
    acl_was_null boolean NOT NULL DEFAULT false,
    captured_at  timestamptz NOT NULL DEFAULT now(),
    UNIQUE (migration, object_name)
  );
  ALTER TABLE public.migration_grant_snapshot_digests
    ADD COLUMN IF NOT EXISTS acl_was_null boolean NOT NULL DEFAULT false;

  -- Both tables hold the privilege history of a table, so neither is readable from a session: the house
  -- pattern for an internal table (000_baseline:4921-4924), RLS on with no policy at all, which denies
  -- every non-bypassing role, and the grants revoked from PUBLIC, anon and authenticated. They are
  -- created protected in the statement that creates them, because a table that starts life readable and
  -- is tightened later has a window nobody knows about.
  ALTER TABLE public.migration_grant_snapshots ENABLE ROW LEVEL SECURITY;
  ALTER TABLE public.migration_grant_snapshot_digests ENABLE ROW LEVEL SECURITY;
  REVOKE ALL ON TABLE public.migration_grant_snapshots FROM PUBLIC;
  REVOKE ALL ON TABLE public.migration_grant_snapshot_digests FROM PUBLIC;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
    EXECUTE 'REVOKE ALL ON TABLE public.migration_grant_snapshots FROM anon';
    EXECUTE 'REVOKE ALL ON TABLE public.migration_grant_snapshot_digests FROM anon';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
    EXECUTE 'REVOKE ALL ON TABLE public.migration_grant_snapshots FROM authenticated';
    EXECUTE 'REVOKE ALL ON TABLE public.migration_grant_snapshot_digests FROM authenticated';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.migration_grant_snapshots
                  WHERE migration = '1028' AND object_name = 'public.platform_settlements') THEN
    INSERT INTO public.migration_grant_snapshots (object_name, migration, grantee, privilege, is_grantable)
    SELECT 'public.platform_settlements', '1028',
           COALESCE((SELECT rolname FROM pg_roles WHERE oid = a.grantee), 'PUBLIC'),
           a.privilege_type, a.is_grantable
      FROM pg_class c, aclexplode(c.relacl) a
     WHERE c.oid = 'public.platform_settlements'::regclass;
  END IF;

  -- The digest covers exactly the rows just captured, in a fixed order, so the rollback can tell a
  -- captured snapshot from an edited one. It is written even when there are no rows, because "this table
  -- had no explicit ACL" is a fact worth recording and is the difference between a rollback that restores
  -- nothing and one that refuses to run. md5('') for the empty case, so the comparison at restore is the
  -- same comparison either way.
  IF NOT EXISTS (SELECT 1 FROM public.migration_grant_snapshot_digests
                  WHERE migration = '1028' AND object_name = 'public.platform_settlements') THEN
    INSERT INTO public.migration_grant_snapshot_digests (object_name, migration, row_count, digest, acl_was_null)
    SELECT 'public.platform_settlements', '1028', count(*),
           md5(COALESCE(string_agg(grantee || ':' || privilege || ':' || is_grantable::text, ','
                                   ORDER BY grantee, privilege, is_grantable), '')),
           (SELECT c.relacl IS NULL FROM pg_class c WHERE c.oid = 'public.platform_settlements'::regclass)
      FROM public.migration_grant_snapshots
     WHERE migration = '1028' AND object_name = 'public.platform_settlements';
  END IF;
END
$snapshot$;

DO $revoke_table$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
    EXECUTE 'REVOKE DELETE, TRUNCATE ON TABLE public.platform_settlements FROM authenticated';
  END IF;
END
$revoke_table$;

DO $postcheck$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'platform_settlements_no_delete'
                    AND tgrelid = 'public.platform_settlements'::regclass AND NOT tgisinternal) THEN
    RAISE EXCEPTION '1028: the BEFORE DELETE trigger is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'platform_settlements_no_truncate'
                    AND tgrelid = 'public.platform_settlements'::regclass AND NOT tgisinternal) THEN
    RAISE EXCEPTION '1028: the BEFORE TRUNCATE trigger is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_proc WHERE proname = 'platform_settlements_refuse_delete') THEN
    RAISE EXCEPTION '1028: the trigger function is missing';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
    IF has_table_privilege('authenticated', 'public.platform_settlements', 'DELETE') THEN
      RAISE EXCEPTION '1028: authenticated still holds DELETE on platform_settlements';
    END IF;
    IF has_table_privilege('authenticated', 'public.platform_settlements', 'TRUNCATE') THEN
      RAISE EXCEPTION '1028: authenticated still holds TRUNCATE on platform_settlements';
    END IF;
  END IF;
  RAISE NOTICE '1028: delete and truncate of platform_settlements now raise; DELETE and TRUNCATE revoked from authenticated; service_role, postgres and supabase_admin keep both, and the trigger covers them because BYPASSRLS does not bypass a trigger';
END
$postcheck$;

-- The triggers must be ENABLE ALWAYS, not merely present: a trigger in the default state is absent in
-- everything but name when a session sets session_replication_role = replica, and that bypass leaves
-- no catalog change to notice. This is the assertion that fails if a later edit recreates them plain.
DO $postcheck_triggers$
DECLARE
  v_state "char";
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'platform_settlements_no_delete'
                    AND tgrelid = 'public.platform_settlements'::regclass AND NOT tgisinternal) THEN
    RAISE EXCEPTION '1028: the BEFORE DELETE trigger is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'platform_settlements_no_truncate'
                    AND tgrelid = 'public.platform_settlements'::regclass AND NOT tgisinternal) THEN
    RAISE EXCEPTION '1028: the BEFORE TRUNCATE trigger is missing';
  END IF;
  SELECT tgenabled INTO v_state FROM pg_trigger WHERE tgname = 'platform_settlements_no_delete'
                    AND tgrelid = 'public.platform_settlements'::regclass;
  IF v_state IS DISTINCT FROM 'A' THEN
    RAISE EXCEPTION '1028: the delete trigger is left in state %, expected A (ENABLE ALWAYS, so replica mode does not bypass it)', v_state;
  END IF;
  SELECT tgenabled INTO v_state FROM pg_trigger WHERE tgname = 'platform_settlements_no_truncate'
                    AND tgrelid = 'public.platform_settlements'::regclass;
  IF v_state IS DISTINCT FROM 'A' THEN
    RAISE EXCEPTION '1028: the truncate trigger is left in state %, expected A (ENABLE ALWAYS, so replica mode does not bypass it)', v_state;
  END IF;
END
$postcheck_triggers$;
