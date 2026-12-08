-- 1136_pos_stock_drop_product_inventory.sql
-- Previously 989_pos_stock_drop_product_inventory.sql; renumbered to 1136 so the series can land in order.
--
-- Do not apply this migration to a database serving an app build older than merchant app
-- c35dd392. That build is the first that stops reading product_inventory and calls
-- cashier_inventory_board instead; every older build still on a merchant's phone throws
-- PGRST205 on the inventory screen the moment this table is gone.

-- The second copy of stock is gone, and the merchant screen reads the board.
--
-- 1133 stopped every server writer of product_inventory; 1134 snapshotted the products it
-- disagreed about into pos_stock_reconcile and closed the loop for the merchant. What is
-- left is the table itself and the merchant app's read of it. Both go here, together,
-- because a frozen copy that a screen still reads is a screen showing numbers that stopped
-- moving: that is a regression on the merchant's main profit line, not a tidy-up.
--
-- Ordering is enforced, not assumed. This file refuses to run unless 1134 recorded its
-- snapshot, so a missing reconcile table is a loud failure instead of a lost number.
--
-- The purge function is replaced in this file, not in 726 where it was written: 726 is
-- already applied on every database that exists, and a migration's identity is its
-- number and its blob. Section 0b says why, and what the replacement changes.
--
-- The Dart half of this change is not in this commit, and it never could be: this file
-- arrived in 744aba20e, which already had 37 commits and 11 merges above it on the series
-- lane, so amending it would rewrite the lane. The app half lands later in the series, in
-- commit 3a8056220d056e101a8e5e4356064be7f8a7accf ("986's app half: the merchant stock screen reads the board, not
-- product_inventory"), which changes
-- lib/features/provider/merchant/presentation/providers/merchant_stock_providers.dart to
-- read cashier_inventory_board and to stop reading and seeding this table. Follow that
-- commit, not this file, when you want the app side.

-- ===================== 0b. the purge function, before the guard can see it =====================

-- 726's admin_purge_demo_merchant deletes the merchant's product_inventory rows as one
-- step of its cleanup. That was right when it was written and it is wrong from the drop
-- below onward: this file removes the table, and the function would raise 42P01 the
-- first time an owner purged a demo shop.
--
-- Replaced here and not in 726 on purpose. 726 is applied on every database that already
-- exists; editing it would change the text of a migration that is already installed and
-- leave the installed body alone, so the two would disagree while both claiming to be
-- 726. A migration's identity is its number and its blob. The replacement belongs in the
-- migration that removes the table, and it has to run BEFORE the guard, because the
-- guard refuses this file while any function still names the table in code.
--
-- What the replacement changes: the DELETE on the dropped table and the 'inventory' key
-- it added to the returned counts. Nothing else. The signature is unchanged, so the
-- REVOKE/GRANT at 726:360-364 still apply to it (CREATE OR REPLACE keeps the ACL), and
-- the owner check, the demo check, the confirm-name check and the three blockers
-- (LIVE_ORDERS, APPROVED_PAYOUT, WALLET_MOVEMENT) are the same statements in the same
-- order. 726's own test still exercises this function end to end after the drop, so the
-- replacement is proven by a suite that was written before it.

CREATE OR REPLACE FUNCTION public.admin_purge_demo_merchant(
  p_merchant_id uuid, p_confirm_name text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_merchant public.merchants%rowtype;
  v_n integer;
  v_counts jsonb := '{}'::jsonb;
BEGIN
  IF v_uid IS NULL OR NOT public._is_owner_uid(v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  SELECT * INTO v_merchant FROM public.merchants WHERE id = p_merchant_id FOR UPDATE;
  IF v_merchant.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF NOT coalesce(v_merchant.is_demo, false) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_DEMO');
  END IF;
  IF p_confirm_name IS NULL OR btrim(p_confirm_name) IS DISTINCT FROM v_merchant.name THEN
    RETURN jsonb_build_object('ok', false, 'code', 'CONFIRM_MISMATCH');
  END IF;
  IF EXISTS (SELECT 1 FROM public.orders
              WHERE merchant_id = p_merchant_id
                AND status IN ('pending','confirmed','preparing','ready','delivering')) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'LIVE_ORDERS');
  END IF;
  IF EXISTS (SELECT 1 FROM public.merchant_payout_requests
              WHERE merchant_id = p_merchant_id AND status = 'approved') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'APPROVED_PAYOUT');
  END IF;
  IF EXISTS (SELECT 1 FROM public.wallet_transactions wt
              WHERE wt.reference_id IN
                    (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id)
                 OR wt.reference_id IN
                    (SELECT id FROM public.refund_requests
                      WHERE order_id IN
                        (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id))) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'WALLET_MOVEMENT');
  END IF;

  -- Order-linked rows first (children before parents; no FKs exist, so this
  -- is logical order, not constraint order).
  DELETE FROM public.chat_messages
   WHERE room_id IN (SELECT id FROM public.chat_rooms
                      WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id));
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('chat_messages', v_n);
  DELETE FROM public.chat_rooms
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('chat_rooms', v_n);
  DELETE FROM public.delivery_handoff_challenges
   WHERE ride_id IN (SELECT id FROM public.rides
                      WHERE merchant_id = p_merchant_id
                         OR order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id));
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('handoff_challenges', v_n);
  DELETE FROM public.delivery_incidents
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id)
      OR ride_id IN (SELECT id FROM public.rides
                      WHERE merchant_id = p_merchant_id
                         OR order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id));
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('incidents', v_n);
  DELETE FROM public.driver_delay_events
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id)
      OR ride_id IN (SELECT id FROM public.rides
                      WHERE merchant_id = p_merchant_id
                         OR order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id));
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('delay_events', v_n);
  DELETE FROM public.driver_earnings
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('driver_earnings', v_n);
  DELETE FROM public.order_edit_events
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('edit_events', v_n);
  DELETE FROM public.refusal_events
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('refusal_events', v_n);
  DELETE FROM public.complaints
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id)
      OR ride_id IN (SELECT id FROM public.rides
                      WHERE merchant_id = p_merchant_id
                         OR order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id));
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('complaints', v_n);
  UPDATE public.drivers SET current_delivery_id = NULL
   WHERE current_delivery_id IN (SELECT id FROM public.rides
                                  WHERE merchant_id = p_merchant_id
                                     OR order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id));
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('drivers_cleared', v_n);
  DELETE FROM public.order_dispatch
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('dispatch', v_n);
  DELETE FROM public.order_tracking
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('tracking', v_n);
  DELETE FROM public.order_items
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('order_items', v_n);
  DELETE FROM public.refund_requests
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('refund_requests', v_n);
  DELETE FROM public.payment_transactions
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('payment_transactions', v_n);
  DELETE FROM public.platform_commissions
   WHERE (reference_type = 'order'
          AND reference_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id))
      OR (reference_type = 'ride'
          AND reference_id IN (SELECT id FROM public.rides
                                WHERE merchant_id = p_merchant_id
                                   OR order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id)));
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('commissions', v_n);
  DELETE FROM public.driver_obligations
   WHERE merchant_id = p_merchant_id
      OR order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id)
      OR ride_id IN (SELECT id FROM public.rides
                      WHERE merchant_id = p_merchant_id
                         OR order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id));
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('obligations', v_n);
  DELETE FROM public.rides
   WHERE merchant_id = p_merchant_id
      OR order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('rides', v_n);
  DELETE FROM public.merchant_ledger WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('ledger', v_n);
  DELETE FROM public.merchant_payout_requests WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('payout_requests', v_n);
  DELETE FROM public.pos_sales WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('pos_sales', v_n);
  DELETE FROM public.favorites
   WHERE merchant_id = p_merchant_id
      OR product_id IN (SELECT id FROM public.products WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('favorites', v_n);
  DELETE FROM public.reviews
   WHERE merchant_id = p_merchant_id
      OR product_id IN (SELECT id FROM public.products WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('reviews', v_n);
  DELETE FROM public.product_modifier_options
   WHERE group_id IN (SELECT id FROM public.product_modifier_groups
                       WHERE product_id IN (SELECT id FROM public.products WHERE merchant_id = p_merchant_id));
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('modifier_options', v_n);
  DELETE FROM public.product_modifier_groups
   WHERE product_id IN (SELECT id FROM public.products WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('modifier_groups', v_n);
  DELETE FROM public.product_modifiers
   WHERE product_id IN (SELECT id FROM public.products WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('modifiers', v_n);
  DELETE FROM public.pos_stock_moves WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('stock_moves', v_n);
  DELETE FROM public.pos_price_history WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('price_history', v_n);
  DELETE FROM public.products WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('products', v_n);
  DELETE FROM public.coupons WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('coupons', v_n);
  DELETE FROM public.offers WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('offers', v_n);
  DELETE FROM public.branches WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('branches', v_n);
  DELETE FROM public.catalog_categories WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('categories', v_n);
  DELETE FROM public.delivery_zones WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('zones', v_n);
  DELETE FROM public.working_hours WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('hours', v_n);
  DELETE FROM public.restaurant_settings WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('restaurant_settings', v_n);
  DELETE FROM public.merchant_profiles WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('profiles', v_n);
  DELETE FROM public.provider_business_profiles WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('business_profiles', v_n);
  DELETE FROM public.reservations WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('reservations', v_n);
  DELETE FROM public.orders WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('orders', v_n);
  DELETE FROM public.merchants WHERE id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('merchants', v_n);

  PERFORM public.write_audit('ADMIN_DEMO_MERCHANT_PURGED', 'merchants', p_merchant_id::text,
    jsonb_build_object('name', v_merchant.name, 'deleted', v_counts));
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'deleted', v_counts);
END $$;

-- ===================== 0. the guards =====================

DO $g989$
DECLARE
  v_left text;
  v_dyn  text;
  v_note text;
BEGIN
  IF to_regclass('public.pos_stock_reconcile') IS NULL THEN
    RAISE EXCEPTION '1136: pos_stock_reconcile is missing - 1134 must run before the copy is dropped';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.pos_stock_backfill_log WHERE note LIKE '1134:%') THEN
    RAISE EXCEPTION '1136: 1134 recorded no reconcile snapshot - refusing to drop a table whose disagreements would go with it';
  END IF;

  -- Matching prosrc directly fired on 1134's own note ('reconcile from product_inventory copy')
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
    RAISE EXCEPTION '1136: these functions name product_inventory in CODE, not in a note: % - rewrite them before dropping the table, or they raise 42P01 the first time they run', v_left;
  END IF;
  IF v_dyn IS NOT NULL THEN
    RAISE EXCEPTION '1136: these functions name product_inventory only inside a string literal, but the body runs dynamic SQL (EXECUTE or format), so it is a probable runtime reference: % - check it and rewrite it before dropping the table', v_dyn;
  END IF;
  IF v_note IS NOT NULL THEN
    RAISE NOTICE '1136: product_inventory is named only inside a comment or a literal in a body with no dynamic SQL in: % (not code; the drop does not break them)', v_note;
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

-- 906 recorded the revoked client surface of every pinned table in _906_revoked, and its test
-- compares the pins that moved against the tables that record says were revoked. A table that
-- leaves the pin set has to leave that record too, or the comparison reports a table that no
-- longer exists - which is the same wrong-reason drift the pin delete above exists to stop,
-- one table further along.
DO $d906_revoked$
BEGIN
  IF to_regclass('public._906_revoked') IS NOT NULL THEN
    DELETE FROM public._906_revoked
     WHERE schema_name = 'public' AND relname = 'product_inventory';
  END IF;
END
$d906_revoked$;

-- The surface record has to cover the pinned set, and 906's test says so: every pinned table
-- needs a recorded surface, or a re-pin would have had nothing to compare against. The
-- pos_stock_* tables this series pinned arrived without one, and product_inventory's row
-- outlives the table.
--
-- The rows this file adds are NAMED, and the first version of it derived them - "record every
-- pinned table that has no row" - which blessed drift: it recorded whatever surface a table
-- happened to have at the moment it was recorded, so a table that arrived with the wrong
-- grants would have had them written down as its baseline, and 906's comparison would then
-- agree with it forever. A record that adopts what it finds is not a record.
--
-- The eight below are the ones this series created and pinned, so the surface recorded here is
-- the surface this series installed. Anything else pinned and unrecorded is a table this file
-- knows nothing about, and it refuses by name rather than guessing. The mask is not widened to
-- cover them: REFERENCES and TRIGGER are masked because 906's revoke took them from every
-- public table, and widening the mask would hide exactly the drift this record exists to catch
-- on the tables where the revoke does not apply.
--
-- pg_temp._906_surface is 906's own definition, copied verbatim: a temporary function does not
-- survive the session that applied 906, and a hand-rewritten copy of its shape is a copy that
-- drifts. The mask is 906's too: REFERENCES and TRIGGER are recorded as absent, because they
-- are the privileges 906's revoke took from every public table. The record is the requirement,
-- not a snapshot - a table that somehow holds them differs from its record and the re-pin
-- refuses rather than adopting it.
CREATE OR REPLACE FUNCTION pg_temp._906_surface(p_oid oid, p_mask boolean)
RETURNS text[] LANGUAGE sql STABLE AS $q$
  SELECT array_agg(x ORDER BY x) FROM (
    SELECT 'priv:' || r || '.' || p || '=' ||
           (CASE WHEN p_mask AND p IN ('REFERENCES', 'TRIGGER') THEN false
                 ELSE has_table_privilege(r, p_oid, p) END)::text AS x
      FROM unnest(ARRAY['anon', 'authenticated']) AS r,
           unnest(ARRAY['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER']) AS p
    UNION ALL
    SELECT 'col:' || r || '.' || a.attname || '.' || p || '=' ||
           (CASE WHEN p_mask AND p = 'REFERENCES' THEN false
                 ELSE has_column_privilege(r, p_oid, a.attnum, p) END)::text
      FROM unnest(ARRAY['anon', 'authenticated']) AS r, pg_attribute a,
           unnest(ARRAY['SELECT', 'INSERT', 'UPDATE', 'REFERENCES']) AS p
     WHERE a.attrelid = p_oid AND a.attnum > 0 AND NOT a.attisdropped
    UNION ALL
    SELECT 'pol:' || policyname || ':' || cmd || ':' || permissive || ':' || roles::text || ':' ||
           coalesce(qual, '<null>') || ':' || coalesce(with_check, '<null>')
      FROM pg_policies
     WHERE schemaname = 'public'
       AND tablename = (SELECT c.relname FROM pg_class c WHERE c.oid = p_oid)
    UNION ALL
    SELECT 'rls:' || relrowsecurity::text || ':' || relforcerowsecurity::text
      FROM pg_class WHERE oid = p_oid
  ) AS s
$q$;

DO $d906_surface$
DECLARE
  v_missing text;
BEGIN
  IF to_regclass('public._906_surface_before') IS NOT NULL THEN
    DELETE FROM public._906_surface_before b
     WHERE NOT EXISTS (SELECT 1 FROM public.cashier_policy_pins p WHERE p.table_name = b.table_name);

    INSERT INTO public._906_surface_before (table_name, surface)
    SELECT p.table_name, pg_temp._906_surface(to_regclass(format('public.%I', p.table_name)), true)
      FROM public.cashier_policy_pins p
     WHERE p.table_name IN ('pos_stock_moves', 'pos_stock_batches', 'pos_stock_levels',
                            'pos_stock_receipts', 'pos_stock_ops', 'pos_stock_reconcile',
                            'pos_stock_flags', 'pos_alert_dismissals')
       AND NOT EXISTS (SELECT 1 FROM public._906_surface_before b WHERE b.table_name = p.table_name);

    -- pos_alert_dismissals is in that list although it is not a pos_stock_* table: 1131 creates
    -- and pins it too, and 906 never recorded it, so it needs a baseline for the same reason.
    SELECT string_agg(p.table_name, ', ' ORDER BY p.table_name) INTO v_missing
      FROM public.cashier_policy_pins p
     WHERE NOT EXISTS (SELECT 1 FROM public._906_surface_before b WHERE b.table_name = p.table_name);
    IF v_missing IS NOT NULL THEN
      RAISE EXCEPTION '1136: pinned tables with no recorded surface: % - this file records only the eight tables the stock series created and pinned, from the surface that series installed. Recording another table here would record whatever surface it happens to have as its baseline, which is the drift this record exists to catch. Record it in the migration that pins it.', v_missing;
    END IF;
  END IF;
END
$d906_surface$;

DROP FUNCTION IF EXISTS pg_temp._906_surface(oid, boolean);

DROP TABLE IF EXISTS public.product_inventory;

DO $d989$
DECLARE v_after text;
BEGIN
  SELECT string_agg(d, ', ' ORDER BY d) INTO v_after FROM public.cashier_policy_pin_drift() d;
  ASSERT v_after IS NULL,
    '1136: 471 policy pin drift after dropping the copy: ' || coalesce(v_after, '(none)');
END
$d989$;

NOTIFY pgrst, 'reload schema';
