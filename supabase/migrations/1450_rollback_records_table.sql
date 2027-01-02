-- 1450: supabase_migrations.rollback_records - the table every rollback writes to and no database has.
--
-- THE DEFECT. Since 1381 every rollback in this tree ends with the same guarded block: if
-- supabase_migrations.rollback_records exists, insert a row naming the version that was rolled back and why.
-- No migration in this tree creates that table, and no other file creates it either - not a tool, not a
-- script. Measured on the running database rather than inferred from the tree, because a rebuilt chain
-- cannot answer this: at the 2027-01-02 09:00 production read (project bttnlkmwhorjamzemwda, read-only)
-- `to_regclass('supabase_migrations.rollback_records')` returned NULL and no table whose name matches
-- '%rollback%' exists in any schema. So on production that block has been a silent skip, and
-- `tool/check_rollback_file.py --require-record` has been a check on source text - it can prove an INSERT is
-- written and cannot prove one ran.
--
-- THE COLLISION RISK, stated here so the next reader does not have to rediscover it. supabase_migrations is a
-- schema Supabase manages, and this file adds a table to it. If Supabase ever ships its own
-- rollback_records with a different shape, ours is already there and the collision is ours to resolve:
-- read the columns the rollbacks write - version, reason, rolled_back_at, operator - before assuming this
-- file won. The table is additive and names nothing Supabase owns.
--
-- WHAT THIS DOES NOT DO. It writes no rows. It grants nothing: no GRANT to PUBLIC, anon or authenticated,
-- and RLS is enabled with no policies, so only the table's owner - the role the rollbacks run as - can read
-- or write it. Rollback files keep their `to_regclass` guard, which is now always true where this migration
-- has run; the guard stays because an older database may run a newer rollback file before this reaches it.
--
-- No BEGIN;/COMMIT; (the applier wraps the batch).

CREATE TABLE IF NOT EXISTS supabase_migrations.rollback_records (
  version        text        NOT NULL PRIMARY KEY,
  reason         text        NOT NULL,
  rolled_back_at timestamptz NOT NULL DEFAULT now(),
  operator       text        NOT NULL DEFAULT current_user
);

ALTER TABLE supabase_migrations.rollback_records ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE supabase_migrations.rollback_records FROM PUBLIC;
REVOKE ALL ON TABLE supabase_migrations.rollback_records FROM anon, authenticated;

COMMENT ON TABLE supabase_migrations.rollback_records IS
  '1450: one row per rollback that ran. supabase_migrations.schema_migrations keeps the version row after a rollback, so this is the only place that says a fix is gone. Written by the guarded block at the end of each rollback file.';
COMMENT ON COLUMN supabase_migrations.rollback_records.version IS
  'The migration number that was rolled back, as the rollback file writes it (e.g. 1449). Primary key: a second rollback of the same version updates the row rather than adding one.';
COMMENT ON COLUMN supabase_migrations.rollback_records.rolled_back_at IS
  'When the rollback ran. Updated by the ON CONFLICT DO UPDATE in the rollback block, so it is the newest run.';
COMMENT ON COLUMN supabase_migrations.rollback_records.operator IS
  'current_user at the moment of the rollback, i.e. the role the runner connected as.';

-- Postcheck: the table exists with the four columns the rollbacks write, RLS is on, it starts empty, and a
-- client role holds no privilege on it. Each of those is a way this migration could be wrong while the
-- CREATE above succeeded.
DO $post$
DECLARE
  v_cols int;
  v_rows bigint;
BEGIN
  IF to_regclass('supabase_migrations.rollback_records') IS NULL THEN
    RAISE EXCEPTION '1450 postcheck: supabase_migrations.rollback_records was not created';
  END IF;

  SELECT count(*) INTO v_cols
    FROM information_schema.columns
   WHERE table_schema = 'supabase_migrations'
     AND table_name = 'rollback_records'
     AND column_name IN ('version','reason','rolled_back_at','operator');
  IF v_cols <> 4 THEN
    RAISE EXCEPTION '1450 postcheck: the table has % of the four columns the rollbacks write', v_cols;
  END IF;

  IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid = 'supabase_migrations.rollback_records'::regclass) THEN
    RAISE EXCEPTION '1450 postcheck: RLS is not enabled on rollback_records';
  END IF;

  IF has_table_privilege('anon', 'supabase_migrations.rollback_records', 'INSERT')
     OR has_table_privilege('authenticated', 'supabase_migrations.rollback_records', 'INSERT')
     OR has_table_privilege('anon', 'supabase_migrations.rollback_records', 'SELECT')
     OR has_table_privilege('authenticated', 'supabase_migrations.rollback_records', 'SELECT') THEN
    RAISE EXCEPTION '1450 postcheck: a client role can reach rollback_records';
  END IF;

  EXECUTE 'SELECT count(*) FROM supabase_migrations.rollback_records' INTO v_rows;
  IF v_rows <> 0 THEN
    RAISE EXCEPTION '1450 postcheck: this migration writes no rows, but the table holds %', v_rows;
  END IF;

  RAISE NOTICE '1450 postcheck: rollback_records created, four columns, RLS on, 0 rows, no client privilege';
END $post$;
