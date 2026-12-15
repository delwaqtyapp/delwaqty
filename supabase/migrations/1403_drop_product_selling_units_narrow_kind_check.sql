-- 1403_drop_product_selling_units_narrow_kind_check.sql
--
-- Re-cut of #1661 (1306) and #1738 (1346) above the 1401 high-water,
-- landing after 1402 in the same series. Production carries two CHECK
-- constraints on public.product_selling_units.unit_kind with different
-- allowed sets, both validated, so every row must satisfy both:
--   product_selling_units_unit_kind_check  unit_kind IN ('piece','kg')   <- this file drops it
--   product_selling_units_unit_kind_chk    unit_kind IN ('weight','money','bundle','piece','pack','carton','liter')
-- Their intersection is 'piece' alone: weight, money, bundle, pack,
-- carton and liter are refused by the narrow check, and 'kg' is refused
-- by kind_value_chk (it has no 'kg' branch), so the table can store
-- exactly one kind. The narrow check is residue of the substituted 704
-- design; 910's repair installed the real contract beside it instead of
-- replacing it. Dropping it lets through nothing the seven-kind check
-- does not name: 'piece' is in the seven, and 'kg' stays refused by
-- kind_value_chk after this file, measured below.
--
-- LIVE MEASUREMENTS, production bttnlkmwhorjamzemwda, read-only,
-- 2026-12-15 18:29 EET (resume-1822/measure1822-pre.json +
-- redworld1822.json): the narrow check stands with definition
-- CHECK ((unit_kind = ANY (ARRAY['piece'::text, 'kg'::text]))), validated;
-- unit_kind_chk and kind_value_chk stand validated; rows 15, all 'piece',
-- zero rows outside the seven kinds; pg_depend dependents on the narrow
-- check 0. RED WORLD, proven live in a rolled-back transaction: weight
-- 250 g, weight 500 g and money 10 inserts are refused 23514 on
-- product_selling_units_unit_kind_check; 'kg' is refused 23514 on
-- product_selling_units_kind_value_chk.
--
-- Guards are #1661's (no row outside the seven kinds; the two checks
-- that stay must be present and validated before and after), the
-- pre-drop catalog backup is #1738's (the definition is read from the
-- catalog into public._1403_constraint_before before the drop, and the
-- rollback restores from that row, falling back to the pinned copy).
--
-- TWO MEASURED SHAPES, ONE NAME. The constraint name
-- product_selling_units_unit_kind_check carries the narrow (piece, kg)
-- definition on production (measured above) and the seven-kind
-- definition on a chain build, where 704's inline column CHECK
-- auto-names to it and 910 then adds unit_kind_chk beside it - the
-- chain therefore holds the seven-kind rule twice. The first CI run of
-- this series proved the chain shape by refusing on it (pgTAP job
-- 152707585968, 2026-12-15 18:35 EET). This file accepts exactly those
-- two definitions and refuses any other: the narrow one is the defect
-- and is dropped; the seven-kind one is a redundant duplicate of
-- unit_kind_chk and is dropped so chain and production converge on one
-- seven-kind check. Either way the backup records what was dropped and
-- the rollback restores that recorded definition.
--
-- No top-level BEGIN/COMMIT: the applier wraps every file in one
-- transaction and the txn lint refuses a second BEGIN inside it.

CREATE TABLE IF NOT EXISTS public._1403_constraint_before (
  captured_at     timestamptz NOT NULL DEFAULT now(),
  schema_name     text        NOT NULL,
  table_name      text        NOT NULL,
  constraint_name text        NOT NULL,
  definition      text        NOT NULL,
  validated       boolean     NOT NULL,
  PRIMARY KEY (constraint_name, captured_at)
);

ALTER TABLE public._1403_constraint_before ENABLE ROW LEVEL SECURITY;

COMMENT ON TABLE public._1403_constraint_before IS
  '1403: the definition of the constraint this migration drops, read from the catalog before the '
  'drop so the rollback can put it back. Kept rather than dropped because a rollback that cannot '
  'read it still works from its pinned copy, and because the row is the evidence of what production '
  'enforced at the moment of the repair.';

DO $guard$
DECLARE
  v_kinds text;
  v_n integer;
BEGIN
  IF to_regclass('public.product_selling_units') IS NULL THEN
    RAISE EXCEPTION 'REFUSED_1403: public.product_selling_units is absent, so there is nothing to change';
  END IF;

  SELECT count(*), string_agg(DISTINCT unit_kind, ', ' ORDER BY unit_kind)
    INTO v_n, v_kinds
    FROM public.product_selling_units
   WHERE unit_kind NOT IN ('weight','money','bundle','piece','pack','carton','liter');
  IF v_n > 0 THEN
    RAISE EXCEPTION 'REFUSED_1403: % row(s) carry a unit_kind the seven-kind check does not name (%). This file does not choose what happens to those rows; resolve them first.', v_n, v_kinds;
  END IF;

  -- The constraints this file leaves behind have to be there, validated,
  -- before the narrow one goes. Without them the column would end up
  -- with no kind vocabulary at all, which is worse than the state this
  -- file finds.
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid = 'public.product_selling_units'::regclass
       AND conname = 'product_selling_units_unit_kind_chk'
       AND contype = 'c' AND convalidated
  ) THEN
    RAISE EXCEPTION 'REFUSED_1403: product_selling_units_unit_kind_chk is absent or not validated. That is the kind vocabulary this file leaves in place; dropping the narrow check without it would leave unit_kind unconstrained. Stop and read the state.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid = 'public.product_selling_units'::regclass
       AND conname = 'product_selling_units_kind_value_chk'
       AND contype = 'c' AND convalidated
  ) THEN
    RAISE EXCEPTION 'REFUSED_1403: product_selling_units_kind_value_chk is absent or not validated. The wider kind list is only safe with the per-kind value rule in place; a kind with no value rule stores a rung nothing can price.';
  END IF;
END
$guard$;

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
    RAISE NOTICE '1403: product_selling_units_unit_kind_check is not on public.product_selling_units; nothing to drop. This is the re-apply case or the chain-build case, and both are a success rather than a failure.';
    RETURN;
  END IF;

  IF v_definition NOT IN (
    'CHECK ((unit_kind = ANY (ARRAY[''piece''::text, ''kg''::text])))',
    'CHECK ((unit_kind = ANY (ARRAY[''weight''::text, ''money''::text, ''bundle''::text, ''piece''::text, ''pack''::text, ''carton''::text, ''liter''::text])))'
  ) THEN
    RAISE EXCEPTION 'REFUSED_1403: product_selling_units_unit_kind_check carries definition %, which is neither measured shape (production narrow (piece, kg), chain seven-kind duplicate). The shape drifted from the 2026-12-15 measurements; read the state before dropping anything.', v_definition;
  END IF;

  INSERT INTO public._1403_constraint_before
         (schema_name, table_name, constraint_name, definition, validated)
  VALUES ('public', 'product_selling_units', 'product_selling_units_unit_kind_check',
          v_definition, v_validated)
  ON CONFLICT DO NOTHING;

  EXECUTE 'ALTER TABLE public.product_selling_units DROP CONSTRAINT product_selling_units_unit_kind_check';

  RAISE NOTICE '1403: dropped product_selling_units_unit_kind_check (validated=%, shape=%). Its definition is recorded in public._1403_constraint_before: %',
    v_validated,
    CASE WHEN v_definition LIKE '%''kg''%' THEN 'narrow (piece, kg) - the production defect'
         ELSE 'seven-kind duplicate of unit_kind_chk - the chain shape' END,
    v_definition;
END
$m$;

-- POSTCHECK: reads the catalog, not the statement above.
DO $p$
DECLARE
  v_left   text;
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
      MESSAGE = pg_catalog.format('1403 postcheck: product_selling_units_unit_kind_check is still on the table (%s). The drop did not happen and the table can still store only ''piece''.', v_left),
      HINT = 'Do not edit this migration to skip the check. Read why the drop did not apply - a lock, a dependent object, or a search_path that resolved the wrong table - and fix that.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_constraint c
     WHERE c.conrelid = 'public.product_selling_units'::regclass
       AND c.conname = 'product_selling_units_unit_kind_chk'
       AND c.contype = 'c' AND c.convalidated
  ) THEN
    RAISE EXCEPTION USING
      ERRCODE = '55000',
      MESSAGE = '1403 postcheck: product_selling_units_unit_kind_chk is gone or not validated. This file drops one constraint by name and must never remove the seven-value one; something else removed it.',
      HINT = 'Restore it from 910_704_repair_align_prod.sql before going further. A table with no unit_kind constraint accepts any string, which is worse than the defect this migration repairs.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_constraint c
     WHERE c.conrelid = 'public.product_selling_units'::regclass
       AND c.conname = 'product_selling_units_kind_value_chk'
       AND c.contype = 'c' AND c.convalidated
  ) THEN
    RAISE EXCEPTION USING
      ERRCODE = '55000',
      MESSAGE = '1403 postcheck: product_selling_units_kind_value_chk is gone or not validated after the drop; the per-kind value rule must survive this file.';
  END IF;

  SELECT count(*) INTO v_backup
    FROM public._1403_constraint_before
   WHERE constraint_name = 'product_selling_units_unit_kind_check';

  IF v_backup = 0 THEN
    RAISE NOTICE '1403 postcheck: the constraint was already absent, so no definition was recorded. Nothing to restore and nothing was lost.';
  ELSE
    RAISE NOTICE '1403 postcheck: constraint absent, seven-value constraint and value rule present, % definition(s) recorded for the rollback.', v_backup;
  END IF;
END
$p$;
