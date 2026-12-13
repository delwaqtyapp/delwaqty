-- 1311_admin_upsert_product_keeps_stock.sql
-- An admin edit that does not name a stock quantity must not zero the stock.
--
-- The defect, measured on the body production runs today: admin_upsert_product declares
-- `p_stock_quantity integer DEFAULT 0` (1241:27) and writes
-- `stock_quantity = COALESCE(p_stock_quantity, 0)` on the update path (1241:63, carried
-- unchanged through 1242's rewrite and 1243's). So an admin who renames a product or
-- changes its price from the admin screen - a call that says nothing about stock - writes 0
-- into stock_quantity. On a tracked product that is a shelf emptied by an edit: the product
-- leaves the shelf, customers stop seeing it, and the till's count is wrong until somebody
-- recounts. Measured in the local harness against the assembled body before this file was
-- written: 42 -> 0 on a name-and-price edit.
--
-- THE ORDERING CONDITION, and it decides whether this ever runs:
--
--   1311 must be applied to production BEFORE 1314 is, or the high-water refuses it
--   permanently.
--
-- 1311 sits below 1314 deliberately. This repairs a live defect, so it goes under the mark
-- while it can still reach production; the paged inventory read is new work that breaks
-- nothing by waiting and moved up to 1323 for that reason. Nothing here depends on 1314.
--
-- Why anchor surgery instead of a static body: the live function is assembled by two later
-- files. 1242 wraps the update in `pos.stock_kind = 'count_adjustment'` (1242:461-523) and
-- 1243 changes the availability default and the availability write (1243:1021-1055).
-- Re-emitting a whole body from this file would silently revert both. So this file does
-- what they did - reads the live definition, asserts the anchor is there exactly once,
-- replaces it, puts it back - and then proves both of their lines survived.
--
-- The insert branch is left exactly as it is. `COALESCE(p_stock_quantity, 0)` there is
-- right: a new product that does not name a quantity opens at zero. Only the update path
-- changes, and only its default and its write.
--
-- An edit that keeps the count leaves no trace. products_stock_accounting returns before it
-- raises or consumes anything when NEW.stock_quantity = OLD.stock_quantity (1243:424-426),
-- so the column is still named in the update and the trigger is what decides that no
-- movement happened. Nothing is written to pos_stock_moves and no ledger row appears.
--
-- 1243's DO block raises its messages labelled `1215:` although the file is 1243. That is
-- left as it is: touching it puts a diff in a money migration for no benefit.
--
-- Idempotent: a second run finds the new write and returns with a notice.
DO $admin_upsert_product_keeps_stock$
DECLARE
  v_oid oid := to_regprocedure('public.admin_upsert_product(uuid,uuid,text,text,numeric,numeric,text,text,boolean,integer)');
  v_src text;
  v_def text;
  v_newest text;
  v_old_default text := $o$p_stock_quantity integer DEFAULT 0$o$;
  v_new_default text := $o$p_stock_quantity integer DEFAULT NULL$o$;
  v_old_line text := $o$           stock_quantity = COALESCE(p_stock_quantity, 0),$o$;
  v_new_line text := $o$           stock_quantity = COALESCE(p_stock_quantity, stock_quantity),$o$;
  v_kind_line text := $o$PERFORM set_config('pos.stock_kind', 'count_adjustment', true);$o$;
  v_avail_line text := $o$is_available = COALESCE(p_is_available, is_available),$o$;
  v_insert_line text := $o$COALESCE(p_is_available, true), COALESCE(p_stock_quantity, 0)$o$;
BEGIN
  ASSERT v_oid IS NOT NULL, '1311: admin_upsert_product is missing';
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF v_src LIKE '%COALESCE(p_stock_quantity, stock_quantity)%' THEN
    RAISE NOTICE '1311: admin_upsert_product already keeps the stock on an edit, skipped';
    RETURN;
  END IF;

  ASSERT position(v_old_line IN v_src) > 0,
    '1311: the update stock line in admin_upsert_product is not the one this file was written against (1241:63, carried by 1242 and 1243) - re-pin before rewriting';
  IF (length(v_src) - length(replace(v_src, v_old_line, ''))) <> length(v_old_line) THEN
    RAISE EXCEPTION '1311: the update stock line in admin_upsert_product appears more than once';
  END IF;

  v_def := pg_get_functiondef(v_oid);
  ASSERT position(v_old_default IN v_def) > 0,
    '1311: p_stock_quantity does not default to 0 in admin_upsert_product - the door this closes is not the one that is there';
  IF (length(v_def) - length(replace(v_def, v_old_default, ''))) <> length(v_old_default) THEN
    RAISE EXCEPTION '1311: p_stock_quantity DEFAULT 0 appears more than once in admin_upsert_product';
  END IF;
  v_def := replace(v_def, v_old_default, v_new_default);
  v_def := replace(v_def, v_old_line, v_new_line);
  ASSERT position(v_new_default IN v_def) > 0, '1311: the stock default was not installed';
  ASSERT position(v_new_line IN v_def) > 0, '1311: the stock write was not installed';
  EXECUTE v_def;

  -- The postcheck. Two files put their own work into this body, and this rewrite is the
  -- thing that could take it away, so both are named here rather than assumed.
  SELECT p.prosrc INTO v_newest FROM pg_proc p WHERE p.oid = v_oid;
  ASSERT position(v_new_line IN v_newest) > 0,
    '1311: the stock write did not survive its own rewrite';
  ASSERT position(v_old_line IN v_newest) = 0,
    '1311: the update still writes 0 when no quantity is named';
  ASSERT position(v_kind_line IN v_newest) > 0,
    '1311: 1242''s count_adjustment marker did not survive this rewrite';
  ASSERT position(v_avail_line IN v_newest) > 0,
    '1311: 1243''s availability line did not survive this rewrite';
  ASSERT position(v_insert_line IN v_newest) > 0,
    '1311: the insert branch no longer opens a new product at zero';
  ASSERT position('p_stock_quantity integer DEFAULT NULL' IN pg_get_function_arguments(v_oid)) > 0,
    '1311: the signature does not carry the new default';
END
$admin_upsert_product_keeps_stock$;
