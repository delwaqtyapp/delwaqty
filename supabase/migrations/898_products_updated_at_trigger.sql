-- 898: a product's stock or availability change always moves products.updated_at.
--
-- 865 made the till pull products by updated_at. That is only as good as the promise
-- that every writer moves the timestamp. Six of the sixteen functions that write
-- products.stock_quantity or products.is_available do not:
--
--   set_stock_absolute      (617) the merchant stock screen
--   adjust_stock            (617) the merchant's +/- adjustment
--   merchant_remove_preset  (446) switches a preset product off
--   create_order            (349) platform order stock decrement
--   add_order_items         (000) platform order stock decrement
--   _price_order_line       (234) order line pricing helper
--
-- So a stock change made from the merchant app never reached the till until something
-- else touched the same row: the shop kept selling a product it no longer had, and the
-- till showed a stock figure the owner had already corrected. Review found this on
-- PR #729 as finding 865:149.
--
-- The fix is one BEFORE UPDATE trigger rather than six rewritten functions, because the
-- hole is not those six writers, it is that every NEW writer has to remember. The
-- trigger only fills the timestamp in when the statement did not move it itself, so a
-- writer that stamps updated_at deliberately keeps its value, and nothing here can
-- overwrite a backdated correction.
--
-- What this does NOT do: it does not make the cursor see a change committed after a
-- pull started. That is a commit-order window, not a timestamp window, and the till
-- answers it with one full product pull per launch.
--
-- No top-level BEGIN/COMMIT. Idempotent: re-applying replaces the same trigger.

DO $guard$
BEGIN
  IF NOT (to_regclass('public.products') IS NOT NULL) THEN
    RAISE EXCEPTION '898: products is missing';
  END IF;
  IF NOT (EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'products'
                    AND column_name = 'updated_at')) THEN
    RAISE EXCEPTION '898: products.updated_at is missing, so there is nothing to move';
  END IF;
END
$guard$;

CREATE OR REPLACE FUNCTION public._products_stamp_updated_at()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $fn$
BEGIN
  -- Only when the statement left the timestamp where it was. A writer that sets
  -- updated_at itself is telling us something (a correction, a backfill), and this
  -- must not overwrite it.
  IF NEW.updated_at IS NOT DISTINCT FROM OLD.updated_at THEN
    NEW.updated_at := now();
  END IF;
  RETURN NEW;
END;
$fn$;

REVOKE ALL ON FUNCTION public._products_stamp_updated_at() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS products_stamp_updated_at ON public.products;
CREATE TRIGGER products_stamp_updated_at
  BEFORE UPDATE ON public.products
  FOR EACH ROW EXECUTE FUNCTION public._products_stamp_updated_at();

COMMENT ON FUNCTION public._products_stamp_updated_at() IS
  '898: keeps products.updated_at truthful for the till''s incremental pull (865). The pull only sees what this timestamp reports, and six writers of stock or availability never moved it.';

DO $chk$
BEGIN
  IF NOT (EXISTS (SELECT 1 FROM pg_trigger t
                  WHERE t.tgrelid = 'public.products'::regclass
                    AND t.tgname = 'products_stamp_updated_at' AND NOT t.tgisinternal)) THEN
    RAISE EXCEPTION '898 post: the products timestamp trigger is missing';
  END IF;
END
$chk$;
