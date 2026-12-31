-- Rollback for 1439_acl_residue_invariant_assert.sql
--
-- Drops the assert function this migration created and nothing else. 1412's three functions are not
-- touched: 1439 did not define them, it calls them, and they belong to the migration that installs
-- the invariant.
--
-- The list entry in tool/chain_invariant_asserts.txt is not SQL and is not removed here: the applier
-- refuses a listed function that does not exist, so a rollback that dropped the function while the
-- line stayed would turn every build red with a message about a missing function rather than about
-- the rollback. Whoever rolls this back removes the line in the same change.
--
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DROP FUNCTION IF EXISTS public._1439_acl_residue_invariant();

-- THE RECORD. 1038's table is the only place that can say this fix is gone: the registry row stays
-- on purpose, so it cannot. Guarded by to_regclass() because a database that predates 1038 has no
-- table and this rollback must still run there, and an upsert because this file is written to
-- survive a second run - a bare INSERT would be the one statement in it that cannot.
DO $record$
BEGIN
  IF to_regclass('supabase_migrations.rollback_records') IS NOT NULL THEN
    INSERT INTO supabase_migrations.rollback_records (version, reason)
    VALUES ('1439', 'rolled back 1439: the invariant assert _1439_acl_residue_invariant is dropped and 1412''s residue functions are untouched')
    ON CONFLICT (version) DO UPDATE
      SET rolled_back_at = now(), reason = excluded.reason, operator = current_user;
  END IF;
END
$record$;
