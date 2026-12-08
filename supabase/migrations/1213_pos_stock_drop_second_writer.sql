-- 1213_pos_stock_drop_second_writer.sql
-- Previously 982_pos_stock_drop_second_writer.sql; renumbered to 1213 so the series can land in order.
-- The server stops keeping a second copy of stock.
--
-- After 1212 the only writers of product_inventory left are two server-side ones:
-- admin_upsert_product (356:149) and the auto_sync_product_inventory trigger, which
-- fires on is_available and seeds COALESCE(stock_quantity, 50). Both go here. What
-- remains is the merchant app's own upsert, which 1214 moves onto
-- cashier_inventory_board and then drops the table.
--
-- The table itself is NOT dropped here on purpose: the merchant inventory screen
-- reads and writes it directly
-- (lib/features/provider/merchant/presentation/providers/merchant_stock_providers.dart),
-- so dropping it before that screen moves breaks the screen. Removing the two
-- server writers tonight stops new drift; the app's own writes are the last copy and
-- they go with the screen.
--
-- Consequence worth knowing: with the auto_sync trigger gone, a product created
-- through the app no longer gets a product_inventory row seeded at 50. Until 1214
-- lands, the merchant inventory screen will show nothing for a product it did not
-- itself create. That is the drift dying, not a new fault, and it is why 1214 is
-- paired with the Dart change rather than sitting behind it.

-- 1. admin_upsert_product stops writing product_inventory. Its write to
--    products.stock_quantity stays and is accounted by the 1211 trigger, so the
--    admin path keeps working with one fewer copy.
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

-- 2. the auto_sync trigger and its function
DROP TRIGGER IF EXISTS trg_auto_sync_product_inventory ON public.products;
DROP FUNCTION IF EXISTS public.auto_sync_product_inventory();

-- 3. the record: which functions still name the table, so 1214 starts from a list
--    rather than a search.
DO $audit$
DECLARE
  r record;
BEGIN
  FOR r IN
    SELECT p.proname
      FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public' AND p.prosrc ILIKE '%product_inventory%'
     ORDER BY p.proname
  LOOP
    RAISE NOTICE '1213: still mentions product_inventory: %', r.proname;
  END LOOP;
END
$audit$;

NOTIFY pgrst, 'reload schema';
