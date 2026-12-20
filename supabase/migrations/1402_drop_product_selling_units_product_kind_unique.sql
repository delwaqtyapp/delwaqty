-- 1402_drop_product_selling_units_product_kind_unique.sql
--
-- Re-cut of #1626 (1299) above the 1401 high-water. Production carries
--   product_selling_units_product_id_unit_kind_key  UNIQUE (product_id, unit_kind)
-- on public.product_selling_units, and no repository file has ever created
-- it: it is residue of the substituted 704 design production actually ran
-- (910's repair aligned the columns and checks and left this constraint
-- standing). 704's uniqueness is per kind on the value column -
-- (product_id, grams), (product_id, amount_egp), (product_id, item_count),
-- (product_id, liters) - so a product may hold several rungs of one kind
-- (250 g and 500 g) and only a duplicate rung is forbidden. The production
-- UNIQUE forbids the second rung outright, so by-weight selling with a
-- ladder cannot be stored. This file drops it; 1403 drops the narrow
-- (piece, kg) check beside it, and a weight ladder needs both.
--
-- LIVE MEASUREMENTS, production bttnlkmwhorjamzemwda, read-only,
-- 2026-12-15 18:29 EET (resume-1822/measure1822-pre.json +
-- redworld1822.json):
--   the constraint stands, pg_get_constraintdef = 'UNIQUE (product_id, unit_kind)';
--   rows 15, every one 'piece', 15 of them is_default, duplicate
--   (product_id, unit_kind) groups 0; foreign keys referencing the table 0;
--   pg_depend dependents on the constraint and on its index 0;
--   the six per-kind uniqueness indexes stand with the definitions pinned
--   in the guard below.
-- RED WORLD, proven live in a rolled-back transaction the same hour: a
-- second 'piece' row for one product under a different label is refused
-- 23505 on this constraint - the one refusal that isolates it, since
-- 'piece' passes both kind checks. Weight and money inserts are refused
-- 23514 on the narrow check 1403 drops; 'kg' is refused 23514 on
-- kind_value_chk and stays refused after both files.
--
-- The pins below are those measurements. If the constraint is present
-- with a different definition, or a per-kind index is missing or carries
-- a different definition, this file refuses rather than dropping a shape
-- nobody measured. On a chain build the constraint never existed (704
-- and 910 do not create it), so the drop is a recorded no-op there and
-- the index pins are what the file proves.
--
-- No top-level BEGIN/COMMIT: the applier wraps every file in one
-- transaction and the txn lint refuses a second BEGIN inside it.

DO $guard$
DECLARE
  v_fks text;
  v_def text;
  v_bad text;
BEGIN
  IF to_regclass('public.product_selling_units') IS NULL THEN
    RAISE EXCEPTION 'REFUSED_1402: public.product_selling_units is absent';
  END IF;

  -- A unique constraint can be the target of a foreign key; dropping it
  -- under one would fail halfway or break the reference. Measured 0 on
  -- production 2026-12-15; re-checked here because one could appear later.
  SELECT string_agg(conrelid::regclass::text || '.' || conname, ', ' ORDER BY conname)
    INTO v_fks
    FROM pg_constraint
   WHERE confrelid = 'public.product_selling_units'::regclass
     AND contype = 'f';

  IF v_fks IS NOT NULL THEN
    RAISE EXCEPTION 'REFUSED_1402: a foreign key references public.product_selling_units (%). A unique constraint can be the target of one, so this file will not drop it blind. Check that FK first.', v_fks;
  END IF;

  SELECT pg_get_constraintdef(oid) INTO v_def
    FROM pg_constraint
   WHERE conrelid = 'public.product_selling_units'::regclass
     AND conname = 'product_selling_units_product_id_unit_kind_key';

  IF v_def IS NULL THEN
    RAISE NOTICE '1402: product_selling_units_product_id_unit_kind_key is absent; the drop below is a no-op (chain build or re-apply).';
  ELSIF v_def <> 'UNIQUE (product_id, unit_kind)' THEN
    RAISE EXCEPTION 'REFUSED_1402: product_selling_units_product_id_unit_kind_key carries definition %, not the measured UNIQUE (product_id, unit_kind). The shape drifted from the 2026-12-15 measurement; read the state before dropping anything.', v_def;
  END IF;

  -- Removing one restriction must not leave the table with none: the
  -- per-kind uniqueness indexes are what still make a duplicate rung
  -- impossible, and each must carry exactly the measured definition.
  SELECT string_agg(want || ' [' || coalesce(got, 'absent') || ']', '; ' ORDER BY want)
    INTO v_bad
    FROM (VALUES
      ('uq_product_selling_units_weight',
       'CREATE UNIQUE INDEX uq_product_selling_units_weight ON public.product_selling_units USING btree (product_id, grams) WHERE (unit_kind = ''weight''::text)'),
      ('uq_product_selling_units_money',
       'CREATE UNIQUE INDEX uq_product_selling_units_money ON public.product_selling_units USING btree (product_id, amount_egp) WHERE (unit_kind = ''money''::text)'),
      ('uq_product_selling_units_pack',
       'CREATE UNIQUE INDEX uq_product_selling_units_pack ON public.product_selling_units USING btree (product_id, item_count) WHERE (unit_kind = ''pack''::text)'),
      ('uq_product_selling_units_liter',
       'CREATE UNIQUE INDEX uq_product_selling_units_liter ON public.product_selling_units USING btree (product_id, liters) WHERE (unit_kind = ''liter''::text)'),
      ('uq_product_selling_units_carton',
       'CREATE UNIQUE INDEX uq_product_selling_units_carton ON public.product_selling_units USING btree (product_id) WHERE (unit_kind = ''carton''::text)'),
      ('uq_product_selling_units_bundle_piece',
       'CREATE UNIQUE INDEX uq_product_selling_units_bundle_piece ON public.product_selling_units USING btree (product_id, unit_kind) WHERE ((unit_kind = ANY (ARRAY[''bundle''::text, ''piece''::text])) AND (label_ar IS NULL))')
    ) AS pin(want, pinned)
    LEFT JOIN pg_indexes i
      ON i.schemaname = 'public' AND i.tablename = 'product_selling_units'
     AND i.indexname = pin.want
    CROSS JOIN LATERAL (SELECT i.indexdef AS got) g
   WHERE g.got IS DISTINCT FROM pin.pinned;

  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'REFUSED_1402: per-kind uniqueness indexes are missing or drifted (%). After this drop they are the only duplicate-rung guard; stop and read the state.', v_bad;
  END IF;
END
$guard$;

ALTER TABLE public.product_selling_units
  DROP CONSTRAINT IF EXISTS product_selling_units_product_id_unit_kind_key;

-- POSTCHECK: reads the catalog, not the statement above.
DO $post$
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid = 'public.product_selling_units'::regclass
       AND conname = 'product_selling_units_product_id_unit_kind_key'
  ) THEN
    RAISE EXCEPTION 'REFUSED_1402: product_selling_units_product_id_unit_kind_key is still present after the drop';
  END IF;

  IF (SELECT count(*) FROM pg_indexes
       WHERE schemaname = 'public' AND tablename = 'product_selling_units'
         AND indexname IN ('uq_product_selling_units_weight', 'uq_product_selling_units_money',
                           'uq_product_selling_units_pack', 'uq_product_selling_units_liter',
                           'uq_product_selling_units_carton', 'uq_product_selling_units_bundle_piece')) <> 6 THEN
    RAISE EXCEPTION 'REFUSED_1402: a per-kind uniqueness index is missing after the drop; this database would allow a duplicate rung';
  END IF;

  -- The kind vocabulary is 1403's business, but this file must not have
  -- disturbed it: both checks still stand, validated.
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid = 'public.product_selling_units'::regclass
       AND conname = 'product_selling_units_unit_kind_chk' AND contype = 'c' AND convalidated
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid = 'public.product_selling_units'::regclass
       AND conname = 'product_selling_units_kind_value_chk' AND contype = 'c' AND convalidated
  ) THEN
    RAISE EXCEPTION 'REFUSED_1402: unit_kind_chk or kind_value_chk is absent or not validated after the drop; something else moved';
  END IF;
END
$post$;
