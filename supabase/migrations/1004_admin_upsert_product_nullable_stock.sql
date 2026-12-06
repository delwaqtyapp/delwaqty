-- 1004_admin_upsert_product_nullable_stock.sql
-- A NULL stock argument means "leave the stock alone", not "set it to zero".
--
-- Today the admin dialog sends no stock value when the admin did not touch the
-- field (PR #998), and the function's parameter defaults to 0, so the rename
-- writes 0 over the product's stock. NULL makes the omission explicit.
--
-- Derived from the post-982 body (982_pos_stock_drop_second_writer.sql:26-90),
-- which is the body 989 leaves behind: 982 removes the product_inventory upsert
-- from this function, and 989 then refuses to drop the table while any function
-- still names it. Three changes only, everything else verbatim:
--   1. p_stock_quantity integer DEFAULT 0  ->  numeric(12,3) DEFAULT NULL
--      (the numeric(12,3) is 1002's widening of the column and this parameter)
--   2. UPDATE ... stock_quantity = COALESCE(p_stock_quantity, stock_quantity)
--   3. nothing else: the INSERT keeps COALESCE(p_stock_quantity, 0), because a
--      brand new product with no stock argument does start at zero.
--
-- If 1002 changes anything about this function besides the type, cut 1004 against
-- 1002's file instead of this one, or it reverts that change.
--
-- Lands BEFORE #998. With the client half alone, an omitted argument falls back to
-- DEFAULT 0 and every untouched-stock rename zeroes the product.

-- Preflight: CREATE OR REPLACE cannot change a parameter's type, it silently adds
-- an overload and leaves the old one in place. 1002 must have widened this
-- parameter first, or this file would ship a second function nobody calls.
DO $mig1004$
DECLARE
  v_count int;
  v_args  text;
BEGIN
  SELECT count(*), min(pg_get_function_arguments(p.oid))
    INTO v_count, v_args
    FROM pg_proc p
   WHERE p.pronamespace = 'public'::regnamespace
     AND p.proname = 'admin_upsert_product';

  IF v_count <> 1 THEN
    RAISE EXCEPTION '1004: expected exactly one public.admin_upsert_product, found %', v_count;
  END IF;

  IF v_args NOT LIKE '%p_stock_quantity numeric(12,3)%' THEN
    RAISE EXCEPTION '1004: p_stock_quantity is not numeric(12,3) yet, so 1002 has not applied: %', v_args;
  END IF;
END;
$mig1004$;

CREATE OR REPLACE FUNCTION public.admin_upsert_product(p_id uuid, p_merchant_id uuid, p_name text, p_description text DEFAULT NULL::text, p_price numeric DEFAULT 0, p_compare_at_price numeric DEFAULT NULL::numeric, p_category text DEFAULT NULL::text, p_image_url text DEFAULT NULL::text, p_is_available boolean DEFAULT true, p_stock_quantity numeric(12,3) DEFAULT NULL)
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
           stock_quantity = COALESCE(p_stock_quantity, stock_quantity),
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
