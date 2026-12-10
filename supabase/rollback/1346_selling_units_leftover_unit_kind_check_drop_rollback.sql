-- Rollback for 1346: put product_selling_units_unit_kind_check back.
--
-- This restores the constraint that 1346 dropped, and nothing else. It reads the definition the
-- migration recorded before the drop and falls back to the pinned copy below, so a rollback still
-- works on a database where the backup row is missing - which is the state after a re-apply, and
-- the state a restore from a dump taken before 1346 leaves behind.
--
-- The pinned definition is the one production carried at 2026-12-10 17:50:36 EET:
--   CHECK ((unit_kind = ANY (ARRAY['piece'::text, 'kg'::text])))
-- Restoring it restores the defect as well, which is the point of a rollback: it puts the database
-- back where it was, and the forward fix is re-applied afterwards rather than patched around.
--
-- The backup table is dropped at the end. It exists to carry one definition across one migration,
-- and a rollback that leaves a scratch table behind is a rollback that needs a second rollback.
--
-- NO TRANSACTION OF ITS OWN. The runner opens the transaction and owns it: a file that issues its
-- own BEGIN;/COMMIT; closes the runner's transaction early and leaves everything after it outside
-- one, which is the defect the runner exists to end. Do not add them back, and do not hand-run this
-- as its own transaction - tool/check_rollback_file.py refuses it if you do.


DO $r$
DECLARE
  v_definition text;
  v_exists     boolean;
  v_offenders  bigint;
  v_kinds      text;
BEGIN
  SELECT c.definition
    INTO v_definition
    FROM public._1346_constraint_before c
   WHERE c.constraint_name = 'product_selling_units_unit_kind_check'
   ORDER BY c.captured_at DESC
   LIMIT 1;

  IF v_definition IS NULL THEN
    v_definition := 'CHECK ((unit_kind = ANY (ARRAY[''piece''::text, ''kg''::text])))';
    RAISE NOTICE '1346 rollback: no recorded definition; restoring the pinned one: %', v_definition;
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM pg_catalog.pg_constraint c
     WHERE c.conrelid = 'public.product_selling_units'::regclass
       AND c.conname  = 'product_selling_units_unit_kind_check'
  ) INTO v_exists;

  IF v_exists THEN
    RAISE NOTICE '1346 rollback: product_selling_units_unit_kind_check is already present; nothing to restore.';
    RETURN;
  END IF;

  -- THE REHEARSAL FOUND THIS, AND IT IS A PROPERTY OF THE CHANGE RATHER THAN A DEFECT IN THIS
  -- FILE: once 1346 has been used, the table holds unit_kinds the old constraint refuses, so
  -- restoring the constraint cannot succeed and must not appear to. Adding it and letting
  -- Postgres raise "violated by some row" tells the operator that something is wrong without
  -- telling them what to do, which is the shape of a control that says no and names no door.
  SELECT count(*), string_agg(DISTINCT unit_kind, ', ' ORDER BY unit_kind)
    INTO v_offenders, v_kinds
    FROM public.product_selling_units s
   WHERE NOT (s.unit_kind = ANY (ARRAY['piece'::text, 'kg'::text]));

  IF v_offenders > 0 THEN
    RAISE EXCEPTION USING
      ERRCODE = '55000',
      MESSAGE = pg_catalog.format('1346 rollback: refusing to restore product_selling_units_unit_kind_check. %s row(s) carry unit_kind outside (%s) - kinds present: %s - and the constraint this rollback restores is the defect 1346 removed. Restoring it would fail on those rows, and adding it NOT VALID would report the table as protected while those rows keep their kinds.',
        v_offenders, '''piece'', ''kg''', v_kinds),
      HINT = 'There are three honest doors and no fourth: (1) decide what those rows should be and change them deliberately in a migration of their own, then re-run this rollback; (2) accept that 1346 cannot be rolled back once by-weight, by-money, by-pack or by-carton rows exist, and record that in the ledger as a one-way door rather than discovering it under pressure; (3) restore from a dump taken before 1346. Do not add the constraint NOT VALID to make this command succeed.';
  END IF;

  EXECUTE pg_catalog.format(
    'ALTER TABLE public.product_selling_units ADD CONSTRAINT product_selling_units_unit_kind_check %s',
    v_definition);
  RAISE NOTICE '1346 rollback: restored product_selling_units_unit_kind_check as %', v_definition;
END
$r$;

DROP TABLE IF EXISTS public._1346_constraint_before;

DO $c$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_constraint c
     WHERE c.conrelid = 'public.product_selling_units'::regclass
       AND c.conname  = 'product_selling_units_unit_kind_check'
  ) THEN
    RAISE EXCEPTION USING
      ERRCODE = '55000',
      MESSAGE = '1346 rollback postcheck: product_selling_units_unit_kind_check is not on the table after the restore. The rollback did not do what it says it did.',
      HINT = 'The likely cause is a search_path that resolved a different product_selling_units, or a role that cannot alter the table. Do not report this rollback as run.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM pg_catalog.pg_constraint c
     WHERE c.conrelid = 'public.product_selling_units'::regclass
       AND c.conname  = 'product_selling_units_unit_kind_chk'
  ) THEN
    RAISE NOTICE '1346 rollback: seven-value constraint still present, as it should be; the rollback restores only what the migration dropped.';
  ELSE
    RAISE NOTICE '1346 rollback: the seven-value constraint is absent. That is not this rollback''s doing - it never touched it - and it needs its own investigation.';
  END IF;
END
$c$;

