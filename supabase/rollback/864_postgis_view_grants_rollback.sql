-- Rollback for migration 864: the grant sweep on public relations.
--
-- Two halves, two different answers.
--
-- The revokes this file actually made are NOT restored. Re-granting anon
-- INSERT/UPDATE/DELETE/TRUNCATE/TRIGGER on a relation restores a hole and buys
-- nothing: no code path in the app writes them, and the grants were a dump
-- artifact rather than a decision. If a caller ever does need one, that is a
-- grant to add in its own migration with a reason, not a rollback to run blind.
--
-- The three grants it could NOT make were never ours to touch, so there is
-- nothing here to undo for them either: geography_columns, geometry_columns and
-- spatial_ref_sys still carry anon's write-class grants from the baseline dump,
-- exactly as before, held by supabase_admin. Re-granting them is not part of any
-- rollback.
--
-- The audit table is this migration's own artifact, so it goes.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint).

DO $rb$
BEGIN
  DROP TABLE IF EXISTS public._864_grants_audit;
  RAISE NOTICE '864 rollback: audit table dropped; revoked grants are not restored on purpose, and the supabase_admin-owned grants were never ours to change';
END
$rb$;
