-- 1418: the wallet lock takes the commission-account row it reads.
--
-- THE DEFECT, measured on production. _trg_wallet_lock_merchant_write (deployed md5
-- c85715d5872f9043841e9da022f01ae3, 2624 chars) is wired to five BEFORE triggers - merchants,
-- products, catalog_categories, merchant_payment_methods, merchant_payment_settings - and its name
-- promises a lock. It takes none: it reads public._merchant_lock_state(v_m) (whose own deployed body
-- contains neither FOR UPDATE nor FOR SHARE) and `SELECT balance < 0 FROM merchant_commission_accounts
-- WHERE merchant_id = v_m`, and then decides. A commission charge landing between that read and the
-- commit can take the merchant into debt or into 'locked' while the write it should have refused goes
-- through.
--
-- THIS FILE SHIPPED ONCE WITH ITS INSERTION BROKEN, and the reason earns a line. The lock text was
-- written with doubled backslashes, so its newlines arrived literally: three comment lines and the
-- statement collapsed into ONE comment line, which swallowed the state assignment under it. v_state
-- stayed NULL, the trigger refused nothing, and 533's menu edit while locked went straight through.
-- Every substring check at the foot of the file still passed, because the text was there - inside a
-- comment. Those checks now look for both statements as whole lines.
--
-- ITS TEST. supabase/tests/1418_wallet_lock_two_session_test.sql holds the account row in the mode a charge
-- takes and watches a price edit block, holds a mode that does not conflict and watches it pass, and holds
-- the charge mode again while a stock-only edit goes through. Written, not yet run - CI is its first reader.
--
-- WHY FOR SHARE. The charge moves merchant_commission_accounts.balance with a non-key UPDATE, which
-- takes FOR NO KEY UPDATE on that row. FOR SHARE conflicts with FOR NO KEY UPDATE, so a shared lock
-- held by the reader makes the two meet on the account row without blocking other readers - and it is
-- the narrowest lock that does the job, which matters because this trigger fires on five tables.
--
-- WHAT THIS FIX DOES NOT COVER, stated so nobody reads it as complete: if the merchant has no
-- merchant_commission_accounts row yet, FOR SHARE locks nothing, and a charge that CREATES the row
-- can still land in the window. That case needs the account row to exist before the read - a
-- different change, and this file does not make it.
--
--
-- THE TRAP THIS FILE ALMOST FELL INTO, kept because the next person will: the first version of this
-- patch re-emitted prosrc inside a CREATE OR REPLACE. prosrc is the body only - SECURITY DEFINER, SET
-- search_path and the volatility marker are attributes of the function, not text in its body - so that
-- version would have silently stripped them, and a lock fix that quietly changed a function's security
-- attributes would be a worse defect than the race it fixed. The patch below reads pg_get_functiondef
-- and rewrites the whole definition for that reason.

-- ROLLBACK: supabase/rollback/1418_wallet_lock_takes_the_account_row_rollback.sql restores the
-- deployed definition this file pinned.

DO $pin$
DECLARE v_md5 text; v_len integer;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public._trg_wallet_lock_merchant_write()'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'c85715d5872f9043841e9da022f01ae3' OR v_len IS DISTINCT FROM 2624 THEN
    RAISE EXCEPTION '1418 pins _trg_wallet_lock_merchant_write at md5 c85715d5872f9043841e9da022f01ae3 length 2624; the installed body is md5 % length %. Read the difference and re-pin before applying.', v_md5, v_len;
  END IF;
END
$pin$;

DO $patch$
DECLARE
  v_def text;
  v_new text;
  v_anchor constant text := 'v_state := public._merchant_lock_state(v_m)';
  v_lock constant text := E'  -- 1418: hold the row the state is read from, so a charge cannot land between the read and the\n  -- write. FOR SHARE conflicts with the charge''s FOR NO KEY UPDATE. Locks nothing if the account row\n  -- does not exist yet - see the header.\n  PERFORM 1 FROM public.merchant_commission_accounts WHERE merchant_id = v_m FOR SHARE;\n  ';
BEGIN
  SELECT pg_get_functiondef('public._trg_wallet_lock_merchant_write()'::regprocedure) INTO v_def;
  IF position(v_anchor in v_def) = 0 THEN
    RAISE EXCEPTION '1418: the state read anchor is not in the deployed definition - read it and re-pin';
  END IF;
  IF position('FOR SHARE' in v_def) > 0 OR position('FOR UPDATE' in v_def) > 0 THEN
    RAISE EXCEPTION '1418: the deployed definition already takes a lock - this file has been applied or the body moved; refusing to patch it twice';
  END IF;
  v_new := replace(v_def, v_anchor, v_lock || v_anchor);
  EXECUTE v_new;
END
$patch$;

DO $check$
DECLARE v_a text;
BEGIN
  SELECT pg_get_functiondef('public._trg_wallet_lock_merchant_write()'::regprocedure) INTO v_a;
  IF position('FROM public.merchant_commission_accounts WHERE merchant_id = v_m FOR SHARE' in v_a) = 0 THEN
    RAISE EXCEPTION '1418: the trigger did not take the account row';
  END IF;
  -- the five decisions it makes must survive the patch
  IF position('WALLET_LOCKED' in v_a) = 0 OR position('WALLET_DEBT' in v_a) = 0 THEN
    RAISE EXCEPTION '1418: the trigger lost one of its refusals';
  END IF;
  IF position('_merchant_lock_state(v_m)' in v_a) = 0 THEN
    RAISE EXCEPTION '1418: the trigger lost the state read';
  END IF;
  -- CHECKED BY LINE, NOT BY SUBSTRING. The insertion is three comment lines plus the statement. If its
  -- newlines ever arrive as literal backslash-n, the whole thing collapses into one comment line and
  -- swallows the assignment after it; every substring search above still passes, because the text is
  -- there - in a comment. That is exactly how this file shipped once: v_state stayed NULL, nothing was
  -- refused, and 533's menu edit went through. So the two statements are looked for as whole lines.
  IF NOT EXISTS (SELECT 1 FROM regexp_split_to_table(v_a, E'\n') AS t(line)
                  WHERE btrim(line) = 'PERFORM 1 FROM public.merchant_commission_accounts WHERE merchant_id = v_m FOR SHARE;') THEN
    RAISE EXCEPTION '1418: the account-row lock is not a statement of its own - it is commented out or inside a string';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM regexp_split_to_table(v_a, E'\n') AS t(line)
                  WHERE btrim(line) LIKE 'v_state := public._merchant_lock_state(v_m)%') THEN
    RAISE EXCEPTION '1418: the state assignment is not a statement of its own - the lock swallowed it';
  END IF;
  IF EXISTS (SELECT 1 FROM regexp_split_to_table(v_a, E'\n') AS t(line)
              WHERE btrim(line) LIKE '--%' AND position('PERFORM 1 FROM public.merchant_commission_accounts' in line) > 0) THEN
    RAISE EXCEPTION '1418: the account-row lock is sitting inside a comment line';
  END IF;
END
$check$;
