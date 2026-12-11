-- Rollback for 1344: the five comparisons go back to the bare `<>` they had.
--
-- This is the reversal of a body rewrite, so it puts back exactly the text 1344 replaced. It is a
-- rollback for a reinstall, not for a defect: after it runs, an order with no captain assigned
-- passes the ownership guard again, because `NULL <> v_d` is NULL and the IF does not fire. Check
-- open orders and batches with a NULL driver_id before running it.
--
-- Five literal replace() calls, one per comparison, for the same reason the migration has five:
-- tool/sqlbody.py reads a rewrite from the replace() call whose arguments it can evaluate, so a
-- loop over two arrays puts this file outside the sweep. A rollback nobody can read is a rollback
-- nobody can check, and this one is the direction that puts a defect back.
--
-- Run as the migration owner (postgres). No top-level BEGIN/COMMIT.

DO $rollback$
DECLARE
  v_def text;
  v_new text;
BEGIN
  -- 1. driver_reserve_for_order - the driver comparison back to the bare comparison.
  v_def := pg_get_functiondef('public.driver_reserve_for_order(uuid)'::regprocedure);
  v_new := replace(v_def,
    $n1$  IF NOT FOUND OR o.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$n1$,
    $o1$  IF NOT FOUND OR o.driver_id <> v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$o1$);
  IF v_new IS NOT DISTINCT FROM v_def THEN
    IF position($o1$  IF NOT FOUND OR o.driver_id <> v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$o1$ in v_def) = 0 THEN
      RAISE EXCEPTION '1344 rollback: driver_reserve_for_order carries neither the corrected comparison nor the bare one - body drifted, read it before reversing';
    END IF;
    RAISE NOTICE '1344 rollback: driver_reserve_for_order already carries the bare comparison, left alone';
  ELSE
    IF (length(v_def) - length(replace(v_def, $n1$  IF NOT FOUND OR o.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$n1$, ''))) <> length($n1$  IF NOT FOUND OR o.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$n1$) THEN
      RAISE EXCEPTION '1344 rollback: the corrected comparison in driver_reserve_for_order does not appear exactly once - body drifted, read it before reversing';
    END IF;
    EXECUTE v_new;
    IF position($o1$  IF NOT FOUND OR o.driver_id <> v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$o1$ in pg_get_functiondef('public.driver_reserve_for_order(uuid)'::regprocedure)) = 0 THEN
      RAISE EXCEPTION '1344 rollback: driver_reserve_for_order did not take the bare comparison back';
    END IF;
  END IF;

  -- 2. driver_accept_batch - the driver comparison back to the bare comparison.
  v_def := pg_get_functiondef('public.driver_accept_batch(uuid)'::regprocedure);
  v_new := replace(v_def,
    $n2$  IF NOT FOUND OR b.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$n2$,
    $o2$  IF NOT FOUND OR b.driver_id <> v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$o2$);
  IF v_new IS NOT DISTINCT FROM v_def THEN
    IF position($o2$  IF NOT FOUND OR b.driver_id <> v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$o2$ in v_def) = 0 THEN
      RAISE EXCEPTION '1344 rollback: driver_accept_batch carries neither the corrected comparison nor the bare one - body drifted, read it before reversing';
    END IF;
    RAISE NOTICE '1344 rollback: driver_accept_batch already carries the bare comparison, left alone';
  ELSE
    IF (length(v_def) - length(replace(v_def, $n2$  IF NOT FOUND OR b.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$n2$, ''))) <> length($n2$  IF NOT FOUND OR b.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$n2$) THEN
      RAISE EXCEPTION '1344 rollback: the corrected comparison in driver_accept_batch does not appear exactly once - body drifted, read it before reversing';
    END IF;
    EXECUTE v_new;
    IF position($o2$  IF NOT FOUND OR b.driver_id <> v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$o2$ in pg_get_functiondef('public.driver_accept_batch(uuid)'::regprocedure)) = 0 THEN
      RAISE EXCEPTION '1344 rollback: driver_accept_batch did not take the bare comparison back';
    END IF;
  END IF;

  -- 3. captain_confirm_trip_start - the driver comparison back to the bare comparison.
  v_def := pg_get_functiondef('public.captain_confirm_trip_start(text,uuid[])'::regprocedure);
  v_new := replace(v_def,
    $n3$  IF NOT FOUND OR b.merchant_id <> tok.merchant_id OR b.driver_id IS DISTINCT FROM v_d THEN$n3$,
    $o3$  IF NOT FOUND OR b.merchant_id <> tok.merchant_id OR b.driver_id <> v_d THEN$o3$);
  IF v_new IS NOT DISTINCT FROM v_def THEN
    IF position($o3$  IF NOT FOUND OR b.merchant_id <> tok.merchant_id OR b.driver_id <> v_d THEN$o3$ in v_def) = 0 THEN
      RAISE EXCEPTION '1344 rollback: captain_confirm_trip_start carries neither the corrected comparison nor the bare one - body drifted, read it before reversing';
    END IF;
    RAISE NOTICE '1344 rollback: captain_confirm_trip_start already carries the bare comparison, left alone';
  ELSE
    IF (length(v_def) - length(replace(v_def, $n3$  IF NOT FOUND OR b.merchant_id <> tok.merchant_id OR b.driver_id IS DISTINCT FROM v_d THEN$n3$, ''))) <> length($n3$  IF NOT FOUND OR b.merchant_id <> tok.merchant_id OR b.driver_id IS DISTINCT FROM v_d THEN$n3$) THEN
      RAISE EXCEPTION '1344 rollback: the corrected comparison in captain_confirm_trip_start does not appear exactly once - body drifted, read it before reversing';
    END IF;
    EXECUTE v_new;
    IF position($o3$  IF NOT FOUND OR b.merchant_id <> tok.merchant_id OR b.driver_id <> v_d THEN$o3$ in pg_get_functiondef('public.captain_confirm_trip_start(text,uuid[])'::regprocedure)) = 0 THEN
      RAISE EXCEPTION '1344 rollback: captain_confirm_trip_start did not take the bare comparison back';
    END IF;
  END IF;

  -- 4. captain_confirm_delivery_code - the driver comparison back to the bare comparison.
  v_def := pg_get_functiondef('public.captain_confirm_delivery_code(uuid,text)'::regprocedure);
  v_new := replace(v_def,
    $n4$  IF NOT FOUND OR o.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$n4$,
    $o4$  IF NOT FOUND OR o.driver_id <> v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$o4$);
  IF v_new IS NOT DISTINCT FROM v_def THEN
    IF position($o4$  IF NOT FOUND OR o.driver_id <> v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$o4$ in v_def) = 0 THEN
      RAISE EXCEPTION '1344 rollback: captain_confirm_delivery_code carries neither the corrected comparison nor the bare one - body drifted, read it before reversing';
    END IF;
    RAISE NOTICE '1344 rollback: captain_confirm_delivery_code already carries the bare comparison, left alone';
  ELSE
    IF (length(v_def) - length(replace(v_def, $n4$  IF NOT FOUND OR o.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$n4$, ''))) <> length($n4$  IF NOT FOUND OR o.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$n4$) THEN
      RAISE EXCEPTION '1344 rollback: the corrected comparison in captain_confirm_delivery_code does not appear exactly once - body drifted, read it before reversing';
    END IF;
    EXECUTE v_new;
    IF position($o4$  IF NOT FOUND OR o.driver_id <> v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$o4$ in pg_get_functiondef('public.captain_confirm_delivery_code(uuid,text)'::regprocedure)) = 0 THEN
      RAISE EXCEPTION '1344 rollback: captain_confirm_delivery_code did not take the bare comparison back';
    END IF;
  END IF;

  -- 5. captain_confirm_delivery_code - the code comparison back to the bare comparison.
  v_def := pg_get_functiondef('public.captain_confirm_delivery_code(uuid,text)'::regprocedure);
  v_new := replace(v_def,
    $n5$  IF o.delivery_code IS DISTINCT FROM v_code THEN$n5$,
    $o5$  IF o.delivery_code <> v_code THEN$o5$);
  IF v_new IS NOT DISTINCT FROM v_def THEN
    IF position($o5$  IF o.delivery_code <> v_code THEN$o5$ in v_def) = 0 THEN
      RAISE EXCEPTION '1344 rollback: captain_confirm_delivery_code carries neither the corrected comparison nor the bare one - body drifted, read it before reversing';
    END IF;
    RAISE NOTICE '1344 rollback: captain_confirm_delivery_code already carries the bare comparison, left alone';
  ELSE
    IF (length(v_def) - length(replace(v_def, $n5$  IF o.delivery_code IS DISTINCT FROM v_code THEN$n5$, ''))) <> length($n5$  IF o.delivery_code IS DISTINCT FROM v_code THEN$n5$) THEN
      RAISE EXCEPTION '1344 rollback: the corrected comparison in captain_confirm_delivery_code does not appear exactly once - body drifted, read it before reversing';
    END IF;
    EXECUTE v_new;
    IF position($o5$  IF o.delivery_code <> v_code THEN$o5$ in pg_get_functiondef('public.captain_confirm_delivery_code(uuid,text)'::regprocedure)) = 0 THEN
      RAISE EXCEPTION '1344 rollback: captain_confirm_delivery_code did not take the bare comparison back';
    END IF;
  END IF;
END
$rollback$;

NOTIFY pgrst, 'reload schema';
