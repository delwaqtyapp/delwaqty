-- 1320: the three wallet funnels refuse a value that is not a finite number.
--
-- A BALANCE IS NOT A PLACE TO DISCOVER THAT AN AMOUNT WAS NEVER A NUMBER.
--
-- THE HOLE, and it is arithmetic rather than opinion. `numeric` has two values that are neither
-- null nor <= 0, and every one of these guards compared against zero:
--     'NaN' <= 0        is FALSE   (NaN sorts ABOVE every other value, so NaN > 0 is TRUE)
--     'Infinity' <= 0   is FALSE
--     '-Infinity' <= 0  is TRUE    (already caught)
-- So a NaN passes `p_amount <= 0` and a NaN passes `p_amount = 0`, and both funnels below add it to
-- a balance. A NaN balance is not a wrong balance: it is a balance that every later comparison
-- answers FALSE for, so the account stops being readable rather than the request being refused.
--
-- THE FAMILY, AND THE COUNT, UNDER A RULE ANYONE CAN RE-RUN. Rule: take the live body of every
-- public function in the tree (latest definition per name, in numeric order), keep the ones with at
-- least one numeric parameter, then split on whether the body mentions NaN or Infinity at all.
-- Measured at origin/master 08947268d:
--     1122 live public functions
--      112 take a numeric parameter
--        5 mention NaN or Infinity: create_topup_request, request_courier_delivery,
--          set_insurance_adjust_ceiling, insurance_adjust_preview, owner_adjust_insurance_balance
--       73 compare an amount against zero and never mention NaN or Infinity
--       12 of those 73 write a money table, and those 12 are this family:
--          _wallet_credit, _dwallet_post, _mwallet_post, _merchant_cash_credit,
--          _749_settle_obligation, _driver_insurance_consume, _driver_insurance_reserve,
--          _driver_insurance_reserve_capped, admin_direct_topup, wallet_adjust, wallet_pay,
--          wallet_topup
-- This file fixes the three every wallet movement passes through and does not claim the other nine.
-- A PR titled as a NaN fix that changes three amount-taking RPCs and none of these leaves the
-- funnels exactly as they were while reading as if the family were closed.
--
-- TWO PREDICATES, AND WHY THEY ARE NOT THE SAME PREDICATE.
--   _wallet_credit takes money in, so the amount must be positive and finite:
--     NOT (x > 0 AND x < 'Infinity'::numeric)
--   _dwallet_post and _mwallet_post post a signed amount to a commission ledger, where a negative
--   amount is a debit and legitimate and zero is the no-op the existing line already answers:
--     NOT (abs(x) < 'Infinity'::numeric)
--   abs() is what lets the second form leave the sign alone. abs('NaN') is NaN, and
--   `NaN < 'Infinity'` is FALSE, so NaN and both infinities are refused and every finite value of
--   either sign passes. The two forms differ because the domains differ, not because one is looser:
--   a `> 0` test on a post would refuse every debit, and an abs test on a credit would let a
--   negative credit through.
--
-- WHY THE POSTS RAISE INSTEAD OF RETURNING NULL. The existing line answers NULL for null and zero,
-- which is right: there is nothing to post. A NaN is different. It is not a small amount or an
-- absent amount, it is a caller that computed something that is not a number, and a silent no-op
-- would let that caller believe the money moved. The exception rolls the caller's transaction back.
--
-- THE PRE-IMAGES, AND WHY _wallet_credit's IS NOT 601's. The live body of _wallet_credit is 1166's,
-- not 601's: 1166 drops the five-argument function and recreates it with the reference requirement,
-- and 840 only alters its search_path. The guard is the same line in both, so the defect is the
-- same, but a pin taken from 601 would pin a body that is not installed.
--   _wallet_credit   1166_wallet_credit_requires_reference.sql  len 4605  md5 6cce525b351e3293d9bee2b1bc455cdb
--   _dwallet_post    749_settlement_fix.sql                     len 1765  md5 f6d1e769473380b526e73b819e85d2a5
--   _mwallet_post    533 + 749 P-MWALLET2 patch (749:3996-4024)  len 1791  md5 10b0362e3b21f2fbb7da423532599b4f
--
-- HOW THESE PINS WERE TAKEN, AND THE RULE THAT COST ME A PUSH. A pin is only a pin if it is the
-- body the chain installs. 533 creates _mwallet_post and 749's P-MWALLET2 block patches that body
-- through pg_get_functiondef and replace, so the installed body is not the file that created it;
-- a pin taken from 533 is a pin to a body that does not exist, and the chain proves it by refusing
-- at this file. Before pinning a body, prove which migration LAST writes it: the creator is not
-- the last writer, and a later patch is invisible in the creator's text. The same rule is why
-- _wallet_credit's pin is 1166's body and not 601's.
--
-- ONE DEFECT PER FILE. This is the input-validation hole. The missing reconciliation steps for
-- carried shortfalls are 1321 and 1322, and a rollback of this file must not restore those.
--
-- WHAT HAS AND HAS NOT HAPPENED TO THIS FILE. Two claims, and both are true at
-- once. It HAS been run: the job named "pgTAP RLS negative tests" applies the
-- migration chain to a real database and then runs every .sql file under
-- supabase/tests because it exists, and 1320_money_funnels_reject_nan_test.sql is
-- one of them, green at the head this file ships on. It has NOT been applied to
-- production, and nothing in this file has touched a database outside a CI run.
-- The line that used to stand here said "UNEXECUTED. Nothing in this file has been
-- run", which was true when it was written and stopped being true at the first
-- green run: a sentence about the state of the work is only true at the moment it
-- is written, and every head after that is a chance for it to be false.

DO $pre_wc$
DECLARE v_src text; v_md5 text; v_fdef text; v_len integer;
BEGIN
  SELECT p.prosrc, length(p.prosrc) INTO v_src, v_len FROM pg_proc p
   WHERE p.oid = 'public._wallet_credit(uuid,numeric,text,text,uuid)'::regprocedure;
  IF v_src IS NULL THEN RAISE EXCEPTION '1320: public._wallet_credit(uuid,numeric,text,text,uuid) does not exist'; END IF;
  v_md5 := md5(v_src);
  v_fdef := md5(pg_get_functiondef('public._wallet_credit(uuid,numeric,text,text,uuid)'::regprocedure));
  IF v_md5 <> '6cce525b351e3293d9bee2b1bc455cdb' AND v_fdef <> '6cce525b351e3293d9bee2b1bc455cdb' THEN
    RAISE EXCEPTION '1320: public._wallet_credit(uuid,numeric,text,text,uuid) is not the body this file was written against (prosrc md5 %, functiondef md5 %, length %, expected 6cce525b351e3293d9bee2b1bc455cdb and 4605). Nothing has been changed by this attempt.',
      v_md5, v_fdef, v_len;
  END IF;
END
$pre_wc$;
DO $p_wc$
DECLARE v_def text; v_n integer;
  v_a constant text := $q$  if p_amount is null or p_amount <= 0 then return jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT'); end if;$q$;
  v_b constant text := $q$  -- 1320: a credit is money coming in, so the amount must be a positive finite number. The old
  -- test was `p_amount <= 0`, and 'NaN' <= 0 is FALSE in Postgres because NaN sorts above every
  -- value, so a NaN credit passed the only guard there was and wrote a balance that no later
  -- comparison can reason about. NOT (x > 0 AND x < 'Infinity') is FALSE only for a finite value
  -- above zero.
  if p_amount is null or not (p_amount > 0 and p_amount < 'Infinity'::numeric) then
    return jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT');
  end if;$q$;
BEGIN
  v_def := pg_get_functiondef('public._wallet_credit(uuid,numeric,text,text,uuid)'::regprocedure);
  IF position('not (p_amount > 0 and p_amount < ' in v_def) > 0 THEN
    RAISE NOTICE '1320: public._wallet_credit(uuid,numeric,text,text,uuid) already refuses a value that is not a finite number';
    RETURN;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1320: the guard in public._wallet_credit(uuid,numeric,text,text,uuid) appears % times, expected 1', v_n;
  END IF;
  EXECUTE replace(v_def, v_a, v_b);
END
$p_wc$;
DO $pre_dw$
DECLARE v_src text; v_md5 text; v_fdef text; v_len integer;
BEGIN
  SELECT p.prosrc, length(p.prosrc) INTO v_src, v_len FROM pg_proc p
   WHERE p.oid = 'public._dwallet_post(uuid,text,numeric,uuid,text,uuid)'::regprocedure;
  IF v_src IS NULL THEN RAISE EXCEPTION '1320: public._dwallet_post(uuid,text,numeric,uuid,text,uuid) does not exist'; END IF;
  v_md5 := md5(v_src);
  v_fdef := md5(pg_get_functiondef('public._dwallet_post(uuid,text,numeric,uuid,text,uuid)'::regprocedure));
  IF v_md5 <> 'f6d1e769473380b526e73b819e85d2a5' AND v_fdef <> 'f6d1e769473380b526e73b819e85d2a5' THEN
    RAISE EXCEPTION '1320: public._dwallet_post(uuid,text,numeric,uuid,text,uuid) is not the body this file was written against (prosrc md5 %, functiondef md5 %, length %, expected f6d1e769473380b526e73b819e85d2a5 and 1765). Nothing has been changed by this attempt.',
      v_md5, v_fdef, v_len;
  END IF;
END
$pre_dw$;
DO $p_dw$
DECLARE v_def text; v_n integer;
  v_a constant text := $q$  IF p_amount IS NULL OR p_amount = 0 THEN RETURN NULL; END IF;$q$;
  v_b constant text := $q$  IF p_amount IS NULL OR p_amount = 0 THEN RETURN NULL; END IF;
  -- 1320: a post is signed, so this guard cannot be `> 0`: a negative amount is a debit and is
  -- legitimate here, and zero is the no-op the line above already answers. What is not legitimate
  -- is a value that is not a finite number at all, and abs() is the form that leaves the sign
  -- alone: abs('NaN') is NaN and `NaN < 'Infinity'` is FALSE, so NaN and both infinities are
  -- refused while every finite value of either sign passes. It refuses loudly instead of returning
  -- NULL the way zero does, because a caller that computed a NaN has a bug and a silent no-op
  -- would let it believe the money moved.
  IF NOT (abs(p_amount) < 'Infinity'::numeric) THEN
    RAISE EXCEPTION '1320: this post refuses an amount that is not a finite number';
  END IF;$q$;
BEGIN
  v_def := pg_get_functiondef('public._dwallet_post(uuid,text,numeric,uuid,text,uuid)'::regprocedure);
  IF position('abs(p_amount) < ' in v_def) > 0 THEN
    RAISE NOTICE '1320: public._dwallet_post(uuid,text,numeric,uuid,text,uuid) already refuses a value that is not a finite number';
    RETURN;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1320: the guard in public._dwallet_post(uuid,text,numeric,uuid,text,uuid) appears % times, expected 1', v_n;
  END IF;
  EXECUTE replace(v_def, v_a, v_b);
END
$p_dw$;
DO $pre_mw$
DECLARE v_src text; v_md5 text; v_fdef text; v_len integer;
BEGIN
  SELECT p.prosrc, length(p.prosrc) INTO v_src, v_len FROM pg_proc p
   WHERE p.oid = 'public._mwallet_post(uuid,text,numeric,uuid,text,uuid)'::regprocedure;
  IF v_src IS NULL THEN RAISE EXCEPTION '1320: public._mwallet_post(uuid,text,numeric,uuid,text,uuid) does not exist'; END IF;
  v_md5 := md5(v_src);
  v_fdef := md5(pg_get_functiondef('public._mwallet_post(uuid,text,numeric,uuid,text,uuid)'::regprocedure));
  IF v_md5 <> '10b0362e3b21f2fbb7da423532599b4f' AND v_fdef <> '10b0362e3b21f2fbb7da423532599b4f' THEN
    RAISE EXCEPTION '1320: public._mwallet_post(uuid,text,numeric,uuid,text,uuid) is not the body this file was written against (prosrc md5 %, functiondef md5 %, length %, expected 10b0362e3b21f2fbb7da423532599b4f and 1791). Nothing has been changed by this attempt.',
      v_md5, v_fdef, v_len;
  END IF;
END
$pre_mw$;
DO $p_mw$
DECLARE v_def text; v_n integer;
  v_a constant text := $q$  IF p_amount IS NULL OR p_amount = 0 THEN RETURN NULL; END IF;$q$;
  v_b constant text := $q$  IF p_amount IS NULL OR p_amount = 0 THEN RETURN NULL; END IF;
  -- 1320: a post is signed, so this guard cannot be `> 0`: a negative amount is a debit and is
  -- legitimate here, and zero is the no-op the line above already answers. What is not legitimate
  -- is a value that is not a finite number at all, and abs() is the form that leaves the sign
  -- alone: abs('NaN') is NaN and `NaN < 'Infinity'` is FALSE, so NaN and both infinities are
  -- refused while every finite value of either sign passes. It refuses loudly instead of returning
  -- NULL the way zero does, because a caller that computed a NaN has a bug and a silent no-op
  -- would let it believe the money moved.
  IF NOT (abs(p_amount) < 'Infinity'::numeric) THEN
    RAISE EXCEPTION '1320: this post refuses an amount that is not a finite number';
  END IF;$q$;
BEGIN
  v_def := pg_get_functiondef('public._mwallet_post(uuid,text,numeric,uuid,text,uuid)'::regprocedure);
  IF position('abs(p_amount) < ' in v_def) > 0 THEN
    RAISE NOTICE '1320: public._mwallet_post(uuid,text,numeric,uuid,text,uuid) already refuses a value that is not a finite number';
    RETURN;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1320: the guard in public._mwallet_post(uuid,text,numeric,uuid,text,uuid) appears % times, expected 1', v_n;
  END IF;
  EXECUTE replace(v_def, v_a, v_b);
END
$p_mw$;
DO $pc_nan$
DECLARE v_def text;
BEGIN
  v_def := pg_get_functiondef('public._wallet_credit(uuid,numeric,text,text,uuid)'::regprocedure);
  IF position('not (p_amount > 0 and p_amount < ''Infinity''::numeric)' in v_def) = 0 THEN
    RAISE EXCEPTION '1320 postcheck: _wallet_credit still cannot refuse NaN';
  END IF;
  -- Match the guard statement, not the substring: the replacement body quotes the old test in a
  -- comment, and a postcheck that matches its own explanatory text fails on nothing.
  IF position('if p_amount is null or p_amount <= 0 then return' in v_def) > 0 THEN
    RAISE EXCEPTION '1320 postcheck: _wallet_credit still carries its zero-only test';
  END IF;
  v_def := pg_get_functiondef('public._dwallet_post(uuid,text,numeric,uuid,text,uuid)'::regprocedure);
  IF position('abs(p_amount) < ''Infinity''::numeric' in v_def) = 0 THEN
    RAISE EXCEPTION '1320 postcheck: _dwallet_post still cannot refuse NaN';
  END IF;
  v_def := pg_get_functiondef('public._mwallet_post(uuid,text,numeric,uuid,text,uuid)'::regprocedure);
  IF position('abs(p_amount) < ''Infinity''::numeric' in v_def) = 0 THEN
    RAISE EXCEPTION '1320 postcheck: _mwallet_post still cannot refuse NaN';
  END IF;
END
$pc_nan$;
