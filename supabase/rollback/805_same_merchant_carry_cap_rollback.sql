-- Rollback for 805: same-merchant carry cap back from 6 to 3.
--
-- 805 changed exactly two things, both by anchored replacement inside the
-- functions 706 had already patched:
--   * accept_ride_request: the cap block (>= 3 + 'driver_busy') became
--     (>= 6 + 'carry_limit_reached' + limit 6);
--   * _dispatch_delivery_internal: the same-merchant exclusion cap
--     (… < 3) became (… < 6).
--
-- This file reverses both, so the database returns to the 706 state: a
-- captain may carry three orders from one shop and no more, and the fourth
-- answers 'driver_busy'. It does NOT touch the 706 multi-order feature
-- itself (the v_ride_merchant declaration, the different-merchant exclusion
-- and the dispatch exclusion all stay as 706 wrote them).
--
-- Both directions are pinned: the 805 marker must appear exactly once, and
-- the restored body must then contain the 706 marker and no trace of
-- 'carry_limit_reached'. A rollback that reports clean while leaving the
-- six-cap in place is worse than no rollback, so every miss aborts.
--
-- Run as the migration owner (postgres). No top-level BEGIN/COMMIT
-- (tool/migration_txn_lint.sh).

DO $rollback805$
DECLARE
  v_def text;
  v_hits int;
  c_cap_if_805 constant text :=
    E'  IF v_ride_merchant IS NOT NULL AND (SELECT count(*) FROM rides WHERE driver_id = p_driver_id\n'
    '             AND status IN (''matched'',''arrived'',''inTrip'') AND merchant_id = v_ride_merchant) >= 6 THEN\n'
    '    RETURN jsonb_build_object(''success'', false, ''reason'', ''carry_limit_reached'', ''limit'', 6);\n'
    '  END IF;';
  c_cap_if_706 constant text :=
    E'  IF v_ride_merchant IS NOT NULL AND (SELECT count(*) FROM rides WHERE driver_id = p_driver_id\n'
    '             AND status IN (''matched'',''arrived'',''inTrip'') AND merchant_id = v_ride_merchant) >= 3 THEN\n'
    '    RETURN jsonb_build_object(''success'', false, ''reason'', ''driver_busy'');\n'
    '  END IF;';
  c_dispatch_805 constant text := 'same.merchant_id = v_ride.merchant_id) < 6)';
  c_dispatch_706 constant text := 'same.merchant_id = v_ride.merchant_id) < 3)';
BEGIN
  -- ── 1. accept_ride_request: back to the 706 cap block ────────────────────
  SELECT pg_get_functiondef(p.oid) INTO v_def
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = 'accept_ride_request';
  IF v_def IS NULL THEN
    RAISE EXCEPTION '805 rollback: accept_ride_request not found';
  END IF;

  v_hits := (length(v_def) - length(replace(v_def, c_cap_if_805, ''))) / length(c_cap_if_805);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '805 rollback: the 805 cap block appears % times in accept_ride_request (expected 1)', v_hits;
  END IF;
  v_def := replace(v_def, c_cap_if_805, c_cap_if_706);
  IF position('carry_limit_reached' in v_def) > 0 THEN
    RAISE EXCEPTION '805 rollback: carry_limit_reached survives in accept_ride_request';
  END IF;
  EXECUTE v_def;

  -- ── 2. _dispatch_delivery_internal: back to the 706 exclusion cap ────────
  SELECT pg_get_functiondef(p.oid) INTO v_def
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = '_dispatch_delivery_internal';
  IF v_def IS NULL THEN
    RAISE EXCEPTION '805 rollback: _dispatch_delivery_internal not found';
  END IF;

  v_hits := (length(v_def) - length(replace(v_def, c_dispatch_805, ''))) / length(c_dispatch_805);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '805 rollback: the 805 dispatch cap appears % times (expected 1)', v_hits;
  END IF;
  v_def := replace(v_def, c_dispatch_805, c_dispatch_706);
  EXECUTE v_def;

  RAISE NOTICE '805 rollback: same-merchant carry cap restored to 3';
END
$rollback805$;
