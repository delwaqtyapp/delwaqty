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
    RAISE EXCEPTION 'platform_settlements cannot be truncated: it is the record of money that moved, and a truncate would remove every settlement at once, referenced or not. Nothing in this schema truncates it. If this is a deliberate reset of a database nobody depends on, disable the trigger first: ALTER TABLE public.platform_settlements DISABLE TRIGGER platform_settlements_no_truncate;'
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
    RAISE EXCEPTION 'settlement % cannot be deleted: % commission row(s) and % collection row(s) name it as the settlement that paid them, and deleting it would leave those rows pointing at nothing. Correct those rows with an adjusting entry rather than removing the settlement. If the settlement genuinely must go, resolve those rows first, then disable the trigger deliberately: ALTER TABLE public.platform_settlements DISABLE TRIGGER platform_settlements_no_delete;',
      v_id, v_commissions, v_collections
      USING ERRCODE = 'restrict_violation';
  END IF;

  RAISE EXCEPTION 'settlement % cannot be deleted. Nothing references it, so nothing depends on it: this refusal is a policy and not a constraint. platform_settlements is the record of money that moved, and a delete is never the right instrument for correcting a money record, even one nothing points at; the right instrument is an adjusting entry. If you have decided this row should never have existed, disable the trigger deliberately first: ALTER TABLE public.platform_settlements DISABLE TRIGGER platform_settlements_no_delete;',
    v_id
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
