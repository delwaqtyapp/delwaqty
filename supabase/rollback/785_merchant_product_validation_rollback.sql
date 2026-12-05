-- Rollback for 785 (merchant product write path + product validation).
--
-- Restores exactly the pre-785 state:
--   * merchant_upsert_product is dropped (it did not exist before);
--   * adjust_stock and set_stock_absolute go back to the 617 bodies
--     (verbatim, from supabase/migrations/617_platform_discovery_8_25.sql);
--   * cashier_set_reorder_level goes back to the 361 body (verbatim, from
--     supabase/migrations/361_lab_f06_f07_f08_regional_isolation.sql);
--   * admin_upsert_product goes back to the 356 body (verbatim, from
--     supabase/migrations/356_admin_region_scope_enforcement.sql);
--   * the seven CHECK constraints are dropped.
--
-- The reorder_level values 785 mirrored into products.reorder_level are data,
-- not schema: they are left in place, because they are the numbers the
-- merchants actually set and the pre-785 code already reads that column.
--
-- No BEGIN/COMMIT: the applier wraps a rollback in its own transaction.

DROP FUNCTION IF EXISTS public.merchant_upsert_product(uuid, jsonb);

CREATE OR REPLACE FUNCTION public.adjust_stock(
  p_product_id uuid, p_delta int, p_low_stock_threshold int DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_inv public.product_inventory%ROWTYPE;
  v_merchant uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  SELECT * INTO v_inv FROM public.product_inventory
   WHERE product_id = p_product_id FOR UPDATE;
  IF NOT FOUND THEN
    SELECT merchant_id INTO v_merchant FROM public.products WHERE id = p_product_id;
    IF v_merchant IS NULL OR NOT public._is_merchant_owner_only(v_merchant) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
    END IF;
    INSERT INTO public.product_inventory
      (product_id, merchant_id, stock_quantity, reserved_quantity,
       low_stock_threshold, is_in_stock)
    VALUES (p_product_id, v_merchant, GREATEST(p_delta, 0), 0,
      COALESCE(p_low_stock_threshold, 10), GREATEST(p_delta, 0) > 0)
    ON CONFLICT (product_id) DO UPDATE SET
      stock_quantity = GREATEST(product_inventory.stock_quantity + EXCLUDED.stock_quantity, 0),
      low_stock_threshold = COALESCE(p_low_stock_threshold, product_inventory.low_stock_threshold),
      is_in_stock = (GREATEST(product_inventory.stock_quantity + EXCLUDED.stock_quantity, 0) > 0)
    RETURNING * INTO v_inv;
  ELSE
    IF NOT public._is_merchant_owner_only(v_inv.merchant_id) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
    END IF;
    UPDATE public.product_inventory SET
      stock_quantity = GREATEST(stock_quantity + p_delta, 0),
      low_stock_threshold = COALESCE(p_low_stock_threshold, low_stock_threshold),
      is_in_stock = (GREATEST(stock_quantity + p_delta, 0) > 0)
     WHERE product_id = p_product_id
    RETURNING * INTO v_inv;
  END IF;
  UPDATE public.products SET
    stock_quantity = v_inv.stock_quantity,
    is_available = v_inv.is_in_stock
   WHERE id = p_product_id;
  RETURN jsonb_build_object('ok', true, 'stock_quantity', v_inv.stock_quantity,
    'is_in_stock', v_inv.is_in_stock);
END;
$function$;
REVOKE ALL ON FUNCTION public.adjust_stock(uuid, int, int) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.adjust_stock(uuid, int, int) TO authenticated;

CREATE OR REPLACE FUNCTION public.set_stock_absolute(
  p_product_id uuid, p_quantity int, p_low_stock_threshold int DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_inv public.product_inventory%ROWTYPE;
  v_merchant uuid;
  v_qty int := GREATEST(p_quantity, 0);
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  SELECT merchant_id INTO v_merchant FROM public.products WHERE id = p_product_id;
  IF v_merchant IS NULL OR NOT public._is_merchant_owner_only(v_merchant) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  INSERT INTO public.product_inventory
    (product_id, merchant_id, stock_quantity, reserved_quantity,
     low_stock_threshold, is_in_stock)
  VALUES (p_product_id, v_merchant, v_qty, 0,
    COALESCE(p_low_stock_threshold, 10), v_qty > 0)
  ON CONFLICT (product_id) DO UPDATE SET
    stock_quantity = EXCLUDED.stock_quantity,
    low_stock_threshold = COALESCE(p_low_stock_threshold, product_inventory.low_stock_threshold),
    is_in_stock = EXCLUDED.is_in_stock
  RETURNING * INTO v_inv;
  UPDATE public.products SET
    stock_quantity = v_qty, is_available = (v_qty > 0)
   WHERE id = p_product_id;
  RETURN jsonb_build_object('ok', true, 'stock_quantity', v_qty,
    'is_in_stock', v_qty > 0);
END;
$function$;
REVOKE ALL ON FUNCTION public.set_stock_absolute(uuid, int, int) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_stock_absolute(uuid, int, int) TO authenticated;

CREATE OR REPLACE FUNCTION public.cashier_set_reorder_level(p_merchant_id uuid, p_product_id uuid, p_level integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL OR NOT public.is_merchant_owner(p_merchant_id) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  UPDATE public.products SET reorder_level = p_level, updated_at = now()
   WHERE id = p_product_id AND merchant_id = p_merchant_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Product not found'; END IF;
  RETURN jsonb_build_object('ok', true);
END;
$function$;

ALTER TABLE public.products DROP CONSTRAINT IF EXISTS products_price_positive;
ALTER TABLE public.products DROP CONSTRAINT IF EXISTS products_price_max;
ALTER TABLE public.products DROP CONSTRAINT IF EXISTS products_stock_non_negative;
ALTER TABLE public.products DROP CONSTRAINT IF EXISTS products_stock_max;
ALTER TABLE public.products DROP CONSTRAINT IF EXISTS products_reorder_non_negative;
ALTER TABLE public.products DROP CONSTRAINT IF EXISTS products_name_not_blank;
ALTER TABLE public.products DROP CONSTRAINT IF EXISTS products_compare_at_above_price;

CREATE OR REPLACE FUNCTION public.admin_upsert_product(p_id uuid, p_merchant_id uuid, p_name text, p_description text DEFAULT NULL::text, p_price numeric DEFAULT 0, p_compare_at_price numeric DEFAULT NULL::numeric, p_category text DEFAULT NULL::text, p_image_url text DEFAULT NULL::text, p_is_available boolean DEFAULT true, p_stock_quantity integer DEFAULT 0)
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
    UPDATE public.products
       SET name = p_name,
           description = p_description,
           price = COALESCE(p_price, 0),
           compare_at_price = p_compare_at_price,
           category = p_category,
           image_url = p_image_url,
           is_available = COALESCE(p_is_available, true),
           stock_quantity = COALESCE(p_stock_quantity, 0),
           updated_at = NOW()
     WHERE id = p_id AND merchant_id = p_merchant_id;
    IF NOT FOUND THEN
      RETURN jsonb_build_object('success', false, 'reason', 'product_not_found');
    END IF;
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

  INSERT INTO public.product_inventory (
    product_id, merchant_id, stock_quantity, is_in_stock, updated_at
  ) VALUES (
    v_product_id, p_merchant_id, COALESCE(p_stock_quantity, 0),
    COALESCE(p_stock_quantity, 0) > 0, NOW()
  )
  ON CONFLICT (product_id) DO UPDATE
    SET stock_quantity = EXCLUDED.stock_quantity,
        is_in_stock = EXCLUDED.stock_quantity > 0,
        updated_at = NOW();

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

-- 785 replaced _finalize_order_cancel (601) with a per-product restock guard.
-- Put the 601 body back verbatim.
CREATE OR REPLACE FUNCTION public._finalize_order_cancel(p_order_id uuid, p_actor text, p_reason text, p_restock boolean DEFAULT true, p_refund boolean DEFAULT true, p_release_coupon boolean DEFAULT true, p_ride_cancelled_by text DEFAULT 'system'::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_order public.orders%rowtype;
begin
  select * into v_order from public.orders where id = p_order_id for update;
  if not found then
    raise exception 'ORDER_NOT_FOUND';
  end if;
  if v_order.status in ('delivered','cancelled') then
    return; -- already closed: nothing to finalize
  end if;

  if p_restock and v_order.stock_decremented then
    update public.products p
       set stock_quantity = p.stock_quantity + s.qty
      from (select oi.product_id, sum(oi.quantity) as qty
              from public.order_items oi
             where oi.order_id = p_order_id
             group by oi.product_id) s
     where p.id = s.product_id
       and p.stock_quantity is not null;
  end if;

  if p_release_coupon and v_order.coupon_id is not null then
    delete from public.coupon_redemptions
     where coupon_id = v_order.coupon_id
       and user_id = v_order.user_id;
    if found then
      update public.coupons
         set used_count = greatest(used_count - 1, 0)
       where id = v_order.coupon_id;
    end if;
  end if;

  -- 395: an order cancelled or rejected before delivery returns the
  -- platform credit it consumed, so the gift survives the failed order.
  -- The terminal-state early return above plus the order row lock make
  -- this fire once; the ledger partial-unique index backstops it.
  if coalesce(v_order.platform_credit_applied, 0) > 0 then
    perform public._platform_credit_restore(
      v_order.user_id, v_order.platform_credit_applied, p_order_id);
  end if;

  if p_refund and v_order.payment_status = 'paid' then
    PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);
    perform public._wallet_credit(
      p_user_id := v_order.user_id,
      p_amount := v_order.total_amount,
      p_description := 'Refund for cancelled order ' || p_order_id::text,
      p_reference_type := 'refund',
      p_reference_id := p_order_id
    );
  end if;

  update public.orders
     set status = 'cancelled',
         cancelled_reason = p_reason,
         cancelled_by = p_actor,
         cancelled_at = now(),
         payment_status = case when p_refund and payment_status = 'paid' then 'refunded' else payment_status end,
         stock_decremented = false,
         driver_id = null,
         updated_at = now()
   where id = p_order_id;

  -- 196: release the driver and close open offers on every ride of the order.
  update public.driver_locations
     set ride_id = null
   where ride_id in (select id from public.rides where order_id = p_order_id);
  update public.ride_requests
     set status = 'expired', responded_at = now()
   where ride_id in (select id from public.rides where order_id = p_order_id)
     and status = 'offered';
  update public.ride_requests
     set status = 'cancelled', responded_at = now()
   where ride_id in (select id from public.rides where order_id = p_order_id)
     and status = 'accepted';

  update public.rides
     set status = 'cancelled',
         cancelled_at = now(),
         cancelled_by = p_ride_cancelled_by,
         cancellation_reason = p_reason
   where order_id = p_order_id
     and status not in ('completed', 'cancelled');
end;
$function$;

DO $post$
BEGIN
  IF to_regprocedure('public.merchant_upsert_product(uuid,jsonb)') IS NOT NULL THEN
    RAISE EXCEPTION '785 rollback: merchant_upsert_product still exists';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_constraint
              WHERE conrelid = 'public.products'::regclass
                AND conname IN ('products_price_positive','products_price_max',
                                'products_stock_non_negative','products_stock_max',
                                'products_reorder_non_negative','products_name_not_blank',
                                'products_compare_at_above_price')) THEN
    RAISE EXCEPTION '785 rollback: a 785 CHECK constraint survived';
  END IF;
  IF position('reorder_level = v_inv.low_stock_threshold' in
              (SELECT prosrc FROM pg_proc WHERE oid = 'public.adjust_stock(uuid,int,int)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '785 rollback: adjust_stock still mirrors the threshold';
  END IF;
  IF position('785: restock skipped' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public._finalize_order_cancel(uuid,text,text,boolean,boolean,boolean,text)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '785 rollback: _finalize_order_cancel still carries the 785 restock guard';
  END IF;
  RAISE NOTICE '785 rollback: merchant_upsert_product dropped, stock/settings bodies restored, CHECK constraints removed';
END $post$;
