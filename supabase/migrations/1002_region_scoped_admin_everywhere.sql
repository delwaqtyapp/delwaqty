-- 1002_region_scoped_admin_everywhere.sql
--
-- An admin is not a country. Three merchant-scoped policies still authorize a bare
-- `is_admin()`: any active admin, assigned to a region or not, reads any merchant's
-- rows. This migration replaces that arm with
-- `_admin_write_scope(_ops_scope_region(_merchant_region_id(merchant_id)))`, so an
-- admin with no assignment gets nothing and an assigned admin gets only the regions
-- it covers. Why that inner call and not the bare region id: see THE PREDICATE below,
-- which also corrects this file's own first cut.
-- Every other arm on each policy is left exactly as it is: only `is_admin()` moves.
--
-- WHY THREE AND NOT EIGHT. This file was first cut with twenty policies, then with
-- eight. Both counts came from sweeping the migration files, and the eight still
-- included five that are already scoped LIVE: `pos_customers_owner`,
-- `pos_debt_ledger_owner`, `pos_price_history_owner`, `pos_shifts_owner` and
-- `pos_stock_moves_owner`. Their last writer in the text is 340_cashier_core, but
-- 359_close_admin_passthroughs.sql:86-100 replaces every pos_* owner inside a DO
-- loop with EXECUTE format, so no text sweep sees the replacement at all. Their live
-- predicate is
--
--   _is_merchant_owner_only(merchant_id) OR _admin_write_scope(_merchant_region_id(merchant_id))
--
-- (The plain form there, without `_ops_scope_region`. That is a live divergence, not
-- an oversight in this comment; it is named as an open item under THE PREDICATE.)
--
-- Rewriting them from the 340 text would have replaced the stricter owner arm
-- (`_is_merchant_owner_only`) with `is_merchant_owner` and swapped the region
-- expression: a regression wearing a hardening's clothes. They are not in this file.
--
-- What is unscoped is these three, confirmed against pg_policies on production and on
-- staging (identical, 406 policies each), not only from the file text:
--   dine_in_tables_read               442:695
--   merchant_staff_events_owner_read  442:691
--   inventory_select_merchant         563:47
-- Nothing rewrites any of the three after those lines - no ALTER POLICY anywhere in
-- the tree, no format loop, no later CREATE - so the text below matches what runs.
--
-- THE PREDICATE, AND A CORRECTION TO THIS FILE'S OWN FIRST CUT. The first cut used the
-- plain `_admin_write_scope(_merchant_region_id(...))`, on the argument that it is the
-- stricter form because 356:81-83 returns false when the region argument is NULL. That
-- argument was wrong for these three tables, and 617_platform_discovery_8_25_test.sql:427
-- is what showed it. The plain form denies a region admin the inventory, the dine-in
-- tables and the staff events of a merchant whose coordinates are NULL, while the same
-- admin keeps that merchant's reservations, because the reservation policy already
-- routes through `_ops_scope_region`. A predicate that makes one merchant half visible
-- is not stricter, it is incoherent, and it would be found by whoever had to explain it.
--
-- So these three use 449's shape exactly:
--
--   _admin_write_scope(_ops_scope_region(_merchant_region_id(merchant_id)))
--
-- `_ops_scope_region` maps a NULL entity region to the root region (361:14-25), which is
-- what keeps a coordinate-less merchant reachable by the admins the root covers. It is
-- also the form 449 uses on the customer surfaces these three sit beside, and the form
-- the existing suite already pins on the sibling table in the same fixture.
--
-- WHAT IS NOT RECORDED, so the next reader does not inherit a false citation. The 617
-- comment above those assertions calls this "the ADR-143 NULL-region decision". ADR-143
-- in docs/DECISION_LOG.md is demo-shop removal, an owner-only purge, and the decision
-- log contains no NULL-region entry at all - no mention of `_ops_scope_region`, of the
-- root region, or of a merchant without coordinates. The behaviour is real and the suite
-- pins it, and the sibling table pins it through the wrapper, but no owner decision
-- records it. That is how a real behaviour comes to look like a recorded decision.
--
-- THE MIRROR-IMAGE ITEM, named here and not fixed here. 359_close_admin_passthroughs.sql:86-100
-- applies the plain form to the five pos_* owners, so a region admin cannot reach a
-- coordinate-less merchant's POS rows today. That is the same question from the other
-- side. This file does not settle it, and it is written down so nobody reads the wrapper
-- above as having answered it.
--
-- WHAT A REGION-LESS MERCHANT MEANS, AND THE ORDER OF THE FIX. The region is not a
-- column: `_merchant_region_id` is `_point_region_id` on the merchant's latitude and
-- longitude, so "no region" means "no coordinates". Measured: 1 of 7 production
-- merchants has none (the row named "owner", created 2026-11-27, active, both
-- coordinates NULL), and 7 of 17 on staging, all QA fixtures. The creation paths keep
-- producing them - 796:106 and 835:109 both insert a merchant without coordinates, and
-- nothing in the migration set ever writes merchants.latitude afterwards. The order is:
-- close the creation paths so no shop can appear without an address and a pin, then
-- measure how many coordinate-less shops exist, then decide what reach they should have.
-- Until that decision, the wrapper keeps the reach they have today.
--
-- POLICY PINS. `cashier_policy_pins` (471) snapshots the policy set of thirteen shop
-- tables and `cashier_policy_pin_drift()` reports any table whose set moved.
-- `product_inventory` is the only pinned table this file touches, and it is re-pinned
-- below, deliberately, the way 631 and 670 did. `dine_in_tables` and
-- `merchant_staff_events` are not pinned.
--
-- THE STACK-SIDE OBJECTS WITH THE SAME DEFECT ARE NOT IN THIS FILE. They do not exist
-- on master: they arrive with the pos-stock stack. Four functions (`pos_stock_apply`
-- 967, `cashier_alert_dismiss` 981, `cashier_stock_reconcile_resolve` 983,
-- `cashier_inventory_board` 986) and seven policies (five in 967 including
-- `pos_stock_levels_owner`, `pos_stock_reconcile_read` 983, `pos_stock_flags_read`
-- 986) are amended in those files on the stack branch, where their tables exist.
-- `pos_stock_backfill_log_admin` (967) is deliberately not among them: it is
-- admin-only on a table with no merchant dimension, so a region scope there would
-- have to be manufactured, and a manufactured scope reads as covered to the next
-- sweep. It stays platform-wide, and the stack amendment says so in 967's header.
--
-- Test: supabase/tests/1002_region_scoped_admin_test.sql. Per policy: the platform
-- owner reads its row, a country admin reads it, an admin assigned to the merchant's
-- region reads it, an admin assigned to another region gets zero rows, an admin with
-- no assignment gets zero rows, and the merchant's own owner reads it.

-- ---------- precheck: nothing has drifted, so the re-pin below is ours ----------
-- The 906 pattern. If a pin had already drifted, re-pinning here would make someone
-- else's unreviewed change the new baseline, so this refuses instead.
DO $pre1002$
DECLARE
  v_drift text;
BEGIN
  SELECT string_agg(d, ', ' ORDER BY d) INTO v_drift
    FROM public.cashier_policy_pin_drift() AS d;
  -- RAISE, never ASSERT - plpgsql.check_asserts is a session setting an applier can switch off
  -- (1001:52, 985:68), and a precheck that can be disabled is not a precheck.
  IF v_drift IS NOT NULL THEN
    RAISE EXCEPTION '1002: a cashier policy pin had already drifted before this migration (%); re-pinning it here would make someone else''s change the new baseline', v_drift;
  END IF;
END
$pre1002$;

-- ---------- dine-in tables ----------
-- The staff arm is 442's and stays: a manager or cashier with the POS flag reads the
-- tables of their own branch. Only the admin arm moves.
DROP POLICY IF EXISTS dine_in_tables_read ON public.dine_in_tables;
CREATE POLICY dine_in_tables_read ON public.dine_in_tables FOR SELECT TO authenticated
  USING (public.is_merchant_owner(merchant_id)
         OR public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(merchant_id)))
         OR public.staff_pos_read_ok(merchant_id, branch_id));

-- ---------- staff events ----------
DROP POLICY IF EXISTS merchant_staff_events_owner_read ON public.merchant_staff_events;
CREATE POLICY merchant_staff_events_owner_read ON public.merchant_staff_events FOR SELECT TO authenticated
  USING (public.is_merchant_owner(merchant_id)
         OR public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(merchant_id))));

-- ---------- inventory, when the table is still there ----------
-- 989 drops product_inventory on the pos-stock stack, so on a database where it has
-- run, the table and its policy are already gone and this is a NOTICE, not a pass.
DO $inv1002$
DECLARE
  v_before text;
BEGIN
  IF to_regclass('public.product_inventory') IS NULL THEN
    RAISE NOTICE '1002: product_inventory is already gone (989 has run), so inventory_select_merchant is skipped - its table took the policy with it';
    RETURN;
  END IF;

  -- 563 asserts exactly one SELECT policy here and that it is not open. Hold the
  -- pre-image so a hand-edited database cannot be re-based silently.
  SELECT string_agg(qual, ' | ') INTO v_before
    FROM pg_policies
   WHERE schemaname = 'public' AND tablename = 'product_inventory'
     AND policyname = 'inventory_select_merchant' AND cmd = 'SELECT';
  IF v_before IS NULL OR v_before NOT LIKE '%is_active_staff%' THEN
    RAISE EXCEPTION '1002: inventory_select_merchant is not the 563 shape (found: %), so this file was not written against this database', COALESCE(v_before, 'nothing');
  END IF;

  DROP POLICY IF EXISTS inventory_select_merchant ON public.product_inventory;
  CREATE POLICY inventory_select_merchant ON public.product_inventory
    FOR SELECT TO authenticated
    USING (public.is_merchant_owner(merchant_id)
           OR public.is_active_staff(merchant_id)
           OR public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(merchant_id))));

  INSERT INTO public.cashier_policy_pins(table_name, pin)
  VALUES ('product_inventory', public._cashier_policy_set_md5('product_inventory'))
  ON CONFLICT (table_name) DO UPDATE SET pin = EXCLUDED.pin, pinned_at = now();
END
$inv1002$;

-- ---------- postcheck: the pins agree with the policies now in place ----------
DO $post1002$
DECLARE
  v_drift text;
BEGIN
  SELECT string_agg(d, ', ' ORDER BY d) INTO v_drift
    FROM public.cashier_policy_pin_drift() AS d;
  IF v_drift IS NOT NULL THEN
    RAISE EXCEPTION '1002 postcheck: a cashier policy pin drifted: %', v_drift;
  END IF;
END
$post1002$;
