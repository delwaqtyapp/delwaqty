-- 1346: drop the substituted design's leftover unit_kind check from public.product_selling_units.
--
-- ONE STATEMENT, AND WHY IT IS ONLY ONE. Production carries two constraints on unit_kind with
-- different allowed sets, both contype 'c' and both convalidated, so every row must satisfy both:
--   product_selling_units_unit_kind_check  unit_kind IN ('piece','kg')                       <- this file drops it
--   product_selling_units_unit_kind_chk    unit_kind IN ('weight','money','bundle','piece','pack','carton','liter')
-- Their intersection is 'piece' alone. So the table can hold 'piece' and nothing else: weight,
-- money, bundle, pack, carton and liter are refused by the second check, and 'kg' is refused by
-- the first. 704's contract is inert on production in both directions, measured read-only on
-- production 2026-12-10 17:50:36 EET, not inferred.
--
-- Where the leftover came from, read from the tree rather than guessed: 910_704_repair_align_prod.sql
-- drops and re-adds kind_value_chk (:395-:397), unit_kind_chk (:423-:425), weight_ladder_chk (:430)
-- and money_ladder_chk (:437), and never mentions unit_kind_check. The repair installed the real
-- contract beside the old check instead of replacing it. The two-value set is the substituted
-- design's (ADR-177), which production carried in place of 704 before the repair.
--
-- WHY THE OTHER FOUR CHECKS ARE LEFT ALONE. product_selling_units_unit_kind_chk is redundant, not
-- contradictory: its seven values are a subset of what product_selling_units_kind_value_chk
-- already permits, so it refuses nothing the table would otherwise accept. A redundant constraint
-- is harmless, and dropping it in this file would mix a tidy-up into a fix, so that a repair that
-- breaks something reads as a repair that broke something. If it is ever removed it gets its own
-- migration, its own reason and its own rehearsal. kind_value_chk, weight_ladder_chk and
-- money_ladder_chk are the contract itself and are not touched.
--
-- FORWARD-ONLY, AND NOTHING ELSE MOVES. The 704 registry row is not deleted, no other constraint is
-- altered, no column, policy, grant or function is touched. This file is safe to re-apply: if the
-- constraint is already gone it records that it found nothing and does nothing, because a partial
-- apply is exactly the case where a re-apply happens and a file that refuses to re-apply turns a
-- half-applied repair into a manual fix under pressure.
--
-- THE BACKUP IS THE ROLLBACK'S SOURCE. Before the drop, the constraint's definition is read from
-- the catalog and written to public._1346_constraint_before with the time it was read. The rollback
-- restores from that row and falls back to the pinned definition it carries, so the constraint can
-- come back even if the backup table is missing.
--
-- Tree: master df6c4a83c (2026-12-10 17:17:55). Number 1346, allocated by the keeper at 2026-12-10
-- 17:52 EET against tree top 1345 and production's applied high-water 1290, with no 1346 file on
-- any pushed ref at that moment.

-- No top-level BEGIN/COMMIT: tool/apply_migration.py wraps every file in one transaction
-- (the advisory lock, the registry re-check, the file, the registry row, COMMIT), and a second
-- BEGIN inside that is the shape the txn lint refuses.

CREATE TABLE IF NOT EXISTS public._1346_constraint_before (
  captured_at     timestamptz NOT NULL DEFAULT now(),
  schema_name     text        NOT NULL,
  table_name      text        NOT NULL,
  constraint_name text        NOT NULL,
  definition      text        NOT NULL,
  validated       boolean     NOT NULL,
  PRIMARY KEY (constraint_name, captured_at)
);

COMMENT ON TABLE public._1346_constraint_before IS
  '1346: the definition of the constraint this migration drops, read from the catalog before the '
  'drop so the rollback can put it back. Kept rather than dropped because a rollback that cannot '
  'read it still works from its pinned copy, and because the row is the evidence of what production '
  'enforced at the moment of the repair.';

DO $m$
DECLARE
  v_definition text;
  v_validated  boolean;
BEGIN
  SELECT pg_catalog.pg_get_constraintdef(c.oid), c.convalidated
    INTO v_definition, v_validated
    FROM pg_catalog.pg_constraint c
   WHERE c.conrelid = 'public.product_selling_units'::regclass
     AND c.conname  = 'product_selling_units_unit_kind_check';

  IF v_definition IS NULL THEN
    RAISE NOTICE '1346: product_selling_units_unit_kind_check is not on public.product_selling_units; nothing to drop. This is the re-apply case or the already-repaired case, and both are a success rather than a failure.';
    RETURN;
  END IF;

  INSERT INTO public._1346_constraint_before
         (schema_name, table_name, constraint_name, definition, validated)
  VALUES ('public', 'product_selling_units', 'product_selling_units_unit_kind_check',
          v_definition, v_validated)
  ON CONFLICT DO NOTHING;

  EXECUTE 'ALTER TABLE public.product_selling_units DROP CONSTRAINT product_selling_units_unit_kind_check';

  RAISE NOTICE '1346: dropped product_selling_units_unit_kind_check (validated=%). Its definition is recorded in public._1346_constraint_before: %', v_validated, v_definition;
END
$m$;

-- POSTCHECK. It reads the catalog, not the statement above: a drop that reported success and left
-- the constraint behind would pass a check written from the file's own intention.
DO $p$
DECLARE
  v_left   text;
  v_seven  boolean;
  v_backup integer;
BEGIN
  SELECT pg_catalog.pg_get_constraintdef(c.oid)
    INTO v_left
    FROM pg_catalog.pg_constraint c
   WHERE c.conrelid = 'public.product_selling_units'::regclass
     AND c.conname  = 'product_selling_units_unit_kind_check';

  IF v_left IS NOT NULL THEN
    RAISE EXCEPTION USING
      ERRCODE = '55000',
      MESSAGE = pg_catalog.format('1346 postcheck: product_selling_units_unit_kind_check is still on the table (%s). The drop did not happen and the table can still store only ''piece''.', v_left),
      HINT = 'Do not edit this migration to skip the check. Read why the drop did not apply - a lock, a dependent object, or a search_path that resolved the wrong table - and fix that.';
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM pg_catalog.pg_constraint c
     WHERE c.conrelid = 'public.product_selling_units'::regclass
       AND c.conname  = 'product_selling_units_unit_kind_chk'
  ) INTO v_seven;

  IF NOT v_seven THEN
    RAISE EXCEPTION USING
      ERRCODE = '55000',
      MESSAGE = '1346 postcheck: product_selling_units_unit_kind_chk is gone too. This file drops one constraint by name and must never remove the seven-value one; something else removed it.',
      HINT = 'Restore it from 910_704_repair_align_prod.sql before going further. A table with no unit_kind constraint accepts any string, which is worse than the defect this migration repairs.';
  END IF;

  SELECT count(*) INTO v_backup
    FROM public._1346_constraint_before
   WHERE constraint_name = 'product_selling_units_unit_kind_check';

  IF v_backup = 0 THEN
    RAISE NOTICE '1346 postcheck: the constraint was already absent, so no definition was recorded. Nothing to restore and nothing was lost.';
  ELSE
    RAISE NOTICE '1346 postcheck: constraint absent, seven-value constraint present, % definition(s) recorded for the rollback.', v_backup;
  END IF;
END
$p$;
