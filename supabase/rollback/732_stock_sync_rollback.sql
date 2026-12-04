-- 732 rollback: restore the baseline trigger + function exactly.
-- The backfill is one-way by design: it only fixed rows that disagreed
-- with the rule, and reverting it would reintroduce the lies. The
-- products/is_available values fixed by 732 stay fixed.
-- The 732 split added a second trigger + function; both go away here.
DROP TRIGGER IF EXISTS trg_sync_product_inventory_row ON public.products;
DROP FUNCTION IF EXISTS public.sync_product_inventory_row();
CREATE OR REPLACE FUNCTION public.auto_sync_product_inventory()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NEW.merchant_id IS NOT NULL THEN
    INSERT INTO public.product_inventory (
      product_id,
      merchant_id,
      stock_quantity,
      reserved_quantity,
      low_stock_threshold,
      is_in_stock,
      updated_at
    )
    VALUES (
      NEW.id,
      NEW.merchant_id,
      COALESCE(NEW.stock_quantity, 50),
      0,
      5,
      COALESCE(NEW.is_available, true),
      now()
    )
    ON CONFLICT (product_id) DO UPDATE
      SET is_in_stock = COALESCE(NEW.is_available, true),
          updated_at = now();
  END IF;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_auto_sync_product_inventory ON public.products;
CREATE TRIGGER trg_auto_sync_product_inventory
  AFTER INSERT OR UPDATE OF is_available ON public.products
  FOR EACH ROW EXECUTE FUNCTION public.auto_sync_product_inventory();

NOTIFY pgrst, 'reload schema';
