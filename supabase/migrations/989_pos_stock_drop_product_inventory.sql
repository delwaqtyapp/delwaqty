-- 989_pos_stock_drop_product_inventory.sql
--
-- Do not apply this migration to a database serving an app build older than merchant app
-- c35dd392. That build is the first that stops reading product_inventory and calls
-- cashier_inventory_board instead; every older build still on a merchant's phone throws
-- PGRST205 on the inventory screen the moment this table is gone.

-- The second copy of stock is gone, and the merchant screen reads the board.
--
-- 982 stopped every server writer of product_inventory; 983 snapshotted the products it
-- disagreed about into pos_stock_reconcile and closed the loop for the merchant. What is
-- left is the table itself and the merchant app's read of it. Both go here, together,
-- because a frozen copy that a screen still reads is a screen showing numbers that stopped
-- moving: that is a regression on the merchant's main profit line, not a tidy-up.
--
-- Ordering is enforced, not assumed. This file refuses to run unless 983 recorded its
-- snapshot, so a missing reconcile table is a loud failure instead of a lost number.
--
-- The Dart half of this change is in the same commit:
-- lib/features/provider/merchant/presentation/providers/merchant_stock_providers.dart now
-- reads cashier_inventory_board and no longer reads or seeds this table.

-- ===================== 0. the guards =====================

DO $g989$
DECLARE
  v_left text;
  v_dyn  text;
  v_note text;
BEGIN
  IF to_regclass('public.pos_stock_reconcile') IS NULL THEN
    RAISE EXCEPTION '989: pos_stock_reconcile is missing - 983 must run before the copy is dropped';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.pos_stock_backfill_log WHERE note LIKE '983:%') THEN
    RAISE EXCEPTION '989: 983 recorded no reconcile snapshot - refusing to drop a table whose disagreements would go with it';
  END IF;

  -- Matching prosrc directly fired on 983's own note ('reconcile from product_inventory copy')
  -- and would have refused this file for a string that reads nothing. A guard that aborts on a
  -- note gets "fixed" by editing the note, and then it is not a guard. So: strip block comments,
  -- then line comments, then string literals, and decide on what is left - and say which form
  -- each function was found in, because the two need different work.
  -- Three outcomes, not two. Stripping literals would otherwise lose the realistic dynamic
  -- reference: format('SELECT ... FROM public.%I', 'product_inventory') carries the name in a
  -- literal, and a body that builds SQL that way really does read the table at runtime.
  --   * CODE names it                  -> blocks
  --   * literal only, body has EXECUTE
  --     or format(                     -> blocks (probable runtime reference)
  --   * comment, or literal with no
  --     dynamic SQL in the body        -> named NOTICE, does not block
  --
  -- Why a text scan and not the catalog: a plpgsql body is a string, so pg_depend records
  -- nothing for it. Catalog dependencies exist for SQL-standard bodies and for views. The scan
  -- is not a lazy substitute for pg_depend - for plpgsql it is the only thing that sees the
  -- reference at all.
  WITH src AS (
    SELECT p.proname,
           p.prosrc AS raw,
           regexp_replace(
             regexp_replace(
               regexp_replace(p.prosrc, $re$/\*.*?\*/$re$, '', 'gn'),
               $re$--[^\n]*$re$, '', 'g'),
             $re$'([^']|'')*'$re$, $rep$''$rep$, 'g') AS code
      FROM pg_proc p
      JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public'
       AND p.prosrc ILIKE '%product_inventory%'
  ), hit AS (
    SELECT proname,
           (code ILIKE '%product_inventory%')   AS in_code,
           (raw  ILIKE '%product_inventory%')   AS in_raw,
           (code ~* '(EXECUTE|format\s*\()')     AS dynamic_sql
      FROM src
  )
  SELECT string_agg(proname, ', ' ORDER BY proname) FILTER (WHERE in_code),
         string_agg(proname, ', ' ORDER BY proname) FILTER (WHERE NOT in_code AND in_raw AND dynamic_sql),
         string_agg(proname, ', ' ORDER BY proname) FILTER (WHERE NOT in_code AND NOT (in_raw AND dynamic_sql))
    INTO v_left, v_dyn, v_note
    FROM hit;
  IF v_left IS NOT NULL THEN
    RAISE EXCEPTION '989: these functions name product_inventory in CODE, not in a note: % - rewrite them before dropping the table, or they raise 42P01 the first time they run', v_left;
  END IF;
  IF v_dyn IS NOT NULL THEN
    RAISE EXCEPTION '989: these functions name product_inventory only inside a string literal, but the body runs dynamic SQL (EXECUTE or format), so it is a probable runtime reference: % - check it and rewrite it before dropping the table', v_dyn;
  END IF;
  IF v_note IS NOT NULL THEN
    RAISE NOTICE '989: product_inventory is named only inside a comment or a literal in a body with no dynamic SQL in: % (not code; the drop does not break them)', v_note;
  END IF;
END
$g989$;

-- ===================== 1. the threshold he already saw =====================

-- The merchant screen showed product_inventory.low_stock_threshold. The board shows
-- products.reorder_level, which is also what the low-stock alert fires on. Where the
-- merchant never set a reorder level, the copy's threshold becomes it, so the screen keeps
-- the number he already saw and the alert now uses that same number instead of a default.
UPDATE public.products p
   SET reorder_level = pi.low_stock_threshold
  FROM public.product_inventory pi
 WHERE pi.product_id = p.id
   AND p.reorder_level IS NULL
   AND pi.low_stock_threshold IS NOT NULL
   AND pi.low_stock_threshold >= 0;

-- ===================== 2. the table =====================

-- The pin goes with the table: cashier_policy_pin_drift() reads every pinned name, and a
-- pin whose table is gone reports drift forever (471's _cashier_policy_set_md5 returns
-- 'missing:<table>' for a dropped table, which never equals a pin).
DELETE FROM public.cashier_policy_pins WHERE table_name = 'product_inventory';

DROP TABLE IF EXISTS public.product_inventory;

DO $d989$
DECLARE v_after text;
BEGIN
  SELECT string_agg(d, ', ' ORDER BY d) INTO v_after FROM public.cashier_policy_pin_drift() d;
  ASSERT v_after IS NULL,
    '989: 471 policy pin drift after dropping the copy: ' || coalesce(v_after, '(none)');
END
$d989$;

NOTIFY pgrst, 'reload schema';
