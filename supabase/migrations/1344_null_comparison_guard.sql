-- 1344: five comparisons that read as guards, against columns that can be NULL, and therefore
-- do not guard.
--
-- THE DEFECT, measured at da42f978 across the live bodies. `NULL <> 'x'` is NULL, not true, and an
-- IF whose condition is NULL does not fire. So a row whose column is NULL walks through the guard
-- that was written to stop it:
--
--   driver_reserve_for_order(uuid)              o.driver_id <> v_d      orders.driver_id is nullable
--   driver_accept_batch(uuid)                   b.driver_id <> v_d      delivery_batches.driver_id is nullable
--   captain_confirm_trip_start(text,uuid[])     b.driver_id <> v_d      same column, same hole
--   captain_confirm_delivery_code(uuid,text)    o.driver_id <> v_d      same
--   captain_confirm_delivery_code(uuid,text)    o.delivery_code <> v_code   orders.delivery_code is nullable
--
-- The consequence on the first four is the one that matters: an order or batch with no captain
-- assigned has driver_id NULL, so the ownership check that should return NOT_FOUND returns nothing
-- at all, and the call proceeds. On the fifth, an order with no code set accepts any code.
--
-- THE SIXTH COMPARISON, named and deliberately left alone. driver_request_remittance_extension
-- compares ob.driver_id <> v_d against driver_obligations.driver_id, which 000_baseline.sql:89
-- declares NOT NULL and which no file in the tree alters; v_d itself is guarded non-null at that
-- function's own :9. It cannot produce this defect, and rewriting a money-path body for a
-- comparison that cannot bite is noise a reviewer would have to re-derive.
--
-- WHERE THE GUARD WENT. captain_confirm_delivery_code has three bodies in this tree. 749:3482 has
-- `IF o.delivery_code IS NULL OR o.delivery_code <> btrim(COALESCE(p_code, ''))` - the NULL check
-- is there. 896:41 and 1286:206 both have the bare `IF o.delivery_code <> v_code THEN`. So the
-- later reinstall dropped a guard an earlier file had, and that is why a postcheck written into
-- 749 cannot see it: 749's own postcheck passed, and then 896 replaced the body.
--
-- WHY THE ASSERTION IS IN THE SUITE AS WELL AS HERE. A postcheck inside a migration proves the
-- state at its own application and nothing after it. supabase/tests/1344_null_comparison_guard_test.sql
-- reads pg_get_functiondef after the whole chain, so a later file that reinstalls one of these
-- bodies with `<>` reds the suite rather than silently restoring the defect.
--
-- NO FILE IS EDITED. 749 and 1286 are applied and immutable; #844 carries the same family mixed
-- with lock-order work and fixes only the dead copy at 749:3481, so it is left as it is.
--
-- IDEMPOTENT. Each patch is skipped when the corrected text is already present and the old text is
-- absent, and the whole block asserts its end state.
--
-- NO DEPENDENCY DECLARATION, deliberately. The bodies this patches were last written by 749 and,
-- where they ran, by 896 and 1286. Naming 896 or 1286 in DEPENDENCIES.txt would refuse this file on
-- any target that is missing those rows - which is the exact hole the registry audit reports - and
-- the file is correct without them: it patches whichever of the known shapes it finds, and refuses
-- on a shape it does not know. The ordering it needs is supplied by its number, which is the highest
-- in the tree.
--
-- Rollback: supabase/rollback/1344_null_comparison_guard_rollback.sql restores the five old
-- comparisons from the bodies it finds, and refuses if it finds neither shape.

-- ─── A0: the five functions exist, and the bodies are the shape this patches ─
DO $a0_1344$
DECLARE
  v_sig text;
  v_def text;
BEGIN
  FOREACH v_sig IN ARRAY ARRAY[
    'public.driver_reserve_for_order(uuid)',
    'public.driver_accept_batch(uuid)',
    'public.captain_confirm_trip_start(text,uuid[])',
    'public.captain_confirm_delivery_code(uuid,text)',
    'public.driver_request_remittance_extension(uuid)'] LOOP
    IF to_regprocedure(v_sig) IS NULL THEN
      RAISE EXCEPTION '1344 A0: % is missing. This file fixes the body of a function that is not here', v_sig;
    END IF;
  END LOOP;
  v_def := pg_get_functiondef('public.captain_confirm_delivery_code(uuid,text)'::regprocedure);
  IF position('o.delivery_code <> v_code' in v_def) = 0
     AND position('o.delivery_code IS DISTINCT FROM v_code' in v_def) = 0 THEN
    RAISE EXCEPTION '1344 A0: captain_confirm_delivery_code compares the delivery code in a shape this file does not know. Read the body before patching it';
  END IF;
END
$a0_1344$;

-- ─── 1. the five comparisons ──────────────────────────────────────────────
-- Each rewrite is one `v_new := replace(v_def, <literal>, <literal>)` call with both
-- arguments written out. That is deliberate: tool/sqlbody.py reads the chain by lexing the
-- file, and it reads a rewrite from the replace() call whose arguments it can evaluate. A
-- loop over two arrays (`replace(v_def, v_olds[i], v_news[i])`) is not readable that way -
-- the anchors live in the array, not in a literal - so the file was refused outright and
-- every body it installs was outside the sweep's view. Five literal calls cost five
-- paragraphs and put the file back inside the only check that looks at what a migration
-- does to a body it did not write.
DO $apply$
DECLARE
  v_def text;
  v_new text;
BEGIN
  -- 1. driver_reserve_for_order - orders.driver_id is nullable, so an order with no captain
  --    assigned walks through `o.driver_id <> v_d`, which is NULL and never true.
  v_def := pg_get_functiondef('public.driver_reserve_for_order(uuid)'::regprocedure);
  v_new := replace(v_def,
    $o1$  IF NOT FOUND OR o.driver_id <> v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$o1$,
    $n1$  IF NOT FOUND OR o.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$n1$);
  IF v_new IS NOT DISTINCT FROM v_def THEN
    IF position($n1$  IF NOT FOUND OR o.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$n1$ in v_def) = 0 THEN
      RAISE EXCEPTION '1344: driver_reserve_for_order carries neither the old comparison nor the corrected one - body drifted, read it before patching';
    END IF;
    RAISE NOTICE '1344: driver_reserve_for_order already carries the corrected comparison';
  ELSE
    IF (length(v_def) - length(replace(v_def, $o1$  IF NOT FOUND OR o.driver_id <> v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$o1$, ''))) <> length($o1$  IF NOT FOUND OR o.driver_id <> v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$o1$) THEN
      RAISE EXCEPTION '1344: the comparison in driver_reserve_for_order does not appear exactly once - body drifted, read it before patching';
    END IF;
    EXECUTE v_new;
    IF position($n1$  IF NOT FOUND OR o.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$n1$ in
         pg_get_functiondef('public.driver_reserve_for_order(uuid)'::regprocedure)) = 0 THEN
      RAISE EXCEPTION '1344: driver_reserve_for_order did not take the corrected comparison';
    END IF;
  END IF;

  -- 2. driver_accept_batch - the same comparison on delivery_batches.driver_id.
  v_def := pg_get_functiondef('public.driver_accept_batch(uuid)'::regprocedure);
  v_new := replace(v_def,
    $o2$  IF NOT FOUND OR b.driver_id <> v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$o2$,
    $n2$  IF NOT FOUND OR b.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$n2$);
  IF v_new IS NOT DISTINCT FROM v_def THEN
    IF position($n2$  IF NOT FOUND OR b.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$n2$ in v_def) = 0 THEN
      RAISE EXCEPTION '1344: driver_accept_batch carries neither the old comparison nor the corrected one - body drifted, read it before patching';
    END IF;
    RAISE NOTICE '1344: driver_accept_batch already carries the corrected comparison';
  ELSE
    IF (length(v_def) - length(replace(v_def, $o2$  IF NOT FOUND OR b.driver_id <> v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$o2$, ''))) <> length($o2$  IF NOT FOUND OR b.driver_id <> v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$o2$) THEN
      RAISE EXCEPTION '1344: the comparison in driver_accept_batch does not appear exactly once - body drifted, read it before patching';
    END IF;
    EXECUTE v_new;
    IF position($n2$  IF NOT FOUND OR b.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$n2$ in
         pg_get_functiondef('public.driver_accept_batch(uuid)'::regprocedure)) = 0 THEN
      RAISE EXCEPTION '1344: driver_accept_batch did not take the corrected comparison';
    END IF;
  END IF;

  -- 3. captain_confirm_trip_start - the same column on the batch, inside a compound condition.
  v_def := pg_get_functiondef('public.captain_confirm_trip_start(text,uuid[])'::regprocedure);
  v_new := replace(v_def,
    $o3$  IF NOT FOUND OR b.merchant_id <> tok.merchant_id OR b.driver_id <> v_d THEN$o3$,
    $n3$  IF NOT FOUND OR b.merchant_id <> tok.merchant_id OR b.driver_id IS DISTINCT FROM v_d THEN$n3$);
  IF v_new IS NOT DISTINCT FROM v_def THEN
    IF position($n3$  IF NOT FOUND OR b.merchant_id <> tok.merchant_id OR b.driver_id IS DISTINCT FROM v_d THEN$n3$ in v_def) = 0 THEN
      RAISE EXCEPTION '1344: captain_confirm_trip_start carries neither the old comparison nor the corrected one - body drifted, read it before patching';
    END IF;
    RAISE NOTICE '1344: captain_confirm_trip_start already carries the corrected comparison';
  ELSE
    IF (length(v_def) - length(replace(v_def, $o3$  IF NOT FOUND OR b.merchant_id <> tok.merchant_id OR b.driver_id <> v_d THEN$o3$, ''))) <> length($o3$  IF NOT FOUND OR b.merchant_id <> tok.merchant_id OR b.driver_id <> v_d THEN$o3$) THEN
      RAISE EXCEPTION '1344: the comparison in captain_confirm_trip_start does not appear exactly once - body drifted, read it before patching';
    END IF;
    EXECUTE v_new;
    IF position($n3$  IF NOT FOUND OR b.merchant_id <> tok.merchant_id OR b.driver_id IS DISTINCT FROM v_d THEN$n3$ in
         pg_get_functiondef('public.captain_confirm_trip_start(text,uuid[])'::regprocedure)) = 0 THEN
      RAISE EXCEPTION '1344: captain_confirm_trip_start did not take the corrected comparison';
    END IF;
  END IF;

  -- 4. captain_confirm_delivery_code - the order's driver_id, the same hole as 1.
  v_def := pg_get_functiondef('public.captain_confirm_delivery_code(uuid,text)'::regprocedure);
  v_new := replace(v_def,
    $o4$  IF NOT FOUND OR o.driver_id <> v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$o4$,
    $n4$  IF NOT FOUND OR o.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$n4$);
  IF v_new IS NOT DISTINCT FROM v_def THEN
    IF position($n4$  IF NOT FOUND OR o.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$n4$ in v_def) = 0 THEN
      RAISE EXCEPTION '1344: captain_confirm_delivery_code carries neither the old driver comparison nor the corrected one - body drifted, read it before patching';
    END IF;
    RAISE NOTICE '1344: captain_confirm_delivery_code already carries the corrected driver comparison';
  ELSE
    IF (length(v_def) - length(replace(v_def, $o4$  IF NOT FOUND OR o.driver_id <> v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$o4$, ''))) <> length($o4$  IF NOT FOUND OR o.driver_id <> v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$o4$) THEN
      RAISE EXCEPTION '1344: the driver comparison in captain_confirm_delivery_code does not appear exactly once - body drifted, read it before patching';
    END IF;
    EXECUTE v_new;
    IF position($n4$  IF NOT FOUND OR o.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$n4$ in
         pg_get_functiondef('public.captain_confirm_delivery_code(uuid,text)'::regprocedure)) = 0 THEN
      RAISE EXCEPTION '1344: captain_confirm_delivery_code did not take the corrected driver comparison';
    END IF;
  END IF;

  -- 5. captain_confirm_delivery_code again - orders.delivery_code is nullable, so an order
  --    with no code set accepted any code. 749:3482 had the NULL check; 896 and 1286
  --    reinstalled the body without it.
  v_def := pg_get_functiondef('public.captain_confirm_delivery_code(uuid,text)'::regprocedure);
  v_new := replace(v_def,
    $o5$  IF o.delivery_code <> v_code THEN$o5$,
    $n5$  IF o.delivery_code IS DISTINCT FROM v_code THEN$n5$);
  IF v_new IS NOT DISTINCT FROM v_def THEN
    IF position($n5$  IF o.delivery_code IS DISTINCT FROM v_code THEN$n5$ in v_def) = 0 THEN
      RAISE EXCEPTION '1344: captain_confirm_delivery_code carries neither the old code comparison nor the corrected one - body drifted, read it before patching';
    END IF;
    RAISE NOTICE '1344: captain_confirm_delivery_code already carries the corrected code comparison';
  ELSE
    IF (length(v_def) - length(replace(v_def, $o5$  IF o.delivery_code <> v_code THEN$o5$, ''))) <> length($o5$  IF o.delivery_code <> v_code THEN$o5$) THEN
      RAISE EXCEPTION '1344: the code comparison in captain_confirm_delivery_code does not appear exactly once - body drifted, read it before patching';
    END IF;
    EXECUTE v_new;
    IF position($n5$  IF o.delivery_code IS DISTINCT FROM v_code THEN$n5$ in
         pg_get_functiondef('public.captain_confirm_delivery_code(uuid,text)'::regprocedure)) = 0 THEN
      RAISE EXCEPTION '1344: captain_confirm_delivery_code did not take the corrected code comparison';
    END IF;
  END IF;
END
$apply$;

-- ─── 2. postcheck: the state this file leaves ────────────────────────────
DO $post$
DECLARE
  v_sig text;
  v_def text;
BEGIN
  FOREACH v_sig IN ARRAY ARRAY[
    'public.driver_reserve_for_order(uuid)',
    'public.driver_accept_batch(uuid)',
    'public.captain_confirm_trip_start(text,uuid[])',
    'public.captain_confirm_delivery_code(uuid,text)'] LOOP
    v_def := pg_get_functiondef(to_regprocedure(v_sig));
    IF v_def ~ 'driver_id[[:space:]]*<>' THEN
      RAISE EXCEPTION '1344 post: % still compares a nullable driver_id with <>', v_sig;
    END IF;
    IF v_def !~ 'driver_id[[:space:]]+IS DISTINCT FROM' THEN
      RAISE EXCEPTION '1344 post: % does not carry IS DISTINCT FROM on driver_id', v_sig;
    END IF;
  END LOOP;
  v_def := pg_get_functiondef('public.captain_confirm_delivery_code(uuid,text)'::regprocedure);
  IF v_def ~ 'delivery_code[[:space:]]*<>' THEN
    RAISE EXCEPTION '1344 post: captain_confirm_delivery_code still compares a nullable delivery_code with <>';
  END IF;
  IF v_def !~ 'delivery_code[[:space:]]+IS DISTINCT FROM' THEN
    RAISE EXCEPTION '1344 post: captain_confirm_delivery_code does not carry IS DISTINCT FROM on delivery_code';
  END IF;
  -- the earlier guards in these bodies must survive: this file replaces a body, so a lost marker
  -- here would mean it replaced more than the comparison
  IF position('NOT_A_DRIVER' in pg_get_functiondef('public.driver_reserve_for_order(uuid)'::regprocedure)) = 0
     OR position('NOT_A_DRIVER' in pg_get_functiondef('public.driver_accept_batch(uuid)'::regprocedure)) = 0
     OR position('NOT_A_DRIVER' in pg_get_functiondef('public.captain_confirm_trip_start(text,uuid[])'::regprocedure)) = 0
     OR position('NOT_A_DRIVER' in pg_get_functiondef('public.captain_confirm_delivery_code(uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1344 post: a patched body lost its NOT_A_DRIVER guard';
  END IF;
END
$post$;

NOTIFY pgrst, 'reload schema';
