-- 1397: five comparisons that read as guards, against columns that can be NULL, and therefore
-- do not guard. Re-cut of 1344 (PR #1785) above the 1396 high-water; 1344's number is dead
-- (claimed twice, below the waterline) and its delta never landed.
--
-- THE DEFECT, measured 2026-12-15 on the live bodies (production at the 1396 high-water,
-- master 7919d110). `NULL <> 'x'` is NULL, not true, and an IF whose condition is NULL does
-- not fire. So a row whose column is NULL walks through the guard that was written to stop it:
--
--   driver_reserve_for_order(uuid)              o.driver_id <> v_d      orders.driver_id is nullable
--   driver_accept_batch(uuid)                   b.driver_id <> v_d      delivery_batches.driver_id is nullable
--   captain_confirm_trip_start(text,uuid[])     b.driver_id <> v_d      same column, same hole
--   captain_confirm_delivery_code(uuid,text)    o.driver_id <> v_d      same
--   captain_confirm_delivery_code(uuid,text)    o.delivery_code <> v_code   orders.delivery_code is nullable
--
-- The consequence on the first four is the one that matters: an order or batch with no captain
-- assigned has driver_id NULL, so the ownership check that should return NOT_FOUND (or
-- TOKEN_INVALID) returns nothing at all, and the call proceeds - a captain who was never
-- assigned the order can reserve it, accept its batch, start its trip, or confirm its code.
-- On the fifth, the live body today returns NO_CODE before the comparison (896's guard), so
-- the hole is shut by ordering; the comparison is converted anyway, because a guard that
-- only works while another guard stands in front of it is the shape 896 and 1286 already
-- proved fragile: 749:3482 had the NULL check, both later reinstalls dropped it.
--
-- THE SIXTH COMPARISON, named and deliberately left alone. driver_request_remittance_extension
-- compares ob.driver_id <> v_d against driver_obligations.driver_id, which the live catalogue
-- declares NOT NULL (measured 2026-12-15); v_d itself is guarded non-null at that function's
-- own head. It cannot produce this defect, and rewriting a money-path body for a comparison
-- that cannot bite is noise a reviewer would have to re-derive. The postcheck pins its body
-- unchanged (2073/a263f7574652dfe2c9539e6cb0cfc2c3) so this file proves it did not touch it.
--
-- PINNED BOTH ENDS, dual-sourced. Each splice is pinned on the stripped prosrc
-- (rtrim(prosrc, E'\n') length/md5) of the body it rewrites. The pre-images below were
-- measured on production and re-derived from the master chain files - reserve 749->1171->1175,
-- accept 749->907->1171->1175, trip_start 749 alone, delivery_code 1286's installed body
-- (1388's splice skips where its marker already stands) - and the two sources agree
-- byte-identically at 7919d110. A body that is neither the pre-image nor the post-image is
-- refused by name with the fingerprint it was found at; there is no splice onto a body this
-- file cannot name. After each splice the removal proof runs: the inverse replace on the
-- stored body must return the pre-image fingerprint exactly, so the splice changed the
-- comparison and nothing else.
--
--   driver_reserve_for_order(uuid)            2031/b4d5c30812e875b6ecf988f3c555bbb1 -> 2045/0f2bc0011fcfc0b8e85e4886f530c88e
--   driver_accept_batch(uuid)                 3058/54327cbda907130b624809460072f268 -> 3072/5a2fd01a9b0925c5f965e077d55d67a1
--   captain_confirm_trip_start(text,uuid[])   6009/b22e35266be0a768132c6cda2dab5af0 -> 6023/de1d96cc1e7746b1cdae1ea3d7b50980
--   captain_confirm_delivery_code(uuid,text)  7870/9575bab0bfc6051f12d7a20592433de1 -> 7898/84d31e1742d5bb4819df901e5d6e7c68
--
-- WHAT CHANGED FROM 1344, and why. The fix is 1344's own (IS DISTINCT FROM, five literal
-- replace() calls so tool/sqlbody.py can read the rewrites). Three things differ:
--   1. the splices are pinned as above; 1344 refused on anchor count alone, which cannot
--      tell a body that drifted elsewhere from the body it was written against.
--   2. DEPENDENCIES.txt declares 749 896 907 1171 1175 1286 1388 - the files that last
--      wrote these four bodies. 1344 deliberately declared none, fearing a refusal on a
--      target missing those rows; every one of the seven is recorded on production today
--      (measured 2026-12-15), so the declaration refuses only a target whose bodies are
--      not the ones pinned here, which is the refusal this file wants anyway.
--   3. the test proves behaviour instead of body text: supabase/tests/1397_null_comparison_guard_test.sql
--      seeds NULL-driver orders and batches and asserts the guards refuse them by name, and
--      its schema-wide scan resolves INTO-target aliases, which 1344's scan could not - the
--      four functions fixed here were invisible to that scan (their aliases are rowtype
--      targets), so its baseline could not witness their fix. This one's can.
--
-- WHY THE ASSERTION IS IN THE SUITE AS WELL AS HERE. A postcheck inside a migration proves the
-- state at its own application and nothing after it. The test reads the live bodies after the
-- whole chain, so a later file that reinstalls one of these bodies with `<>` reds the suite
-- rather than silently restoring the defect.
--
-- NO FILE IS EDITED. 749, 896, 907, 1171, 1175, 1286 and 1388 are applied and immutable.
--
-- IDEMPOTENT. A body already at its post-image is skipped by name; the postcheck asserts
-- the end state either way.
--
-- Rollback: supabase/rollback/1397_null_comparison_guard_rollback.sql restores the five bare
-- comparisons, pinned on the same fingerprints in reverse, and says plainly that it reopens
-- the hole.

-- ─── A0: the five functions exist ─────────────────────────────────────────
DO $a0_1397$
DECLARE
  v_sig text;
BEGIN
  FOREACH v_sig IN ARRAY ARRAY[
    'public.driver_reserve_for_order(uuid)',
    'public.driver_accept_batch(uuid)',
    'public.captain_confirm_trip_start(text,uuid[])',
    'public.captain_confirm_delivery_code(uuid,text)',
    'public.driver_request_remittance_extension(uuid)'] LOOP
    IF to_regprocedure(v_sig) IS NULL THEN
      RAISE EXCEPTION '1397 A0: % is missing. This file fixes the body of a function that is not here', v_sig;
    END IF;
  END LOOP;
END
$a0_1397$;

-- ─── 1. the five comparisons ──────────────────────────────────────────────
-- Five literal replace() calls, both arguments written out, for the reason 1344 gave:
-- tool/sqlbody.py reads a rewrite from the replace() call whose arguments it can evaluate,
-- and a loop over arrays puts the file outside the sweep that looks at what a migration
-- does to a body it did not write.
DO $apply$
DECLARE
  v_src text;
  v_def text;
  v_new text;
BEGIN
  -- 1. driver_reserve_for_order - orders.driver_id is nullable, so an order with no captain
  --    assigned walks through `o.driver_id <> v_d`, which is NULL and never true.
  SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.driver_reserve_for_order(uuid)'::regprocedure;
  IF length(v_src) = 2045 AND md5(v_src) = '0f2bc0011fcfc0b8e85e4886f530c88e' THEN
    RAISE NOTICE '1397: driver_reserve_for_order already carries the corrected comparison';
  ELSIF length(v_src) = 2031 AND md5(v_src) = 'b4d5c30812e875b6ecf988f3c555bbb1' THEN
    v_def := pg_get_functiondef('public.driver_reserve_for_order(uuid)'::regprocedure);
    IF (length(v_def) - length(replace(v_def, $o1$  IF NOT FOUND OR o.driver_id <> v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$o1$, ''))) <> length($o1$  IF NOT FOUND OR o.driver_id <> v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$o1$) THEN
      RAISE EXCEPTION '1397: the comparison in driver_reserve_for_order does not appear exactly once - body drifted, read it before patching';
    END IF;
    v_new := replace(v_def,
      $o1$  IF NOT FOUND OR o.driver_id <> v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$o1$,
      $n1$  IF NOT FOUND OR o.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$n1$);
    EXECUTE v_new;
    SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
     WHERE p.oid = 'public.driver_reserve_for_order(uuid)'::regprocedure;
    IF length(v_src) <> 2045 OR md5(v_src) <> '0f2bc0011fcfc0b8e85e4886f530c88e' THEN
      RAISE EXCEPTION '1397: driver_reserve_for_order did not take the corrected comparison (found % / %)', length(v_src), md5(v_src);
    END IF;
    IF md5(replace(v_src,
      $n1$  IF NOT FOUND OR o.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$n1$,
      $o1$  IF NOT FOUND OR o.driver_id <> v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$o1$)) <> 'b4d5c30812e875b6ecf988f3c555bbb1' THEN
      RAISE EXCEPTION '1397: the splice into driver_reserve_for_order changed more than the comparison - the inverse replace does not return the pre-image';
    END IF;
  ELSE
    RAISE EXCEPTION '1397: driver_reserve_for_order is neither the pinned pre-image (2031/b4d5c30812e875b6ecf988f3c555bbb1) nor the post-image; found % / %. Read the body before patching it', length(v_src), md5(v_src);
  END IF;

  -- 2. driver_accept_batch - the same comparison on delivery_batches.driver_id.
  SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.driver_accept_batch(uuid)'::regprocedure;
  IF length(v_src) = 3072 AND md5(v_src) = '5a2fd01a9b0925c5f965e077d55d67a1' THEN
    RAISE NOTICE '1397: driver_accept_batch already carries the corrected comparison';
  ELSIF length(v_src) = 3058 AND md5(v_src) = '54327cbda907130b624809460072f268' THEN
    v_def := pg_get_functiondef('public.driver_accept_batch(uuid)'::regprocedure);
    IF (length(v_def) - length(replace(v_def, $o2$  IF NOT FOUND OR b.driver_id <> v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$o2$, ''))) <> length($o2$  IF NOT FOUND OR b.driver_id <> v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$o2$) THEN
      RAISE EXCEPTION '1397: the comparison in driver_accept_batch does not appear exactly once - body drifted, read it before patching';
    END IF;
    v_new := replace(v_def,
      $o2$  IF NOT FOUND OR b.driver_id <> v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$o2$,
      $n2$  IF NOT FOUND OR b.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$n2$);
    EXECUTE v_new;
    SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
     WHERE p.oid = 'public.driver_accept_batch(uuid)'::regprocedure;
    IF length(v_src) <> 3072 OR md5(v_src) <> '5a2fd01a9b0925c5f965e077d55d67a1' THEN
      RAISE EXCEPTION '1397: driver_accept_batch did not take the corrected comparison (found % / %)', length(v_src), md5(v_src);
    END IF;
    IF md5(replace(v_src,
      $n2$  IF NOT FOUND OR b.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$n2$,
      $o2$  IF NOT FOUND OR b.driver_id <> v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$o2$)) <> '54327cbda907130b624809460072f268' THEN
      RAISE EXCEPTION '1397: the splice into driver_accept_batch changed more than the comparison - the inverse replace does not return the pre-image';
    END IF;
  ELSE
    RAISE EXCEPTION '1397: driver_accept_batch is neither the pinned pre-image (3058/54327cbda907130b624809460072f268) nor the post-image; found % / %. Read the body before patching it', length(v_src), md5(v_src);
  END IF;

  -- 3. captain_confirm_trip_start - the same column on the batch, inside a compound
  --    condition. b.merchant_id <> tok.merchant_id stays bare: both columns are NOT NULL
  --    in the live catalogue, so that comparison cannot evaluate to NULL.
  SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.captain_confirm_trip_start(text,uuid[])'::regprocedure;
  IF length(v_src) = 6023 AND md5(v_src) = 'de1d96cc1e7746b1cdae1ea3d7b50980' THEN
    RAISE NOTICE '1397: captain_confirm_trip_start already carries the corrected comparison';
  ELSIF length(v_src) = 6009 AND md5(v_src) = 'b22e35266be0a768132c6cda2dab5af0' THEN
    v_def := pg_get_functiondef('public.captain_confirm_trip_start(text,uuid[])'::regprocedure);
    IF (length(v_def) - length(replace(v_def, $o3$  IF NOT FOUND OR b.merchant_id <> tok.merchant_id OR b.driver_id <> v_d THEN$o3$, ''))) <> length($o3$  IF NOT FOUND OR b.merchant_id <> tok.merchant_id OR b.driver_id <> v_d THEN$o3$) THEN
      RAISE EXCEPTION '1397: the comparison in captain_confirm_trip_start does not appear exactly once - body drifted, read it before patching';
    END IF;
    v_new := replace(v_def,
      $o3$  IF NOT FOUND OR b.merchant_id <> tok.merchant_id OR b.driver_id <> v_d THEN$o3$,
      $n3$  IF NOT FOUND OR b.merchant_id <> tok.merchant_id OR b.driver_id IS DISTINCT FROM v_d THEN$n3$);
    EXECUTE v_new;
    SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
     WHERE p.oid = 'public.captain_confirm_trip_start(text,uuid[])'::regprocedure;
    IF length(v_src) <> 6023 OR md5(v_src) <> 'de1d96cc1e7746b1cdae1ea3d7b50980' THEN
      RAISE EXCEPTION '1397: captain_confirm_trip_start did not take the corrected comparison (found % / %)', length(v_src), md5(v_src);
    END IF;
    IF md5(replace(v_src,
      $n3$  IF NOT FOUND OR b.merchant_id <> tok.merchant_id OR b.driver_id IS DISTINCT FROM v_d THEN$n3$,
      $o3$  IF NOT FOUND OR b.merchant_id <> tok.merchant_id OR b.driver_id <> v_d THEN$o3$)) <> 'b22e35266be0a768132c6cda2dab5af0' THEN
      RAISE EXCEPTION '1397: the splice into captain_confirm_trip_start changed more than the comparison - the inverse replace does not return the pre-image';
    END IF;
  ELSE
    RAISE EXCEPTION '1397: captain_confirm_trip_start is neither the pinned pre-image (6009/b22e35266be0a768132c6cda2dab5af0) nor the post-image; found % / %. Read the body before patching it', length(v_src), md5(v_src);
  END IF;

  -- 4+5. captain_confirm_delivery_code - the order's driver_id (the same hole as 1), and
  --    orders.delivery_code, nullable: today 896's NO_CODE return stands in front of the
  --    comparison, and this conversion keeps the guard correct if that ordering ever moves.
  --    One pin covers both splices; they land together or not at all.
  SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.captain_confirm_delivery_code(uuid,text)'::regprocedure;
  IF length(v_src) = 7898 AND md5(v_src) = '84d31e1742d5bb4819df901e5d6e7c68' THEN
    RAISE NOTICE '1397: captain_confirm_delivery_code already carries the corrected comparisons';
  ELSIF length(v_src) = 7870 AND md5(v_src) = '9575bab0bfc6051f12d7a20592433de1' THEN
    v_def := pg_get_functiondef('public.captain_confirm_delivery_code(uuid,text)'::regprocedure);
    IF (length(v_def) - length(replace(v_def, $o4$  IF NOT FOUND OR o.driver_id <> v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$o4$, ''))) <> length($o4$  IF NOT FOUND OR o.driver_id <> v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$o4$) THEN
      RAISE EXCEPTION '1397: the driver comparison in captain_confirm_delivery_code does not appear exactly once - body drifted, read it before patching';
    END IF;
    IF (length(v_def) - length(replace(v_def, $o5$  IF o.delivery_code <> v_code THEN$o5$, ''))) <> length($o5$  IF o.delivery_code <> v_code THEN$o5$) THEN
      RAISE EXCEPTION '1397: the code comparison in captain_confirm_delivery_code does not appear exactly once - body drifted, read it before patching';
    END IF;
    v_new := replace(v_def,
      $o4$  IF NOT FOUND OR o.driver_id <> v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$o4$,
      $n4$  IF NOT FOUND OR o.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$n4$);
    v_new := replace(v_new,
      $o5$  IF o.delivery_code <> v_code THEN$o5$,
      $n5$  IF o.delivery_code IS DISTINCT FROM v_code THEN$n5$);
    EXECUTE v_new;
    SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
     WHERE p.oid = 'public.captain_confirm_delivery_code(uuid,text)'::regprocedure;
    IF length(v_src) <> 7898 OR md5(v_src) <> '84d31e1742d5bb4819df901e5d6e7c68' THEN
      RAISE EXCEPTION '1397: captain_confirm_delivery_code did not take the corrected comparisons (found % / %)', length(v_src), md5(v_src);
    END IF;
    IF md5(replace(replace(v_src,
      $n4$  IF NOT FOUND OR o.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$n4$,
      $o4$  IF NOT FOUND OR o.driver_id <> v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$o4$),
      $n5$  IF o.delivery_code IS DISTINCT FROM v_code THEN$n5$,
      $o5$  IF o.delivery_code <> v_code THEN$o5$)) <> '9575bab0bfc6051f12d7a20592433de1' THEN
      RAISE EXCEPTION '1397: the splices into captain_confirm_delivery_code changed more than the comparisons - the inverse replaces do not return the pre-image';
    END IF;
  ELSE
    RAISE EXCEPTION '1397: captain_confirm_delivery_code is neither the pinned pre-image (7870/9575bab0bfc6051f12d7a20592433de1) nor the post-image; found % / %. Read the body before patching it', length(v_src), md5(v_src);
  END IF;
END
$apply$;

-- ─── 2. postcheck: the state this file leaves ────────────────────────────
DO $post$
DECLARE
  v_src text;
  v_def text;
  v_sig text;
BEGIN
  -- the four post-images, exactly
  SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.driver_reserve_for_order(uuid)'::regprocedure;
  IF length(v_src) <> 2045 OR md5(v_src) <> '0f2bc0011fcfc0b8e85e4886f530c88e' THEN
    RAISE EXCEPTION '1397 post: driver_reserve_for_order is not at its post-image (found % / %)', length(v_src), md5(v_src);
  END IF;
  SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.driver_accept_batch(uuid)'::regprocedure;
  IF length(v_src) <> 3072 OR md5(v_src) <> '5a2fd01a9b0925c5f965e077d55d67a1' THEN
    RAISE EXCEPTION '1397 post: driver_accept_batch is not at its post-image (found % / %)', length(v_src), md5(v_src);
  END IF;
  SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.captain_confirm_trip_start(text,uuid[])'::regprocedure;
  IF length(v_src) <> 6023 OR md5(v_src) <> 'de1d96cc1e7746b1cdae1ea3d7b50980' THEN
    RAISE EXCEPTION '1397 post: captain_confirm_trip_start is not at its post-image (found % / %)', length(v_src), md5(v_src);
  END IF;
  SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.captain_confirm_delivery_code(uuid,text)'::regprocedure;
  IF length(v_src) <> 7898 OR md5(v_src) <> '84d31e1742d5bb4819df901e5d6e7c68' THEN
    RAISE EXCEPTION '1397 post: captain_confirm_delivery_code is not at its post-image (found % / %)', length(v_src), md5(v_src);
  END IF;

  -- the sixth comparison's body is untouched
  SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.driver_request_remittance_extension(uuid)'::regprocedure;
  IF length(v_src) <> 2073 OR md5(v_src) <> 'a263f7574652dfe2c9539e6cb0cfc2c3' THEN
    RAISE EXCEPTION '1397 post: driver_request_remittance_extension moved (found % / %); this file does not rewrite it', length(v_src), md5(v_src);
  END IF;

  -- no bare comparison on the nullable columns survives in the four bodies, and the
  -- earlier guards in those bodies survive with it: this file replaces bodies, so a lost
  -- marker here would mean it replaced more than the comparisons
  FOREACH v_sig IN ARRAY ARRAY[
    'public.driver_reserve_for_order(uuid)',
    'public.driver_accept_batch(uuid)',
    'public.captain_confirm_trip_start(text,uuid[])',
    'public.captain_confirm_delivery_code(uuid,text)'] LOOP
    v_def := pg_get_functiondef(to_regprocedure(v_sig));
    IF v_def ~ 'driver_id[[:space:]]*<>' THEN
      RAISE EXCEPTION '1397 post: % still compares a nullable driver_id with <>', v_sig;
    END IF;
    IF v_def !~ 'driver_id[[:space:]]+IS DISTINCT FROM' THEN
      RAISE EXCEPTION '1397 post: % does not carry IS DISTINCT FROM on driver_id', v_sig;
    END IF;
    IF position('NOT_A_DRIVER' in v_def) = 0 THEN
      RAISE EXCEPTION '1397 post: % lost its NOT_A_DRIVER guard', v_sig;
    END IF;
  END LOOP;
  v_def := pg_get_functiondef('public.captain_confirm_delivery_code(uuid,text)'::regprocedure);
  IF v_def ~ 'delivery_code[[:space:]]*<>' THEN
    RAISE EXCEPTION '1397 post: captain_confirm_delivery_code still compares a nullable delivery_code with <>';
  END IF;
  IF v_def !~ 'delivery_code[[:space:]]+IS DISTINCT FROM' THEN
    RAISE EXCEPTION '1397 post: captain_confirm_delivery_code does not carry IS DISTINCT FROM on delivery_code';
  END IF;
END
$post$;

NOTIFY pgrst, 'reload schema';
