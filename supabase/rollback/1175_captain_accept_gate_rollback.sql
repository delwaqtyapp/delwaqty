-- Rollback of 1175 (the captain accept gate).
--
-- 1175 inserted one block into each of four accept paths and added one read-only
-- predicate. This rollback removes exactly what 1175 wrote and nothing else:
--   1. accept_order (230)            — the declare line and the gate block
--   2. accept_ride_request (217)     — the declare line and the gate that replaced
--                                      its inline eligibility re-derivation
--   3. driver_accept_batch (749)     — the declare line and the gate block
--   4. driver_reserve_for_order (749) — the declare line and the gate block
--   5. drops public._driver_accept_state(uuid)
--
-- Each reversal replaces the text 1175 wrote with the text it replaced, and each
-- one checks the written text is present exactly once before touching the body,
-- so a body that a later migration has already changed raises instead of being
-- silently rewritten. A body that no longer carries the marker is skipped with a
-- notice: that is a body someone else already restored, not an error.
--
-- After the rollback the accept paths go back to what they were: accept_order
-- checks the caller, the order state and a pending offer and nothing about the
-- driver; accept_ride_request re-derives eligibility from drivers.status;
-- driver_accept_batch and driver_reserve_for_order check neither. The lock
-- triggers (aa_driver_lock_rides / aa_driver_lock_orders, 749) still stop an
-- assignment to a locked captain, which is why removing this gate does not
-- reopen the wallet hole — it only removes the reason the captain is given.

DO $r1175a$
DECLARE
  v_def text;
  v_sig constant text := 'public.accept_order(uuid,uuid)';
  v_r1 constant text := $r$DECLARE
  v_order orders%ROWTYPE;
  v_accept jsonb; /* 1175 */$r$;
  v_a1 constant text := $a$DECLARE
  v_order orders%ROWTYPE;$a$;
  v_r2 constant text := $r$  -- 1175: one gate for eligibility, lock and the remittance window. /* 1175 */
  v_accept := public._driver_accept_state(p_driver_id);
  IF (v_accept->>'ok') IS DISTINCT FROM 'true' THEN
    RETURN jsonb_build_object('ok', false, 'reason', v_accept->>'code', 'detail', v_accept);
  END IF;
  IF v_order.dispatch_status <> 'PENDING_DISPATCH' OR v_order.driver_id IS NOT NULL THEN$r$;
  v_a2 constant text := $a$  IF v_order.dispatch_status <> 'PENDING_DISPATCH' OR v_order.driver_id IS NOT NULL THEN$a$;
BEGIN
  v_def := pg_get_functiondef(v_sig::regprocedure);
  IF position('/* 1175 */' in v_def) = 0 THEN RAISE NOTICE '1175 rollback: accept_order carries no 1175 block'; RETURN; END IF;
  IF (length(v_def) - length(replace(v_def, v_r1, ''))) / length(v_r1) <> 1 THEN
    RAISE EXCEPTION '1175 rollback: accept_order declare block not found exactly once';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_r2, ''))) / length(v_r2) <> 1 THEN
    RAISE EXCEPTION '1175 rollback: accept_order gate block not found exactly once';
  END IF;
  v_def := replace(replace(v_def, v_r1, v_a1), v_r2, v_a2);
  EXECUTE v_def;
  IF position('_driver_accept_state' in pg_get_functiondef(v_sig::regprocedure)) > 0 THEN
    RAISE EXCEPTION '1175 rollback: accept_order still asks the gate';
  END IF;
END $r1175a$;

DO $r1175b$
DECLARE
  v_def text;
  v_sig constant text := 'public.accept_ride_request(uuid,uuid)';
  v_r1 constant text := $r$  drv drivers%ROWTYPE;
  v_accept jsonb; /* 1175 */$r$;
  v_a1 constant text := $a$  drv drivers%ROWTYPE;$a$;
  v_r2 constant text := $r$  -- 1175: eligibility, lock and the remittance window come from the one
  -- predicate instead of being re-derived here. /* 1175 */
  v_accept := public._driver_accept_state(p_driver_id);
  IF (v_accept->>'ok') IS DISTINCT FROM 'true' THEN
    RETURN jsonb_build_object('success', false,
      'reason', CASE WHEN v_accept->>'code' = 'DRIVER_INELIGIBLE' THEN 'driver_ineligible'
                     ELSE v_accept->>'code' END,
      'detail', v_accept);
  END IF;$r$;
  v_a2 constant text := $a$  IF drv.is_verified IS DISTINCT FROM true OR drv.is_active IS DISTINCT FROM true
     OR drv.status IS DISTINCT FROM 'online' THEN
    RETURN jsonb_build_object('success', false, 'reason', 'driver_ineligible');
  END IF;$a$;
BEGIN
  v_def := pg_get_functiondef(v_sig::regprocedure);
  IF position('/* 1175 */' in v_def) = 0 THEN RAISE NOTICE '1175 rollback: accept_ride_request carries no 1175 block'; RETURN; END IF;
  IF (length(v_def) - length(replace(v_def, v_r1, ''))) / length(v_r1) <> 1 THEN
    RAISE EXCEPTION '1175 rollback: accept_ride_request declare block not found exactly once';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_r2, ''))) / length(v_r2) <> 1 THEN
    RAISE EXCEPTION '1175 rollback: accept_ride_request gate block not found exactly once';
  END IF;
  v_def := replace(replace(v_def, v_r1, v_a1), v_r2, v_a2);
  EXECUTE v_def;
  IF position('_driver_accept_state' in pg_get_functiondef(v_sig::regprocedure)) > 0 THEN
    RAISE EXCEPTION '1175 rollback: accept_ride_request still asks the gate';
  END IF;
END $r1175b$;

DO $r1175c$
DECLARE
  v_def text;
  v_sig constant text := 'public.driver_accept_batch(uuid)';
  v_r1 constant text := $r$v_code text; v_tries integer; v_accept jsonb; /* 1175 */$r$;
  v_a1 constant text := $a$v_code text; v_tries integer;$a$;
  v_r2 constant text := $r$  -- 1175: the gate, before any insurance arithmetic. /* 1175 */
  v_accept := public._driver_accept_state(v_d);
  IF (v_accept->>'ok') IS DISTINCT FROM 'true' THEN
    RETURN jsonb_build_object('ok', false, 'code', v_accept->>'code', 'detail', v_accept);
  END IF;
  IF NOT public._insurance_enabled() THEN RETURN jsonb_build_object('ok', true, 'insurance_disabled', true); END IF;$r$;
  v_a2 constant text := $a$  IF NOT public._insurance_enabled() THEN RETURN jsonb_build_object('ok', true, 'insurance_disabled', true); END IF;$a$;
BEGIN
  v_def := pg_get_functiondef(v_sig::regprocedure);
  IF position('/* 1175 */' in v_def) = 0 THEN RAISE NOTICE '1175 rollback: driver_accept_batch carries no 1175 block'; RETURN; END IF;
  IF (length(v_def) - length(replace(v_def, v_r1, ''))) / length(v_r1) <> 1 THEN
    RAISE EXCEPTION '1175 rollback: driver_accept_batch declare block not found exactly once';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_r2, ''))) / length(v_r2) <> 1 THEN
    RAISE EXCEPTION '1175 rollback: driver_accept_batch gate block not found exactly once';
  END IF;
  v_def := replace(replace(v_def, v_r1, v_a1), v_r2, v_a2);
  EXECUTE v_def;
  IF position('_driver_accept_state' in pg_get_functiondef(v_sig::regprocedure)) > 0 THEN
    RAISE EXCEPTION '1175 rollback: driver_accept_batch still asks the gate';
  END IF;
END $r1175c$;

DO $r1175d$
DECLARE
  v_def text;
  v_sig constant text := 'public.driver_reserve_for_order(uuid)';
  v_r1 constant text := $r$v_code text; v_tries integer := 0; v_accept jsonb; /* 1175 */$r$;
  v_a1 constant text := $a$v_code text; v_tries integer := 0;$a$;
  v_r2 constant text := $r$  -- 1175: the gate, before the reservation is attempted. /* 1175 */
  v_accept := public._driver_accept_state(v_d);
  IF (v_accept->>'ok') IS DISTINCT FROM 'true' THEN
    RETURN jsonb_build_object('ok', false, 'code', v_accept->>'code', 'detail', v_accept);
  END IF;
  IF NOT public._insurance_enabled() THEN
    RETURN jsonb_build_object('ok', true, 'insurance_disabled', true);
  END IF;$r$;
  v_a2 constant text := $a$  IF NOT public._insurance_enabled() THEN
    RETURN jsonb_build_object('ok', true, 'insurance_disabled', true);
  END IF;$a$;
BEGIN
  v_def := pg_get_functiondef(v_sig::regprocedure);
  IF position('/* 1175 */' in v_def) = 0 THEN RAISE NOTICE '1175 rollback: driver_reserve_for_order carries no 1175 block'; RETURN; END IF;
  IF (length(v_def) - length(replace(v_def, v_r1, ''))) / length(v_r1) <> 1 THEN
    RAISE EXCEPTION '1175 rollback: driver_reserve_for_order declare block not found exactly once';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_r2, ''))) / length(v_r2) <> 1 THEN
    RAISE EXCEPTION '1175 rollback: driver_reserve_for_order gate block not found exactly once';
  END IF;
  v_def := replace(replace(v_def, v_r1, v_a1), v_r2, v_a2);
  EXECUTE v_def;
  IF position('_driver_accept_state' in pg_get_functiondef(v_sig::regprocedure)) > 0 THEN
    RAISE EXCEPTION '1175 rollback: driver_reserve_for_order still asks the gate';
  END IF;
END $r1175d$;

-- 5. the predicate itself, last: nothing calls it by now, and if something still
--    does the drop is refused rather than left half-applied.
DO $r1175e$
DECLARE
  v_callers text := '';
  r record;
BEGIN
  FOR r IN SELECT p.oid::regprocedure::text AS sig
             FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
            WHERE n.nspname = 'public'
              AND p.oid <> to_regprocedure('public._driver_accept_state(uuid)')::oid
              AND position('_driver_accept_state' in pg_get_functiondef(p.oid)) > 0 LOOP
    v_callers := v_callers || r.sig || '; ';
  END LOOP;
  IF v_callers <> '' THEN
    RAISE EXCEPTION '1175 rollback: these functions still call the gate, drop refused: %', v_callers;
  END IF;
  DROP FUNCTION IF EXISTS public._driver_accept_state(uuid);
  RAISE NOTICE '1175 rollback: gate dropped, four accept paths restored';
END $r1175e$;
