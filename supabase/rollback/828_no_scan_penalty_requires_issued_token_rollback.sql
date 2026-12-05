-- Rollback for 828: the no-scan penalty stops requiring an issued trip token,
-- and captain_confirm_delivery_code goes back to its own hand-rolled
-- penalty_applied flag.
--
-- WARNING: after this rollback a batch created without a trip token charges the
-- captain 10 EGP per order for a scan that could not exist, and the flag says
-- penalty_applied true on batches that were never charged. Nothing in the apps
-- creates batches or tokens today, so this only bites server-created batches —
-- which is exactly the case 828 exists to prevent.
--
-- Run as the migration owner (postgres). No top-level BEGIN/COMMIT. Safe to run
-- after 749 is rolled back (the functions are simply gone: nothing to undo).

DO $rollback828$
DECLARE
  v_def text; v_new text;
  v_a1 constant text := $q$  -- 828: a penalty needs a token that EXISTED (owner ruling 2026-12-05).
  -- No token ever issued for the batch means no scan was possible: nothing is
  -- due, whoever closes the order and however the batch was created. A token
  -- issued and left unused is a captain who skipped a step that existed.
  RETURN EXISTS (SELECT 1 FROM public.merchant_trip_tokens
                  WHERE batch_id = o.batch_id)
     AND NOT EXISTS (SELECT 1 FROM public.merchant_trip_tokens
                      WHERE batch_id = o.batch_id AND used_at IS NOT NULL);$q$;
  v_r1 constant text := $q$  RETURN NOT EXISTS (SELECT 1 FROM public.merchant_trip_tokens
                      WHERE batch_id = o.batch_id AND used_at IS NOT NULL);$q$;
  v_a2 constant text := $q$  -- 828: one predicate for the charge AND the flag, evaluated BEFORE the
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
  v_r2 constant text := $q$  -- Penalty: no trip-start scan for this batch.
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
  v_a3 constant text := $q$DECLARE o public.orders%ROWTYPE; v_d uuid; v_penalty_due boolean; v_m_user uuid; v_d_user uuid;$q$;
  v_r3 constant text := $q$DECLARE o public.orders%ROWTYPE; v_d uuid; v_scanned boolean; v_m_user uuid; v_d_user uuid;$q$;
BEGIN
  IF to_regprocedure('public._749_no_scan_penalty_admin_due(uuid)') IS NULL
     OR to_regprocedure('public.captain_confirm_delivery_code(uuid,text)') IS NULL THEN
    RAISE NOTICE '828 rollback: the 749 functions are not installed (749 rolled back?), nothing to undo';
    RETURN;
  END IF;

  v_def := pg_get_functiondef('public._749_no_scan_penalty_admin_due(uuid)'::regprocedure);
  IF position('828: a penalty needs a token that EXISTED' in v_def) = 0 THEN
    RAISE NOTICE '828 rollback: the rule condition is not present, nothing to undo there';
  ELSE
    IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1 THEN
      RAISE EXCEPTION '828 rollback: the rule condition was not found exactly once — body drifted, do not guess';
    END IF;
    EXECUTE replace(v_def, v_a1, v_r1);
    IF position('828: a penalty needs a token that EXISTED' in pg_get_functiondef('public._749_no_scan_penalty_admin_due(uuid)'::regprocedure)) > 0 THEN
      RAISE EXCEPTION '828 rollback: the rule condition is still there';
    END IF;
  END IF;

  v_def := pg_get_functiondef('public.captain_confirm_delivery_code(uuid,text)'::regprocedure);
  IF position('828: one predicate for the charge AND the flag' in v_def) = 0 THEN
    RAISE NOTICE '828 rollback: the flag change is not present, nothing to undo there';
  ELSE
    IF (length(v_def) - length(replace(v_def, v_a3, ''))) / length(v_a3) <> 1 THEN
      RAISE EXCEPTION '828 rollback: the DECLARE line was not found exactly once — body drifted, do not guess';
    END IF;
    IF (length(v_def) - length(replace(v_def, v_a2, ''))) / length(v_a2) <> 1 THEN
      RAISE EXCEPTION '828 rollback: the flag block was not found exactly once — body drifted, do not guess';
    END IF;
    v_new := replace(replace(v_def, v_a3, v_r3), v_a2, v_r2);
    EXECUTE v_new;
    IF position('828: one predicate for the charge AND the flag' in pg_get_functiondef('public.captain_confirm_delivery_code(uuid,text)'::regprocedure)) > 0 THEN
      RAISE EXCEPTION '828 rollback: the flag change is still there';
    END IF;
  END IF;

  RAISE NOTICE '828 rollback: the no-scan penalty and its flag are back to 749''s behaviour';
END $rollback828$;
