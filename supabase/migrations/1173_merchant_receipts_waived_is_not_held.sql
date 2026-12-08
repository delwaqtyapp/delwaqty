-- 1173_merchant_receipts_waived_is_not_held.sql
-- A waived obligation is not money the captain is holding.
--
-- THE DEFECT. merchant_receipts (1057) shows a "held" block - the block the screen puts
-- under its own heading, outside the total - described in the file as "money he collected
-- from a customer and has not handed the shop". That block selects
--     AND ob.status <> 'settled'
-- so it also selects rows an admin wrote off. admin_waive_obligation moves an obligation
-- from ('open','disputed') to 'waived' precisely so it is no longer collected; a waived row
-- in this block tells a merchant that a captain is still holding cash the merchant himself
-- cancelled. The row survives in the block for as long as the obligation exists, and it
-- carries an amount, so it is not a cosmetic row: it is a debt the shop has forgiven
-- presented as a debt outstanding.
--
-- WHAT IT CHANGES. One predicate, one line:
--     before: AND ob.status <> 'settled'
--     after:  AND ob.status NOT IN ('settled', 'waived')
-- The obligation statuses are open, settled, disputed, waived. This file removes exactly
-- one of them from the block: 'open' and 'disputed' still land there, because in both the
-- captain has the money and the question is only whether it reached the shop. 'settled'
-- stays out, as before. No other branch, total, window or field of the function changes.
--
-- HOW IT PROVES WHAT IT REPLACES. The whole body is pinned - md5(prosrc) and its length -
-- not a snippet, and the file refuses if either differs from the body 1057 installs. A
-- snippet check plus a whole-body rewrite proves the snippet was there and nothing about
-- the rest of the body it overwrites. After the write it asserts the new fingerprint, so a
-- replacement that changed anything beyond that one predicate fails here.
--
-- The definition is edited in place through pg_get_functiondef, so the signature, the
-- SECURITY DEFINER attribute, the search_path and the grants stay exactly as they are.
--
-- This is a new file on purpose: 1057 is already applied where it is applied, and editing
-- an applied migration changes nothing on any database that has run it.

DO $pin$
DECLARE
  v_oid oid := to_regprocedure('public.merchant_receipts(uuid,date,date)');
  v_src text;
  v_def text;
  v_new_def text;
  v_after text;
  v_old_line constant text := $q$AND ob.status <> 'settled'$q$;
  v_new_line constant text := $q$AND ob.status NOT IN ('settled', 'waived')$q$;
  v_pin_md5 constant text := 'a935de9f2e475f4c73ce98316459c96c';
  v_pin_len constant int := 10235;
  v_out_md5 constant text := '3c5600ecc12a38a7c9b6e5146070cf51';
  v_out_len constant int := 10251;
  v_n int;
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '1173: public.merchant_receipts(uuid,date,date) is missing. 1057 must be applied first. Nothing changed.';
  END IF;
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;

  IF position(v_new_line IN v_src) > 0 THEN
    RAISE NOTICE '1173: the held block already excludes waived obligations, skipped';
    RETURN;
  END IF;

  IF md5(v_src) <> v_pin_md5 OR length(v_src) <> v_pin_len THEN
    RAISE EXCEPTION '1173: the installed body of merchant_receipts is not the body this file was written against (installed md5 %, length %; pinned md5 %, length %). 1057 installs the pinned body, so either 1057 has not been applied or the body has moved since - re-read it and rewrite this file against what is actually installed. Nothing changed.',
      md5(v_src), length(v_src), v_pin_md5, v_pin_len;
  END IF;

  v_def := pg_get_functiondef(v_oid);
  v_n := (length(v_def) - length(replace(v_def, v_old_line, ''))) / length(v_old_line);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1173: the held predicate appears % times in the definition, expected exactly once. The pin passed, so this is a defect in this file rather than in the database. Nothing changed.', v_n;
  END IF;

  v_new_def := replace(v_def, v_old_line, v_new_line);
  EXECUTE v_new_def;

  SELECT p.prosrc INTO v_after FROM pg_proc p WHERE p.oid = v_oid;
  IF md5(v_after) <> v_out_md5 OR length(v_after) <> v_out_len THEN
    RAISE EXCEPTION '1173: the installed body after the rewrite is not the one this file produces (got md5 %, length %; expected md5 %, length %).',
      md5(v_after), length(v_after), v_out_md5, v_out_len;
  END IF;
  RAISE NOTICE '1173: the held block no longer counts a waived obligation as money the captain holds';
END
$pin$;
