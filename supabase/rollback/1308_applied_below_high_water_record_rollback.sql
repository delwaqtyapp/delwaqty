-- 1308_applied_below_high_water_record_rollback.sql
-- Drops the gap-fill record table, which is the state 1308 found.
--
-- IT REFUSES WHILE THE TABLE HOLDS ROWS, and that is the point rather than a limitation. Every
-- row in it is the only record of a migration that was applied below the registry high-water,
-- and the reason column is a person's sentence explaining why that order was chosen. A rollback
-- that deletes the record of a decision is not a rollback; it is a second decision, and it is
-- not this file's to make. An empty table is a different matter and drops cleanly.

DO $guard$
DECLARE
  v_n bigint;
BEGIN
  IF to_regclass('supabase_migrations.applied_below_high_water') IS NULL THEN
    RAISE EXCEPTION 'ROLLBACK_1308_REFUSED: supabase_migrations.applied_below_high_water is absent, so there is nothing to drop';
  END IF;

  SELECT count(*) INTO v_n FROM supabase_migrations.applied_below_high_water;
  IF v_n > 0 THEN
    RAISE EXCEPTION 'ROLLBACK_1308_REFUSED: the table holds % row(s). Each one is the only record of a migration applied below the high-water, with the reason a person wrote. Dropping it would delete that record, and that is a data decision rather than a rollback. Read the rows, decide what they should say, and delete them deliberately.', v_n;
  END IF;
END
$guard$;

DROP TABLE supabase_migrations.applied_below_high_water;

DO $post$
BEGIN
  IF to_regclass('supabase_migrations.applied_below_high_water') IS NOT NULL THEN
    RAISE EXCEPTION 'ROLLBACK_1308_REFUSED: the table is still present after the drop';
  END IF;
END
$post$;
