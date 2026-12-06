-- Rollback for migration 910: 704 repair (align prod with repo 704).
-- Restores prod to its pre-repair state as far as it is recoverable:
-- the 449-era products_public view, the 704 columns dropped, and the
-- wrong-704 columns re-added. Run only if 705 has NOT been applied
-- (705 depends on the repaired columns); if 705 is already applied,
-- roll 705 back first.
--
-- DATA LOSS (unavoidable, documented — prod data is demo):
--   * The backfilled values (weight 1000 g, money 10 EGP, pack 10,
--     carton 30, liter 1 L) are not recoverable — the pre-repair rows
--     carried no value at all.
--   * Rows deduped by the repair (duplicates that would have violated
--     the unique indexes) are not restored by this rollback, but every
--     one of them is in public.product_selling_units_910_backup.
--   * selling_unit_default values and label_en text are RECOVERABLE.
--     910 copies every row into public.product_selling_units_910_backup
--     and public.products_910_unit_columns_backup before it changes or
--     drops anything, and THIS ROLLBACK DOES NOT DROP THOSE TABLES. What
--     is not recoverable is the derived base_unit_kind: the mapping from
--     selling_unit_default is one-way for 'kg'/'kilo'/'g'/'gram' and for
--     unmapped values that fell back to 'piece'. Hand restore, after this
--     rollback has re-added the columns the marker says were there:
--
--     Each apply writes ONE snapshot id for its whole snapshot. Restore from
--     the NEWEST snapshot that actually carries the values 910 destroyed, and
--     never from one that is empty in those columns. Newest wins because a
--     second apply after real data changes takes no snapshot at all (both
--     branches return early once the columns are gone), so a later snapshot
--     exists only when a rollback re-added the columns and the operator
--     repopulated them - and that repopulation is the newer truth. Empty
--     snapshots are excluded because the rollback re-adds the columns empty,
--     and a reapply with no hand restore would otherwise put blanks over the
--     rows still pending recovery.
--
--     Costs, written down so they are not discovered later: an operator who
--     deliberately clears the labels and re-applies gets the older text back on
--     rollback, because the newer snapshot has nothing to offer; a pre-910
--     database whose labels were all empty qualifies no snapshot, so the
--     restore writes nothing, which is correct because nothing was lost; and
--     the predicate names columns, so a column added to the snapshot later
--     needs the predicate extended.
--
--     Step 7 re-adds `label_en` and each products column only when the marker
--     recorded it, so a hand restore names only the columns that came back:
--     leave `label_en = ...` out when `had_label_en` is false, and leave each
--     `selling_unit_allows_* = ...` out when its own flag is false. Naming a
--     column the rollback did not re-add is an error, not a no-op.
--
--     Each column picks its OWN source row. A snapshot is not a unit of truth:
--     the rollback re-adds label_en and label_ar empty while unit_kind survives,
--     so a reapply writes a snapshot whose label_ar is populated and whose
--     label_en is null. Selecting one snapshot and reading every column from it
--     would then write that null over the English text. For each column take the
--     newest snapshot where THAT column is not null, independently:
--
--       UPDATE product_selling_units u SET
--              label_en   = (SELECT b.label_en FROM public.product_selling_units_910_backup b
--                             WHERE b.id = u.id AND b.label_en IS NOT NULL
--                             ORDER BY b.snapshot_at DESC, b.snapshot_id DESC LIMIT 1),
--              label_ar   = (SELECT b.label_ar FROM public.product_selling_units_910_backup b
--                             WHERE b.id = u.id AND b.label_ar IS NOT NULL
--                             ORDER BY b.snapshot_at DESC, b.snapshot_id DESC LIMIT 1),
--              unit_kind  = (SELECT b.unit_kind FROM public.product_selling_units_910_backup b
--                             WHERE b.id = u.id AND b.unit_kind IS NOT NULL
--                             ORDER BY b.snapshot_at DESC, b.snapshot_id DESC LIMIT 1),
--              is_default = (SELECT b.is_default FROM public.product_selling_units_910_backup b
--                             WHERE b.id = u.id
--                             ORDER BY b.snapshot_at DESC, b.snapshot_id DESC LIMIT 1)
--        WHERE u.id IN (SELECT id FROM public.product_selling_units_910_backup);
--
--     Reinsert rows the dedup removed the same way, one row per id, with each
--     column from its own newest non-null snapshot. products works identically,
--     with selling_unit_default and the two flags each choosing their own row.
--
--     This is the rule for EVERY restore in this repo, not only this one. A
--     restore that picks one snapshot and reads all its columns from that row
--     takes columns from a row that never carried them, and the loss is silent.
--     Copy this per-column shape when writing the next rollback.
--
--     Costs, written down so they are not discovered later: a column that was
--     null in every snapshot stays null, which is right because nothing was
--     there to lose; an operator who deliberately clears one column and
--     reapplies gets the older value back for that column only, not for the
--     others; and the lookup names columns, so a column added to the snapshot
--     later needs its own line here.
--
--   * The wrong 704's exact view/RLS (if it created any) is NOT
--     restored — it was never in the repo and its shape is unknown.
--     The rollback restores the 449 view, which is the last KNOWN
--     view before 704.
--
--   * The same rule covers the objects beside the columns, and it is the rule
--     for every restore in this repo. The marker records which of the eight
--     indexes, the four constraints, the policy, the RPC and the two views were
--     already there when 910 ran, and this rollback removes only the ones 910
--     created. On a database at canonical 704 every one of them was 704's, so
--     the rollback leaves all of them standing; on a database where 910 created
--     them it removes them and does not recreate a view the database never had.
--
--     Absent is not false. A marker written before this record existed has NULL
--     in those six fields, which means unknown, and unknown means this rollback
--     does not drop. It says so with a NOTICE rather than deciding quietly. The
--     asymmetry is deliberate: a leftover index is a cleanup, a dropped index
--     on production is an outage.
-- No top-level BEGIN/COMMIT (migration_txn_lint.sh).
-- ORDER MATTERS: products_public depends on product_selling_units
-- (its selling_units subquery), so the view must be dropped BEFORE
-- the 9 columns are dropped; and CREATE OR REPLACE VIEW cannot
-- remove columns, so the 449 view is restored with a plain CREATE
-- VIEW after the drop.

-- 0. Refuse unless 910 actually ran here.
-- 910 writes public.migration_910_marker in both branches. Without it, this
-- rollback drops columns, a policy, an RPC and a view on a database where 910
-- did nothing - and on a database already at canonical 704 everything it drops
-- is 704's work. The guard raises with the reason instead of guessing.
SELECT public._910_rollback_guard();

-- 1. Drop the RPC - only if 910 created it. The apply replaces it with
--    CREATE OR REPLACE, so on a database that already had it the function is
--    704's, restored to 704's body by the apply; dropping it here would take
--    away an object the rollback did not create.
DO $rpc$
DECLARE
  v_had boolean;
BEGIN
  SELECT had_rpc INTO v_had FROM public.migration_910_marker WHERE id;
  IF v_had IS NULL THEN
    RAISE NOTICE '910 rollback: the marker predates the object record, so the RPC is left standing';
  ELSIF NOT v_had THEN
    EXECUTE 'DROP FUNCTION IF EXISTS public.get_my_product_units(uuid)';
  END IF;
END $rpc$;

-- 2. Drop the view FIRST — it depends on product_selling_units.
--    product_images_public (641) depends on products_public: drop it first
--    and recreate it identically after step 8.
DROP VIEW IF EXISTS public.product_images_public;
DROP VIEW IF EXISTS public.products_public;

-- 3. Drop the RLS policy - only if 910 created it. Same rule as the RPC: the
--    apply drops and recreates the policy, so a database at canonical 704 ends
--    the apply with 704's policy body and keeps it through the rollback.
DO $pol$
DECLARE
  v_had boolean;
BEGIN
  SELECT had_policy INTO v_had FROM public.migration_910_marker WHERE id;
  IF v_had IS NULL THEN
    RAISE NOTICE '910 rollback: the marker predates the object record, so the policy is left standing';
  ELSIF NOT v_had THEN
    EXECUTE 'DROP POLICY IF EXISTS product_selling_units_owner_manage
               ON public.product_selling_units';
  END IF;
END $pol$;

-- 3b. Revoke the DML grant 910 added. A rollback that leaves a privilege
--     behind has not rolled back. The table itself stays (wrong-704 created
--     it), so RLS is left ENABLED: with the policy gone no client role has
--     access, which is the safe direction. Privileges wrong-704 may have
--     granted are not restored, same as its view and RLS (see the header).
REVOKE SELECT, INSERT, UPDATE, DELETE
  ON public.product_selling_units FROM authenticated;

-- 4. Drop the 8 repair indexes - only the ones 910 created. The apply creates
--    them with IF NOT EXISTS, so on a database that already carried an index of
--    the same name 910 created nothing there and this must leave it alone.
DO $idx$
DECLARE
  v_had text[];
  i     text;
BEGIN
  SELECT had_psu_indexes INTO v_had FROM public.migration_910_marker WHERE id;
  IF v_had IS NULL THEN
    RAISE NOTICE '910 rollback: the marker predates the object record, so the indexes are left standing';
    RETURN;
  END IF;
  FOREACH i IN ARRAY ARRAY['uq_product_selling_units_default',
                           'uq_product_selling_units_bundle_piece',
                           'uq_product_selling_units_carton',
                           'uq_product_selling_units_liter',
                           'uq_product_selling_units_pack',
                           'uq_product_selling_units_money',
                           'uq_product_selling_units_weight',
                           'idx_product_selling_units_product'] LOOP
    IF NOT (i = ANY (v_had)) THEN
      EXECUTE format('DROP INDEX IF EXISTS public.%I', i);
    END IF;
  END LOOP;
END $idx$;

-- 5. Drop the 4 repair constraints - only the ones 910 created. The apply
--    drops and re-adds each one, so on a database at canonical 704 the body
--    that survives the rollback is 704's own.
DO $con$
DECLARE
  v_had text[];
  k     text;
BEGIN
  SELECT had_psu_constraints INTO v_had FROM public.migration_910_marker WHERE id;
  IF v_had IS NULL THEN
    RAISE NOTICE '910 rollback: the marker predates the object record, so the constraints are left standing';
    RETURN;
  END IF;
  FOREACH k IN ARRAY ARRAY['product_selling_units_money_ladder_chk',
                           'product_selling_units_weight_ladder_chk',
                           'product_selling_units_unit_kind_chk',
                           'product_selling_units_kind_value_chk'] LOOP
    IF NOT (k = ANY (v_had)) THEN
      EXECUTE format('ALTER TABLE public.product_selling_units
                        DROP CONSTRAINT IF EXISTS %I', k);
    END IF;
  END LOOP;
END $con$;

-- 6. Drop the 9 columns the repair added - only the ones it added. The marker
--    names the canonical columns that were already there, and a database at
--    canonical 704 that also carried selling_unit_default passes the guard, so
--    an unconditional drop would take 704's own columns with no snapshot of
--    their values.
DO $$
DECLARE
  v_had text[];
  c     text;
BEGIN
  SELECT had_psu_columns INTO v_had FROM public.migration_910_marker WHERE id;
  FOREACH c IN ARRAY ARRAY['updated_at','sort_order','is_active',
                           'approx_weight_grams','fixed_price_egp','liters',
                           'item_count','amount_egp','grams'] LOOP
    IF NOT (c = ANY (coalesce(v_had, '{}'::text[]))) THEN
      EXECUTE format('ALTER TABLE public.product_selling_units DROP COLUMN IF EXISTS %I', c);
    END IF;
  END LOOP;
END $$;

-- 7. Re-add the wrong-704 columns the database actually had, and only those.
--    The marker recorded which of them existed before 910. Re-adding one that
--    was never there would change the schema rather than restore it, which is
--    the case on a partially-repaired database that carried selling_unit_default
--    without its companion flags. Values come back by hand from the backup
--    tables (see the header); these columns come back empty.
DO $$
DECLARE
  v_le    boolean;
  v_sud   boolean;
  v_kg    boolean;
  v_piece boolean;
BEGIN
  SELECT had_label_en, had_selling_unit_default, had_allows_kg, had_allows_piece
    INTO v_le, v_sud, v_kg, v_piece
    FROM public.migration_910_marker WHERE id;
  IF v_le THEN
    EXECUTE 'ALTER TABLE public.product_selling_units ADD COLUMN IF NOT EXISTS label_en text';
  END IF;
  IF v_sud THEN
    EXECUTE 'ALTER TABLE public.products ADD COLUMN IF NOT EXISTS selling_unit_default text';
  END IF;
  IF v_kg THEN
    EXECUTE 'ALTER TABLE public.products ADD COLUMN IF NOT EXISTS selling_unit_allows_kg boolean';
  END IF;
  IF v_piece THEN
    EXECUTE 'ALTER TABLE public.products ADD COLUMN IF NOT EXISTS selling_unit_allows_piece boolean';
  END IF;
END $$;

-- 8. Restore the 449 products_public view, byte-for-byte (449:296) - but only
--    on a database that had it before 910. Where 910 created the view,
--    recreating it here would leave behind the object the rollback exists to
--    remove.
--    Plain CREATE VIEW (not OR REPLACE): OR REPLACE cannot drop the
--    three 704 columns.
DO $ppub$
DECLARE
  v_had boolean;
BEGIN
  SELECT had_products_public INTO v_had FROM public.migration_910_marker WHERE id;
  -- Recorded absent: 910 created it, so the drop above already removed it and
  -- recreating it here would leave an object the rollback exists to remove.
  -- Recorded present, or unknown because the marker predates the record: put
  -- the known-good 449 view back, because leaving the database without a view
  -- is the loss this rollback is trying to avoid.
  IF v_had IS FALSE THEN
    RAISE NOTICE '910 rollback: products_public did not exist before 910, so it is not recreated';
    RETURN;
  END IF;
  EXECUTE $v$
  CREATE VIEW public.products_public
  WITH (security_barrier = true) AS
  SELECT p.id, p.merchant_id, p.category, p.name, p.name_ar, p.description,
         p.description_ar, p.price, p.compare_at_price, p.image_url,
         p.is_available, p.is_featured, p.sort_order, p.tags, p.created_at,
         p.updated_at
    FROM public.products p
   WHERE p.merchant_id IN (SELECT m.id FROM public.merchants m WHERE m.status = 'active')
  $v$;
  EXECUTE $c$
  COMMENT ON VIEW public.products_public IS
    '449: public product browse shape (guest menu, customer search). '
    'Products of active merchants only; no sku/barcode/reorder_level/'
    'stock_quantity/preset provenance. Owners read their own full rows via '
    'get_my_products; no owner branch here by design.'
  $c$;
  EXECUTE 'REVOKE ALL ON public.products_public FROM PUBLIC';
  EXECUTE 'REVOKE ALL ON public.products_public FROM anon, authenticated';
  EXECUTE 'GRANT SELECT ON public.products_public TO anon, authenticated';
END $ppub$;

-- 8b. Recreate product_images_public (641), same body and grants - only if the
--     database had it before 910.
DO $imgview$
DECLARE
  v_had boolean;
BEGIN
  SELECT had_product_images_public INTO v_had FROM public.migration_910_marker WHERE id;
  IF v_had IS NOT FALSE
     AND to_regclass('public.product_images_public') IS NULL
     AND to_regclass('public.products_public') IS NOT NULL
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

-- 9. Drop the products columns the repair added, and only those (data in them
--    is lost - expected: the repair data is unit config only, recreatable from
--    the merchant form; base_unit_kind values came from the now-dropped
--    selling_unit_default column). Same rule as step 6: the marker names the
--    canonical columns that were already there.
DO $$
DECLARE
  v_had text[];
  c     text;
BEGIN
  SELECT had_products_columns INTO v_had FROM public.migration_910_marker WHERE id;
  FOREACH c IN ARRAY ARRAY['stock_grams','min_money_amount','base_unit_kind'] LOOP
    IF NOT (c = ANY (coalesce(v_had, '{}'::text[]))) THEN
      EXECUTE format('ALTER TABLE public.products DROP COLUMN IF EXISTS %I', c);
    END IF;
  END LOOP;
END $$;

-- 9b. Drop the table comment 910 set: it describes the 704 shape this
--     rollback has just removed. Column comments went with their columns.
COMMENT ON TABLE public.product_selling_units IS NULL;

-- 10. Re-pin products to the restored (pre-repair) column set so the
--     471 pin check passes again (563 rollback pattern).
INSERT INTO public.cashier_policy_pins(table_name, pin)
VALUES ('products', public._cashier_policy_set_md5('products'))
ON CONFLICT (table_name) DO UPDATE SET pin = EXCLUDED.pin, pinned_at = now();

-- 10b. Assert the state, not that the re-pin ran: the same postcheck the
--      apply does, so a rollback that leaves drift cannot pass silently.
DO $$
DECLARE v_after text;
BEGIN
  SELECT string_agg(d, ', ' ORDER BY d) INTO v_after
    FROM public.cashier_policy_pin_drift() d;
  ASSERT v_after IS NULL,
    '910 rollback: 471 policy pin drift after the re-pin: ' || coalesce(v_after, '(none)');
END $$;

-- 11. Remove the marker and its guard: after this rollback 910 has not run
--     here, and a second rollback must refuse rather than repeat. The two
--     backup tables are deliberately NOT dropped; see the header.
DROP FUNCTION IF EXISTS public._910_rollback_guard();
DROP TABLE IF EXISTS public.migration_910_marker;
