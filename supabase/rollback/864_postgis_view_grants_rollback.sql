-- Rollback for migration 864: write-class grants on the PostGIS catalog
-- relations in public.
--
-- This rollback deliberately does NOT restore the grants. Re-granting anon
-- INSERT/UPDATE/DELETE/TRUNCATE/TRIGGER on a PostGIS catalog view restores a
-- hole and buys nothing: no code path in the app writes those relations, and
-- the grants were a dump artifact rather than a decision. If a caller ever
-- does need one of them, that is a grant to add in its own migration with a
-- reason, not a rollback to run blind.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint).

DO $rb$
BEGIN
  RAISE NOTICE '864 rollback: no-op on purpose - re-granting anon write access to the PostGIS catalog views is not an undo, it is a regression';
END
$rb$;
