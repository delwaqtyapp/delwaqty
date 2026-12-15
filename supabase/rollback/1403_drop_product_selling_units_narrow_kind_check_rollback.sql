-- Rollback for 1403_drop_product_selling_units_narrow_kind_check.sql
-- (re-cut of #1738's 1346 rollback): put
-- product_selling_units_unit_kind_check back.
--
-- This restores the constraint that 1403 dropped, and nothing else. It
-- reads the definition the migration recorded before the drop and falls
-- back to the pinned copy below, so a rollback still works on a
-- database where the backup row (or the backup table) is missing -
-- which is the state after a re-apply, and the state a restore from a
-- dump taken before 1403 leaves behind.
--
-- The pinned definition is the one production carried at
-- 2026-12-15 18:29 EET (resume-1822/measure1822-pre.json):
--   CHECK ((unit_kind = ANY (ARRAY['piece'::text, 'kg'::text])))
-- Restoring it restores the defect as well, which is the point of a
-- rollback: it puts the database back where it was, and the forward fix
-- is re-applied afterwards rather than patched around.
--
-- The recorded definition may instead be the chain shape (the
-- seven-kind duplicate 704's inline CHECK auto-names to this
-- constraint): 1403 drops either measured shape and records which.
-- The offender refusal below is keyed to the recorded definition -
-- restoring the narrow shape refuses over rows outside (piece, kg),
-- restoring the seven-kind shape refuses over rows outside the seven -
-- and an unrecognised recorded definition refuses outright rather than
-- being executed blind.
--
-- The backup table is dropped at the end. It exists to carry one
-- definition across one migration, and a rollback that leaves a scratch
-- table behind is a rollback that needs a second rollback.

DO $r$
DECLARE
  v_definition text;
  v_present    text;
  v_offenders  bigint;
  v_kinds      text;
BEGIN
  IF to_regclass('public._1403_constraint_before') IS NOT NULL THEN
    SELECT c.definition
      INTO v_definition
      FROM public._1403_constraint_before c
     WHERE c.constraint_name = 'product_selling_units_unit_kind_check'
     ORDER BY c.captured_at DESC
     LIMIT 1;
  END IF;

  IF v_definition IS NULL THEN
    v_definition := 'CHECK ((unit_kind = ANY (ARRAY[''piece''::text, ''kg''::text])))';
    RAISE NOTICE '1403 rollback: no recorded definition; restoring the pinned one: %', v_definition;
  END IF;

  SELECT pg_catalog.pg_get_constraintdef(c.oid)
    INTO v_present
    FROM pg_catalog.pg_constraint c
   WHERE c.conrelid = 'public.product_selling_units'::regclass
     AND c.conname  = 'product_selling_units_unit_kind_check';

  IF v_present IS NOT NULL THEN
    -- Already present is only "nothing to restore" when what stands is
    -- the shape this rollback would have restored. A present constraint
    -- with a different definition is drift wearing the rollback's name:
    -- reporting success here would drop the backup evidence below and
    -- leave a shape nobody measured standing as if restored.
    IF v_present <> v_definition THEN
      RAISE EXCEPTION USING
        ERRCODE = '55000',
        MESSAGE = pg_catalog.format('1403 rollback: product_selling_units_unit_kind_check is present but carries definition %s, not the recorded definition %s this rollback restores. Refusing to report success over a shape nobody measured.', v_present, v_definition),
        HINT = 'Read the catalog and public._1403_constraint_before, decide which measured shape this database should carry, and record that decision before re-running. The backup table is left in place.';
    END IF;
    RAISE NOTICE '1403 rollback: product_selling_units_unit_kind_check is already present with the recorded definition; nothing to restore.';
    RETURN;
  END IF;

  -- Once 1403 has been used, the table holds unit_kinds the restored
  -- constraint refuses, so restoring it cannot succeed and must not
  -- appear to. Adding it and letting Postgres raise "violated by some
  -- row" tells the operator that something is wrong without telling
  -- them what to do, which is the shape of a control that says no and
  -- names no door. The offender set is keyed to the recorded
  -- definition: only the two shapes 1403 measured are restorable.
  IF v_definition = 'CHECK ((unit_kind = ANY (ARRAY[''piece''::text, ''kg''::text])))' THEN
    SELECT count(*), string_agg(DISTINCT unit_kind, ', ' ORDER BY unit_kind)
      INTO v_offenders, v_kinds
      FROM public.product_selling_units s
     WHERE NOT (s.unit_kind = ANY (ARRAY['piece'::text, 'kg'::text]));
  ELSIF v_definition = 'CHECK ((unit_kind = ANY (ARRAY[''weight''::text, ''money''::text, ''bundle''::text, ''piece''::text, ''pack''::text, ''carton''::text, ''liter''::text])))' THEN
    SELECT count(*), string_agg(DISTINCT unit_kind, ', ' ORDER BY unit_kind)
      INTO v_offenders, v_kinds
      FROM public.product_selling_units s
     WHERE NOT (s.unit_kind = ANY (ARRAY['weight'::text, 'money'::text, 'bundle'::text, 'piece'::text, 'pack'::text, 'carton'::text, 'liter'::text]));
  ELSE
    RAISE EXCEPTION USING
      ERRCODE = '55000',
      MESSAGE = pg_catalog.format('1403 rollback: refusing to restore an unrecognised recorded definition: %s. 1403 measured exactly two shapes for product_selling_units_unit_kind_check (production narrow (piece, kg), chain seven-kind duplicate); anything else is drift, not a rollback source.', v_definition),
      HINT = 'Read public._1403_constraint_before and the catalog, decide which measured shape this database should return to, and record that decision before re-running.';
  END IF;

  IF v_offenders > 0 THEN
    RAISE EXCEPTION USING
      ERRCODE = '55000',
      MESSAGE = pg_catalog.format('1403 rollback: refusing to restore product_selling_units_unit_kind_check as %s. %s row(s) carry unit_kind the restored constraint refuses - kinds present: %s. Restoring it would fail on those rows, and adding it NOT VALID would report the table as protected while those rows keep their kinds.',
        v_definition, v_offenders, v_kinds),
      HINT = 'There are three honest doors and no fourth: (1) decide what those rows should be and change them deliberately in a migration of their own, then re-run this rollback; (2) accept that 1403 cannot be rolled back once rows exist that the restored shape refuses, and record that in the ledger as a one-way door rather than discovering it under pressure; (3) restore from a dump taken before 1403. Do not add the constraint NOT VALID to make this command succeed.';
  END IF;

  EXECUTE pg_catalog.format(
    'ALTER TABLE public.product_selling_units ADD CONSTRAINT product_selling_units_unit_kind_check %s',
    v_definition);
  RAISE NOTICE '1403 rollback: restored product_selling_units_unit_kind_check as %', v_definition;
END
$r$;

DROP TABLE IF EXISTS public._1403_constraint_before;

DO $c$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_constraint c
     WHERE c.conrelid = 'public.product_selling_units'::regclass
       AND c.conname  = 'product_selling_units_unit_kind_check'
       AND pg_catalog.pg_get_constraintdef(c.oid) IN (
         'CHECK ((unit_kind = ANY (ARRAY[''piece''::text, ''kg''::text])))',
         'CHECK ((unit_kind = ANY (ARRAY[''weight''::text, ''money''::text, ''bundle''::text, ''piece''::text, ''pack''::text, ''carton''::text, ''liter''::text])))'
       )
  ) THEN
    RAISE EXCEPTION USING
      ERRCODE = '55000',
      MESSAGE = '1403 rollback postcheck: product_selling_units_unit_kind_check is not on the table with a measured definition after the restore. The rollback did not do what it says it did.',
      HINT = 'The likely cause is a search_path that resolved a different product_selling_units, or a role that cannot alter the table. Do not report this rollback as run.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM pg_catalog.pg_constraint c
     WHERE c.conrelid = 'public.product_selling_units'::regclass
       AND c.conname  = 'product_selling_units_unit_kind_chk'
  ) THEN
    RAISE NOTICE '1403 rollback: seven-value constraint still present, as it should be; the rollback restores only what the migration dropped.';
  ELSE
    RAISE NOTICE '1403 rollback: the seven-value constraint is absent. That is not this rollback''s doing - it never touched it - and it needs its own investigation.';
  END IF;
END
$c$;
