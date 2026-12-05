-- 828: the no-scan penalty needs a trip token to have been ISSUED, and the
-- penalty_applied flag must agree with what was actually charged.
--
-- Owner ruling 2026-12-05: the penalty charges only when a trip token was
-- actually created for that batch. No token ever created means no scan was
-- possible, so nothing is charged, whoever closes the order and however the
-- batch was created. A token created and not used is a captain who skipped a
-- step that existed, and that is who the penalty is for.
--
-- Why this is a real hole and not a hypothetical: nothing in either app creates
-- a delivery_batch or a trip token. No Dart file references
-- merchant_create_delivery_batch, merchant_create_trip_token,
-- driver_accept_batch or captain_confirm_trip_start, and neither app has a
-- trip-token screen. Meanwhile _749_no_scan_penalty fires from every
-- delivery-closing route: captain_confirm_delivery_code (749 §4t) and both ride
-- completions, complete_delivery and complete_delivery_no_code, through
-- _749_no_scan_penalty_for_ride (749 §4t). So any batch created server-side —
-- a seed, an ops script, an admin tool, a future UI — charged the captain
-- 10 EGP per order for a scan no app could perform.
--
-- TWO changes, both anchored body replaces (pg_get_functiondef + exactly-one-hit
-- check + verify-after, the same shape as 749's P-TRIP and P-MWALLET blocks), so
-- both functions keep their signatures, SECURITY DEFINER and search_path and
-- nothing re-creates them from a stale body:
--
--   1. _749_no_scan_penalty_admin_due — the one function that decides whether a
--      penalty is due. _749_no_scan_penalty charges through it and all three
--      closing routes charge through that, so this single condition governs
--      every route: a token row exists for the batch AND none was used.
--
--   2. captain_confirm_delivery_code — its penalty_applied flag was a
--      hand-rolled copy of the old rule, so it reported true on a batch that
--      never had a token while nothing was charged. The flag and the charge now
--      come from the same predicate, evaluated before the charge. A charge
--      moves money and someone notices; a flag that says a penalty was applied
--      when nothing was taken is a lie sitting in the data, and the admin money
--      screen reads it.
--
-- Who pays does not change: the captain only. At 749 head the merchant is not
-- charged for the captain forgetting (owner decision 2026-12-05, 749:3028-3032
-- and 749:3106-3111), and admin closes are exempt by design (749:3200-3214).
-- 828 changes WHEN the captain charge happens and what the flag says, nothing
-- about who pays.
--
-- Requires 749 applied. Rollback: supabase/rollback/828_no_scan_penalty_requires_issued_token_rollback.sql.
-- Test: supabase/tests/828_no_scan_penalty_requires_issued_token_test.sql.

DO $p828$
DECLARE
  v_def text; v_new text;
  v_a1 constant text := $q$  RETURN NOT EXISTS (SELECT 1 FROM public.merchant_trip_tokens
                      WHERE batch_id = o.batch_id AND used_at IS NOT NULL);$q$;
  v_r1 constant text := $q$  -- 828: a penalty needs a token that EXISTED (owner ruling 2026-12-05).
  -- No token ever issued for the batch means no scan was possible: nothing is
  -- due, whoever closes the order and however the batch was created. A token
  -- issued and left unused is a captain who skipped a step that existed.
  RETURN EXISTS (SELECT 1 FROM public.merchant_trip_tokens
                  WHERE batch_id = o.batch_id)
     AND NOT EXISTS (SELECT 1 FROM public.merchant_trip_tokens
                      WHERE batch_id = o.batch_id AND used_at IS NOT NULL);$q$;
  v_a2 constant text := $q$  -- Penalty: no trip-start scan for this batch.
  v_scanned := false;
  IF o.batch_id IS NOT NULL THEN
    v_scanned := EXISTS (SELECT 1 FROM public.merchant_trip_tokens
                          WHERE batch_id = o.batch_id AND used_at IS NOT NULL);
  END IF;
  -- The charge itself lives in _749_no_scan_penalty, shared with the two ride
  -- completion routes: confirming the code is not the only way a delivery
  -- closes, and the photo route never reaches this function. penalty_applied
  -- keeps its meaning — a penalty is due for this order — whether or not this
  -- call was the one that charged it.
  IF o.batch_id IS NOT NULL AND NOT v_scanned THEN
    PERFORM public._749_no_scan_penalty(p_order_id);
  END IF;
  RETURN jsonb_build_object('ok', true, 'penalty_applied', (o.batch_id IS NOT NULL AND NOT v_scanned));$q$;
  v_r2 constant text := $q$  -- 828: one predicate for the charge AND the flag, evaluated BEFORE the
  -- charge (after it, the new ledger row makes the predicate false). The
  -- hand-rolled copy that used to live here ignored whether a token was ever
  -- issued, so a batch that could not be scanned reported penalty_applied true
  -- with nothing charged: a lie in the data, and the admin money screen reads
  -- this field, so it would show a captain penalised for a scan the apps
  -- cannot perform with no money moved to explain it.
  v_penalty_due := public._749_no_scan_penalty_admin_due(p_order_id);
  IF v_penalty_due THEN
    PERFORM public._749_no_scan_penalty(p_order_id);
  END IF;
  RETURN jsonb_build_object('ok', true, 'penalty_applied', v_penalty_due);$q$;
  v_a3 constant text := $q$DECLARE o public.orders%ROWTYPE; v_d uuid; v_scanned boolean; v_m_user uuid; v_d_user uuid;$q$;
  v_r3 constant text := $q$DECLARE o public.orders%ROWTYPE; v_d uuid; v_penalty_due boolean; v_m_user uuid; v_d_user uuid;$q$;
BEGIN
  IF to_regprocedure('public._749_no_scan_penalty_admin_due(uuid)') IS NULL
     OR to_regprocedure('public.captain_confirm_delivery_code(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '828: 749 functions are missing — apply 749 first';
  END IF;

  -- ── 1. the rule ────────────────────────────────────────────────────────────
  v_def := pg_get_functiondef('public._749_no_scan_penalty_admin_due(uuid)'::regprocedure);
  IF position('828: a penalty needs a token that EXISTED' in v_def) = 0 THEN
    -- prove we are looking at 749's rule, not something that merely has the line
    IF position('a used trip-start token, nothing due' in v_def) = 0 THEN
      RAISE EXCEPTION '828: the installed body is not 749''s _749_no_scan_penalty_admin_due (749 marker missing)';
    END IF;
    IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1 THEN
      RAISE EXCEPTION '828: anchor A1 (the final RETURN of the rule) not found exactly once — body drifted, do not guess';
    END IF;
    EXECUTE replace(v_def, v_a1, v_r1);
    IF position('828: a penalty needs a token that EXISTED' in pg_get_functiondef('public._749_no_scan_penalty_admin_due(uuid)'::regprocedure)) = 0 THEN
      RAISE EXCEPTION '828: the rule patch did not land';
    END IF;
  ELSE
    RAISE NOTICE '828: _749_no_scan_penalty_admin_due already requires an issued token';
  END IF;

  -- ── 2. the flag ────────────────────────────────────────────────────────────
  v_def := pg_get_functiondef('public.captain_confirm_delivery_code(uuid,text)'::regprocedure);
  IF position('828: one predicate for the charge AND the flag' in v_def) = 0 THEN
    IF position('penalty_applied' in v_def) = 0 THEN
      RAISE EXCEPTION '828: the installed captain_confirm_delivery_code has no penalty_applied (body drifted)';
    END IF;
    IF (length(v_def) - length(replace(v_def, v_a3, ''))) / length(v_a3) <> 1 THEN
      RAISE EXCEPTION '828: anchor A3 (the DECLARE line of captain_confirm_delivery_code) not found exactly once — body drifted, do not guess';
    END IF;
    IF (length(v_def) - length(replace(v_def, v_a2, ''))) / length(v_a2) <> 1 THEN
      RAISE EXCEPTION '828: anchor A2 (the penalty block of captain_confirm_delivery_code) not found exactly once — body drifted, do not guess';
    END IF;
    v_new := replace(replace(v_def, v_a3, v_r3), v_a2, v_r2);
    EXECUTE v_new;
    IF position('828: one predicate for the charge AND the flag' in pg_get_functiondef('public.captain_confirm_delivery_code(uuid,text)'::regprocedure)) = 0 THEN
      RAISE EXCEPTION '828: the flag patch did not land';
    END IF;
  ELSE
    RAISE NOTICE '828: captain_confirm_delivery_code already reports the real charge';
  END IF;

  RAISE NOTICE '828: the no-scan penalty requires an issued trip token, and the flag follows the charge';
END $p828$;
