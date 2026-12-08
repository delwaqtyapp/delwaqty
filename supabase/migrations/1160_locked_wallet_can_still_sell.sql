-- A wallet lock stops money moving. It does not stop the shop trading.
--
-- 533's wallet trigger lets a products UPDATE through only when the change is
-- confined to stock_quantity and updated_at. That was the whole of a stock write
-- when 533 was written. It is not any more: the stock accountant now writes
-- shelf_qty, store_qty, is_available and withdrawn_at alongside the number,
-- because availability is derived from stock. So every products write the sale
-- path makes carries a column the exemption does not name, falls through to
-- "IF v_state = 'locked' THEN RAISE 'WALLET_LOCKED'", and a merchant whose wallet
-- is locked cannot complete a sale at all.
--
-- The fix is not to stop the accountant writing those columns and it is not a
-- fourth exception: the exemption's column set is stale, so it is widened to the
-- set the accountant owns. That set belongs to products_stock_accounting(); a
-- column it starts writing has to be added here in the same change that
-- introduces it, or a locked shop stops selling again with nothing connecting
-- the two.
--
-- This is a whole-body re-emission of a function landed by 533, so it carries two
-- separate assertions: a pre-image pin, which is the entitlement to replace what
-- is there, and a postcheck, which is the proof that what is installed is what
-- this file promised. A file with only the second can overwrite somebody's fix
-- and report success.
--
-- Ordering: this lands before the stock series' availability work. In a tree that
-- has that work and not this file, a locked merchant cannot sell.
DO $wallet_exemption$
DECLARE
  v_oid oid := to_regprocedure('public._trg_wallet_lock_merchant_write()');
  v_src text;
  v_def text;
  v_new text;
  v_old text := $anchor$  -- Stock-only product changes (POS sale, void, restock) always pass.
  IF TG_TABLE_NAME = 'products' AND TG_OP = 'UPDATE'
     AND (to_jsonb(NEW) - 'stock_quantity' - 'updated_at') IS NOT DISTINCT FROM (to_jsonb(OLD) - 'stock_quantity' - 'updated_at') THEN
    RETURN NEW;
  END IF;$anchor$;
  v_wide text := $wide$  -- The columns the stock accountant owns. A products write that changes only
  -- these is a stock write, and a stock write has to pass even when the merchant's
  -- wallet is locked: a lock stops money moving, it does not stop the shop trading.
  -- The set belongs to products_stock_accounting(); a column it starts writing must
  -- be added here in the same change that introduces it, or a locked shop silently
  -- stops selling again.
  -- Stock-only product changes (POS sale, void, restock) always pass.
  IF TG_TABLE_NAME = 'products' AND TG_OP = 'UPDATE'
     AND (to_jsonb(NEW) - 'stock_quantity' - 'updated_at' - 'shelf_qty' - 'store_qty'
          - 'is_available' - 'withdrawn_at')
         IS NOT DISTINCT FROM
         (to_jsonb(OLD) - 'stock_quantity' - 'updated_at' - 'shelf_qty' - 'store_qty'
          - 'is_available' - 'withdrawn_at') THEN
    RETURN NEW;
  END IF;$wide$;
BEGIN
  IF NOT (v_oid IS NOT NULL) THEN
    RAISE EXCEPTION 'locked wallet: _trg_wallet_lock_merchant_write is missing (533 not applied)';
  END IF;

  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;

  -- Skip only when the live body IS this migration's body. A substring test - "the
  -- body mentions withdrawn_at, so this has run" - treats mentioning the thing as
  -- being the thing, and on a drifted body it would skip silently and never run the
  -- postcondition below, on a migration whose whole subject is who may write.
  IF md5(v_src) = 'c85715d5872f9043841e9da022f01ae3' AND length(v_src) = 2624 THEN
    RAISE NOTICE 'locked wallet: the installed body is already this migration''s body (md5 %, % characters), skipped',
      md5(v_src), length(v_src);
  ELSIF position($p$'withdrawn_at'$p$ IN v_src) > 0 THEN
    RAISE EXCEPTION 'locked wallet: the live trigger names withdrawn_at but is not the body this migration installs (live md5 %, length %; expected md5 c85715d5872f9043841e9da022f01ae3, length 2624) - the exemption was widened by something else, and that change needs its own migration',
      md5(v_src), length(v_src);
  ELSE
    -- Entitlement: replace exactly the body 533 installed, and say so with the
    -- numbers when it is something else.
    IF md5(v_src) <> 'fba2b692a6430f2681c3ff31c04a9c1b' OR length(v_src) <> 2019 THEN
      RAISE EXCEPTION 'locked wallet: _trg_wallet_lock_merchant_write is not the 533 body (live md5 %, length %) - re-pin before rewriting',
        md5(v_src), length(v_src);
    END IF;

    v_def := pg_get_functiondef(v_oid);
    IF NOT (position(v_old IN v_def) > 0) THEN
      RAISE EXCEPTION 'locked wallet: the stock-only exemption anchor was not found, so this patch would have matched nothing';
    END IF;
    v_new := replace(v_def, v_old, v_wide);
    IF NOT (v_new IS DISTINCT FROM v_def) THEN
      RAISE EXCEPTION 'locked wallet: the rewrite changed nothing';
    END IF;
    EXECUTE v_new;

    -- What is installed, read back, not what was sent.
    SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
    IF NOT (position($p$- 'withdrawn_at')$p$ IN v_src) > 0) THEN
      RAISE EXCEPTION 'locked wallet: the installed body does not name withdrawn_at, so a locked merchant still cannot sell';
    END IF;
    -- The narrow exemption is the one that closes the parenthesis straight after
    -- updated_at. Naming the column alone would match the wide body too, and an
    -- assertion that the fix's own text is absent is an assertion that fails on
    -- success.
    IF NOT (position($p$- 'updated_at') IS NOT DISTINCT FROM$p$ IN v_src) = 0) THEN
      RAISE EXCEPTION 'locked wallet: the installed body still carries the narrow exemption';
    END IF;
    -- The exact body, not a fragment count: this is what the rollback pins too.
    IF NOT (md5(v_src) = 'c85715d5872f9043841e9da022f01ae3' AND length(v_src) = 2624) THEN
      RAISE EXCEPTION '%', format('locked wallet: the installed body is md5 %s / %s characters, expected c85715d5872f9043841e9da022f01ae3 / 2624',
        md5(v_src), length(v_src));
    END IF;
    IF NOT (v_src LIKE '%does not stop the shop trading%') THEN
      RAISE EXCEPTION 'locked wallet: the installed body lost the comment that says why the set is what it is';
    END IF;
  END IF;
END
$wallet_exemption$;
