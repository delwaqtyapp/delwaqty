-- 1308_applied_below_high_water_record.sql
-- The home of the record the applier writes when it is allowed to apply a file below the
-- registry's high-water.
--
-- WHY A TABLE AND NOT A LOG LINE. tool/apply_migration.py refuses any file whose number is at
-- or below the registry's high-water, with no override, so a migration cut early and merged
-- late is permanently unappliable and renumbering is the only way out. The change that lifts
-- that refusal makes membership the test and the mark a warning, and adds a one-file opt-in,
-- --allow-gap-fill, for the late arrival. An opt-in that leaves no trace is worse than the
-- refusal it replaces: the next reader sees a registry row with a number below everything
-- around it and nothing that says a person chose that. A NOTICE on a terminal is not a record,
-- and neither is a line in a run log nobody keeps.
--
-- So the applier writes one row here, inside the same transaction as the migration and its
-- registry row: the record and the apply commit together or neither does, which is the same
-- guarantee the registry row already has. The registry row itself is not touched. That table
-- belongs to the Supabase CLI, it has three columns, and a marker in `name` would break the
-- CLI's own reading of it.
--
-- WHAT EACH COLUMN IS FOR.
--   id          a surrogate key, GENERATED ALWAYS AS IDENTITY, and the primary key. It carries
--               no meaning. The record is append-only: two rows for one version are two events,
--               not a contradiction. `version` alone was the primary key in the first version of
--               this file, and that turned a second gap-fill of the same file - after a rollback,
--               say - into an apply that could not commit, because the record refused the write
--               and the migration rolled back with it. A record of who chose an order is history,
--               and history appends.
--   version     the registry version the row is about. NOT NULL, indexed together with
--               applied_at so one file's history reads in order, and deliberately not unique.
--   name        the file stem, so the record can be read without the tree it came from.
--   high_water  the mark the file landed BELOW, read inside the same transaction under the
--               applier's advisory lock. A record that names a stale number is not a record.
--   applied_at  when the transaction committed, from the server's clock.
--   applied_by  the database role that ran it. This is the connection, not the person.
--   reason      the person, in their own words, passed as --gap-fill-reason. NOT NULL with a
--               CHECK that refuses an empty or whitespace-only value: a gap that can be filled
--               without a sentence is a gap that gets filled without one.
--
-- THE SCHEMA. This table lives in supabase_migrations, which the CLI owns. This file does not
-- create that schema: a database without it has never been advanced by the CLI or by
-- tool/apply_migration.py, and creating it here would make an empty database look like an
-- initialised one. It refuses instead, and says which state it found.
--
-- WHAT THIS FILE DOES NOT DO. It does not write the registry, does not grant anything to a
-- client role, and does not touch any other object. It is a new table and nothing else.

DO $guard$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_namespace WHERE nspname = 'supabase_migrations') THEN
    RAISE EXCEPTION 'REFUSED_1308: the supabase_migrations schema is absent. That schema is the registry''s, created by the Supabase CLI or by the applier''s bootstrap; a database without it has never been advanced by either, and this file will not make one look initialised. Apply the chain from the beginning.';
  END IF;
END
$guard$;

CREATE TABLE IF NOT EXISTS supabase_migrations.applied_below_high_water (
  id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  version     text NOT NULL,
  name        text NOT NULL,
  high_water  bigint NOT NULL,
  applied_at  timestamptz NOT NULL DEFAULT now(),
  applied_by  text NOT NULL DEFAULT current_user,
  reason      text NOT NULL CHECK (btrim(reason) <> '')
);

-- One file can be gap-filled more than once - applied, rolled back, applied again - and each of
-- those is a separate decision by a separate person at a separate time. The index is what makes
-- that history readable in order; it is not unique, and it must not be.
CREATE INDEX IF NOT EXISTS applied_below_high_water_version_idx
  ON supabase_migrations.applied_below_high_water (version, applied_at DESC);

COMMENT ON TABLE supabase_migrations.applied_below_high_water IS
  'One row per gap-fill apply of a migration below the registry high-water, with --allow-gap-fill. Append-only: a file applied, rolled back and applied again has one row per apply. Written by tool/apply_migration.py inside the same transaction as the migration and its registry row. The reason column is the person who chose that order; applied_by is only the database role.';

COMMENT ON COLUMN supabase_migrations.applied_below_high_water.reason IS
  'Who chose this order and why, in their own words. Required, and an empty value is refused.';

-- A new table in this schema inherits whatever default privileges the schema carries, and this
-- database has default ACLs that grant writes on new tables. Nothing outside the applier has any
-- business reading or writing this record, so the grants are removed explicitly rather than
-- inherited and hoped about.
REVOKE ALL ON TABLE supabase_migrations.applied_below_high_water FROM PUBLIC;
DO $revoke$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
    EXECUTE 'REVOKE ALL ON TABLE supabase_migrations.applied_below_high_water FROM anon';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
    EXECUTE 'REVOKE ALL ON TABLE supabase_migrations.applied_below_high_water FROM authenticated';
  END IF;
END
$revoke$;

-- What exists afterwards is what this file meant, or it fails here.
DO $post$
DECLARE
  v_missing text;
  v_bad text;
BEGIN
  SELECT string_agg(c, ', ') INTO v_missing
    FROM unnest(ARRAY['id','version','name','high_water','applied_at','applied_by','reason']) c
   WHERE NOT EXISTS (
     SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'supabase_migrations'
        AND table_name = 'applied_below_high_water'
        AND column_name = c);
  IF v_missing IS NOT NULL THEN
    RAISE EXCEPTION 'REFUSED_1308: the table exists but is missing column(s) %. It was created by something else, and this file will not use a record it does not understand.', v_missing;
  END IF;

  SELECT string_agg(format('%s is %s', column_name, data_type), ', ') INTO v_bad
    FROM information_schema.columns
   WHERE table_schema = 'supabase_migrations'
     AND table_name = 'applied_below_high_water'
     AND ((column_name = 'id'         AND data_type <> 'bigint')
       OR (column_name = 'version'    AND data_type <> 'text')
       OR (column_name = 'name'       AND data_type <> 'text')
       OR (column_name = 'high_water' AND data_type <> 'bigint')
       OR (column_name = 'applied_at' AND data_type <> 'timestamp with time zone')
       OR (column_name = 'applied_by' AND data_type <> 'text')
       OR (column_name = 'reason'     AND data_type <> 'text'));
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'REFUSED_1308: a column has the wrong type (%). The applier writes these six values; a type it cannot write is a record it cannot keep.', v_bad;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint c
     WHERE c.conrelid = 'supabase_migrations.applied_below_high_water'::regclass
       AND c.contype = 'p'
       AND c.conkey = (SELECT ARRAY[a.attnum]::smallint[]
                         FROM pg_attribute a
                        WHERE a.attrelid = c.conrelid
                          AND a.attname = 'id'
                          AND NOT a.attisdropped)
  ) THEN
    RAISE EXCEPTION 'REFUSED_1308: the primary key is not the surrogate id column. The record is append-only; a primary key on version makes a second gap-fill of one file an apply that cannot commit.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_constraint c
     WHERE c.conrelid = 'supabase_migrations.applied_below_high_water'::regclass
       AND c.contype IN ('u','p')
       AND c.conkey = (SELECT ARRAY[a.attnum]::smallint[]
                         FROM pg_attribute a
                        WHERE a.attrelid = c.conrelid
                          AND a.attname = 'version'
                          AND NOT a.attisdropped)
  ) OR EXISTS (
    SELECT 1 FROM pg_index i
     WHERE i.indrelid = 'supabase_migrations.applied_below_high_water'::regclass
       AND i.indisunique
       AND i.indnatts = 1
       AND (SELECT a.attname FROM pg_attribute a
             WHERE a.attrelid = i.indrelid AND a.attnum = i.indkey[0]) = 'version'
  ) THEN
    RAISE EXCEPTION 'REFUSED_1308: version carries a unique constraint or a unique index, so a second gap-fill of the same file could not be recorded.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_index i
     WHERE i.indrelid = 'supabase_migrations.applied_below_high_water'::regclass
       AND NOT i.indisunique
       AND i.indnkeyatts = 2
       AND (SELECT a.attname FROM pg_attribute a
             WHERE a.attrelid = i.indrelid AND a.attnum = i.indkey[0]) = 'version'
       AND (SELECT a.attname FROM pg_attribute a
             WHERE a.attrelid = i.indrelid AND a.attnum = i.indkey[1]) = 'applied_at'
  ) THEN
    RAISE EXCEPTION 'REFUSED_1308: the (version, applied_at) index is missing, so one file''s history does not read in order.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid = 'supabase_migrations.applied_below_high_water'::regclass
       AND contype = 'c'
       AND pg_get_constraintdef(oid) LIKE '%btrim(reason)%'
  ) THEN
    RAISE EXCEPTION 'REFUSED_1308: the CHECK that refuses an empty reason is not there. A gap filled with no sentence is the thing this table exists to prevent.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM unnest(ARRAY['anon','authenticated']) r
     WHERE EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r)
       AND has_table_privilege(r, 'supabase_migrations.applied_below_high_water',
                               'INSERT, UPDATE, DELETE, TRUNCATE')
  ) THEN
    RAISE EXCEPTION 'REFUSED_1308: a client role still holds write privilege on the record. Nothing outside the applier writes this table.';
  END IF;
END
$post$;
