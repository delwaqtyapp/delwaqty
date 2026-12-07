-- Rollback of 1034: put the baseline body of auto_sync_product_inventory() back.
--
-- 1034 replaced this body in place, so undoing it is a replacement and not a re-creation: the
-- function and the trigger were never dropped and their grants were never touched. The body below
-- is the baseline body verbatim, not a rewritten equivalent - a rollback that restores something
-- close changes behaviour under the name of undoing it.
--
-- Restoring it brings back all three invented numbers: fifty units of stock for an absent figure,
-- the availability mirror that clears the badge on a hidden product, and a threshold of 5.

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
$function$
;
