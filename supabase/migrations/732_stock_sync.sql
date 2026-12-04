-- 732: stock stops lying two ways (R4-M06).
--
-- The gap (verified live 2026-12-04): the baseline trigger
-- trg_auto_sync_product_inventory fires only AFTER INSERT OR UPDATE OF
-- is_available on products, so it never runs when create_order decrements
-- products.stock_quantity — the stock screen (product_inventory) kept
-- showing 9 while the true stock was 7. And it copies is_available into
-- the inventory row, so a product created with stock 0 (the column
-- default) is born "available" in both tables, while zeroing stock from
-- the stock screen forces is_available=false — the same zero stock shows
-- two ways.
--
-- One rule, in the one place that sees every write to products: stock 0
-- (and not unlimited) means not available. Two triggers share the job:
-- BEFORE INSERT OR UPDATE OF stock_quantity, is_available forces
-- is_available=false when stock hits 0 (it mutates NEW, so it must run
-- before the row exists), and AFTER INSERT OR UPDATE syncs the inventory
-- row (stock + is_in_stock) on every stock or availability change. The
-- split is forced, not stylistic: the inventory upsert cannot run in the
-- BEFORE INSERT trigger, because the products row does not exist yet and
-- the upsert violates product_inventory_product_id_fkey — that is what
-- broke the 533 wallet test on the first 708 version. The AFTER trigger
-- sees the row as the BEFORE trigger left it, so the rule is still
-- enforced in one statement. It never turns availability back on by
-- itself — a deliberately hidden product stays hidden when its stock
-- changes; the stock RPCs (set_stock_absolute / adjust_stock, 617) set
-- is_available explicitly when they restock. The NULL-stock convention
-- is unchanged: an unlimited product still seeds its inventory row at
-- 50, as the old trigger did.
-- The backfill below makes every existing row pair agree with the rule.
-- No top-level BEGIN/COMMIT: the applier owns the transaction.
-- Rollback: supabase/rollback/732_stock_sync_rollback.sql (restores the
-- old trigger + function; the backfill is one-way by design).

CREATE OR REPLACE FUNCTION public.auto_sync_product_inventory()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  -- Zero stock (and not unlimited) means not available, whatever wrote
  -- the stock: create_order's decrement, the stock RPCs, a direct update.
  IF NEW.stock_quantity IS NOT NULL AND NEW.stock_quantity <= 0 THEN
    NEW.is_available := false;
  END IF;
  RETURN NEW;
END;
$function$;

-- The inventory write lives here, AFTER the row exists: the products row
-- is visible to the foreign key, so the upsert can reference NEW.id.
CREATE OR REPLACE FUNCTION public.sync_product_inventory_row()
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
      COALESCE(NEW.is_available, true)
        AND (NEW.stock_quantity IS NULL OR NEW.stock_quantity > 0),
      now()
    )
    ON CONFLICT (product_id) DO UPDATE
      SET stock_quantity = COALESCE(NEW.stock_quantity, product_inventory.stock_quantity),
          is_in_stock = COALESCE(NEW.is_available, true)
            AND (NEW.stock_quantity IS NULL OR NEW.stock_quantity > 0),
          updated_at = now();
  END IF;
  RETURN NEW;
END;
$function$;

-- Old trigger (baseline): AFTER INSERT OR UPDATE OF is_available.
DROP TRIGGER IF EXISTS trg_auto_sync_product_inventory ON public.products;
CREATE TRIGGER trg_auto_sync_product_inventory
  BEFORE INSERT OR UPDATE OF stock_quantity, is_available ON public.products
  FOR EACH ROW EXECUTE FUNCTION public.auto_sync_product_inventory();
DROP TRIGGER IF EXISTS trg_sync_product_inventory_row ON public.products;
CREATE TRIGGER trg_sync_product_inventory_row
  AFTER INSERT OR UPDATE OF stock_quantity, is_available ON public.products
  FOR EACH ROW EXECUTE FUNCTION public.sync_product_inventory_row();

-- Backfill: every existing row pair agrees with the rule.
UPDATE public.products
   SET is_available = false
 WHERE stock_quantity IS NOT NULL AND stock_quantity <= 0
   AND is_available IS DISTINCT FROM false;

UPDATE public.product_inventory pi
   SET stock_quantity = COALESCE(p.stock_quantity, pi.stock_quantity),
       is_in_stock = COALESCE(p.is_available, true)
         AND (p.stock_quantity IS NULL OR p.stock_quantity > 0),
       updated_at = now()
  FROM public.products p
 WHERE pi.product_id = p.id
   AND (pi.stock_quantity IS DISTINCT FROM COALESCE(p.stock_quantity, pi.stock_quantity)
     OR pi.is_in_stock IS DISTINCT FROM (COALESCE(p.is_available, true)
       AND (p.stock_quantity IS NULL OR p.stock_quantity > 0)));

NOTIFY pgrst, 'reload schema';
