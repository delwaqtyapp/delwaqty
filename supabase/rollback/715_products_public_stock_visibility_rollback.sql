-- Rollback for 715_products_public_stock_visibility.sql (R4-08).
-- Restores the pre-715 products_public view (449 definition, 16 columns,
-- security_barrier, same grants via CREATE OR REPLACE) and drops the two
-- hide triggers + their functions. Any products the backfill hid stay
-- is_available = false until a merchant re-enables them (deliberate: the
-- rollback restores the old visibility RULE, not the old availability FLAGS).
-- Re-runnable.
DROP TRIGGER IF EXISTS trg_products_hide_on_zero_stock ON public.products;
DROP TRIGGER IF EXISTS trg_product_inventory_hide_product ON public.product_inventory;
DROP FUNCTION IF EXISTS public.products_hide_on_zero_stock();
DROP FUNCTION IF EXISTS public.product_inventory_hide_product();

CREATE OR REPLACE VIEW public.products_public
WITH (security_barrier = true) AS
SELECT p.id, p.merchant_id, p.category, p.name, p.name_ar, p.description,
       p.description_ar, p.price, p.compare_at_price, p.image_url,
       p.is_available, p.is_featured, p.sort_order, p.tags, p.created_at,
       p.updated_at
  FROM public.products p
 WHERE p.merchant_id IN (SELECT m.id FROM public.merchants m WHERE m.status = 'active');
COMMENT ON VIEW public.products_public IS
  '449: public product browse shape (guest menu, customer search). '
  'Products of active merchants only; no sku/barcode/reorder_level/'
  'stock_quantity/preset provenance. Owners read their own full rows via '
  'get_my_products; no owner branch here by design.';
