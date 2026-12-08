-- 1034: the pin guards, executed.
--
-- The migration and its rollback each refuse in three places: the function is missing, the body
-- in the database is not the one they pin, and - after the replacement - the body that landed is
-- not the one they install. Until this file existed, every one of those branches was unexecuted
-- code: the pins were computed correctly and had never fired.
--
-- Each refusal is asserted in both directions with its control beside it. A test that only
-- asserts the refusal passes on a guard that refuses everything, so every refusal here has the
-- accepting case next to it, on the same guard, differing only in the body in the database.
--
-- What the two encoding refusals cannot be tested for is stated in the header of the last block:
-- they need a non-UTF8 database, and CREATE DATABASE cannot run inside this transaction.
--
-- The four blocks and the two bodies below are copies of the migration's and the rollback's, taken
-- at the cut. SQL cannot read the migration file from the server side, so a change to either file's
-- block has to be mirrored here; the copies are not decoration, they are what fires.
--
-- DISPOSABLE-DATABASE-ONLY. Every change below is inside one transaction that rolls back, including
-- the trigger and function drops at the end.

BEGIN;
SET LOCAL plpgsql.check_asserts = on;

DO $t$
DECLARE
  -- Each block below names its supplier and the lines it was copied from, the way a pin names the
  -- file that supplies its body: a copy that does not declare where it came from cannot be compared
  -- to it, and a comparison that has to guess ends in an allowlist.
  -- supplier: supabase/migrations/1034_product_inventory_no_invented_stock.sql lines 58-95
  v_guard    text := $blk$DO $guard$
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
$guard$$blk$;
  -- supplier: supabase/migrations/1034_product_inventory_no_invented_stock.sql lines 129-156
  v_post     text := $blk$DO $post$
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
$post$$blk$;
  -- supplier: supabase/rollback/1034_product_inventory_no_invented_stock_rollback.sql lines 25-55
  v_rguard   text := $blk$DO $guard$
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
$guard$$blk$;
  -- supplier: supabase/rollback/1034_product_inventory_no_invented_stock_rollback.sql lines 92-114
  v_rpost    text := $blk$DO $post$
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
$post$$blk$;
  -- supplier: supabase/migrations/1034_product_inventory_no_invented_stock.sql lines 97-127
  v_install  text := $blk$CREATE OR REPLACE FUNCTION public.auto_sync_product_inventory()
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
$function$$blk$;
  -- supplier: supabase/rollback/1034_product_inventory_no_invented_stock_rollback.sql lines 57-90
  v_baseline text := $blk$CREATE OR REPLACE FUNCTION public.auto_sync_product_inventory()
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
$blk$;
  v_drift    text;
  v_refused  boolean;
  v_msg      text;
  v_md5      text;
  v_len      int;
BEGIN
  -- 1. The live pin. What is in this database after the migration chain is the body 1034 installs;
  --    if it is not, every case below would be testing something other than what shipped.
  SELECT md5(p.prosrc), length(p.prosrc) INTO v_md5, v_len
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = 'auto_sync_product_inventory'
     AND pg_get_function_identity_arguments(p.oid) = '';
  ASSERT v_md5 = 'd96cd5a455b35ce81dcf4443bb83064c' AND v_len = 507,
    'live body is ' || coalesce(v_md5, '(function missing)') || ' / ' || coalesce(v_len, -1)
    || ', expected d96cd5a455b35ce81dcf4443bb83064c / 507';

  -- 2. The embedded baseline is the real baseline body, measured rather than assumed.
  EXECUTE v_baseline;
  SELECT md5(p.prosrc), length(p.prosrc) INTO v_md5, v_len
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = 'auto_sync_product_inventory'
     AND pg_get_function_identity_arguments(p.oid) = '';
  ASSERT v_md5 = '4eeec48dd59337a909da61c04364e1e1' AND v_len = 563,
    'the baseline text in this file installs ' || coalesce(v_md5, '(nothing)') || ' / ' || coalesce(v_len, -1)
    || ', not the 4eeec48dd59337a909da61c04364e1e1 / 563 that 1034 replaced';

  -- 3. A body that is neither pin, used by every refusal below. One digit apart from the baseline,
  --    so the only thing that separates the accepting case from the refusing one is the body.
  v_drift := replace(v_baseline, 'COALESCE(NEW.stock_quantity, 50)', 'COALESCE(NEW.stock_quantity, 51)');
  ASSERT v_drift <> v_baseline, 'the drift fixture did not change the baseline text';

  -- 4. CONTROL for the pre-image refusal: the pinned body is accepted.
  BEGIN
    EXECUTE v_guard;
  EXCEPTION WHEN OTHERS THEN
    ASSERT false, 'control: the guard refused the body it pins (4eeec48d / 563): ' || SQLERRM;
  END;

  -- 5. The pre-image refusal fires on a body it does not pin, and says both numbers.
  EXECUTE v_drift;
  v_refused := false; v_msg := '';
  BEGIN
    EXECUTE v_guard;
  EXCEPTION WHEN OTHERS THEN
    v_refused := true; v_msg := SQLERRM;
  END;
  ASSERT v_refused, 'the guard accepted a body it does not pin';
  ASSERT v_msg LIKE '%expected 4eeec48dd59337a909da61c04364e1e1 / 563%',
    'the refusal must name what it expected, got: ' || v_msg;
  ASSERT v_msg LIKE '%re-derive 1034%',
    'the refusal must tell the next author to re-derive rather than retry, got: ' || v_msg;

  -- 6. The rerun branch: this file's own body is a no-op, not a drift.
  EXECUTE v_install;
  BEGIN
    EXECUTE v_guard;
  EXCEPTION WHEN OTHERS THEN
    ASSERT false, 'a second apply saw its own body and called it drift: ' || SQLERRM;
  END;

  -- 7. CONTROL for the post-pin: what was installed is accepted.
  BEGIN
    EXECUTE v_post;
  EXCEPTION WHEN OTHERS THEN
    ASSERT false, 'the post-pin refused the body the migration installs: ' || SQLERRM;
  END;

  -- 8. The post-pin refuses a body that landed differently.
  EXECUTE v_drift;
  v_refused := false; v_msg := '';
  BEGIN
    EXECUTE v_post;
  EXCEPTION WHEN OTHERS THEN
    v_refused := true; v_msg := SQLERRM;
  END;
  ASSERT v_refused, 'the post-pin accepted a body that is not the one it pins';
  ASSERT v_msg LIKE '%expected d96cd5a455b35ce81dcf4443bb83064c / 507%',
    'the post-pin refusal must name what it expected, got: ' || v_msg;

  -- 9. CONTROL for the rollback guard: 1034's body is what a rollback expects to find.
  EXECUTE v_install;
  BEGIN
    EXECUTE v_rguard;
  EXCEPTION WHEN OTHERS THEN
    ASSERT false, 'the rollback guard refused the body 1034 installs: ' || SQLERRM;
  END;

  -- 10. The rollback guard refuses when the function has moved on since 1034, and says so.
  EXECUTE v_drift;
  v_refused := false; v_msg := '';
  BEGIN
    EXECUTE v_rguard;
  EXCEPTION WHEN OTHERS THEN
    v_refused := true; v_msg := SQLERRM;
  END;
  ASSERT v_refused, 'the rollback guard accepted a body that is not 1034''s and not the baseline';
  ASSERT v_msg LIKE '%re-emitted since 1034%',
    'the rollback refusal must say the function has moved on, got: ' || v_msg;
  ASSERT v_msg LIKE '%d96cd5a455b35ce81dcf4443bb83064c / 507%',
    'the rollback refusal must name what it expected, got: ' || v_msg;

  -- 11. The rollback''s rerun branch: already rolled back is a no-op, not drift.
  EXECUTE v_baseline;
  BEGIN
    EXECUTE v_rguard;
  EXCEPTION WHEN OTHERS THEN
    ASSERT false, 'a second rollback saw the baseline body and called it drift: ' || SQLERRM;
  END;

  -- 12. CONTROL for the rollback''s post-pin, then its refusal.
  BEGIN
    EXECUTE v_rpost;
  EXCEPTION WHEN OTHERS THEN
    ASSERT false, 'the rollback post-pin refused the baseline body it restores: ' || SQLERRM;
  END;
  EXECUTE v_install;
  v_refused := false; v_msg := '';
  BEGIN
    EXECUTE v_rpost;
  EXCEPTION WHEN OTHERS THEN
    v_refused := true; v_msg := SQLERRM;
  END;
  ASSERT v_refused, 'the rollback post-pin accepted a database where the rollback did not run';
  ASSERT v_msg LIKE '%expected 4eeec48dd59337a909da61c04364e1e1 / 563%',
    'the rollback post-pin refusal must name what it expected, got: ' || v_msg;

  -- 13. Both guards refuse when there is no function at all, and name it rather than raising a bare
  --     does-not-exist from a regprocedure cast. The drop is inside this transaction and rolls back;
  --     it is last because everything above needs the function to exist.
  DROP TRIGGER trg_auto_sync_product_inventory ON public.products;
  DROP FUNCTION public.auto_sync_product_inventory();
  v_refused := false; v_msg := '';
  BEGIN
    EXECUTE v_guard;
  EXCEPTION WHEN OTHERS THEN
    v_refused := true; v_msg := SQLERRM;
  END;
  ASSERT v_refused, 'the guard passed with no function in the database';
  ASSERT v_msg LIKE '%does not exist; there is nothing to install over%',
    'the missing-function refusal must name the function, got: ' || v_msg;

  v_refused := false; v_msg := '';
  BEGIN
    EXECUTE v_rguard;
  EXCEPTION WHEN OTHERS THEN
    v_refused := true; v_msg := SQLERRM;
  END;
  ASSERT v_refused, 'the rollback guard passed with no function in the database';
  ASSERT v_msg LIKE '%there is nothing to roll back%',
    'the rollback''s missing-function refusal must say there is nothing to roll back, got: ' || v_msg;

  -- 14. What is NOT tested, and why, rather than left as a silent gap: both encoding refusals need
  --     a database whose encoding is not UTF8. CREATE DATABASE cannot run inside a transaction block,
  --     and every test file here is one transaction, so that branch cannot be constructed from this
  --     harness. It is the one refusal in the two files that this suite does not fire.
END
$t$;

ROLLBACK;
