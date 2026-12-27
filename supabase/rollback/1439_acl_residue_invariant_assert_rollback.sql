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
