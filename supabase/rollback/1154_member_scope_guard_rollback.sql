-- 1154_member_scope_guard_rollback.sql
--
-- Restores public._admin_member_scope's body verbatim: the exact pre-image 1154's
-- preflight pinned by md5 (647b569bdf3d82b9d0fe5ddfce274668, 100 characters), not a
-- re-derivation from the intent. Signature, volatility, SECURITY DEFINER, search_path and
-- ACL are untouched by 1154, so nothing else has to be restored.
--
-- WHY THE BODY IS GATED RATHER THAN JUST WRITTEN. This file's own notice tells the operator
-- to keep the 1154 ledger row and bring a rolled-back fix back as a new migration number.
-- That recovery replaces this function's body, and the ledger still says the recovery
-- applied. A second run of this file would then overwrite the recovery with the pre-image
-- while the ledger kept recording it, and nothing would raise: the function and the ledger
-- would disagree and the disagreement would be silent. The same hazard applies to any other
-- change to this body made after 1154.
--
-- So the gate reads the installed body first and refuses to guess. Three outcomes, and only
-- one of them writes:
--
--   * the pre-image is already installed (md5 and length both match) - a second run, or a
--     database where 1154 never ran. Nothing to restore, nothing changed, a notice.
--   * 1154's own body is installed (md5 and length both match) - the case this file exists
--     for. The pre-image is written, and read back from pg_proc in the same block.
--   * anything else - refused, with the observed digest, the length, both known digests, and
--     whether the body mentions _admin_scope_guard. Nothing is written.
--
-- A separate top-level CREATE OR REPLACE after a raising guard is not a guard at all: psql
-- carries on and the replacement lands anyway. The guard and the write are one block, and the
-- write is EXECUTE of a literal, so there is no path where the check is skipped.
--
-- EVERY NOTICE DESCRIBES THE PATH IT WAS EMITTED ON. The closing notice is raised inside that
-- same block, on the branch that actually ran, so the skip path cannot announce a restore it
-- did not perform and the write path cannot stay silent about it. The ledger is read here,
-- never written, and what the notice says about the 1154 row is what the read returned: if the
-- row is there it says so, if it is not it says that, and if this file cannot read the ledger
-- it says it did not check rather than describing a row it never saw.
--
-- Re-runnable: the skip case above is the re-run. 1116's helper is left in place - it is
-- 1116's to drop, and dropping it here would leave the five policies 1116 rewrote pointing at
-- a function that no longer exists.
--
-- The ledger is not this file's to touch. What it reports is the ledger's own answer, and the
-- instruction it gives about the row depends on that answer.

DO $rb1154$
DECLARE
  c_pre_md5  CONSTANT text := '647b569bdf3d82b9d0fe5ddfce274668';
  c_pre_len  CONSTANT int  := 100;
  c_post_md5 CONSTANT text := 'd8736918bd56b38fbd1f84a65c376ed8';
  c_post_len CONSTANT int  := 401;
  v_body      text;
  v_md5       text;
  v_len       int;
  v_after_md5 text;
  v_after_len int;
  v_ledger    text;
  v_state     text := 'unknown';
  v_new  text := $body$
CREATE OR REPLACE FUNCTION public._admin_member_scope(p_user_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT public._admin_write_scope(public._ops_scope_region(public._member_region_id(p_user_id)));
$function$;
$body$;
BEGIN
  SELECT p.prosrc, md5(p.prosrc), length(p.prosrc)
    INTO v_body, v_md5, v_len
    FROM pg_proc p
   WHERE p.oid = to_regprocedure('public._admin_member_scope(uuid)');

  IF v_md5 IS NULL THEN
    RAISE EXCEPTION '1154 rollback abort: public._admin_member_scope(uuid) does not exist here, so there is no body to restore. Nothing was changed.'
      USING ERRCODE = 'raise_exception';
  END IF;

  IF v_md5 = c_pre_md5 AND v_len = c_pre_len THEN
    RAISE NOTICE '1154 rollback: nothing to restore - _admin_member_scope already carries the pre-1154 body (md5 %, % characters). Nothing was changed and no action is required of this file. The ledger was not read on this path and this file never writes it.', v_md5, v_len;
    RETURN;
  END IF;

  IF NOT (v_md5 = c_post_md5 AND v_len = c_post_len) THEN
    RAISE EXCEPTION '1154 rollback abort: the installed _admin_member_scope body is md5 % (% characters), which is neither 1154''s body (md5 %, % characters) nor the pre-1154 body this file restores (md5 %, % characters), and %. Refusing to overwrite it: this file tells the operator to keep the 1154 ledger row and bring a rolled-back fix back as a new migration, so a body that is neither is most likely that recovery, or another change made after 1154, and replacing it would undo it while the ledger still records it. Nothing was changed. Read the current body before deciding: select prosrc from pg_proc where oid = ''public._admin_member_scope(uuid)''::regprocedure;',
      v_md5, v_len, c_post_md5, c_post_len, c_pre_md5, c_pre_len,
      CASE WHEN v_body LIKE '%_admin_scope_guard%'
           THEN 'it mentions _admin_scope_guard, so it is a body written after 1154 rather than before it'
           ELSE 'it does not mention _admin_scope_guard at all'
      END
      USING ERRCODE = 'raise_exception';
  END IF;

  EXECUTE v_new;

  -- Postcheck: the body is now the pre-image, by digest and length, and this is read back
  -- from the catalog rather than assumed from the statement above having succeeded.
  SELECT md5(p.prosrc), length(p.prosrc)
    INTO v_after_md5, v_after_len
    FROM pg_proc p
   WHERE p.oid = to_regprocedure('public._admin_member_scope(uuid)');

  IF v_after_md5 IS DISTINCT FROM c_pre_md5 OR v_after_len IS DISTINCT FROM c_pre_len THEN
    RAISE EXCEPTION '1154 rollback postcheck: public._admin_member_scope(uuid) reads back as % / %, expected 647b569bdf3d82b9d0fe5ddfce274668 / 100',
      coalesce(v_after_md5, '<missing>'), coalesce(v_after_len, -1)
      USING ERRCODE = 'raise_exception';
  END IF;

  -- What the ledger says, read and not written. A read that fails is a fact too, and it must
  -- not abort the restore that has already happened, so it is caught and reported as unknown.
  BEGIN
    IF to_regclass('supabase_migrations.schema_migrations') IS NULL THEN
      v_state := 'no_table';
      v_ledger := 'this database has no supabase_migrations.schema_migrations table, so this file did not check for a 1154 row';
    ELSIF EXISTS (SELECT 1 FROM supabase_migrations.schema_migrations WHERE version = '1154') THEN
      v_state := 'recorded';
      v_ledger := 'the 1154 row is still in supabase_migrations.schema_migrations';
    ELSE
      v_state := 'absent';
      v_ledger := 'there is no 1154 row in supabase_migrations.schema_migrations';
    END IF;
  EXCEPTION WHEN OTHERS THEN
    v_state := 'unknown';
    v_ledger := format('this file could not read supabase_migrations.schema_migrations (SQLSTATE %s: %s), so it does not know whether a 1154 row exists', SQLSTATE, SQLERRM);
  END;

  RAISE NOTICE '1154 rollback: _admin_member_scope restored to its pre-1154 body (md5 %, % characters), read back from pg_proc after the write, replacing the body that was installed (md5 %). Ledger, read only: %.', c_pre_md5, c_pre_len, v_md5, v_ledger;

  IF v_state = 'recorded' THEN
    RAISE NOTICE 'ACTION REQUIRED, once this rollback has COMMITTED: it restored the pre-1154 body and did NOT touch supabase_migrations.schema_migrations. The ledger row still says 1154 was applied, so a pending-only deployment will not re-apply it, and the twenty-six policies that call this helper are back to raising for a member with no region whenever more than one root exists. KEEP THE ROW. Do not delete it: deleting it does not make this file applicable again (the applier refuses any version at or below its high-water mark, which rolling back never lowers), so the file would be neither recorded nor applicable, and the delete destroys the only record of what actually ran. A rolled-back fix comes back as a new migration number, reviewed with its own pre-image guard, not by re-selecting this file.';
  ELSIF v_state = 'absent' THEN
    RAISE NOTICE '1154 rollback: there is no 1154 row in the ledger to keep or delete, so nothing here needs doing to it. A pending-only deployment will select 1154 again if its file is still in the tree, and _admin_member_scope stays the pre-1154 body until that happens.';
  ELSE
    RAISE NOTICE 'ACTION REQUIRED, once this rollback has COMMITTED: it restored the pre-1154 body and did NOT touch supabase_migrations.schema_migrations. On the ledger this file can only report what it saw, and %. If a 1154 row is there, it still says 1154 was applied, so a pending-only deployment will not re-apply it, and the twenty-six policies that call this helper are back to raising for a member with no region whenever more than one root exists: KEEP THE ROW, because deleting it does not make this file applicable again (the applier refuses any version at or below its high-water mark, which rolling back never lowers) and the delete destroys the only record of what ran. Confirm the row before acting on this paragraph: select version from supabase_migrations.schema_migrations where version = ''1154'';', v_ledger;
  END IF;
END
$rb1154$;
