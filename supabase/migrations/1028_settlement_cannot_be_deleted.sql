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
    captured_at  timestamptz NOT NULL DEFAULT now()
  );
  -- The snapshot holds the privilege history of a table, so it is not a table anyone with a session
  -- should be able to read: the house pattern for an internal table (000_baseline:4921-4924), RLS on
  -- with no policy at all, which denies every non-bypassing role, and the grants revoked from PUBLIC,
  -- anon and authenticated. It is created protected in the same statement that creates it, because a
  -- table that starts life readable and is tightened later has a window nobody knows about.
  ALTER TABLE public.migration_grant_snapshots ENABLE ROW LEVEL SECURITY;
  REVOKE ALL ON TABLE public.migration_grant_snapshots FROM PUBLIC;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
    EXECUTE 'REVOKE ALL ON TABLE public.migration_grant_snapshots FROM anon';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
    EXECUTE 'REVOKE ALL ON TABLE public.migration_grant_snapshots FROM authenticated';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.migration_grant_snapshots
                  WHERE migration = '1028' AND object_name = 'public.platform_settlements') THEN
    INSERT INTO public.migration_grant_snapshots (object_name, migration, grantee, privilege)
    SELECT 'public.platform_settlements', '1028',
           COALESCE((SELECT rolname FROM pg_roles WHERE oid = a.grantee), 'PUBLIC'),
           a.privilege_type
      FROM pg_class c, aclexplode(c.relacl) a
     WHERE c.oid = 'public.platform_settlements'::regclass;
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
