-- Rehearsal for migration 910: run it against prod's shape, not the repo's.
--
-- Why this file exists: CI builds the chain from scratch, so 704 creates the
-- repo shape, 910's guard sees no label_en, and the backup block takes its
-- no-op branch. The copy branch - the one that has to preserve 15 merchant
-- labels on prod - is never executed anywhere before prod runs it. This test
-- fabricates prod's 757 shape inside its own transaction, runs the real
-- migration file against it, and rolls the whole thing back.
--
-- The shape fabricated here is prod's, read live on 2026-12-06 06:24 EET:
--   product_selling_units: 7 columns (id, product_id, unit_kind, label_en,
--     label_ar, is_default, created_at), 15 rows, 15 distinct products, all
--     unit_kind 'piece', every label_en and label_ar populated.
--   products: 15 rows, every selling_unit_default 'piece', plus
--     selling_unit_allows_kg / selling_unit_allows_piece.
-- Prod's 15 label_en values are one repeated string; the fixture uses 15
-- distinct ones so the copy is checked value by value, not just by count.
--
-- The runner hands each file to psql from the repo root, so \i resolves the
-- migration by its repo path. Everything below rolls back.

BEGIN;
SELECT plan(67);

CREATE TEMP TABLE _r910_expected (label_en text, label_ar text);

-- 1. Tear down to prod's shape. The view and the indexes go first because
--    they depend on the columns being dropped; 910 recreates all of them.
DROP VIEW IF EXISTS public.products_public CASCADE;
ALTER TABLE public.product_selling_units DROP CONSTRAINT IF EXISTS product_selling_units_kind_value_chk;
ALTER TABLE public.product_selling_units DROP CONSTRAINT IF EXISTS product_selling_units_unit_kind_chk;
ALTER TABLE public.product_selling_units DROP CONSTRAINT IF EXISTS product_selling_units_weight_ladder_chk;
ALTER TABLE public.product_selling_units DROP CONSTRAINT IF EXISTS product_selling_units_money_ladder_chk;
DROP INDEX IF EXISTS public.idx_product_selling_units_product;
DROP INDEX IF EXISTS public.uq_product_selling_units_weight;
DROP INDEX IF EXISTS public.uq_product_selling_units_money;
DROP INDEX IF EXISTS public.uq_product_selling_units_pack;
DROP INDEX IF EXISTS public.uq_product_selling_units_liter;
DROP INDEX IF EXISTS public.uq_product_selling_units_carton;
DROP INDEX IF EXISTS public.uq_product_selling_units_bundle_piece;
DROP INDEX IF EXISTS public.uq_product_selling_units_default;
ALTER TABLE public.product_selling_units
  DROP COLUMN IF EXISTS grams,
  DROP COLUMN IF EXISTS amount_egp,
  DROP COLUMN IF EXISTS item_count,
  DROP COLUMN IF EXISTS liters,
  DROP COLUMN IF EXISTS fixed_price_egp,
  DROP COLUMN IF EXISTS approx_weight_grams,
  DROP COLUMN IF EXISTS is_active,
  DROP COLUMN IF EXISTS sort_order,
  DROP COLUMN IF EXISTS updated_at;
ALTER TABLE public.products
  DROP COLUMN IF EXISTS base_unit_kind,
  DROP COLUMN IF EXISTS min_money_amount,
  DROP COLUMN IF EXISTS stock_grams;

-- 2. Prod-only columns, with prod's content.
ALTER TABLE public.product_selling_units ADD COLUMN IF NOT EXISTS label_en text;
ALTER TABLE public.products
  ADD COLUMN IF NOT EXISTS selling_unit_default text,
  ADD COLUMN IF NOT EXISTS selling_unit_allows_kg boolean,
  ADD COLUMN IF NOT EXISTS selling_unit_allows_piece boolean;

-- 3. Clear the marker the CI chain wrote. The chain applied 910 before this
--    file ran, so public.migration_910_marker already records the repo shape
--    (had_label_en = false). Prod, which this test simulates, has no marker at
--    all: 910 has not run there. Without this the run below hits ON CONFLICT DO
--    NOTHING, keeps the chain's record, and the guard refuses for a database
--    that is not the one under test.
DO $mk$
BEGIN
  IF to_regclass('public.migration_910_marker') IS NOT NULL THEN
    DELETE FROM public.migration_910_marker;
  END IF;
END $mk$;

-- 4. Fixtures: one merchant, 15 products, 15 selling units, one per product.
DO $fx$
DECLARE
  v_u  uuid := gen_random_uuid();
  v_m  uuid := gen_random_uuid();
  v_p  uuid;
  v_i  int;
  v_en text[] := ARRAY['كيلو','نص كيلو','ربع كيلو','كيلو ونص','ميت جرام',
                       'ميتين جرام','خمسين جرام','تلات ترب كيلو','سبعين جرام',
                       'تلاتة كيلو','خمسة كيلو','اتنين كيلو','بخمسة جنيه',
                       'بعشرة جنيه','بخمستاشر جنيه'];
  v_ar text[] := ARRAY['كيلوجرام','نصف كيلو','ربع كيلو','كيلو ونصف','مائة جرام',
                       'مائتا جرام','خمسون جرام','ثلاثة أرباع كيلو','سبعون جرام',
                       'ثلاثة كيلو','خمسة كيلو','كيلوان','خمسة جنيهات',
                       'عشرة جنيهات','خمسة عشر جنيها'];
BEGIN
  INSERT INTO auth.users(id, email) VALUES (v_u, v_u::text || '@example.invalid');
  INSERT INTO public.users(id, email, role)
    VALUES (v_u, v_u::text || '@example.invalid', 'customer')
    ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, type, status)
    VALUES (v_m, v_u, 'R910-REHEARSAL', 'restaurant', 'active');
  FOR v_i IN 1..15 LOOP
    v_p := gen_random_uuid();
    INSERT INTO public.products(id, merchant_id, category, name, price, is_available,
                                selling_unit_default, selling_unit_allows_kg,
                                selling_unit_allows_piece)
      VALUES (v_p, v_m, 'vegetables', 'R910-P' || v_i, 100 + v_i, true,
              'piece', false, true);
    INSERT INTO public.product_selling_units(id, product_id, unit_kind, label_en,
                                             label_ar, is_default, created_at)
      VALUES (gen_random_uuid(), v_p, 'piece', v_en[v_i], v_ar[v_i], true,
              now() - (v_i || ' days')::interval);
  END LOOP;
  INSERT INTO _r910_expected(label_en, label_ar)
    SELECT v_en[i], v_ar[i] FROM generate_series(1, 15) i;
END $fx$;

-- 5. Run the real migration, unmodified, against prod's shape.
\i supabase/migrations/910_704_repair_align_prod.sql

-- 6. What the copy branch has to have done.
SELECT ok(to_regclass('public.product_selling_units_910_backup') IS NOT NULL,
  'the backup table exists after 910 runs on prod shape');

SELECT is((SELECT count(*)::int FROM public.product_selling_units_910_backup), 15,
  'backup holds one row per source row (15)');

SELECT is(
  (SELECT count(DISTINCT snapshot_id)::int FROM public.product_selling_units_910_backup),
  1,
  'one snapshot id for the whole snapshot, not one per row');

SELECT is(
  (SELECT count(DISTINCT snapshot_at)::int FROM public.product_selling_units_910_backup),
  1,
  'one timestamp for the whole snapshot, so "the newest" means the newest apply');

SELECT is(
  (SELECT array_agg(md5(label_en) ORDER BY md5(label_en))
     FROM public.product_selling_units_910_backup),
  (SELECT array_agg(md5(label_en) ORDER BY md5(label_en)) FROM _r910_expected),
  'every label_en value is byte-identical in the backup');

SELECT is(
  (SELECT array_agg(md5(label_ar) ORDER BY md5(label_ar))
     FROM public.product_selling_units_910_backup),
  (SELECT array_agg(md5(label_ar) ORDER BY md5(label_ar)) FROM _r910_expected),
  'every label_ar value is byte-identical in the backup');

SELECT is(
  (SELECT count(*)::int FROM public.products_910_unit_columns_backup),
  (SELECT count(*)::int FROM public.products),
  'the products backup holds one row per source product');

SELECT is((SELECT count(*)::int FROM public.products_910_unit_columns_backup
            WHERE selling_unit_default = 'piece'), 15,
  'selling_unit_default values are preserved in the products backup');

-- 6. The end state is the repo's, on both tables.
SELECT is(
  (SELECT array_agg(attname::text ORDER BY attname) FROM pg_attribute
    WHERE attrelid = 'public.product_selling_units'::regclass
      AND attnum > 0 AND NOT attisdropped),
  (SELECT array_agg(c ORDER BY c) FROM unnest(ARRAY[
     'id','product_id','unit_kind','label_ar','is_default','created_at',
     'grams','amount_egp','item_count','liters','fixed_price_egp',
     'approx_weight_grams','is_active','sort_order','updated_at']) c),
  'product_selling_units ends on the repo 15 columns, label_en gone');

SELECT is(
  (SELECT count(*)::int FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'products'
      AND column_name IN ('selling_unit_default','selling_unit_allows_kg',
                          'selling_unit_allows_piece')), 0,
  'the three prod-only products columns are gone');

SELECT is(
  (SELECT count(*)::int FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'products'
      AND column_name IN ('base_unit_kind','min_money_amount','stock_grams')), 3,
  'the three repo products columns are present');

SELECT is(
  (SELECT count(*)::int FROM public.products p
     JOIN public.products_910_unit_columns_backup b ON b.id = p.id
    WHERE b.selling_unit_default = 'piece'
      AND p.base_unit_kind IS DISTINCT FROM 'piece'), 0,
  'every selling_unit_default of piece mapped to base_unit_kind piece');

SELECT is(
  (SELECT count(*)::int FROM public.products p
     JOIN public.merchants m ON m.id = p.merchant_id
    WHERE m.name = 'R910-REHEARSAL' AND p.base_unit_kind = 'piece'), 15,
  'all 15 fixture products kept a base_unit_kind');

SELECT is((SELECT count(*)::int FROM public.product_selling_units), 15,
  'all 15 rows survive the repair on prod shape');

SELECT is(
  (SELECT count(*)::int FROM public.product_selling_units_910_backup),
  (SELECT count(*)::int FROM public.product_selling_units),
  'the backup row count equals the surviving source row count');

-- The marker and the rollback guard: 910 must record that it ran, in both
-- branches, or the rollback cannot tell this database from one 910 never
-- touched.
SELECT is((SELECT count(*)::int FROM public.migration_910_marker), 1,
  '910 wrote exactly one marker row');

SELECT is((SELECT had_label_en FROM public.migration_910_marker), true,
  'the marker records that label_en was present when 910 ran');

SELECT lives_ok('SELECT public._910_rollback_guard()',
  'the rollback guard passes while the marker records a real apply');

-- 7. A second run is a no-op: the guard sees no label_en, the backup is not
--    doubled, and nothing raises.
\i supabase/migrations/910_704_repair_align_prod.sql

SELECT is((SELECT count(*)::int FROM public.product_selling_units_910_backup), 15,
  'second run leaves the backup at 15 rows, not 30');

SELECT is(
  (SELECT count(DISTINCT snapshot_id)::int FROM public.product_selling_units_910_backup),
  1,
  'the second run adds no snapshot id, so the selector still reads the real apply');

SELECT is(
  (SELECT (SELECT count(*)::int FROM public.product_selling_units)
        + (SELECT count(*)::int FROM public.products)),
  (SELECT (SELECT count(*)::int FROM public.product_selling_units_910_backup)
        + (SELECT count(*)::int FROM public.products_910_unit_columns_backup)),
  'second run changes no row counts');

SELECT is((SELECT had_label_en FROM public.migration_910_marker), true,
  'the second run leaves the marker as first written, not overwritten');

-- 9. The partial shape: selling_unit_default present and populated, its two
--    companion flags absent. The snapshot must still be taken, with the
--    missing columns written as null. The marker is cleared first so this apply
--    records the partial shape, which is what the rollback reads.
DELETE FROM public.migration_910_marker;
ALTER TABLE public.products ADD COLUMN IF NOT EXISTS selling_unit_default text;
UPDATE public.products SET selling_unit_default = 'kg'
 WHERE id IN (SELECT id FROM public.products ORDER BY id LIMIT 3);
\i supabase/migrations/910_704_repair_align_prod.sql

SELECT is(
  (SELECT count(DISTINCT snapshot_id)::int FROM public.products_910_unit_columns_backup),
  2,
  'the partial-shape apply writes its own snapshot id, separate from the first apply');

SELECT is(
  (SELECT count(*)::int FROM public.products_910_unit_columns_backup b
    WHERE b.snapshot_id = (SELECT snapshot_id FROM public.products_910_unit_columns_backup
                            ORDER BY snapshot_at DESC, snapshot_id DESC LIMIT 1)),
  (SELECT count(*)::int FROM public.products),
  'the newest snapshot id covers the whole apply, so the selector lands on it, not on a sliver');

SELECT is(
  (SELECT count(*)::int FROM public.products_910_unit_columns_backup b
    WHERE b.snapshot_id = (SELECT snapshot_id FROM public.products_910_unit_columns_backup
                            ORDER BY snapshot_at DESC, snapshot_id DESC LIMIT 1)
      AND b.selling_unit_default = 'kg'), 3,
  'a populated selling_unit_default is snapshotted without its companion flags');

SELECT is(
  (SELECT count(*)::int FROM public.products_910_unit_columns_backup b
    WHERE b.snapshot_id = (SELECT snapshot_id FROM public.products_910_unit_columns_backup
                            ORDER BY snapshot_at DESC, snapshot_id DESC LIMIT 1)
      AND b.selling_unit_allows_kg IS NULL AND b.selling_unit_allows_piece IS NULL),
  (SELECT count(*)::int FROM public.products),
  'the columns that did not exist are written as null in that snapshot');

-- 10. The rollback on that partial shape. Its step 7 used to re-add all four
--     columns unconditionally, which would hand a database that only ever had
--     selling_unit_default a schema it never had. Run in a savepoint so the
--     rest of the rehearsal keeps its state.
SAVEPOINT r910;
\i supabase/rollback/910_704_repair_align_prod_rollback.sql

SELECT is(
  (SELECT count(*)::int FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'products'
      AND column_name = 'selling_unit_default'), 1,
  'the rollback re-adds the column the database actually had');

SELECT is(
  (SELECT count(*)::int FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'products'
      AND column_name IN ('selling_unit_allows_kg','selling_unit_allows_piece')), 0,
  'and does not invent the companion flags that were never there');

SELECT is(
  (SELECT count(*)::int FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'product_selling_units'
      AND column_name = 'label_en'), 0,
  'nor label_en, which this database had already lost');

SELECT is(has_table_privilege('authenticated', 'public.product_selling_units', 'INSERT'),
  false,
  'the rollback revokes the DML grant 910 added');

SELECT is((SELECT obj_description('public.product_selling_units'::regclass)), NULL,
  'the rollback drops the table comment 910 set, because the shape it described is gone');

ROLLBACK TO SAVEPOINT r910;

-- 11. The canonical shape plus one extra column: 704's twelve columns already
--     there, and a populated selling_unit_default on top. 910 repairs it, so the
--     guard passes - and the rollback must drop only the columns 910 created,
--     not the twelve that were there before it ran.
ALTER TABLE public.product_selling_units
  ADD COLUMN IF NOT EXISTS grams int,
  ADD COLUMN IF NOT EXISTS amount_egp numeric(10,2),
  ADD COLUMN IF NOT EXISTS item_count int,
  ADD COLUMN IF NOT EXISTS liters numeric(10,3),
  ADD COLUMN IF NOT EXISTS fixed_price_egp numeric(10,2),
  ADD COLUMN IF NOT EXISTS approx_weight_grams int,
  ADD COLUMN IF NOT EXISTS is_active boolean,
  ADD COLUMN IF NOT EXISTS sort_order int,
  ADD COLUMN IF NOT EXISTS updated_at timestamptz;
ALTER TABLE public.products
  ADD COLUMN IF NOT EXISTS base_unit_kind text,
  ADD COLUMN IF NOT EXISTS min_money_amount numeric(10,2),
  ADD COLUMN IF NOT EXISTS stock_grams int;
ALTER TABLE public.products ADD COLUMN IF NOT EXISTS selling_unit_default text;
UPDATE public.products SET selling_unit_default = 'piece' WHERE selling_unit_default IS NULL;
DELETE FROM public.migration_910_marker;
\i supabase/migrations/910_704_repair_align_prod.sql

SELECT is((SELECT cardinality(had_psu_columns) FROM public.migration_910_marker), 9,
  'the marker records the nine canonical product_selling_units columns it found');

SELECT is((SELECT cardinality(had_products_columns) FROM public.migration_910_marker), 3,
  'and the three canonical products columns');

-- The same arm for the objects beside the columns. On this database 910 has
-- already created all of them, so the apply above found them there and created
-- none of them - which is exactly what a database at canonical 704 looks like
-- from the marker's side.
SELECT is((SELECT cardinality(had_psu_indexes) FROM public.migration_910_marker), 8,
  'the marker records the eight repair indexes it found already there');

SELECT is((SELECT cardinality(had_psu_constraints) FROM public.migration_910_marker), 4,
  'and the four repair constraints');

SELECT is((SELECT had_policy FROM public.migration_910_marker), true,
  'and that the RLS policy predated it');

SELECT is((SELECT had_rpc FROM public.migration_910_marker), true,
  'and the get_my_product_units RPC');

SELECT is((SELECT had_products_public FROM public.migration_910_marker), true,
  'and the products_public view');

SELECT is((SELECT had_product_images_public FROM public.migration_910_marker), true,
  'and product_images_public');

SAVEPOINT r910b;
\i supabase/rollback/910_704_repair_align_prod_rollback.sql

SELECT is(
  (SELECT count(*)::int FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'product_selling_units'
      AND column_name IN ('grams','amount_egp','item_count','liters',
                          'fixed_price_egp','approx_weight_grams','is_active',
                          'sort_order','updated_at')), 9,
  'the rollback leaves the nine canonical columns that were there before 910');

SELECT is(
  (SELECT count(*)::int FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'products'
      AND column_name IN ('base_unit_kind','min_money_amount','stock_grams')), 3,
  'and the three canonical products columns');

SELECT is(
  (SELECT count(*)::int FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'products'
      AND column_name = 'selling_unit_default'), 1,
  'while the extra column 910 dropped comes back empty, as before');

SELECT is(
  (SELECT count(*)::int FROM pg_indexes
    WHERE schemaname = 'public'
      AND indexname IN ('uq_product_selling_units_default',
                        'uq_product_selling_units_bundle_piece',
                        'uq_product_selling_units_carton',
                        'uq_product_selling_units_liter',
                        'uq_product_selling_units_pack',
                        'uq_product_selling_units_money',
                        'uq_product_selling_units_weight',
                        'idx_product_selling_units_product')), 8,
  'the rollback leaves the eight indexes that were there before 910');

SELECT is(
  (SELECT count(*)::int FROM pg_constraint
    WHERE conrelid = 'public.product_selling_units'::regclass
      AND conname IN ('product_selling_units_money_ladder_chk',
                      'product_selling_units_weight_ladder_chk',
                      'product_selling_units_unit_kind_chk',
                      'product_selling_units_kind_value_chk')), 4,
  'and the four constraints');

SELECT is(
  (SELECT count(*)::int FROM pg_policies
    WHERE schemaname = 'public' AND tablename = 'product_selling_units'
      AND policyname = 'product_selling_units_owner_manage'), 1,
  'and the RLS policy');

SELECT is(
  (SELECT count(*)::int FROM pg_proc p
     JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname = 'get_my_product_units'), 1,
  'and the get_my_product_units RPC');

SELECT is(to_regclass('public.products_public') IS NOT NULL, true,
  'and the products_public view');

SELECT is(to_regclass('public.product_images_public') IS NOT NULL, true,
  'and product_images_public');

ROLLBACK TO SAVEPOINT r910b;

-- 12. The other direction: a database where 910 created every one of these
--     objects. None of them was there before it ran, so the rollback has to
--     remove all of them - and must not recreate a view the database never had.
--     label_en is put back first so the apply has something to repair and the
--     guard passes; it drops label_en again on its way through.
DROP VIEW IF EXISTS public.product_images_public;
DROP VIEW IF EXISTS public.products_public;
DROP POLICY IF EXISTS product_selling_units_owner_manage
  ON public.product_selling_units;
DROP FUNCTION IF EXISTS public.get_my_product_units(uuid);
DROP INDEX IF EXISTS public.uq_product_selling_units_default;
DROP INDEX IF EXISTS public.uq_product_selling_units_bundle_piece;
DROP INDEX IF EXISTS public.uq_product_selling_units_carton;
DROP INDEX IF EXISTS public.uq_product_selling_units_liter;
DROP INDEX IF EXISTS public.uq_product_selling_units_pack;
DROP INDEX IF EXISTS public.uq_product_selling_units_money;
DROP INDEX IF EXISTS public.uq_product_selling_units_weight;
DROP INDEX IF EXISTS public.idx_product_selling_units_product;
ALTER TABLE public.product_selling_units
  DROP CONSTRAINT IF EXISTS product_selling_units_money_ladder_chk;
ALTER TABLE public.product_selling_units
  DROP CONSTRAINT IF EXISTS product_selling_units_weight_ladder_chk;
ALTER TABLE public.product_selling_units
  DROP CONSTRAINT IF EXISTS product_selling_units_unit_kind_chk;
ALTER TABLE public.product_selling_units
  DROP CONSTRAINT IF EXISTS product_selling_units_kind_value_chk;
DELETE FROM public.migration_910_marker;
ALTER TABLE public.product_selling_units ADD COLUMN IF NOT EXISTS label_en text;
\i supabase/migrations/910_704_repair_align_prod.sql

SELECT is((SELECT cardinality(had_psu_indexes) FROM public.migration_910_marker), 0,
  'with none of the indexes there, the marker records none');

SELECT is((SELECT cardinality(had_psu_constraints) FROM public.migration_910_marker), 0,
  'and none of the constraints');

SELECT is((SELECT had_policy FROM public.migration_910_marker), false,
  'and no policy');

SELECT is((SELECT had_rpc FROM public.migration_910_marker), false,
  'and no RPC');

SELECT is((SELECT had_products_public FROM public.migration_910_marker), false,
  'and no products_public view');

SAVEPOINT r910c;
\i supabase/rollback/910_704_repair_align_prod_rollback.sql

SELECT is(
  (SELECT count(*)::int FROM pg_indexes
    WHERE schemaname = 'public'
      AND indexname IN ('uq_product_selling_units_default',
                        'uq_product_selling_units_bundle_piece',
                        'uq_product_selling_units_carton',
                        'uq_product_selling_units_liter',
                        'uq_product_selling_units_pack',
                        'uq_product_selling_units_money',
                        'uq_product_selling_units_weight',
                        'idx_product_selling_units_product')), 0,
  'the rollback drops the eight indexes 910 created');

SELECT is(
  (SELECT count(*)::int FROM pg_constraint
    WHERE conrelid = 'public.product_selling_units'::regclass
      AND conname IN ('product_selling_units_money_ladder_chk',
                      'product_selling_units_weight_ladder_chk',
                      'product_selling_units_unit_kind_chk',
                      'product_selling_units_kind_value_chk')), 0,
  'and the four constraints');

SELECT is(
  (SELECT count(*)::int FROM pg_policies
    WHERE schemaname = 'public' AND tablename = 'product_selling_units'
      AND policyname = 'product_selling_units_owner_manage'), 0,
  'and the policy');

SELECT is(
  (SELECT count(*)::int FROM pg_proc p
     JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname = 'get_my_product_units'), 0,
  'and the RPC');

SELECT is(to_regclass('public.products_public') IS NULL, true,
  'and does not recreate a view the database never had');

ROLLBACK TO SAVEPOINT r910c;

-- 13. A marker written before the object record existed: the six fields are
--     absent, which is not the same as false. Unknown cannot be acted on - the
--     rollback would have to drop the columns those objects sit on while
--     keeping the objects, which fails or takes them with it - so the guard
--     refuses before anything is dropped, and nothing is. Run inside a
--     savepoint: without it the six NULLs stay in the marker and every later
--     assertion about the guard would be passing because of this state rather
--     than because of what it claims to test.
SAVEPOINT r910d;
UPDATE public.migration_910_marker
   SET had_psu_indexes = NULL, had_psu_constraints = NULL,
       had_policy = NULL, had_rpc = NULL,
       had_products_public = NULL, had_product_images_public = NULL
 WHERE id;

SELECT lives_ok($g$
  DO $do$
  BEGIN
    BEGIN
      PERFORM public._910_rollback_guard();
      RAISE EXCEPTION 'the guard did not refuse';
    EXCEPTION WHEN raise_exception THEN
      IF SQLERRM NOT LIKE 'ROLLBACK_910_REFUSED%' THEN RAISE; END IF;
    END;
  END $do$;
$g$, 'an absent object record makes the guard refuse, rather than drop objects it cannot identify');

SELECT is(
  (SELECT count(*)::int FROM pg_indexes
    WHERE schemaname = 'public'
      AND indexname IN ('uq_product_selling_units_default',
                        'uq_product_selling_units_bundle_piece',
                        'uq_product_selling_units_carton',
                        'uq_product_selling_units_liter',
                        'uq_product_selling_units_pack',
                        'uq_product_selling_units_money',
                        'uq_product_selling_units_weight',
                        'idx_product_selling_units_product')), 8,
  'and the eight indexes are still there, because the refusal ran before any drop');

SELECT is(
  (SELECT count(*)::int FROM pg_proc p
     JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname = 'get_my_product_units'), 1,
  'and so is the RPC');

ROLLBACK TO SAVEPOINT r910d;

SELECT lives_ok('SELECT public._910_rollback_guard()',
  'with the object record restored, the guard passes again - so the refusal above came from the record and not from a leftover');

-- 14. A marker table that has not been widened at all: the six columns are
--     absent from the schema, not merely null. The guard must refuse on that
--     too rather than raise undefined_column halfway through a rollback.
SAVEPOINT r910e;
ALTER TABLE public.migration_910_marker DROP COLUMN had_policy;

SELECT lives_ok($g$
  DO $do$
  BEGIN
    BEGIN
      PERFORM public._910_rollback_guard();
      RAISE EXCEPTION 'the guard did not refuse';
    EXCEPTION WHEN raise_exception THEN
      IF SQLERRM NOT LIKE 'ROLLBACK_910_REFUSED%' THEN RAISE; END IF;
    END;
  END $do$;
$g$, 'a marker table without the object columns is refused, not a runtime error mid-rollback');

ROLLBACK TO SAVEPOINT r910e;

-- The guard has to agree with the apply about what 910 changed. This database
-- is the partial shape: the apply backed up and repaired it, so the guard must
-- pass on the marker that apply wrote.
SELECT lives_ok('SELECT public._910_rollback_guard()',
  'the guard passes on a partial-shape marker, because 910 did repair that database');

-- And it must still refuse a database that really was canonical 704, where
-- 910 changed nothing and this rollback would drop 704's own work.
UPDATE public.migration_910_marker
   SET had_label_en = false, had_products_unit_columns = false,
       had_selling_unit_default = false, had_allows_kg = false,
       had_allows_piece = false, changed_something = false
 WHERE id;

SELECT lives_ok($g$
  DO $do$
  BEGIN
    BEGIN
      PERFORM public._910_rollback_guard();
      RAISE EXCEPTION 'the guard did not refuse';
    EXCEPTION WHEN raise_exception THEN
      IF SQLERRM NOT LIKE 'ROLLBACK_910_REFUSED%' THEN RAISE; END IF;
    END;
  END $do$;
$g$, 'the guard refuses a marker that says canonical 704, so it cannot fire on a real one');

-- And the flags are the record, not the input: put them all back to true and
-- leave changed_something false, and the guard must still refuse. This is the
-- arm that would have caught the widening disagreement.
UPDATE public.migration_910_marker
   SET had_label_en = true, had_selling_unit_default = true,
       had_allows_kg = true, had_allows_piece = true,
       changed_something = false
 WHERE id;

SELECT lives_ok($g$
  DO $do$
  BEGIN
    BEGIN
      PERFORM public._910_rollback_guard();
      RAISE EXCEPTION 'the guard did not refuse';
    EXCEPTION WHEN raise_exception THEN
      IF SQLERRM NOT LIKE 'ROLLBACK_910_REFUSED%' THEN RAISE; END IF;
    END;
  END $do$;
$g$, 'the guard reads changed_something and nothing else, so a widening cannot disagree with it');

-- With the marker gone, the guard must refuse rather than drop what 704 made.
DELETE FROM public.migration_910_marker;
SELECT lives_ok($g$
  DO $do$
  BEGIN
    BEGIN
      PERFORM public._910_rollback_guard();
      RAISE EXCEPTION 'the guard did not refuse';
    EXCEPTION WHEN raise_exception THEN
      IF SQLERRM NOT LIKE 'ROLLBACK_910_REFUSED%' THEN RAISE; END IF;
    END;
  END $do$;
$g$, 'the rollback guard refuses once the marker is gone');

SELECT * FROM finish();
ROLLBACK;
