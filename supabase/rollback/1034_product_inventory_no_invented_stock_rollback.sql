-- Rollback of 1034: put the baseline body of auto_sync_product_inventory() back.
--
-- 1034 replaced this body in place, so undoing it is a replacement and not a re-creation: the
-- function and the trigger were never dropped and their grants were never touched. The body below
-- is the body 1034 replaced, byte for byte - md5 4eeec48dd59337a909da61c04364e1e1, length 563 -
-- not a rewritten equivalent, because a rollback that restores something close changes behaviour
-- under the name of undoing it.
--
-- It is the baseline body as 1034 found it, which is what undoing 1034 has to restore, and that is
-- not the same claim as "the baseline body verbatim": once a later migration re-cuts this function
-- the baseline text is no longer what 1034 replaced, and this file would then be reinstating an
-- older body under the name of undoing 1034. Undoing a later re-cut belongs to that migration's
-- own rollback.
--
-- What it replaces on the way in is 1034's body, d96cd5a455b35ce81dcf4443bb83064c / 507, and that is
-- pinned. This file REFUSES if the function is anything else: after something has re-emitted
-- auto_sync_product_inventory, forcing this rollback would reinstate a body older than the one in
-- the database under the name of undoing 1034, and a header warning nobody who is running a script
-- is not a guard. A second rollback is a no-op, and a post-pin asserts the restored body really is
-- 4eeec48dd59337a909da61c04364e1e1 / 563 rather than assuming the statement ran.
--
-- Restoring it brings back all three invented numbers: fifty units of stock for an absent figure,
-- the availability mirror that clears the badge on a hidden product, and a threshold of 5.

DO $guard$
DECLARE
  v_enc text;
  v_md5 text;
  v_len int;
BEGIN
  -- length(prosrc) is a character count only on a UTF8 database; on SQL_ASCII it counts bytes.
  -- Same guard and same reason as the migration's: a pin checked on the wrong encoding fails for
  -- the wrong reason.
  SELECT pg_encoding_to_char(d.encoding) INTO v_enc FROM pg_database d WHERE d.datname = current_database();
  IF v_enc IS DISTINCT FROM 'UTF8' THEN
    RAISE EXCEPTION '1034 rollback: refusing to pin auto_sync_product_inventory() on a % database; length(prosrc) is only a character count on UTF8', v_enc;
  END IF;
  SELECT md5(p.prosrc), length(p.prosrc) INTO v_md5, v_len
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     AND p.proname = 'auto_sync_product_inventory'
     AND pg_get_function_identity_arguments(p.oid) = '';
  IF v_md5 IS NULL THEN
    RAISE EXCEPTION '1034 rollback: public.auto_sync_product_inventory() does not exist; there is nothing to roll back';
  END IF;
  -- Already this file's own body: a second rollback is a no-op, not a drift.
  IF v_md5 = '4eeec48dd59337a909da61c04364e1e1' THEN
    RETURN;
  END IF;
  IF v_md5 <> 'd96cd5a455b35ce81dcf4443bb83064c' OR v_len <> 507 THEN
    RAISE EXCEPTION '1034 rollback: auto_sync_product_inventory() is % / %, expected d96cd5a455b35ce81dcf4443bb83064c / 507, the body 1034 installed. The function has been re-emitted since 1034, so this rollback would reinstate a body older than the one in the database under the name of undoing 1034. Look at what re-emitted it before rolling back, rather than retrying', v_md5, v_len;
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

DO $post$
DECLARE
  v_enc text;
  v_md5 text;
  v_len int;
BEGIN
  -- What is in the database, not what was written above it: a runner that skipped the replacement
  -- would otherwise leave a rollback that reported success with 1034's body still installed.
  SELECT pg_encoding_to_char(d.encoding) INTO v_enc FROM pg_database d WHERE d.datname = current_database();
  IF v_enc IS DISTINCT FROM 'UTF8' THEN
    RAISE EXCEPTION '1034 rollback: refusing to verify auto_sync_product_inventory() on a % database; length(prosrc) is only a character count on UTF8', v_enc;
  END IF;
  SELECT md5(p.prosrc), length(p.prosrc) INTO v_md5, v_len
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     AND p.proname = 'auto_sync_product_inventory'
     AND pg_get_function_identity_arguments(p.oid) = '';
  IF v_md5 IS DISTINCT FROM '4eeec48dd59337a909da61c04364e1e1' OR v_len IS DISTINCT FROM 563 THEN
    RAISE EXCEPTION '1034 rollback: auto_sync_product_inventory() restored as % / %, expected 4eeec48dd59337a909da61c04364e1e1 / 563. The body this rollback installs is not what is in the database; do not trust a rollback that reported success', v_md5, v_len;
  END IF;
END
$post$;
