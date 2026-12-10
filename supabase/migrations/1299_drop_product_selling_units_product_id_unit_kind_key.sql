-- 1299: drop production's UNIQUE (product_id, unit_kind) on public.product_selling_units, so the rung
-- ladder 704 was written to allow becomes possible there.
--
-- WHY THIS FILE EXISTS, AND WHY IT IS A DROP AND NOT A COPY INTO THE TREE. Production carries
--   product_selling_units_product_id_unit_kind_key  UNIQUE (product_id, unit_kind)
-- and no repository file has ever created it: git log --all -S on that name returns nothing on any
-- ref, and no version of 704 (4068b0457, 357240783, 828d62ce8) contains it. It is the residue of the
-- 704 that production actually ran, which was a substituted file and not the repository's. 910 is the
-- repair migration written for that divergence: its run marker public.migration_910_marker holds one
-- row, applied_at 2026-12-07T15:55:34Z, with had_label_en, had_selling_unit_default, had_allows_kg,
-- had_allows_piece and had_products_unit_columns all true, and 910's own header says the applied 704
-- used a different design. 704's registry row carries no statements at all, so production cannot
-- prove what text it ran; the objects it left are the only record. The old design's check constraint
-- product_selling_units_unit_kind_check, CHECK (unit_kind IN ('piece','kg')), is still on the table
-- beside 910's seven-kind product_selling_units_unit_kind_chk and is the same residue.
--
-- The rule that constraint enforces is the opposite of the repository's design. 704's uniqueness is
-- per kind on the value column - (product_id, grams), (product_id, amount_egp), (product_id,
-- item_count), (product_id, liters) - and its header says why: a product may hold several rungs of
-- one kind, 500 g and 1000 g, and only a duplicate rung is forbidden. UNIQUE (product_id, unit_kind)
-- forbids the second rung outright, so a database that has it cannot express what 704 was written
-- for. Copying it into the tree would make that permanent and legitimate; dropping it on production
-- is the reconciliation.
--
-- DEPENDENCY CHECK, measured on production bttnlkmwhorjamzemwda, read-only, 2026-12-10 09:36-09:37 EET:
--   foreign keys referencing public.product_selling_units: 0
--   pg_depend rows on the constraint's index: 0
--   functions whose body mentions the table: 1, get_my_product_units(uuid); of those, bodies
--     containing "on conflict": 0
--   policies on the table: 1, product_selling_units_owner_manage, cmd '*', testing
--     is_merchant_owner(_product_merchant_id(product_id)) per row; it assumes no uniqueness
--   rows 15, is_default rows 15, products holding more than one row of one kind: 0
-- In the repository at origin/master: no INSERT into public.product_selling_units in any migration,
-- no "on conflict (product_id, unit_kind)" on any ref, and lib/core/units/selling_units.dart mirrors
-- the kinds without writing to the table. Nothing in the database or the tree depends on that
-- uniqueness today. The guard below re-checks the one dependency that could appear later, a foreign
-- key, and refuses rather than failing halfway.
--
-- WHAT THIS FILE DELIBERATELY DOES NOT DO. It does not drop the two other objects that came from the
-- same substituted 704 and do no harm: product_selling_units_product_idx (a narrower duplicate of
-- idx_product_selling_units_product) and product_selling_units_one_default_idx (which 1298 adopts as
-- the tree's own). It does not touch the stale CHECK (unit_kind IN ('piece','kg')) either: that is a
-- separate finding with its own risk, and 910 normalises the data it governs.
--
-- THIS DOES NOT APPLY ON ITS OWN. It is production DDL: it goes out behind the restore proof, in a
-- window, with the rollback rehearsed against a restored copy.

DO $guard$
DECLARE
  v_fks text;
BEGIN
  IF to_regclass('public.product_selling_units') IS NULL THEN
    RAISE EXCEPTION 'REFUSED_1299: public.product_selling_units is absent';
  END IF;

  SELECT string_agg(conrelid::regclass::text || '.' || conname, ', ' ORDER BY conname)
    INTO v_fks
    FROM pg_constraint
   WHERE confrelid = 'public.product_selling_units'::regclass
     AND contype = 'f';

  IF v_fks IS NOT NULL THEN
    RAISE EXCEPTION 'REFUSED_1299: a foreign key references public.product_selling_units (%). A unique constraint can be the target of one, so this file will not drop it blind. Check that FK first.', v_fks;
  END IF;
END
$guard$;

ALTER TABLE public.product_selling_units
  DROP CONSTRAINT IF EXISTS product_selling_units_product_id_unit_kind_key;

-- Removing one restriction must not leave the table with none: the per-kind uniqueness indexes are
-- what still make a duplicate rung impossible, and if they are not all there this database is now
-- more permissive than either design intended.
DO $post$
DECLARE
  v_missing text;
BEGIN
  SELECT string_agg(want, ', ' ORDER BY want)
    INTO v_missing
    FROM unnest(ARRAY[
      'uq_product_selling_units_weight', 'uq_product_selling_units_money',
      'uq_product_selling_units_pack', 'uq_product_selling_units_liter',
      'uq_product_selling_units_carton', 'uq_product_selling_units_bundle_piece'
    ]) AS want
   WHERE NOT EXISTS (
     SELECT 1
       FROM pg_class i
       JOIN pg_namespace n ON n.oid = i.relnamespace
      WHERE n.nspname = 'public' AND i.relname = want AND i.relkind = 'i'
   );

  IF v_missing IS NOT NULL THEN
    RAISE EXCEPTION 'REFUSED_1299: after the drop the per-kind uniqueness indexes are missing (%), so this database would allow a duplicate rung. Stop and read the state before going further.', v_missing;
  END IF;
END
$post$;
