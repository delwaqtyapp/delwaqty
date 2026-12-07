-- 1015: where a rollback says so.
--
-- A rollback deliberately keeps its migration's registry row, because the row is
-- the record that the migration ran here and because deleting it would not make
-- the file applicable again: the applier refuses anything at or below the
-- registry high-water, which a rollback never lowers. See
-- docs/migration-deployment.md, "Rolling back a migration".
--
-- The consequence is that the registry cannot answer "is this fix still in the
-- database". After a rollback the row still says applied, the file still matches
-- the text the row kept, and the objects are gone. This table is the only place
-- that can say otherwise, and tool/apply_migration.py prints what it finds here
-- on every run rather than only when the rolled-back version is in the file list,
-- because the run that follows a rollback usually applies files that have
-- nothing to do with it.
--
-- A rollback writes its own record as its last statement, inside its own
-- transaction, so the record and the schema change commit together. A database
-- that has never run this migration has no records and the applier treats the
-- absent table as "no rollbacks recorded" rather than as an error.

CREATE TABLE IF NOT EXISTS supabase_migrations.rollback_records (
    version        text        PRIMARY KEY,
    rolled_back_at timestamptz NOT NULL DEFAULT now(),
    reason         text        NOT NULL,
    operator       text        NOT NULL DEFAULT current_user
);

COMMENT ON TABLE supabase_migrations.rollback_records IS
    'One row per rolled-back migration. The registry row stays, so this is what '
    'says a migration''s effects are no longer in the database. Written by the '
    'rollback file itself, inside its own transaction.';

COMMENT ON COLUMN supabase_migrations.rollback_records.reason IS
    'Why the rollback was run, in the rollback file''s own words.';
