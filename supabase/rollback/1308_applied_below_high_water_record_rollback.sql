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

  -- THE LOCK, THEN THE COUNT, THEN THE DROP, IN ONE BLOCK. A count followed by a DROP in a
  -- separate statement is a check that can be overtaken: an INSERT that commits in the gap is
  -- destroyed with the table, silently, and the row it destroys is the only record of a
  -- below-high-water apply with the reason a person wrote. ACCESS EXCLUSIVE is the lock DROP
  -- TABLE would take anyway; taking it first means the count is read under it, and nothing can
  -- be added between the two. This is one transaction whatever runs the file, so the lock holds
  -- from here to the drop.
  LOCK TABLE supabase_migrations.applied_below_high_water IN ACCESS EXCLUSIVE MODE;

  SELECT count(*) INTO v_n FROM supabase_migrations.applied_below_high_water;
  IF v_n > 0 THEN
    RAISE EXCEPTION 'ROLLBACK_1308_REFUSED: the table holds % row(s). Each one is the only record of a migration applied below the high-water, with the reason a person wrote. Dropping it would delete that record, and that is a data decision rather than a rollback. Read the rows, decide what they should say, and delete them deliberately.', v_n;
  END IF;

  DROP TABLE supabase_migrations.applied_below_high_water;
END
$guard$;

DO $post$
BEGIN
  IF to_regclass('supabase_migrations.applied_below_high_water') IS NOT NULL THEN
    RAISE EXCEPTION 'ROLLBACK_1308_REFUSED: the table is still present after the drop';
  END IF;
END
$post$;
