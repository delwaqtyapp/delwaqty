-- 1136_pos_stock_drop_product_inventory_rollback.sql
--
-- What this rollback does, and what it cannot do.
--
-- CANNOT: product_inventory does not come back. The table and every row it held were dropped
-- by 1136, and nothing in this repository keeps a copy of a dropped table. 1134 snapshotted the
-- products it disagreed about into pos_stock_reconcile, which is a reconciliation record and not
-- a copy of the table: it says which products disagreed and by how much, not what the inventory
-- rows said. A merchant who needs the old numbers after a rollback has the reconcile rows and
-- the stock levels, not the table.
--
-- CANNOT: product_inventory's own row in _906_surface_before, and its cashier_policy_pins row.
-- 1136 deleted both, and both are derived from the live table: the surface is read from
-- pg_class, pg_attribute, pg_policies and has_table_privilege, and the pin is
-- _cashier_policy_set_md5('product_inventory'). With the table gone there is nothing to derive
-- them from, and a value written here by hand would be a guess wearing a hash.
--
-- DOES: puts _906_surface_before back the way 1136 found it, by removing the eight rows 1136
-- added - the tables the stock series created and pinned, which had no recorded surface before
-- it. They are named rather than derived, for the same reason 1136 names them.
--
-- DELIBERATE, and the list check names it: this rollback leaves
-- admin_purge_demo_merchant as 1136 replaced it, and does not restore 726's body. The original
-- deletes from product_inventory as one step of its cleanup; with the table gone it raises
-- 42P01 the first time an owner purges a demo shop, and this rollback cannot bring the table
-- back. Restoring 726's body would put that failure back and leave it there. So the
-- replacement stays, the purge keeps working, and the only thing it no longer does is clean a
-- table that no longer exists.
--
-- DOES NOT restore 726's admin_purge_demo_merchant. 1136 replaced it because the original
-- deletes from product_inventory as one step of its cleanup, and the original would raise 42P01
-- the first time an owner purged a demo shop once the table was gone. Restoring it here would
-- put that failure back while the table stays dropped, so the replacement stays. The purge
-- function therefore keeps working with the table absent, and simply no longer cleans a table
-- that does not exist.
--
-- The refusal below is the guard: if product_inventory exists again, something re-created it,
-- and this file is not the thing that did - so the record this rollback is about to rewrite is
-- no longer the record it was written for.

DO $rb1136$
DECLARE
  v_surface text;
BEGIN
  IF to_regclass('public.product_inventory') IS NOT NULL THEN
    RAISE EXCEPTION '1136 rollback: public.product_inventory exists again. This rollback removes the surface rows 1136 added for the stock series; it does not restore a dropped table, and a table that came back was created by something else. Re-examine before rolling this file back.';
  END IF;

  IF to_regclass('public._906_surface_before') IS NULL THEN
    -- 906 was rolled back or never applied; there is no record to restore.
    RAISE NOTICE '1136 rollback: _906_surface_before is absent, nothing to restore';
    RETURN;
  END IF;

  DELETE FROM public._906_surface_before b
   WHERE b.table_name IN ('pos_stock_moves', 'pos_stock_batches', 'pos_stock_levels',
                          'pos_stock_receipts', 'pos_stock_ops', 'pos_stock_reconcile',
                          'pos_stock_flags', 'pos_alert_dismissals');

  SELECT string_agg(p.table_name, ', ' ORDER BY p.table_name) INTO v_surface
    FROM public.cashier_policy_pins p
   WHERE NOT EXISTS (SELECT 1 FROM public._906_surface_before b WHERE b.table_name = p.table_name);
  RAISE NOTICE '1136 rollback: surface rows removed; pinned tables with no recorded surface now: %',
    coalesce(v_surface, '(none)');
END
$rb1136$;
