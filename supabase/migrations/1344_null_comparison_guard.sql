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
DO $apply$
DECLARE
  v_sigs  text[] := ARRAY[
    'public.driver_reserve_for_order(uuid)',
    'public.driver_accept_batch(uuid)',
    'public.captain_confirm_trip_start(text,uuid[])',
    'public.captain_confirm_delivery_code(uuid,text)',
    'public.captain_confirm_delivery_code(uuid,text)'];
  v_olds  text[] := ARRAY[
    E'  IF NOT FOUND OR o.driver_id <> v_d THEN RETURN jsonb_build_object(''ok'', false, ''code'', ''NOT_FOUND''); END IF;',
    E'  IF NOT FOUND OR b.driver_id <> v_d THEN RETURN jsonb_build_object(''ok'', false, ''code'', ''NOT_FOUND''); END IF;',
    E'  IF NOT FOUND OR b.merchant_id <> tok.merchant_id OR b.driver_id <> v_d THEN',
    E'  IF NOT FOUND OR o.driver_id <> v_d THEN RETURN jsonb_build_object(''ok'', false, ''code'', ''NOT_FOUND''); END IF;',
    E'  IF o.delivery_code <> v_code THEN'];
  v_news  text[] := ARRAY[
    E'  IF NOT FOUND OR o.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object(''ok'', false, ''code'', ''NOT_FOUND''); END IF;',
    E'  IF NOT FOUND OR b.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object(''ok'', false, ''code'', ''NOT_FOUND''); END IF;',
    E'  IF NOT FOUND OR b.merchant_id <> tok.merchant_id OR b.driver_id IS DISTINCT FROM v_d THEN',
    E'  IF NOT FOUND OR o.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object(''ok'', false, ''code'', ''NOT_FOUND''); END IF;',
    E'  IF o.delivery_code IS DISTINCT FROM v_code THEN'];
  i int;
  v_def text;
  v_new text;
  v_hits int;
BEGIN
  FOR i IN 1 .. array_length(v_sigs, 1) LOOP
    v_def := pg_get_functiondef(to_regprocedure(v_sigs[i]));
    IF position(v_news[i] in v_def) > 0 AND position(v_olds[i] in v_def) = 0 THEN
      RAISE NOTICE '1344: % already carries the corrected comparison', v_sigs[i];
      CONTINUE;
    END IF;
    v_hits := (length(v_def) - length(replace(v_def, v_olds[i], ''))) / length(v_olds[i]);
    IF v_hits <> 1 THEN
      RAISE EXCEPTION '1344: the comparison in % appears % times (expected 1) - body drifted, read it before patching', v_sigs[i], v_hits;
    END IF;
    v_new := replace(v_def, v_olds[i], v_news[i]);
    IF v_new = v_def THEN
      RAISE EXCEPTION '1344: % body was not changed', v_sigs[i];
    END IF;
    EXECUTE v_new;
    v_def := pg_get_functiondef(to_regprocedure(v_sigs[i]));
    IF position(v_news[i] in v_def) = 0 THEN
      RAISE EXCEPTION '1344: % did not take the corrected comparison', v_sigs[i];
    END IF;
  END LOOP;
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
