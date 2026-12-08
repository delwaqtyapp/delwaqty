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
--     for. The pre-image is written, and read back from pg_proc in the same branch.
--   * anything else - refused, with the observed digest, the length, both known digests, and
--     whether the body mentions _admin_scope_guard. Nothing is written.
--
-- A separate top-level CREATE OR REPLACE after a raising guard is not a guard at all: psql
-- carries on and the replacement lands anyway. The guard and the write are one block, and the
-- write is EXECUTE of a literal, so there is no path where the check is skipped.
--
-- EVERY NOTICE DESCRIBES THE PATH IT WAS EMITTED ON, AND EVERY PATH THAT EMITS ONE REPORTS THE
-- LEDGER. The ledger and its high-water are read once, before anything is written, and the
-- advice the operator needs is computed from that read and carried onto the no-op path as well
-- as the write path. The no-op path used to return before the read, so a second run - the run
-- an operator makes when they are not sure the first one worked - was told nothing about a row
-- that still says 1154 applied while the guard is off. The ledger is never written here, and a
-- read that fails is reported as a read that failed, not as a row this file saw.
--
-- Re-runnable: the skip case above is the re-run. 1116's helper is left in place - it is
-- 1116's to drop, and dropping it here would leave the five policies 1116 rewrote pointing at
-- a function that no longer exists.
--
-- The ledger is not this file's to touch. What the notices report is the ledger's own answer,
-- and the instruction they give about the row depends on that answer.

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
  v_high      int;
  v_advice    text;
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

  -- What the ledger says, read once and never written, before anything here changes. A read
  -- that fails is a fact too and it must not abort a restore, so it is caught and reported as
  -- unknown. The high-water is read with it because it decides whether a missing row makes this
  -- file applicable again, and the answer is not the obvious one: the applier refuses a version
  -- at or below the high-water even when the row is absent (tool/apply_migration.py, plan), and
  -- rolling back never lowers it.
  BEGIN
    IF to_regclass('supabase_migrations.schema_migrations') IS NULL THEN
      v_state := 'no_table';
      v_ledger := 'this database has no supabase_migrations.schema_migrations table, so this file did not check for a 1154 row';
    ELSE
      SELECT coalesce(max((regexp_match(version, '^([0-9]+)'))[1]::bigint), 0)
        INTO v_high
        FROM supabase_migrations.schema_migrations
       WHERE version ~ '^[0-9]';
      IF EXISTS (SELECT 1 FROM supabase_migrations.schema_migrations WHERE version = '1154') THEN
        v_state := 'recorded';
        v_ledger := 'the 1154 row is still in supabase_migrations.schema_migrations';
      ELSE
        v_state := 'absent';
        v_ledger := format('there is no 1154 row in supabase_migrations.schema_migrations, and the registry high-water here is %s', v_high);
      END IF;
    END IF;
  EXCEPTION WHEN OTHERS THEN
    v_state := 'unknown';
    v_ledger := format('this file could not read supabase_migrations.schema_migrations (SQLSTATE %s: %s), so it does not know whether a 1154 row exists', SQLSTATE, SQLERRM);
  END;

  -- The advice is the same whether this run restored the body or found it already restored:
  -- the operator's decision is about the ledger row and the way back, not about which run
  -- moved the body.
  IF v_state = 'recorded' THEN
    v_advice := 'The ledger still has the 1154 row, so 1154 counts as applied while its body is the pre-image. A pending-only deployment will not re-apply it - the applier refuses a version at or below the high-water, and rolling back never lowers it - so KEEP THE ROW: deleting it does not make this file applicable again, and it destroys the only record of what ran. The guard comes back as a new migration number, reviewed with its own pre-image guard, not by re-selecting this file. Until it does, the twenty-six policies that call this helper raise for a member with no region whenever more than one root exists.';
  ELSIF v_state = 'absent' THEN
    v_advice := CASE WHEN 1154 <= v_high
      THEN format('There is no 1154 row to keep or delete, and nothing in the ledger puts the guard back: this registry''s high-water is %s, at or above 1154, so a pending-only deployment will not select 1154 even though its row is missing - the applier refuses a version at or below the high-water, and rolling back never lowers it. Nothing this rollback does lowers the high-water - it restores a body - so that reading stands unless a migration above 1154 lands first. The guard has to come back as a new migration number, reviewed with its own pre-image guard. Until it does, the twenty-six policies that call this helper raise for a member with no region whenever more than one root exists.', v_high)
      ELSE format('There is no 1154 row to keep or delete, and nothing in the ledger has to change: this registry''s high-water is %s, below 1154, so as things stand a pending-only deployment will select 1154 again if its file is still in the tree and the guard comes back with it. That holds only while the high-water stays below 1154: it was read at this moment, and a migration that lands above it before that deployment makes the applier refuse 1154 instead. If you want the alternative, it is the same as ever: a new migration number, reviewed with its own pre-image guard. Until the guard is back, the twenty-six policies that call this helper raise for a member with no region whenever more than one root exists.', v_high)
    END;
  ELSE
    v_advice := format('On the ledger this file can only report what it saw, and %s. If a 1154 row is there it still says 1154 was applied, so a pending-only deployment will not re-apply it: KEEP THE ROW, because deleting it does not make this file applicable again and it destroys the only record of what ran, and bring the guard back as a new migration number. Confirm the row first: select version from supabase_migrations.schema_migrations where version = ''1154'';', v_ledger);
  END IF;

  IF v_md5 = c_pre_md5 AND v_len = c_pre_len THEN
    RAISE NOTICE '1154 rollback: nothing to restore - _admin_member_scope already carries the pre-1154 body (md5 %, % characters) and this run changed nothing. supabase_migrations.schema_migrations, read only: %. %', v_md5, v_len, v_ledger, v_advice;
    RETURN;
  END IF;

  IF v_md5 = c_post_md5 AND v_len = c_post_len THEN
    EXECUTE v_new;

    -- The postcheck reads the catalog back rather than trusting the EXECUTE above.
    SELECT md5(p.prosrc), length(p.prosrc)
      INTO v_after_md5, v_after_len
      FROM pg_proc p
     WHERE p.oid = to_regprocedure('public._admin_member_scope(uuid)');

    IF v_after_md5 IS DISTINCT FROM c_pre_md5 OR v_after_len IS DISTINCT FROM c_pre_len THEN
      RAISE EXCEPTION '1154 rollback postcheck: public._admin_member_scope(uuid) reads back as % / %, expected 647b569bdf3d82b9d0fe5ddfce274668 / 100',
        coalesce(v_after_md5, '<missing>'), coalesce(v_after_len, -1)
        USING ERRCODE = 'raise_exception';
    END IF;

    RAISE NOTICE '1154 rollback: _admin_member_scope restored to its pre-1154 body (md5 %, % characters), read back from pg_proc after the write, replacing the body that was installed (md5 %). supabase_migrations.schema_migrations, read before the write: %. %', c_pre_md5, c_pre_len, v_md5, v_ledger, v_advice;
  ELSE
    RAISE EXCEPTION '1154 rollback abort: the installed _admin_member_scope body is md5 % (% characters), which is neither 1154''s body (md5 %, % characters) nor the pre-1154 body this file restores (md5 %, % characters), and %. Refusing to overwrite it: this file tells the operator to keep the 1154 ledger row and bring a rolled-back fix back as a new migration, so a body that is neither is most likely that recovery, or another change made after 1154, and replacing it would undo it while the ledger still records it. Nothing was changed. Read the current body before deciding: select prosrc from pg_proc where oid = ''public._admin_member_scope(uuid)''::regprocedure;',
      v_md5, v_len, c_post_md5, c_post_len, c_pre_md5, c_pre_len,
      CASE WHEN v_body LIKE '%_admin_scope_guard%'
           THEN 'it mentions _admin_scope_guard, so it is a body written after 1154 rather than before it'
           ELSE 'it does not mention _admin_scope_guard at all'
      END
      USING ERRCODE = 'raise_exception';
  END IF;
END
$rb1154$;
