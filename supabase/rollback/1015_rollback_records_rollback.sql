-- 1015 rollback: stop recording rollbacks, and discard the records with it.
--
-- This is the one rollback whose own record cannot survive it: the table it
-- drops is where records live. Dropping it destroys every record of every
-- rollback this database has run, which is the only evidence that a rolled-back
-- fix is not in effect. That is why the file says so here rather than doing it
-- quietly, and why the drop is conditional on the table existing.
--
-- It does NOT touch supabase_migrations.schema_migrations. The 1015 row stays,
-- on purpose: deleting it would not make 1015 applicable again (the applier
-- refuses anything at or below the registry high-water) and would discard the
-- record that it ran here.

DO $rb1015$
BEGIN
    IF to_regclass('supabase_migrations.rollback_records') IS NULL THEN
        RAISE NOTICE '1015 rollback: supabase_migrations.rollback_records is already gone; nothing to do';
        RETURN;
    END IF;

    DROP TABLE supabase_migrations.rollback_records;

    RAISE NOTICE '1015 rollback: supabase_migrations.rollback_records dropped, and with it every rollback record this database held. The 1015 registry row stays, on purpose. See docs/migration-deployment.md, "Rolling back a migration".';
END
$rb1015$;
