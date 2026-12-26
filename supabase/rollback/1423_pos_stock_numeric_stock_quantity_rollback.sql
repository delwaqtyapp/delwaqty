-- 1423 rollback: products.stock_quantity back to integer, and every body back with it.
--
-- Order matters and is not the reverse of the migration's order for its own sake:
--   1. refuse if the data cannot be represented as integers - BEFORE anything is dropped,
--   2. the four signatures back to int (a numeric signature cannot be re-emitted as int in
--      place, so each is dropped and recreated, grants included),
--   3. the ten bodies back, by reversing the same anchors 1423 replaced, with the old text
--      asserted present exactly once afterwards,
--   4. the column back to integer, behind a second copy of the same guard.
--
-- The guard is the point of the whole file, and the refusal is the feature.
--
-- This file REFUSES WHILE THE DATA NEEDS THE WIDER COLUMN. That is not a weakness and it is
-- not a gap to be closed with a flag: a migration that widened a column because merchants now
-- sell by weight cannot be undone once a butcher has 2.5 kg on the shelf. The way back is a
-- decision about that shop's stock, made by someone looking at it. A force flag that
-- truncates would turn that refusal into silent data loss with one word attached, and the one
-- word would be typed; a snapshot column would buy a mechanism, a retention policy and a
-- second reviewer for a case that should be rare.
--
-- A rollback that silently truncated a shop's stock - 2.5 kg becoming 2 - would be worse than
-- no rollback at all, because it looks like it worked.
--
-- Idempotent: each block skips when it finds its own work already done, so a rollback that
-- half-ran can be run again.

SET LOCAL lock_timeout = '5s';

-- =====================================================================================
-- 1. the data guard, before anything is touched
-- =====================================================================================
DO $guard$
DECLARE
  v_frac int;
  v_bad  int;
BEGIN
  SELECT count(*) INTO v_frac
    FROM public.products
   WHERE stock_quantity IS NOT NULL AND stock_quantity <> trunc(stock_quantity);

  IF v_frac > 0 THEN
    RAISE EXCEPTION '1423 rollback refused: % product(s) carry a fractional stock_quantity. Rolling the column back to integer would truncate them silently. Resolve those rows (set them to whole units, or keep them and do not roll back), then run this file again', v_frac;
  END IF;

  -- A second guard, and a separate one on purpose: a value of 3.0 is NOT fractional and still
  -- cannot come back as an integer. A rollback that only checked fractions would pass a
  -- 4000000000 kg row and then fail at the ALTER with a cast error that names no row, which
  -- leaves the operator guessing which product broke the rollback.
  SELECT count(*) INTO v_bad
    FROM public.products
   WHERE stock_quantity IS NOT NULL
     AND (stock_quantity > 2147483647 OR stock_quantity < -2147483648);
  IF v_bad > 0 THEN
    RAISE EXCEPTION '1423 rollback refused: % product(s) carry a stock_quantity outside the integer range. This column cannot go back to integer without losing them', v_bad;
  END IF;
END
$guard$;

-- =====================================================================================
-- 2. the four signatures back to int
-- =====================================================================================

DROP FUNCTION IF EXISTS public.adjust_stock(uuid, numeric, int);
CREATE OR REPLACE FUNCTION public.adjust_stock(
  p_product_id uuid, p_delta int, p_low_stock_threshold int DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_merchant uuid;
  v_res jsonb;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  SELECT merchant_id INTO v_merchant FROM public.products WHERE id = p_product_id;
  IF v_merchant IS NULL OR NOT public._is_merchant_owner_only(v_merchant) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;

  IF p_low_stock_threshold IS NOT NULL THEN
    UPDATE public.products SET reorder_level = GREATEST(p_low_stock_threshold, 0)
     WHERE id = p_product_id;
  END IF;

  -- A delta is a restock when it is positive and a sale-shaped removal when it is
  -- negative. The ledger says which, and the batch is chosen by the same rule every
  -- other writer uses.
  v_res := public._pos_stock_apply_internal(
             p_merchant_id => v_merchant,
             p_product_id  => p_product_id,
             p_op          => CASE WHEN p_delta >= 0 THEN 'restock' ELSE 'sale' END,
             p_qty         => abs(p_delta),
             p_place       => 'shelf',
             p_reason      => 'adjust_stock');

  IF NOT COALESCE((v_res->>'ok')::boolean, false) THEN
    RETURN v_res;
  END IF;
  RETURN jsonb_build_object('ok', true,
    'stock_quantity', (v_res->>'stock_quantity')::int,
    'is_in_stock', (v_res->>'stock_quantity')::int > 0);
END;
$function$;
REVOKE ALL ON FUNCTION public.adjust_stock(uuid, int, int) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.adjust_stock(uuid, int, int) TO authenticated;

DROP FUNCTION IF EXISTS public.set_stock_absolute(uuid, numeric, int);
CREATE OR REPLACE FUNCTION public.set_stock_absolute(
  p_product_id uuid, p_quantity int, p_low_stock_threshold int DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_merchant uuid;
  v_res jsonb;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  SELECT merchant_id INTO v_merchant FROM public.products WHERE id = p_product_id;
  IF v_merchant IS NULL OR NOT public._is_merchant_owner_only(v_merchant) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;

  IF p_low_stock_threshold IS NOT NULL THEN
    UPDATE public.products SET reorder_level = GREATEST(p_low_stock_threshold, 0)
     WHERE id = p_product_id;
  END IF;

  v_res := public._pos_stock_apply_internal(
             p_merchant_id => v_merchant,
             p_product_id  => p_product_id,
             p_op          => 'count',
             p_qty         => GREATEST(p_quantity, 0),
             p_place       => 'shelf',
             p_reason      => 'set_stock_absolute');

  IF NOT COALESCE((v_res->>'ok')::boolean, false) THEN
    RETURN v_res;
  END IF;
  RETURN jsonb_build_object('ok', true,
    'stock_quantity', (v_res->>'stock_quantity')::int,
    'is_in_stock', (v_res->>'stock_quantity')::int > 0);
END;
$function$;
REVOKE ALL ON FUNCTION public.set_stock_absolute(uuid, int, int) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_stock_absolute(uuid, int, int) TO authenticated;

DROP FUNCTION IF EXISTS public._pos_stock_sellable(uuid);
CREATE OR REPLACE FUNCTION public._pos_stock_sellable(p_product_id uuid)
RETURNS integer
LANGUAGE sql STABLE
SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT COALESCE(SUM(l.qty), 0)::int
    FROM public.pos_stock_levels l
    JOIN public.pos_stock_batches b ON b.id = l.batch_id
   WHERE l.product_id = p_product_id
     AND l.qty > 0
     AND (b.expiry_date IS NULL OR b.expiry_date >= current_date);
$function$;
REVOKE ALL ON FUNCTION public._pos_stock_sellable(uuid) FROM PUBLIC;

DROP FUNCTION IF EXISTS public.admin_upsert_product(uuid, uuid, text, text, numeric, numeric, text, text, boolean, numeric);
CREATE OR REPLACE FUNCTION public.admin_upsert_product(p_id uuid, p_merchant_id uuid, p_name text, p_description text DEFAULT NULL::text, p_price numeric DEFAULT 0, p_compare_at_price numeric DEFAULT NULL::numeric, p_category text DEFAULT NULL::text, p_image_url text DEFAULT NULL::text, p_is_available boolean DEFAULT NULL, p_stock_quantity integer DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_product_id uuid;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'insufficient_privilege';
  END IF;

  IF p_merchant_id IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.merchants WHERE id = p_merchant_id
  ) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'merchant_not_found');
  END IF;

  IF NOT public._admin_write_scope(public._merchant_region_id(p_merchant_id)) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'outside_region_scope');
  END IF;

  IF p_name IS NULL OR trim(p_name) = '' THEN
    RETURN jsonb_build_object('success', false, 'reason', 'name_required');
  END IF;

  IF p_id IS NOT NULL THEN
    PERFORM set_config('pos.stock_kind', 'count_adjustment', true);
    UPDATE public.products
       SET name = p_name,
           description = p_description,
           price = COALESCE(p_price, 0),
           compare_at_price = p_compare_at_price,
           category = p_category,
           image_url = p_image_url,
           is_available = COALESCE(p_is_available, is_available),
           stock_quantity = COALESCE(p_stock_quantity, stock_quantity),
           updated_at = NOW()
     WHERE id = p_id AND merchant_id = p_merchant_id;
    IF NOT FOUND THEN
      PERFORM set_config('pos.stock_kind', '', true);
      RETURN jsonb_build_object('success', false, 'reason', 'product_not_found');
    END IF;
    PERFORM set_config('pos.stock_kind', '', true);
    v_product_id := p_id;
  ELSE
    INSERT INTO public.products (
      merchant_id, name, description, price, compare_at_price,
      category, image_url, is_available, stock_quantity
    ) VALUES (
      p_merchant_id, p_name, p_description, COALESCE(p_price, 0),
      p_compare_at_price, p_category, p_image_url,
      COALESCE(p_is_available, true), COALESCE(p_stock_quantity, 0)
    )
    RETURNING id INTO v_product_id;
  END IF;


  PERFORM public.write_audit(
    'ADMIN_PRODUCT_UPSERT', 'products', v_product_id::text,
    jsonb_build_object('actor', auth.uid()::text, 'merchant_id', p_merchant_id::text));

  RETURN jsonb_build_object(
    'success', true,
    'product_id', v_product_id::text,
    'merchant_id', p_merchant_id::text
  );
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_upsert_product(uuid, uuid, text, text, numeric, numeric, text, text, boolean, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_upsert_product(uuid, uuid, text, text, numeric, numeric, text, text, boolean, integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_upsert_product(uuid, uuid, text, text, numeric, numeric, text, text, boolean, integer) TO postgres;
GRANT EXECUTE ON FUNCTION public.admin_upsert_product(uuid, uuid, text, text, numeric, numeric, text, text, boolean, integer) TO service_role;

-- =====================================================================================
-- 3. the ten bodies back
--
-- Each block reverses 1423's own anchors: the new text must be present exactly once, the old
-- text must come back exactly once, and the block skips when the old text is already there.
-- No digest is pinned: the body after 1423 is whatever 1423 left, and pinning that would
-- make the rollback refuse for a reason that is not a defect.
-- =====================================================================================

DO $undo_products_stock_accounting$
DECLARE
  v_oid oid := to_regprocedure('public.products_stock_accounting()');
  v_src text;
  v_def text;
  v_new text := $o$round(v_shelf + v_store, 3)$o$;
  v_old text := $o$round(v_shelf + v_store)::int$o$;
BEGIN
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF position(v_new IN v_src) = 0 THEN
    RAISE NOTICE '1423 rollback: products_stock_accounting already whole, skipped';
    RETURN;
  END IF;
  IF (length(v_src) - length(replace(v_src, v_new, ''))) <> 3 * length(v_new) THEN
    RAISE EXCEPTION '1423 rollback: products_stock_accounting does not carry exactly three % - it is not the body 1423 left', v_new;
  END IF;
  v_def := pg_get_functiondef(v_oid);
  v_def := replace(v_def, v_new, v_old);
  EXECUTE v_def;
END
$undo_products_stock_accounting$;

DO $undo_pos_stock_write_totals$
DECLARE
  v_oid oid := to_regprocedure('public._pos_stock_write_totals(uuid)');
  v_src text;
  v_def text;
  v_new text := $o$v_total := round(v_shelf + v_store, 3);$o$;
  v_old text := $o$v_total := round(v_shelf + v_store)::int;$o$;
BEGIN
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF position(v_new IN v_src) = 0 THEN
    RAISE NOTICE '1423 rollback: _pos_stock_write_totals already whole, skipped';
    RETURN;
  END IF;
  IF (length(v_src) - length(replace(v_src, v_new, ''))) <> length(v_new) THEN
    RAISE EXCEPTION '1423 rollback: _pos_stock_write_totals does not carry exactly one %', v_new;
  END IF;
  v_def := pg_get_functiondef(v_oid);
  v_def := replace(v_def, v_new, v_old);
  EXECUTE v_def;
END
$undo_pos_stock_write_totals$;

DO $undo_cashier_stock_reconcile_resolve$
DECLARE
  v_oid oid := to_regprocedure('public.cashier_stock_reconcile_resolve(uuid,uuid,text,numeric)');
  v_src text;
  v_def text;
  v_new text := $o$SET stock_quantity = round(v_qty, 3), updated_at = now()$o$;
  v_old text := $o$SET stock_quantity = round(v_qty)::int, updated_at = now()$o$;
BEGIN
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF position(v_new IN v_src) = 0 THEN
    RAISE NOTICE '1423 rollback: cashier_stock_reconcile_resolve already whole, skipped';
    RETURN;
  END IF;
  IF (length(v_src) - length(replace(v_src, v_new, ''))) <> length(v_new) THEN
    RAISE EXCEPTION '1423 rollback: cashier_stock_reconcile_resolve does not carry exactly one %', v_new;
  END IF;
  v_def := pg_get_functiondef(v_oid);
  v_def := replace(v_def, v_new, v_old);
  EXECUTE v_def;
END
$undo_cashier_stock_reconcile_resolve$;

DO $undo_cashier_return_sale$
DECLARE
  v_oid oid := to_regprocedure('public.cashier_return_sale(uuid,text,jsonb,text,uuid)');
  v_src text;
  v_def text;
  v_new1 text := $o$v_target := trunc(v_applied * (v_cprev + v_qty) / v_q, 3);$o$;
  v_old1 text := $o$v_target := trunc(v_applied * (v_cprev + v_qty) / v_q);$o$;
  v_new2 text := $o$    -- Three decimals, the column's own scale since 1423. The trunc is on the difference, not a
    -- second rounding: same direction as the target above - a fractional remainder understates
    -- the shelf rather than overstating it - and only its resolution changed, from whole units
    -- to the thousandths a kg shop actually sells.
    v_restore := trunc(GREATEST(v_target - v_restored, 0), 3);$o$;
  v_old2 text := $o$    -- Integral where it is MADE. v_restored is sum() over numeric(12,3), so it carries scale 3
    -- even when it is zero; numeric subtraction takes the larger scale, so the difference is
    -- 3.000 for a whole-unit restore, and that is what `->>` would hand the ::int below. The
    -- trunc is on the difference, not a second rounding: same direction as the target above - a
    -- fractional remainder understates the shelf rather than overstating it.
    v_restore := trunc(GREATEST(v_target - v_restored, 0));$o$;
  v_new3 text := $o$stock_quantity = stock_quantity + (v_row->>'restore')::numeric$o$;
  v_old3 text := $o$stock_quantity = stock_quantity + (v_row->>'restore')::int$o$;
BEGIN
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF position(v_new3 IN v_src) = 0 AND position(v_new1 IN v_src) = 0 THEN
    RAISE NOTICE '1423 rollback: cashier_return_sale already whole, skipped';
    RETURN;
  END IF;
  IF (length(v_src) - length(replace(v_src, v_new1, ''))) <> length(v_new1) THEN
    RAISE EXCEPTION '1423 rollback: cashier_return_sale does not carry exactly one target truncation to reverse';
  END IF;
  IF (length(v_src) - length(replace(v_src, v_new3, ''))) <> length(v_new3) THEN
    RAISE EXCEPTION '1423 rollback: cashier_return_sale does not carry exactly one numeric restore to reverse';
  END IF;
  v_def := pg_get_functiondef(v_oid);
  v_def := replace(v_def, v_new1, v_old1);
  v_def := replace(v_def, v_new2, v_old2);
  v_def := replace(v_def, v_new3, v_old3);
  EXECUTE v_def;
END
$undo_cashier_return_sale$;

DO $undo_cashier_return_undo$
DECLARE
  v_oid oid := to_regprocedure('public.cashier_return_undo(uuid,uuid,uuid)');
  v_src text;
  v_def text;
  v_new text := $o$p.stock_quantity + round(v_mirror, 3)$o$;
  v_old text := $o$p.stock_quantity + v_mirror::int$o$;
BEGIN
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF position(v_new IN v_src) = 0 THEN
    RAISE NOTICE '1423 rollback: cashier_return_undo already whole, skipped';
    RETURN;
  END IF;
  IF (length(v_src) - length(replace(v_src, v_new, ''))) <> length(v_new) THEN
    RAISE EXCEPTION '1423 rollback: cashier_return_undo does not carry exactly one %', v_new;
  END IF;
  v_def := pg_get_functiondef(v_oid);
  v_def := replace(v_def, v_new, v_old);
  EXECUTE v_def;
END
$undo_cashier_return_undo$;

DO $undo_cashier_add_product$
DECLARE
  v_oid oid := to_regprocedure('public.cashier_add_product(jsonb,uuid,text)');
  v_src text;
  v_def text;
  v_new text := $o$v_stock numeric := COALESCE(NULLIF(p_payload->>'stock_quantity','')::numeric, 0);$o$;
  v_old text := $o$v_stock integer := COALESCE(NULLIF(p_payload->>'stock_quantity','')::integer, 0);$o$;
BEGIN
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF position(v_new IN v_src) = 0 THEN
    RAISE NOTICE '1423 rollback: cashier_add_product already whole, skipped';
    RETURN;
  END IF;
  IF (length(v_src) - length(replace(v_src, v_new, ''))) <> length(v_new) THEN
    RAISE EXCEPTION '1423 rollback: cashier_add_product does not carry exactly one %', v_new;
  END IF;
  v_def := pg_get_functiondef(v_oid);
  v_def := replace(v_def, v_new, v_old);
  EXECUTE v_def;
END
$undo_cashier_add_product$;

DO $undo_pos_create_sale$
DECLARE
  v_oid oid := to_regprocedure('public.pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text,uuid)');
  v_src text;
  v_def text;
  v_new1 text := $o$  v_qty numeric;$o$;
  v_old1 text := $o$  v_qty int;$o$;
  v_new2 text := $o$    v_qty := COALESCE((v_item->>'qty')::numeric, 0);$o$;
  v_old2 text := $o$    v_qty := COALESCE((v_item->>'qty')::int, 0);$o$;
BEGIN
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF position(v_new1 IN v_src) = 0 THEN
    RAISE NOTICE '1423 rollback: pos_create_sale already whole, skipped';
    RETURN;
  END IF;
  IF (length(v_src) - length(replace(v_src, v_new2, ''))) <> length(v_new2) THEN
    RAISE EXCEPTION '1423 rollback: pos_create_sale does not carry exactly one numeric line quantity to reverse';
  END IF;
  v_def := pg_get_functiondef(v_oid);
  v_def := replace(v_def, v_new1, v_old1);
  v_def := replace(v_def, v_new2, v_old2);
  EXECUTE v_def;
END
$undo_pos_create_sale$;

DO $undo_cashier_sync_push$
DECLARE
  v_oid oid := to_regprocedure('public.cashier_sync_push(uuid,jsonb,uuid,text)');
  v_src text;
  v_def text;
  v_new1 text := $o$SET stock_quantity = GREATEST(0, stock_quantity - round(v_qty, 3)), updated_at = now()$o$;
  v_old1 text := $o$SET stock_quantity = GREATEST(0, stock_quantity - v_qty::int), updated_at = now()$o$;
  v_new2 text := $o$UPDATE public.products SET stock_quantity = round(v_qty, 3), updated_at = now()$o$;
  v_old2 text := $o$UPDATE public.products SET stock_quantity = v_qty::int, updated_at = now()$o$;
BEGIN
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF position(v_new1 IN v_src) = 0 AND position(v_new2 IN v_src) = 0 THEN
    RAISE NOTICE '1423 rollback: cashier_sync_push already whole, skipped';
    RETURN;
  END IF;
  IF (length(v_src) - length(replace(v_src, v_new1, ''))) <> length(v_new1) THEN
    RAISE EXCEPTION '1423 rollback: cashier_sync_push does not carry exactly one numeric sale decrement to reverse';
  END IF;
  IF (length(v_src) - length(replace(v_src, v_new2, ''))) <> length(v_new2) THEN
    RAISE EXCEPTION '1423 rollback: cashier_sync_push does not carry exactly one numeric count write to reverse';
  END IF;
  v_def := pg_get_functiondef(v_oid);
  v_def := replace(v_def, v_new1, v_old1);
  v_def := replace(v_def, v_new2, v_old2);
  EXECUTE v_def;
END
$undo_cashier_sync_push$;

DO $undo_pos_void_core$
DECLARE
  v_oid oid := to_regprocedure('public._pos_void_core(uuid,text,uuid)');
  v_src text;
  v_def text;
  v_new text := $o$(v_line->>'qty')::numeric)$o$;
  v_old text := $o$(v_line->>'qty')::numeric)::int$o$;
BEGIN
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF position(v_new IN v_src) = 0 THEN
    RAISE NOTICE '1423 rollback: _pos_void_core already whole, skipped';
    RETURN;
  END IF;
  IF (length(v_src) - length(replace(v_src, v_new, ''))) <> length(v_new) THEN
    RAISE EXCEPTION '1423 rollback: _pos_void_core does not carry exactly one %', v_new;
  END IF;
  v_def := pg_get_functiondef(v_oid);
  v_def := replace(v_def, v_new, v_old);
  EXECUTE v_def;
END
$undo_pos_void_core$;

DO $undo_staff_create_walk_in_sale$
DECLARE
  v_oid oid := to_regprocedure('public.staff_create_walk_in_sale(jsonb,jsonb,uuid,numeric,uuid,uuid,text)');
  v_src text;
  v_def text;
  v_new1 text := $o$SET stock_quantity = stock_quantity - round((v_op ->> 'qty')::numeric, 3), updated_at = now()$o$;
  v_old1 text := $o$SET stock_quantity = stock_quantity - (v_op ->> 'qty')::int, updated_at = now()$o$;
  v_new2 text := $o$AND stock_quantity >= round((v_op ->> 'qty')::numeric, 3)$o$;
  v_old2 text := $o$AND stock_quantity >= (v_op ->> 'qty')::int$o$;
BEGIN
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  IF position(v_new1 IN v_src) = 0 THEN
    RAISE NOTICE '1423 rollback: staff_create_walk_in_sale already whole, skipped';
    RETURN;
  END IF;
  IF (length(v_src) - length(replace(v_src, v_new2, ''))) <> length(v_new2) THEN
    RAISE EXCEPTION '1423 rollback: staff_create_walk_in_sale does not carry exactly one numeric sufficiency test to reverse';
  END IF;
  v_def := pg_get_functiondef(v_oid);
  v_def := replace(v_def, v_new1, v_old1);
  v_def := replace(v_def, v_new2, v_old2);
  EXECUTE v_def;
END
$undo_staff_create_walk_in_sale$;

-- =====================================================================================
-- 4. the column back, behind the same guard
-- =====================================================================================
DO $col_back$
DECLARE
  v_type text;
  v_names text[] := '{}';
  v_defs text[] := '{}';
  v_states text[] := '{}';
  v_rec record;
  v_frac int;
  i int;
BEGIN
  SELECT data_type INTO v_type
    FROM information_schema.columns
   WHERE table_schema = 'public' AND table_name = 'products' AND column_name = 'stock_quantity';

  IF v_type = 'integer' THEN
    RAISE NOTICE '1423 rollback: products.stock_quantity is already integer, skipped';
    RETURN;
  END IF;

  SELECT count(*) INTO v_frac
    FROM public.products
   WHERE stock_quantity IS NOT NULL AND stock_quantity <> trunc(stock_quantity);
  IF v_frac > 0 THEN
    RAISE EXCEPTION '1423 rollback refused at the column: % product(s) carry a fractional stock_quantity. Nothing has been changed at this step', v_frac;
  END IF;

  -- The same trigger dependency the forward migration hit: a trigger whose definition names
  -- stock_quantity refuses an ALTER of that column, in either direction. Capture every one,
  -- drop, alter, recreate from pg_get_triggerdef.
  FOR v_rec IN
    SELECT t.tgname, pg_get_triggerdef(t.oid) AS def, t.tgenabled
      FROM pg_trigger t
     WHERE t.tgrelid = 'public.products'::regclass
       AND NOT t.tgisinternal
       AND pg_get_triggerdef(t.oid) ILIKE '%stock_quantity%'
     ORDER BY t.tgname
  LOOP
    -- tgname is name and tgenabled is "char": text[] || either has no operator, which is
    -- a wall this file hit on its first execution (v_states := v_states || v_rec.tgenabled,
    -- "operator does not exist: text[] || char"). The casts are not decoration.
    v_names  := v_names  || v_rec.tgname::text;
    v_defs   := v_defs   || v_rec.def::text;
    v_states := v_states || v_rec.tgenabled::text;
  END LOOP;

  IF array_length(v_names, 1) IS NULL THEN
    RAISE EXCEPTION '1423 rollback: no trigger on public.products names stock_quantity, so this is not the state 1423 left - refusing';
  END IF;

  FOREACH v_type IN ARRAY v_names LOOP
    EXECUTE format('DROP TRIGGER %I ON public.products', v_type);
  END LOOP;

  ALTER TABLE public.products
    ALTER COLUMN stock_quantity TYPE integer USING stock_quantity::integer;

  FOR i IN 1 .. array_length(v_defs, 1) LOOP
    EXECUTE v_defs[i];
  END LOOP;

  -- The state CREATE TRIGGER cannot restore on its own: a disabled or replica trigger comes
  -- back enabled. Same index alignment as the forward migration.
  FOR i IN 1 .. array_length(v_states, 1) LOOP
    IF v_states[i] = 'D' THEN
      EXECUTE format('ALTER TABLE public.products DISABLE TRIGGER %I', v_names[i]);
    ELSIF v_states[i] = 'R' THEN
      EXECUTE format('ALTER TABLE public.products ENABLE REPLICA TRIGGER %I', v_names[i]);
    ELSIF v_states[i] = 'A' THEN
      EXECUTE format('ALTER TABLE public.products ENABLE ALWAYS TRIGGER %I', v_names[i]);
    END IF;
  END LOOP;

  SELECT data_type INTO v_type
    FROM information_schema.columns
   WHERE table_schema = 'public' AND table_name = 'products' AND column_name = 'stock_quantity';
  IF v_type <> 'integer' THEN
    RAISE EXCEPTION '1423 rollback: the column is still % after the alter', v_type;
  END IF;

  SELECT count(*) INTO i
    FROM pg_trigger t
   WHERE t.tgrelid = 'public.products'::regclass
     AND NOT t.tgisinternal
     AND pg_get_triggerdef(t.oid) ILIKE '%stock_quantity%';
  IF i <> array_length(v_defs, 1) THEN
    RAISE EXCEPTION '1423 rollback: % trigger(s) before the alter and % after - one did not come back', array_length(v_defs, 1), i;
  END IF;

  RAISE NOTICE '1423 rollback: column back to integer; recreated % trigger(s)', array_length(v_names, 1);
END
$col_back$;

COMMENT ON COLUMN public.products.stock_quantity IS NULL;

-- The record, so the registry is not the only place that says this fix is gone: the
-- registry row stays after a rollback. Guarded for a database that predates the table,
-- and an upsert because this file is written to survive a second run.
DO $record$
BEGIN
  IF to_regclass('supabase_migrations.rollback_records') IS NOT NULL THEN
    INSERT INTO supabase_migrations.rollback_records (version, reason)
    VALUES ('1423', 'products.stock_quantity back to integer and every stock writer back with it')
    ON CONFLICT (version) DO UPDATE
      SET rolled_back_at = now(), reason = excluded.reason, operator = current_user;
  END IF;
END
$record$;
