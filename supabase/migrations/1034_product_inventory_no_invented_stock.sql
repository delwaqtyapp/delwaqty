-- 1034: a product does not open with stock nobody counted.
--
-- auto_sync_product_inventory() (000_baseline.sql) wrote a product_inventory row for every product
-- insert, carrying three numbers the merchant never entered:
--
--   * COALESCE(NEW.stock_quantity, 50) - an absent figure became fifty units of stock, and the
--     stock screen reads this table, so a merchant who never counted anything saw fifty on hand;
--   * is_in_stock = COALESCE(NEW.is_available, true) - the badge was a copy of availability, and
--     the ON CONFLICT branch re-asserted that copy on every UPDATE OF is_available, so hiding a
--     product cleared the badge on a row that still held 25 units. The merchant's own screen then
--     told them they had nothing when they had 25;
--   * low_stock_threshold = 5 - a threshold the merchant never chose.
--
-- This replaces the body in place. The trigger keeps its event list and its grants, and the
-- function keeps its signature and its definer rights; nothing else about them changes here.
--
-- An explicit NULL gets no row at all; an omitted key gets the column's own 0. `products.stock_quantity`
-- is `integer DEFAULT 0` and nullable (000_baseline.sql:131), so an INSERT that leaves the key out
-- stores 0 and `COALESCE(0, 50)` is 0 - only an importer, a direct statement or a caller not yet
-- written can deliver the NULL this guard catches. A product that carries a figure, including that
-- default 0, gets exactly one row carrying it, with the badge derived from the count and never from
-- availability.
--
-- Visible consequence, on purpose: a product created with no figure now has a row at 0 and reads out
-- of stock while products.is_available is still true. That is truthful and it is a change from the
-- old badge, which mirrored availability; the merchant will see it on the stock screen.
--
-- low_stock_threshold is no longer written here. The value is the schema's own column default, not
-- the trigger's opinion; the merchant's real choice belongs to the cashier inventory lane and this
-- migration does not pre-empt it.
--
-- ON CONFLICT DO NOTHING: an existing row is never rewritten from a product update. That is what
-- closes the availability mirror for the merchant app, the admin page and the importer without
-- touching any of them. If a row has been deleted, a later availability flip restores it from the
-- product's own figure rather than inventing one.
--
-- No client change accompanies this in either direction: the writer is the server, so an older app
-- on this schema and this app on an older schema both behave correctly, and there is no window
-- between the migration and a build going out.
--
-- SECURITY DEFINER is kept deliberately. It means this function writes a merchant-visible business
-- number with rights that bypass the client's policies - the same exception 442 was written to keep
-- staff RPCs out of product_inventory. That is recorded as its own item with its own evidence;
-- changing it here would carry an unrelated behaviour change into a one-function fix.
--
-- Pre-image, pinned: auto_sync_product_inventory() 4eeec48dd59337a909da61c04364e1e1 / 563, the
-- baseline body this file replaces. If that pin does not hold, this file REFUSES to apply rather
-- than overwrite whatever is there: a body re-emitted by a migration this file has not seen is a
-- body whose refusals this file would silently delete, and the test in supabase/tests proves the
-- behaviour in a disposable database, not at apply time. Post-pin: this file installs
-- d96cd5a455b35ce81dcf4443bb83064c / 507 and asserts it after the replacement, so a body that
-- landed differently is named rather than assumed.
--
-- Rollback: supabase/rollback/1034_product_inventory_no_invented_stock_rollback.sql restores the
-- body 1034 replaced, byte for byte (4eeec48dd59337a909da61c04364e1e1 / 563), not a rewritten
-- equivalent.

DO $guard$
DECLARE
  v_enc text;
  v_md5 text;
  v_len int;
BEGIN
  -- length(prosrc) is a character count only on a UTF8 database; on SQL_ASCII it counts bytes.
  -- This body is pure ASCII today, so the two agree - which is why a pin checked on the wrong
  -- encoding fails silently the day the body gains a non-ASCII character. 1115's guard.
  SELECT pg_encoding_to_char(d.encoding) INTO v_enc FROM pg_database d WHERE d.datname = current_database();
  IF v_enc IS DISTINCT FROM 'UTF8' THEN
    RAISE EXCEPTION '1034: refusing to pin auto_sync_product_inventory() on a % database; length(prosrc) is only a character count on UTF8', v_enc;
  END IF;
  -- Resolved by name and arity, never by '...'::regprocedure: the cast raises for a missing
  -- function before the IS NULL branch below can name it, so a guard written that way reports a
  -- bare "does not exist" and the intended message is dead code. This function takes no arguments,
  -- so its identity arguments are the empty string.
  SELECT md5(p.prosrc), length(p.prosrc) INTO v_md5, v_len
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     AND p.proname = 'auto_sync_product_inventory'
     AND pg_get_function_identity_arguments(p.oid) = '';
  IF v_md5 IS NULL THEN
    RAISE EXCEPTION '1034: public.auto_sync_product_inventory() does not exist; there is nothing to install over';
  END IF;
  -- Already this file's body: a rerun is a no-op, not a drift. Without this the second apply of
  -- 1034 would see its own body and report that some other migration had re-emitted the function,
  -- which is true of the pin and false of the world. The pin and the body must be changed
  -- together; a body edit that does not touch this line is the same defect returning.
  IF v_md5 = 'd96cd5a455b35ce81dcf4443bb83064c' THEN
    RETURN;
  END IF;
  IF v_md5 <> '4eeec48dd59337a909da61c04364e1e1' OR v_len <> 563 THEN
    RAISE EXCEPTION '1034: auto_sync_product_inventory() is % / %, expected 4eeec48dd59337a909da61c04364e1e1 / 563. Another migration has re-emitted this body since 1034 was written; re-derive 1034 on the body that is now current instead of applying it blind', v_md5, v_len;
  END IF;
END
$guard$;

CREATE OR REPLACE FUNCTION public.auto_sync_product_inventory()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  -- An explicit NULL gets no row; an omitted key already carries the column's 0.
  IF NEW.merchant_id IS NULL OR NEW.stock_quantity IS NULL THEN
    RETURN NEW;
  END IF;
  INSERT INTO public.product_inventory (
    product_id,
    merchant_id,
    stock_quantity,
    reserved_quantity,
    is_in_stock,
    updated_at
  )
  VALUES (
    NEW.id,
    NEW.merchant_id,
    NEW.stock_quantity,
    0,
    NEW.stock_quantity > 0,
    now()
  )
  ON CONFLICT (product_id) DO NOTHING;
  RETURN NEW;
END;
$function$;

DO $post$
DECLARE
  v_enc text;
  v_md5 text;
  v_len int;
BEGIN
  -- The post-pin asserts what is in the database, not what was written above it: a runner that
  -- skips or reorders statements, or a body re-emitted between the two, otherwise leaves a deploy
  -- that reported success with the old body in place.
  -- 1115 carries no post-pin. Its rerun branch stands in for one there, but that branch only fires
  -- on a LATER apply: it cannot catch a runner that skipped or reordered statements in this one.
  -- The rerun branch above is kept for the opposite reason - so a second apply is a no-op rather
  -- than a false drift report - and the two do different jobs.
  SELECT pg_encoding_to_char(d.encoding) INTO v_enc FROM pg_database d WHERE d.datname = current_database();
  IF v_enc IS DISTINCT FROM 'UTF8' THEN
    RAISE EXCEPTION '1034: refusing to verify auto_sync_product_inventory() on a % database; length(prosrc) is only a character count on UTF8', v_enc;
  END IF;
  SELECT md5(p.prosrc), length(p.prosrc) INTO v_md5, v_len
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     AND p.proname = 'auto_sync_product_inventory'
     AND pg_get_function_identity_arguments(p.oid) = '';
  IF v_md5 IS DISTINCT FROM 'd96cd5a455b35ce81dcf4443bb83064c' OR v_len IS DISTINCT FROM 507 THEN
    RAISE EXCEPTION '1034: auto_sync_product_inventory() installed as % / %, expected d96cd5a455b35ce81dcf4443bb83064c / 507. What is in the database is not the body this file pins; do not trust a deploy that reported success', v_md5, v_len;
  END IF;
END
$post$;
