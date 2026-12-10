-- Migration 910: repair prod's diverged 704 — align prod with repo 704.
--
-- Numbered 910, not 752. It was 752, which is below prod's highest applied
-- version (757) and below master's high-water, so a plain `supabase db push`
-- would not include it: `--include-all` is what pushes migrations missing
-- from the history table, and nothing in this repo passes it. A repair that
-- needs a flag remembered at run time is a repair that silently does not run.
-- 910 is the CI team's next free number (issue #792). Its body is unchanged
-- apart from this note and its own name in the notices below.
--
-- BACKGROUND (verified live 2026-12-05 09:37 EET by the DB browser task):
-- the 704 applied to prod is NOT the repo file
-- (supabase/migrations/704_product_selling_units.sql, 310 lines, blob
-- 8204eee on master b19ade92). The applied 704 used a DIFFERENT design:
--   product_selling_units on prod has ONLY id, product_id, unit_kind,
--     label_en, label_ar, is_default, created_at
--     (NO grams, amount_egp, item_count, liters, fixed_price_egp,
--      approx_weight_grams, is_active, sort_order, updated_at).
--   products on prod has selling_unit_default, selling_unit_allows_kg,
--     selling_unit_allows_piece
--     (NO base_unit_kind, min_money_amount, stock_grams).
-- The repo 704 was never applied to prod as-is (the previous browser task
-- substituted two expressions and applied a different file; see
-- ~/workspace/delwaqty-db-backlog/REPORT.md §3).
--
-- INVESTIGATION (704 repair coordinator, 2026-12-05 ~09:40 EET, all live
-- via GitHub code search on master b19ade92):
--   * The WRONG columns are referenced NOWHERE in the repo:
--     selling_unit_default (0 hits), selling_unit_allows_kg (0 hits),
--     selling_unit_allows_piece (0 hits). The app does NOT depend on
--     them, so they are safe to DROP.
--   * The RIGHT columns are used by exactly one Dart file,
--     lib/core/units/selling_units.dart (pure unit math; SellingUnitConfig
--     fields grams/amountEgp/itemCount/liters/fixedPriceEgp/
--     approxWeightGrams/labelAr/isDefault; products.min_money_amount and
--     products.stock_grams). It uses label_ar, NOT label_en — so
--     label_en is also safe to DROP.
--   * Migration 705 (batch2, ~/workspace/delwaqty-selling-units/batch2/)
--     builds on the RIGHT columns only (base_unit_kind, min_money_amount,
--     stock_grams, selling_units). 705 cannot work until this repair lands.
--   * Prod data is DEMO data (owner clarification 2026-12-02). Existing
--     product_selling_units rows (if any) carry a unit_kind but no value,
--     so they cannot have come from the repo flow. The backfill below
--     assigns documented defaults and logs the counts (RAISE NOTICE) for
--     the DB holder to verify at apply time.
--
-- WHAT THIS MIGRATION DOES (idempotent; safe to run on a correct 704 too,
-- where it is a no-op except the DROP COLUMN IF EXISTS of the wrong
-- columns, which do not exist there):
--   A. Add the 9 missing product_selling_units columns.
--   B. Normalize unit_kind ('kg' -> 'weight'; any other value outside
--      the repo list -> 'piece', logged), backfill values so existing
--      rows satisfy the repo per-kind CHECK (weight 1000 g, money 10 EGP,
--      pack 10 items, carton 30 items, liter 1 L), and dedup rows that
--      would violate the unique indexes.
--   C. Add the repo per-kind CHECK + unit_kind CHECK + weight/money
--      ladders + all 8 indexes.
--   D. Add the 3 missing products columns; migrate selling_unit_default
--      into base_unit_kind ('kg' -> 'weight', etc.); DROP the 3 wrong
--      products columns and label_en.
--   E. Recreate products_public per repo 704 §C (19 columns).
--   F. RLS policy + grants per repo 704 §D.
--   G. get_my_product_units RPC per repo 704 §E.
--   H. 471 re-pin + no-drift postcheck per repo 704 §F.
--   I. Repo comments on the table/columns/view.
--
-- BACKFILL DEFAULTS (documented, logged via RAISE NOTICE):
--   weight -> 1000 g (1 kg, the base unit and most common rung);
--   money -> 10 EGP (the study default minimum, products.min_money_amount
--   default in the Dart file);
--   pack -> 10 items (middle of the 6/10/30 options);
--   carton -> 30 items (a carton is always 30);
--   liter -> 1 L (usually 1 liter).
--   bundle/piece need no value (fixed_price_egp / approx_weight_grams
--   are optional).
--
-- No top-level BEGIN/COMMIT (migration_txn_lint.sh).

-- ─── 0. Run marker, and the rollback's guard ───
-- 910 records that it ran here, in BOTH branches: on prod, where label_en
-- exists and the backup copies rows, and on a database already at canonical
-- 704, where every guarded block is a no-op. Without the marker the rollback
-- cannot tell "910 never ran here" from "910 ran and had nothing to copy", and
-- it would drop columns, a policy, an RPC and a view that on a canonical-704
-- database are 704's work rather than 910's.
-- Written once: a re-run keeps the first record, which is the one that says
-- what 910 actually found.
-- `changed_something` is the one field the rollback guard reads: the apply
-- decides here whether it had anything to repair, so widening the apply's
-- condition cannot leave the guard asking a different question. The four
-- per-column flags and the two row counts are the operator's record of the
-- shape 910 found, and `had_psu_columns`/`had_products_columns` name which of
-- the twelve canonical columns were already there, so the rollback drops only
-- the ones 910 created. A database at canonical 704 that also carries
-- selling_unit_default passes the guard, and without this record the rollback
-- would drop columns 704 made.
CREATE TABLE IF NOT EXISTS public.migration_910_marker (
  id boolean PRIMARY KEY DEFAULT true CHECK (id),
  applied_at timestamptz NOT NULL DEFAULT now(),
  had_label_en boolean NOT NULL,
  had_products_unit_columns boolean NOT NULL,
  had_selling_unit_default boolean NOT NULL,
  had_allows_kg boolean NOT NULL,
  had_allows_piece boolean NOT NULL,
  changed_something boolean NOT NULL,
  had_psu_columns text[] NOT NULL,
  had_products_columns text[] NOT NULL,
  product_selling_units_rows int NOT NULL,
  products_rows int NOT NULL,
  -- The objects 910 creates beside the columns. The apply creates the eight
  -- indexes with IF NOT EXISTS and replaces the four constraints, the policy,
  -- the RPC and the views, so on a database that already carried them 910
  -- created none of them. Recording which were there is the same rule the
  -- columns already follow: the rollback drops only what 910 created.
  --
  -- These six are deliberately NULLABLE with NO default, and the difference
  -- between absent and false is the whole point:
  --   NULL       the record is absent - a marker written before this file
  --              recorded these objects. Unknown, so the rollback does not
  --              drop: a leftover object is a cleanup, a dropped one is an
  --              outage.
  --   '{}'/false recorded: none of them was there, so 910 created them all
  --              and the rollback removes them.
  --   array/true recorded: these were there, and the rollback leaves them.
  -- A default of '{}'/false would make every pre-existing marker claim 910
  -- created all sixteen, which is the defect this record exists to close.
  had_psu_indexes text[],
  had_psu_constraints text[],
  had_policy boolean,
  had_rpc boolean,
  had_products_public boolean,
  had_product_images_public boolean
);
-- A marker written before this file has no object record, and these ALTERs
-- leave it NULL rather than filling it in: NULL means unknown, and unknown
-- means the rollback keeps its hands off.
ALTER TABLE public.migration_910_marker
  ADD COLUMN IF NOT EXISTS had_psu_indexes text[],
  ADD COLUMN IF NOT EXISTS had_psu_constraints text[],
  ADD COLUMN IF NOT EXISTS had_policy boolean,
  ADD COLUMN IF NOT EXISTS had_rpc boolean,
  ADD COLUMN IF NOT EXISTS had_products_public boolean,
  ADD COLUMN IF NOT EXISTS had_product_images_public boolean;
ALTER TABLE public.migration_910_marker ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.migration_910_marker FROM PUBLIC, anon, authenticated;

DO $$
DECLARE
  v_le   boolean;
  v_pu   boolean;
  v_psu  int;
  v_prod int;
  v_ins  int;
  v_sud  boolean;
  v_kg   boolean;
  v_piece boolean;
  v_changed boolean;
  v_psu_cols text[];
  v_prod_cols text[];
  v_psu_idx  text[];
  v_psu_cons text[];
  v_policy   boolean;
  v_rpc      boolean;
  v_ppub     boolean;
  v_pimg     boolean;
BEGIN
  SELECT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'product_selling_units'
                    AND column_name = 'label_en') INTO v_le;
  SELECT (SELECT count(*) FROM information_schema.columns
           WHERE table_schema = 'public' AND table_name = 'products'
             AND column_name IN ('selling_unit_default','selling_unit_allows_kg',
                                 'selling_unit_allows_piece')) = 3 INTO v_pu;
  SELECT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'products'
                    AND column_name = 'selling_unit_default') INTO v_sud;
  SELECT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'products'
                    AND column_name = 'selling_unit_allows_kg') INTO v_kg;
  SELECT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'products'
                    AND column_name = 'selling_unit_allows_piece') INTO v_piece;
  SELECT count(*) INTO v_psu FROM public.product_selling_units;
  SELECT count(*) INTO v_prod FROM public.products;
  SELECT coalesce(array_agg(column_name::text ORDER BY column_name), '{}'::text[])
    INTO v_psu_cols
    FROM information_schema.columns
   WHERE table_schema = 'public' AND table_name = 'product_selling_units'
     AND column_name IN ('grams','amount_egp','item_count','liters',
                         'fixed_price_egp','approx_weight_grams','is_active',
                         'sort_order','updated_at');
  SELECT coalesce(array_agg(column_name::text ORDER BY column_name), '{}'::text[])
    INTO v_prod_cols
    FROM information_schema.columns
   WHERE table_schema = 'public' AND table_name = 'products'
     AND column_name IN ('base_unit_kind','min_money_amount','stock_grams');
  -- Which of the objects 910 creates were already here. Read before any of
  -- them is created or replaced below, so this is the shape 910 found.
  SELECT coalesce(array_agg(c.relname::text ORDER BY c.relname), '{}'::text[])
    INTO v_psu_idx
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
   WHERE n.nspname = 'public' AND c.relkind = 'i'
     AND c.relname = ANY (ARRAY['uq_product_selling_units_default',
                                'uq_product_selling_units_bundle_piece',
                                'uq_product_selling_units_carton',
                                'uq_product_selling_units_liter',
                                'uq_product_selling_units_pack',
                                'uq_product_selling_units_money',
                                'uq_product_selling_units_weight',
                                'idx_product_selling_units_product']);
  SELECT coalesce(array_agg(con.conname::text ORDER BY con.conname), '{}'::text[])
    INTO v_psu_cons
    FROM pg_constraint con
   WHERE con.conrelid = to_regclass('public.product_selling_units')
     AND con.conname = ANY (ARRAY['product_selling_units_money_ladder_chk',
                                  'product_selling_units_weight_ladder_chk',
                                  'product_selling_units_unit_kind_chk',
                                  'product_selling_units_kind_value_chk']);
  SELECT EXISTS (SELECT 1 FROM pg_policies
                  WHERE schemaname = 'public' AND tablename = 'product_selling_units'
                    AND policyname = 'product_selling_units_owner_manage') INTO v_policy;
  -- By signature, not by name: a function of the same name with a different
  -- argument list is a different object, and recording it as "the RPC was
  -- already here" would leave ours standing on a rollback that should drop it.
  SELECT to_regprocedure('public.get_my_product_units(uuid)') IS NOT NULL INTO v_rpc;
  SELECT to_regclass('public.products_public') IS NOT NULL INTO v_ppub;
  SELECT to_regclass('public.product_images_public') IS NOT NULL INTO v_pimg;
  -- The single decision the guard reads. It is the OR of the same conditions
  -- the two backup branches below work under; if one of those widens, this
  -- widens with it in the same place.
  v_changed := coalesce(v_le, false) OR coalesce(v_sud, false)
            OR coalesce(v_kg, false) OR coalesce(v_piece, false);
  INSERT INTO public.migration_910_marker(id, had_label_en, had_products_unit_columns,
                                          had_selling_unit_default, had_allows_kg,
                                          had_allows_piece, changed_something,
                                          had_psu_columns, had_products_columns,
                                          product_selling_units_rows, products_rows,
                                          had_psu_indexes, had_psu_constraints,
                                          had_policy, had_rpc,
                                          had_products_public, had_product_images_public)
  VALUES (true, v_le, v_pu, v_sud, v_kg, v_piece, v_changed,
          v_psu_cols, v_prod_cols, v_psu, v_prod,
          v_psu_idx, v_psu_cons, v_policy, v_rpc, v_ppub, v_pimg)
  ON CONFLICT (id) DO NOTHING;
  GET DIAGNOSTICS v_ins = ROW_COUNT;
  IF v_ins = 1 THEN
    RAISE NOTICE '910: marker written (label_en present: %, products unit columns present: %, product_selling_units rows: %, products rows: %)',
      v_le, v_pu, v_psu, v_prod;
  ELSE
    RAISE NOTICE '910: marker already present from an earlier run, left as written';
  END IF;
END $$;

-- The rollback's guard, as a function so the rehearsal can prove it refuses.
CREATE OR REPLACE FUNCTION public._910_rollback_guard()
RETURNS void
LANGUAGE plpgsql
SET search_path TO 'public', 'pg_temp'
AS $fn$
DECLARE
  v_changed boolean;
  v_obj     jsonb;
BEGIN
  IF to_regclass('public.migration_910_marker') IS NULL THEN
    RAISE EXCEPTION 'ROLLBACK_910_REFUSED: public.migration_910_marker is absent, so 910 never ran on this database';
  END IF;
  -- One source for the decision. The apply computed changed_something from the
  -- shape it found and wrote it in the marker; this reads that and nothing
  -- else, so widening the apply's condition cannot leave the guard refusing a
  -- database the apply repaired. The four per-column flags are the operator's
  -- record, not an input here.
  -- The object record, read as jsonb so a marker table that has not been
  -- widened (a marker written before this file, or a rollback run against an
  -- older schema) reports absent instead of raising undefined_column.
  -- Absent means the rollback cannot tell which of the eight indexes, four
  -- constraints, policy, RPC and two views 910 created. It must not guess:
  -- dropping the columns those objects sit on while keeping the objects either
  -- fails or takes them with it, so this refuses before anything is dropped.
  SELECT to_jsonb(m) INTO v_obj FROM public.migration_910_marker m WHERE m.id;
  IF v_obj IS NULL
     OR (v_obj->>'had_psu_indexes') IS NULL
     OR (v_obj->>'had_psu_constraints') IS NULL
     OR (v_obj->>'had_policy') IS NULL
     OR (v_obj->>'had_rpc') IS NULL
     OR (v_obj->>'had_products_public') IS NULL
     OR (v_obj->>'had_product_images_public') IS NULL THEN
    RAISE EXCEPTION 'ROLLBACK_910_REFUSED: the marker carries no object record (had_psu_indexes and the five beside it), so this rollback cannot tell which indexes, constraints, policy, RPC and views 910 created. Refusing rather than dropping objects that may predate it';
  END IF;
  SELECT changed_something INTO v_changed
    FROM public.migration_910_marker WHERE id;
  IF v_changed IS NOT TRUE THEN
    RAISE EXCEPTION 'ROLLBACK_910_REFUSED: the marker says 910 found nothing to repair here (no label_en, none of the three products unit columns), so it changed nothing and this rollback would drop what 704 created';
  END IF;
END;
$fn$;
REVOKE ALL ON FUNCTION public._910_rollback_guard() FROM PUBLIC, anon, authenticated;

-- ─── A. product_selling_units — add the 9 missing columns ───
ALTER TABLE public.product_selling_units
  ADD COLUMN IF NOT EXISTS grams int CHECK (grams > 0);
ALTER TABLE public.product_selling_units
  ADD COLUMN IF NOT EXISTS amount_egp numeric(10,2) CHECK (amount_egp > 0);
ALTER TABLE public.product_selling_units
  ADD COLUMN IF NOT EXISTS item_count int CHECK (item_count > 0);
ALTER TABLE public.product_selling_units
  ADD COLUMN IF NOT EXISTS liters numeric(10,3) CHECK (liters > 0);
ALTER TABLE public.product_selling_units
  ADD COLUMN IF NOT EXISTS fixed_price_egp numeric(10,2) CHECK (fixed_price_egp > 0);
ALTER TABLE public.product_selling_units
  ADD COLUMN IF NOT EXISTS approx_weight_grams int CHECK (approx_weight_grams > 0);
ALTER TABLE public.product_selling_units
  ADD COLUMN IF NOT EXISTS is_active boolean NOT NULL DEFAULT true;
ALTER TABLE public.product_selling_units
  ADD COLUMN IF NOT EXISTS sort_order int NOT NULL DEFAULT 0;
ALTER TABLE public.product_selling_units
  ADD COLUMN IF NOT EXISTS updated_at timestamptz NOT NULL DEFAULT now();

-- ─── B. Normalize unit_kind, backfill values, dedup ───
-- 1. Pre-change snapshot of every row this section rewrites or deletes (§B
--    remap, backfill, dedup; §D label_en drop). A row count or a checksum
--    cannot give a merchant's typed text back, so this is a per-row copy of
--    the seven columns prod carries today, plus the time it was taken.
--    Restoring is a plain INSERT ... SELECT from the latest snapshot. The DDL is
--    EXECUTEd behind the label_en check rather than declared unconditionally
--    because on the repo shape (CI, a fresh DB) label_en does not exist and
--    there is nothing to preserve.
DO $$
DECLARE
  v_rows int;
  v_bak  int;
  v_snap uuid;
  v_at   timestamptz;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                 WHERE table_schema = 'public' AND table_name = 'product_selling_units'
                   AND column_name = 'label_en') THEN
    RAISE NOTICE '910: product_selling_units has no label_en (repo shape) - nothing to back up';
    RETURN;
  END IF;
  EXECUTE $ddl$
    CREATE TABLE IF NOT EXISTS public.product_selling_units_910_backup AS
      SELECT gen_random_uuid() AS snapshot_id, clock_timestamp() AS snapshot_at,
             id, product_id, unit_kind, label_en, label_ar, is_default, created_at
        FROM public.product_selling_units
       WHERE false
  $ddl$;
  EXECUTE $ddl$ALTER TABLE public.product_selling_units_910_backup ENABLE ROW LEVEL SECURITY$ddl$;
  EXECUTE $ddl$REVOKE ALL ON public.product_selling_units_910_backup FROM anon, authenticated$ddl$;
  SELECT count(*) INTO v_rows FROM public.product_selling_units;
  -- One snapshot per apply, not one snapshot ever. clock_timestamp(), not now():
  -- now() is the transaction's start time, so two applies inside one
  -- transaction would be indistinguishable. A rollback keeps this table,
  -- so an operator who rolls back, changes data and re-applies would otherwise
  -- hit a non-empty backup, skip the copy, and lose the newer values to the
  -- drop while the old row count still looked right.
  -- One id and one timestamp for the whole snapshot, not one per row: a
  -- per-row gen_random_uuid()/clock_timestamp() would give every row its own
  -- snapshot identity, and "the latest snapshot" would then select a single row
  -- out of an apply rather than the apply.
  v_snap := gen_random_uuid();
  v_at   := clock_timestamp();
  EXECUTE format($ddl$
    INSERT INTO public.product_selling_units_910_backup
      (snapshot_id, snapshot_at, id, product_id, unit_kind, label_en, label_ar,
       is_default, created_at)
    SELECT %L::uuid, %L::timestamptz, id, product_id, unit_kind, label_en,
           label_ar, is_default, created_at
      FROM public.product_selling_units
  $ddl$, v_snap, v_at);
  SELECT count(*) INTO v_bak FROM public.product_selling_units_910_backup
   WHERE snapshot_id = (SELECT snapshot_id FROM public.product_selling_units_910_backup
                         ORDER BY snapshot_at DESC, snapshot_id DESC LIMIT 1);
  RAISE NOTICE '910: latest backup snapshot holds % rows; source product_selling_units holds % rows', v_bak, v_rows;
END $$;

-- 2. 'kg' is the wrong-704 variant of 'weight' (its substituted expressions
-- used selling_unit_default <> 'kg'). Counted, so the log shows whether it
-- touched anything real.
DO $$
DECLARE
  v_n int;
BEGIN
  UPDATE public.product_selling_units SET unit_kind = 'weight' WHERE unit_kind = 'kg';
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RAISE NOTICE '910: remapped % rows from unit_kind ''kg'' to ''weight''', v_n;
END $$;

-- Any other unit_kind outside the repo list becomes 'piece' (the most
-- permissive kind — it requires no value). Logged so the DB holder can
-- see whether any row was remapped.
DO $$
DECLARE
  v_n int;
  v_vals text;
BEGIN
  SELECT count(*), string_agg(DISTINCT unit_kind, ', ') INTO v_n, v_vals
    FROM public.product_selling_units
   WHERE unit_kind NOT IN ('weight','money','bundle','piece','pack','carton','liter');
  IF v_n > 0 THEN
    RAISE NOTICE '910: remapping % rows with unrecognized unit_kind (%) to piece', v_n, v_vals;
    UPDATE public.product_selling_units SET unit_kind = 'piece'
     WHERE unit_kind NOT IN ('weight','money','bundle','piece','pack','carton','liter');
  ELSE
    RAISE NOTICE '910: no unrecognized unit_kind rows';
  END IF;
END $$;

-- Backfill values so existing rows satisfy the repo per-kind CHECK.
-- Counts are logged for the DB holder to verify at apply time.
DO $$
DECLARE
  v_weight int; v_money int; v_pack int; v_carton int; v_liter int;
BEGIN
  UPDATE public.product_selling_units SET grams = 1000
   WHERE unit_kind = 'weight' AND grams IS NULL;
  GET DIAGNOSTICS v_weight = ROW_COUNT;
  UPDATE public.product_selling_units SET amount_egp = 10
   WHERE unit_kind = 'money' AND amount_egp IS NULL;
  GET DIAGNOSTICS v_money = ROW_COUNT;
  UPDATE public.product_selling_units SET item_count = 10
   WHERE unit_kind = 'pack' AND item_count IS NULL;
  GET DIAGNOSTICS v_pack = ROW_COUNT;
  UPDATE public.product_selling_units SET item_count = 30
   WHERE unit_kind = 'carton' AND item_count IS NULL;
  GET DIAGNOSTICS v_carton = ROW_COUNT;
  UPDATE public.product_selling_units SET liters = 1
   WHERE unit_kind = 'liter' AND liters IS NULL;
  GET DIAGNOSTICS v_liter = ROW_COUNT;
  RAISE NOTICE '910 backfill: weight=% money=% pack=% carton=% liter=%', v_weight, v_money, v_pack, v_carton, v_liter;
END $$;

-- Dedup: keep one row per (product, kind, value), preferring is_default
-- then earliest created_at. Prevents CREATE UNIQUE INDEX failures on
-- legacy duplicate rows. Each DELETE is a no-op when there are no
-- duplicates.
DELETE FROM public.product_selling_units u USING (
  SELECT id, ROW_NUMBER() OVER (PARTITION BY product_id, grams ORDER BY is_default DESC, created_at ASC, id ASC) rn
  FROM public.product_selling_units WHERE unit_kind = 'weight') d
 WHERE u.id = d.id AND d.rn > 1;
DELETE FROM public.product_selling_units u USING (
  SELECT id, ROW_NUMBER() OVER (PARTITION BY product_id, amount_egp ORDER BY is_default DESC, created_at ASC, id ASC) rn
  FROM public.product_selling_units WHERE unit_kind = 'money') d
 WHERE u.id = d.id AND d.rn > 1;
DELETE FROM public.product_selling_units u USING (
  SELECT id, ROW_NUMBER() OVER (PARTITION BY product_id, item_count ORDER BY is_default DESC, created_at ASC, id ASC) rn
  FROM public.product_selling_units WHERE unit_kind = 'pack') d
 WHERE u.id = d.id AND d.rn > 1;
DELETE FROM public.product_selling_units u USING (
  SELECT id, ROW_NUMBER() OVER (PARTITION BY product_id, liters ORDER BY is_default DESC, created_at ASC, id ASC) rn
  FROM public.product_selling_units WHERE unit_kind = 'liter') d
 WHERE u.id = d.id AND d.rn > 1;
DELETE FROM public.product_selling_units u USING (
  SELECT id, ROW_NUMBER() OVER (PARTITION BY product_id ORDER BY is_default DESC, created_at ASC, id ASC) rn
  FROM public.product_selling_units WHERE unit_kind = 'carton') d
 WHERE u.id = d.id AND d.rn > 1;
DELETE FROM public.product_selling_units u USING (
  SELECT id, ROW_NUMBER() OVER (PARTITION BY product_id, unit_kind ORDER BY is_default DESC, created_at ASC, id ASC) rn
  FROM public.product_selling_units WHERE unit_kind IN ('bundle','piece') AND label_ar IS NULL) d
 WHERE u.id = d.id AND d.rn > 1;
DELETE FROM public.product_selling_units u USING (
  SELECT id, ROW_NUMBER() OVER (PARTITION BY product_id ORDER BY created_at ASC, id ASC) rn
  FROM public.product_selling_units WHERE is_default AND is_active) d
 WHERE u.id = d.id AND d.rn > 1;

DO $$
DECLARE
  v_rows int;
  v_before int;
BEGIN
  SELECT count(*) INTO v_rows FROM public.product_selling_units;
  IF to_regclass('public.product_selling_units_910_backup') IS NOT NULL THEN
    SELECT count(*) INTO v_before FROM public.product_selling_units_910_backup
     WHERE snapshot_id = (SELECT snapshot_id FROM public.product_selling_units_910_backup
                           ORDER BY snapshot_at DESC, snapshot_id DESC LIMIT 1);
    RAISE NOTICE '910: product_selling_units rows after backfill+dedup: % (backup holds %; % removed by dedup)',
      v_rows, v_before, v_before - v_rows;
  ELSE
    RAISE NOTICE '910: product_selling_units rows after backfill+dedup: %', v_rows;
  END IF;
END $$;

-- ─── C. Repo constraints + indexes (704 §A, byte-for-byte where named) ───
-- Per-kind CHECK (repo 704 §A, unnamed in CREATE TABLE — added here as
-- the named constraint product_selling_units_kind_value_chk so it is
-- manageable; the body is byte-for-byte the repo CHECK).
ALTER TABLE public.product_selling_units
  DROP CONSTRAINT IF EXISTS product_selling_units_kind_value_chk;
ALTER TABLE public.product_selling_units
  ADD CONSTRAINT product_selling_units_kind_value_chk
  CHECK (
    (unit_kind = 'weight' AND grams IS NOT NULL
      AND amount_egp IS NULL AND item_count IS NULL AND liters IS NULL)
    OR
    (unit_kind = 'money' AND amount_egp IS NOT NULL
      AND grams IS NULL AND item_count IS NULL AND liters IS NULL)
    OR
    (unit_kind = 'bundle'
      AND grams IS NULL AND amount_egp IS NULL AND item_count IS NULL AND liters IS NULL)
    OR
    (unit_kind = 'piece'
      AND grams IS NULL AND amount_egp IS NULL AND item_count IS NULL AND liters IS NULL)
    OR
    (unit_kind = 'pack' AND item_count IS NOT NULL
      AND grams IS NULL AND amount_egp IS NULL AND liters IS NULL)
    OR
    (unit_kind = 'carton' AND item_count IS NOT NULL AND item_count = 30
      AND grams IS NULL AND amount_egp IS NULL AND liters IS NULL)
    OR
    (unit_kind = 'liter' AND liters IS NOT NULL
      AND grams IS NULL AND amount_egp IS NULL AND item_count IS NULL)
  );

-- unit_kind CHECK (repo 704 §A, unnamed in CREATE TABLE — named here).
ALTER TABLE public.product_selling_units
  DROP CONSTRAINT IF EXISTS product_selling_units_unit_kind_chk;
ALTER TABLE public.product_selling_units
  ADD CONSTRAINT product_selling_units_unit_kind_chk
  CHECK (unit_kind IN ('weight', 'money', 'bundle', 'piece', 'pack', 'carton', 'liter'));

-- Ladder enforcement (repo 704 §A, named — DROP + ADD per LESSON-010).
ALTER TABLE public.product_selling_units
  DROP CONSTRAINT IF EXISTS product_selling_units_weight_ladder_chk;
ALTER TABLE public.product_selling_units
  ADD CONSTRAINT product_selling_units_weight_ladder_chk
  CHECK (unit_kind <> 'weight' OR grams IN
    (50, 100, 125, 250, 500, 750, 1000, 1250, 1500, 2000, 3000, 5000));

ALTER TABLE public.product_selling_units
  DROP CONSTRAINT IF EXISTS product_selling_units_money_ladder_chk;
ALTER TABLE public.product_selling_units
  ADD CONSTRAINT product_selling_units_money_ladder_chk
  CHECK (unit_kind <> 'money' OR amount_egp IN
    (5, 10, 15, 20, 25, 50, 100));

-- Indexes (repo 704 §A, IF NOT EXISTS).
CREATE INDEX IF NOT EXISTS idx_product_selling_units_product
  ON public.product_selling_units (product_id, sort_order, id);
CREATE UNIQUE INDEX IF NOT EXISTS uq_product_selling_units_weight
  ON public.product_selling_units (product_id, grams) WHERE unit_kind = 'weight';
CREATE UNIQUE INDEX IF NOT EXISTS uq_product_selling_units_money
  ON public.product_selling_units (product_id, amount_egp) WHERE unit_kind = 'money';
CREATE UNIQUE INDEX IF NOT EXISTS uq_product_selling_units_pack
  ON public.product_selling_units (product_id, item_count) WHERE unit_kind = 'pack';
CREATE UNIQUE INDEX IF NOT EXISTS uq_product_selling_units_liter
  ON public.product_selling_units (product_id, liters) WHERE unit_kind = 'liter';
CREATE UNIQUE INDEX IF NOT EXISTS uq_product_selling_units_carton
  ON public.product_selling_units (product_id) WHERE unit_kind = 'carton';
CREATE UNIQUE INDEX IF NOT EXISTS uq_product_selling_units_bundle_piece
  ON public.product_selling_units (product_id, unit_kind)
  WHERE unit_kind IN ('bundle', 'piece') AND label_ar IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS uq_product_selling_units_default
  ON public.product_selling_units (product_id) WHERE is_default AND is_active;

-- ─── D. products columns + migrate selling_unit_default + drop wrong ───
ALTER TABLE public.products
  ADD COLUMN IF NOT EXISTS base_unit_kind text NOT NULL DEFAULT 'piece'
  CHECK (base_unit_kind IN ('weight', 'piece', 'liter', 'carton', 'bundle'));
ALTER TABLE public.products
  ADD COLUMN IF NOT EXISTS min_money_amount numeric(10,2)
  CHECK (min_money_amount IS NULL OR min_money_amount > 0);
ALTER TABLE public.products
  ADD COLUMN IF NOT EXISTS stock_grams int
  CHECK (stock_grams IS NULL OR stock_grams >= 0);

-- Migrate selling_unit_default into base_unit_kind, preserving the
-- merchant's base-unit choice. Guarded by an information_schema check
-- so the migration is idempotent (on re-run the source column is gone
-- and this block is a no-op). Unmapped values fall back to 'piece'
-- (the default) and are logged.
DO $$
DECLARE
  v_n int;
  v_vals text;
  v_mig int;
BEGIN
  IF EXISTS (SELECT 1 FROM information_schema.columns
             WHERE table_schema = 'public' AND table_name = 'products'
               AND column_name = 'selling_unit_default') THEN
    SELECT count(*), string_agg(DISTINCT selling_unit_default, ', ') INTO v_n, v_vals
      FROM public.products WHERE selling_unit_default IS NOT NULL
       AND selling_unit_default NOT IN ('kg','kilo','g','gram','piece','liter','l','carton','bundle');
    IF v_n > 0 THEN
      RAISE NOTICE '910: % products have unmapped selling_unit_default values (%) — falling back to piece', v_n, v_vals;
    END IF;
    UPDATE public.products SET base_unit_kind = CASE selling_unit_default
      WHEN 'kg' THEN 'weight' WHEN 'kilo' THEN 'weight'
      WHEN 'g' THEN 'weight' WHEN 'gram' THEN 'weight'
      WHEN 'piece' THEN 'piece' WHEN 'liter' THEN 'liter' WHEN 'l' THEN 'liter'
      WHEN 'carton' THEN 'carton' WHEN 'bundle' THEN 'bundle'
      ELSE 'piece' END
     WHERE selling_unit_default IS NOT NULL;
    GET DIAGNOSTICS v_mig = ROW_COUNT;
    RAISE NOTICE '910: migrated selling_unit_default to base_unit_kind for % products', v_mig;
  ELSE
    RAISE NOTICE '910: selling_unit_default already gone (re-run)';
  END IF;
END $$;

-- Drop the wrong columns. Safe: zero references in the repo (verified
-- live via GitHub code search 2026-12-05 ~09:40 EET). selling_unit_allows_*
-- have no repo equivalent to migrate to — the repo design expresses
-- "allowed units" as the absence/presence of rows in
-- product_selling_units, so nothing is lost.
-- Snapshot of the prod-only columns before they go, for the same reason as
-- §B's: selling_unit_default holds the merchant's own base-unit word and no
-- count can restore it. Taken when ANY of the three exists, not only when all
-- three do: a database carrying selling_unit_default without its companion
-- flags would otherwise skip the snapshot and then drop the column that holds
-- data. The absent columns are written as NULL, so the backup table keeps one
-- fixed shape and the restore still reads the latest snapshot.
DO $$
DECLARE
  v_sud   boolean;
  v_kg    boolean;
  v_piece boolean;
  v_rows  int;
  v_bak   int;
  v_fill  text := '';
  v_n     int;
  v_snap  uuid;
  v_at    timestamptz;
BEGIN
  SELECT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'products'
                    AND column_name = 'selling_unit_default') INTO v_sud;
  SELECT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'products'
                    AND column_name = 'selling_unit_allows_kg') INTO v_kg;
  SELECT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'products'
                    AND column_name = 'selling_unit_allows_piece') INTO v_piece;
  IF NOT (v_sud OR v_kg OR v_piece) THEN
    RAISE NOTICE '910: products has none of the prod-only unit columns (repo shape) - nothing to back up';
    RETURN;
  END IF;
  EXECUTE $ddl$
    CREATE TABLE IF NOT EXISTS public.products_910_unit_columns_backup AS
      SELECT gen_random_uuid() AS snapshot_id, clock_timestamp() AS snapshot_at, id,
             NULL::text AS selling_unit_default,
             NULL::boolean AS selling_unit_allows_kg,
             NULL::boolean AS selling_unit_allows_piece
        FROM public.products
       WHERE false
  $ddl$;
  EXECUTE $ddl$ALTER TABLE public.products_910_unit_columns_backup ENABLE ROW LEVEL SECURITY$ddl$;
  EXECUTE $ddl$REVOKE ALL ON public.products_910_unit_columns_backup FROM anon, authenticated$ddl$;
  SELECT count(*) INTO v_rows FROM public.products;
  v_snap := gen_random_uuid();
  v_at   := clock_timestamp();
  EXECUTE format($f$
    INSERT INTO public.products_910_unit_columns_backup
      (snapshot_id, snapshot_at, id, selling_unit_default, selling_unit_allows_kg,
       selling_unit_allows_piece)
    SELECT %L::uuid, %L::timestamptz, id, %s, %s, %s
      FROM public.products
  $f$, v_snap, v_at,
    CASE WHEN v_sud   THEN 'selling_unit_default'     ELSE 'NULL::text'    END,
    CASE WHEN v_kg    THEN 'selling_unit_allows_kg'   ELSE 'NULL::boolean' END,
    CASE WHEN v_piece THEN 'selling_unit_allows_piece' ELSE 'NULL::boolean' END);
  SELECT count(*) INTO v_bak FROM public.products_910_unit_columns_backup
   WHERE snapshot_id = (SELECT snapshot_id FROM public.products_910_unit_columns_backup
                         ORDER BY snapshot_at DESC, snapshot_id DESC LIMIT 1);
  -- Counts per column through EXECUTE: a static reference to a column that
  -- does not exist would be planned even on the branch that never runs.
  v_fill := '';
  IF v_sud THEN
    EXECUTE 'SELECT count(*) FROM public.products WHERE selling_unit_default IS NOT NULL' INTO v_n;
    v_fill := v_fill || format('selling_unit_default=%s ', v_n);
  END IF;
  IF v_kg THEN
    EXECUTE 'SELECT count(*) FROM public.products WHERE selling_unit_allows_kg IS NOT NULL' INTO v_n;
    v_fill := v_fill || format('selling_unit_allows_kg=%s ', v_n);
  END IF;
  IF v_piece THEN
    EXECUTE 'SELECT count(*) FROM public.products WHERE selling_unit_allows_piece IS NOT NULL' INTO v_n;
    v_fill := v_fill || format('selling_unit_allows_piece=%s ', v_n);
  END IF;
  RAISE NOTICE '910: latest backup snapshot holds % rows; source products holds % rows (non-null: %)',
    v_bak, v_rows, coalesce(nullif(v_fill, ''), 'none');
END $$;

ALTER TABLE public.products DROP COLUMN IF EXISTS selling_unit_default;
ALTER TABLE public.products DROP COLUMN IF EXISTS selling_unit_allows_kg;
ALTER TABLE public.products DROP COLUMN IF EXISTS selling_unit_allows_piece;
-- label_en is a prod-only column (repo 704 has label_ar only; the Dart
-- app reads label_ar, never label_en). Dropping it aligns the table
-- with the repo. Any label text in it is superseded by the app's
-- default labels (lib/core/units/selling_units.dart defaultUnitLabelAr).
ALTER TABLE public.product_selling_units DROP COLUMN IF EXISTS label_en;

-- ─── E. products_public view (repo 704 §C, byte-for-byte) ───
-- DROP + CREATE (not OR REPLACE): prod's view may have a different shape
-- than the 449 16-column version, and OR REPLACE cannot remove columns.
-- Same pattern as the 704 rollback.
--
-- product_images_public (641) selects from products_public, so a plain
-- DROP of products_public fails when that view exists ("cannot drop view
-- products_public because other objects depend on it"). Least invasive
-- path: when the live view already has the 19 repo-704 columns, nothing is
-- dropped and CREATE OR REPLACE below swaps the body in place (dependents
-- stay). Only when the shape differs (prod's diverged view) do we drop the
-- dependent view, drop products_public, and recreate product_images_public
-- right after, identically to 641 (same body, same REVOKE/GRANT).
DO $shape$
DECLARE
  v_cols   text[];
  v_target text[] := ARRAY['id','merchant_id','category','name','name_ar',
    'description','description_ar','price','compare_at_price','image_url',
    'is_available','is_featured','sort_order','tags','created_at','updated_at',
    'base_unit_kind','min_money_amount','selling_units'];
BEGIN
  SELECT array_agg(a.attname::text ORDER BY a.attnum) INTO v_cols
    FROM pg_attribute a
   WHERE a.attrelid = to_regclass('public.products_public')
     AND a.attnum > 0 AND NOT a.attisdropped;
  IF v_cols IS NOT NULL AND v_cols IS DISTINCT FROM v_target THEN
    DROP VIEW IF EXISTS public.product_images_public;
    DROP VIEW public.products_public;
  END IF;
END $shape$;
CREATE OR REPLACE VIEW public.products_public
WITH (security_barrier = true) AS
SELECT p.id, p.merchant_id, p.category, p.name, p.name_ar, p.description,
       p.description_ar, p.price, p.compare_at_price, p.image_url,
       p.is_available, p.is_featured, p.sort_order, p.tags, p.created_at,
       p.updated_at,
       p.base_unit_kind,
       p.min_money_amount,
       coalesce(
         (SELECT jsonb_agg(
            jsonb_build_object(
              'id', u.id,
              'unit_kind', u.unit_kind,
              'grams', u.grams,
              'amount_egp', u.amount_egp,
              'item_count', u.item_count,
              'liters', u.liters,
              'fixed_price_egp', u.fixed_price_egp,
              'approx_weight_grams', u.approx_weight_grams,
              'label_ar', u.label_ar,
              'is_default', u.is_default,
              'sort_order', u.sort_order)
            ORDER BY u.sort_order, u.id)
          FROM public.product_selling_units u
          WHERE u.product_id = p.id AND u.is_active),
         '[]'::jsonb) AS selling_units
  FROM public.products p
 WHERE p.merchant_id IN (SELECT m.id FROM public.merchants m WHERE m.status = 'active');

COMMENT ON VIEW public.products_public IS
  '704: + base_unit_kind, min_money_amount, selling_units (active rows only). Same active-merchants-only rule as 449.';

GRANT SELECT ON public.products_public TO anon, authenticated;

-- Recreate product_images_public only if the shape change above dropped it.
DO $imgview$
BEGIN
  IF to_regclass('public.product_images_public') IS NULL
     AND to_regclass('public.product_images') IS NOT NULL THEN
    EXECUTE $v$
      CREATE VIEW public.product_images_public
      WITH (security_barrier = true) AS
      SELECT i.id, i.product_id, i.url, i.sort_order
        FROM public.product_images i
       WHERE i.product_id IN (SELECT p.id FROM public.products_public p)
    $v$;
    EXECUTE 'REVOKE ALL ON public.product_images_public FROM PUBLIC';
    EXECUTE 'REVOKE ALL ON public.product_images_public FROM anon, authenticated';
    EXECUTE 'GRANT SELECT ON public.product_images_public TO anon, authenticated';
  END IF;
END $imgview$;

-- ─── F. RLS on product_selling_units (repo 704 §D, byte-for-byte) ───
ALTER TABLE public.product_selling_units ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS product_selling_units_owner_manage
  ON public.product_selling_units;
CREATE POLICY product_selling_units_owner_manage
  ON public.product_selling_units
  FOR ALL
  TO authenticated
  USING (public.is_merchant_owner(public._product_merchant_id(product_id)))
  WITH CHECK (public.is_merchant_owner(public._product_merchant_id(product_id)));

REVOKE ALL ON public.product_selling_units FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.product_selling_units TO authenticated;

-- ─── G. get_my_product_units RPC (repo 704 §E, byte-for-byte) ───
CREATE OR REPLACE FUNCTION public.get_my_product_units(p_product_id uuid)
 RETURNS SETOF public.product_selling_units
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_merchant_id uuid;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;
  SELECT merchant_id INTO v_merchant_id
    FROM public.products WHERE id = p_product_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'PRODUCT_NOT_FOUND';
  END IF;
  IF NOT public.is_merchant_owner(v_merchant_id) THEN
    RAISE EXCEPTION 'NOT_YOUR_PRODUCT';
  END IF;
  RETURN QUERY
    SELECT * FROM public.product_selling_units
     WHERE product_id = p_product_id
     ORDER BY sort_order, id;
END;
$function$;

REVOKE ALL ON FUNCTION public.get_my_product_units(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_my_product_units(uuid) TO authenticated;

-- ─── H. 471 pin: re-pin products after the §D column additions ───
-- (repo 704 §F, byte-for-byte). The three new products columns add
-- column-privilege entries to the pinned snapshot, so the pin is retaken
-- after the columns land.
-- What was already drifted on arrival, before the re-pin can absorb it. A
-- re-pin that fixes a pre-existing drift silently makes the postcheck report
-- on what this migration did rather than on the state it found.
DO $$
DECLARE v_before text;
BEGIN
  SELECT string_agg(d, ', ' ORDER BY d) INTO v_before
    FROM public.cashier_policy_pin_drift() d;
  IF v_before IS NULL THEN
    RAISE NOTICE '910: no 471 pin drift before the re-pin';
  ELSE
    RAISE NOTICE '910: 471 pin drift BEFORE the re-pin (pre-existing, not caused here): %', v_before;
  END IF;
END $$;

INSERT INTO public.cashier_policy_pins(table_name, pin)
VALUES ('products', public._cashier_policy_set_md5('products'))
ON CONFLICT (table_name) DO UPDATE SET pin = EXCLUDED.pin, pinned_at = now();

-- Postcheck: assert the STATE (nothing drifts anywhere) and name what drifts
-- when it fails, rather than reporting that the re-pin ran.
DO $$
DECLARE v_after text;
BEGIN
  SELECT string_agg(d, ', ' ORDER BY d) INTO v_after
    FROM public.cashier_policy_pin_drift() d;
  ASSERT v_after IS NULL,
    '910: 471 policy pin drift after the re-pin: ' || coalesce(v_after, '(none)');
END $$;

-- ─── I. Repo comments (704 §A/§B, byte-for-byte) ───
COMMENT ON TABLE public.product_selling_units IS
  '704: one row per unit a product sells by. The client sends only the row id; the server prices from it.';
COMMENT ON COLUMN public.product_selling_units.grams IS
  '704: weight rows only — grams in this unit (ladder rung).';
COMMENT ON COLUMN public.product_selling_units.amount_egp IS
  '704: money rows only — the EGP amount; grams derive from price per kilo, rounded to 10 g.';
COMMENT ON COLUMN public.product_selling_units.fixed_price_egp IS
  '704: bundle/piece/pack/carton rows — merchant price for one unit. NULL means the product base price.';
COMMENT ON COLUMN public.product_selling_units.approx_weight_grams IS
  '704: bundle/piece rows — indicative weight for display only; never used in pricing.';
COMMENT ON COLUMN public.products.base_unit_kind IS
  '704: the ONE base unit of this product; products.price is the price of one base unit (per kilo for weight, per liter for liter).';
COMMENT ON COLUMN public.products.min_money_amount IS
  '704: minimum money-amount purchase for this product (EGP); NULL = study default 10 EGP. Enforced server-side in 705.';
COMMENT ON COLUMN public.products.stock_grams IS
  '704: stock in grams for weight/money lines; NULL = unlimited (same rule as stock_quantity).';
