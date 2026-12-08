-- 1175: one gate on the captain's accept path — eligibility, wallet lock, and the
-- merchant's two-hour remittance window — with the reason he was refused.
--
-- Provenance: the four bodies this patches are accept_order (230), accept_ride_request
-- (217), driver_accept_batch and driver_reserve_for_order (both 749). The remittance
-- obligation it reads is written by _record_order_settlement (749 §4a) on the captain's
-- "تم التحصيل" tap (708/392), with due_at = cash_collected_at + 2 hours.
--
-- WHY THIS EXISTS (owner decision, Dec 2-3): the captain remits the shop's cash within
-- two hours and the shop confirms. 749 sets that deadline and refuses to OFFER work to a
-- captain with an overdue obligation, but the accept paths never asked. So:
--   * accept_order (230) checked the caller, the order state and a pending offer, and
--     nothing about the driver at all: a suspended, offline or locked captain could be
--     assigned and accept a delivery order, while accept_ride_request refused him.
--   * accept_ride_request (217) re-derived eligibility from drivers.status itself, so the
--     two paths could disagree, and its refusal carried no shared code.
--   * driver_accept_batch and driver_reserve_for_order (749) checked neither.
-- One predicate now answers all four, and it also reports how long is left, so a captain
-- who is blocked sees why and until when instead of calling the shop.
--
-- THE TRIGGER IS THE BACKSTOP, NOT THIS. aa_driver_lock_rides / aa_driver_lock_orders
-- (749:1105-1127) raise WALLET_LOCKED on any assignment to a locked or withdrawal-
-- suspended captain, whatever the RPC does. This gate does not replace them and they do
-- not replace it: the trigger stops the write, the gate returns a reason before the write
-- is attempted. A later reader who deletes one of the two has removed a different thing.
--
-- Ordering: applies after 749 (it calls _driver_lock_state,
-- _driver_insurance_withdrawal_suspended and reads 749's obligation rows). It changes no
-- money: it refuses work, it never moves a balance, and it does not touch due_at.
-- Rollback: supabase/rollback/1175_captain_accept_gate_rollback.sql
-- Pins: each of the four bodies is pinned by md5 and length as the chain leaves it -
-- accept_order (230), accept_ride_request (217 as 706 left it), driver_accept_batch (749
-- as 907 and 1171 left it), driver_reserve_for_order (749 as 1171 left it). A body that does
-- not match is refused by name, with what was found, before anything is changed: a body that
-- moved is a body this patch was not written against.
-- Applied only to throwaway local databases, for the pin refusal and the rollback round trip.
-- Not applied to any shared or production database.

DO $g1175$
BEGIN
  IF to_regprocedure('public._driver_lock_state(uuid)') IS NULL THEN
    RAISE EXCEPTION '1175 requires 749: _driver_lock_state is missing';
  END IF;
  IF to_regprocedure('public.accept_order(uuid,uuid)') IS NULL THEN
    RAISE EXCEPTION '1175: accept_order is missing';
  END IF;
  IF to_regprocedure('public.accept_ride_request(uuid,uuid)') IS NULL THEN
    RAISE EXCEPTION '1175: accept_ride_request is missing';
  END IF;
  IF to_regprocedure('public.driver_accept_batch(uuid)') IS NULL THEN
    RAISE EXCEPTION '1175 requires 749: driver_accept_batch is missing';
  END IF;
  IF to_regprocedure('public.driver_reserve_for_order(uuid)') IS NULL THEN
    RAISE EXCEPTION '1175 requires 749: driver_reserve_for_order is missing';
  END IF;
END $g1175$;

-- ── 1. the one predicate ───────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public._driver_accept_state(p_driver uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  d public.drivers%ROWTYPE;
  v_lock text;
  v_ob public.driver_obligations%ROWTYPE;
  v_next timestamptz;
BEGIN
  IF p_driver IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_DRIVER'); END IF;
  SELECT * INTO d FROM public.drivers WHERE id = p_driver;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_DRIVER'); END IF;
  IF d.is_active IS DISTINCT FROM true OR d.is_verified IS DISTINCT FROM true THEN
    RETURN jsonb_build_object('ok', false, 'code', 'DRIVER_INELIGIBLE', 'reason', 'not_active_or_verified');
  END IF;
  IF d.status IS DISTINCT FROM 'online' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'DRIVER_INELIGIBLE', 'reason', 'not_online', 'status', d.status);
  END IF;
  v_lock := public._driver_lock_state(p_driver)->>'state';
  IF v_lock = 'locked' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'WALLET_LOCKED', 'lock_state', v_lock);
  END IF;
  IF public._driver_insurance_withdrawal_suspended(p_driver) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'WITHDRAWAL_SUSPENDED');
  END IF;
  -- The shop's money he has not remitted, once the two hours are up.
  SELECT * INTO v_ob FROM public.driver_obligations
   WHERE driver_id = p_driver AND kind = 'goods' AND status = 'open' AND due_at <= now()
   ORDER BY due_at LIMIT 1;
  IF FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REMITTANCE_OVERDUE',
      'obligation_id', v_ob.id, 'merchant_id', v_ob.merchant_id,
      'amount', v_ob.amount, 'due_at', v_ob.due_at,
      'hours_overdue', round(EXTRACT(EPOCH FROM (now() - v_ob.due_at)) / 3600.0, 2));
  END IF;
  SELECT due_at INTO v_next FROM public.driver_obligations
   WHERE driver_id = p_driver AND kind = 'goods' AND status = 'open'
   ORDER BY due_at LIMIT 1;
  RETURN jsonb_build_object('ok', true, 'lock_state', v_lock,
    'next_remittance_due_at', v_next,
    'hours_left', CASE WHEN v_next IS NULL THEN NULL
                       ELSE round(EXTRACT(EPOCH FROM (v_next - now())) / 3600.0, 2) END);
END;
$function$;
REVOKE ALL ON FUNCTION public._driver_accept_state(uuid) FROM PUBLIC, anon;
-- Not granted to authenticated, and revoked if an earlier version granted it.
-- The gate reports a captain's unremitted amount and the merchant it is owed to,
-- so a grant would let any signed-in user read another captain's debt by uuid.
-- The four accept paths reach it through their own SECURITY DEFINER context:
-- accept_order (230), accept_ride_request (217), driver_accept_batch and
-- driver_reserve_for_order (749) are all SECURITY DEFINER, so this revoke does
-- not change what they can call.
REVOKE ALL ON FUNCTION public._driver_accept_state(uuid) FROM authenticated;

-- ── 2. accept_order: the eligibility gate it never had ─────────────────────
DO $p1175a$
DECLARE
  v_def text;
  v_sig constant text := 'public.accept_order(uuid,uuid)';
  v_src text;
  v_md5 constant text := 'd3c9f93951dbbd7d1e0ebd50fabaf117';
  v_len constant int := 2336;
  v_a1 constant text := $a$DECLARE
  v_order orders%ROWTYPE;$a$;
  v_r1 constant text := $r$DECLARE
  v_order orders%ROWTYPE;
  v_accept jsonb; /* 1175 */$r$;
  v_a2 constant text := $a$  IF v_order.dispatch_status <> 'PENDING_DISPATCH' OR v_order.driver_id IS NOT NULL THEN$a$;
  v_r2 constant text := $r$  -- 1175: one gate for eligibility, lock and the remittance window. /* 1175 */
  v_accept := public._driver_accept_state(p_driver_id);
  IF (v_accept->>'ok') IS DISTINCT FROM 'true' THEN
    RETURN jsonb_build_object('ok', false, 'reason', v_accept->>'code', 'detail', v_accept);
  END IF;
  IF v_order.dispatch_status <> 'PENDING_DISPATCH' OR v_order.driver_id IS NOT NULL THEN$r$;
BEGIN
  v_def := pg_get_functiondef(v_sig::regprocedure);
  IF position('/* 1175 */' in v_def) > 0 THEN RAISE NOTICE '1175: accept_order already gated'; RETURN; END IF;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure(v_sig);
  IF v_src IS NULL OR md5(v_src) <> v_md5 OR length(v_src) <> v_len THEN
    RAISE EXCEPTION '1175: % is not the body this patch was written against (expected % / %, found % / %). Nothing has been changed by this part',
      v_sig, v_md5, v_len, coalesce(md5(v_src), 'absent'), coalesce(length(v_src), 0);
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1 THEN
    RAISE EXCEPTION '1175: accept_order declare anchor not found exactly once';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a2, ''))) / length(v_a2) <> 1 THEN
    RAISE EXCEPTION '1175: accept_order body anchor not found exactly once';
  END IF;
  v_def := replace(replace(v_def, v_a1, v_r1), v_a2, v_r2);
  EXECUTE v_def;
  v_def := pg_get_functiondef(v_sig::regprocedure);
  IF position('_driver_accept_state(p_driver_id)' in v_def) = 0 THEN
    RAISE EXCEPTION '1175: accept_order patch did not take';
  END IF;
END $p1175a$;

-- ── 3. accept_ride_request: the same gate, and it stops re-deriving ────────
DO $p1175b$
DECLARE
  v_def text;
  v_sig constant text := 'public.accept_ride_request(uuid,uuid)';
  v_src text;
  v_md5 constant text := 'f4511102d6c5fb78b6551e7989b001e9';
  v_len constant int := 4307;
  v_a1 constant text := $a$  drv drivers%ROWTYPE;$a$;
  v_r1 constant text := $r$  drv drivers%ROWTYPE;
  v_accept jsonb; /* 1175 */$r$;
  v_a2 constant text := $a$  IF drv.is_verified IS DISTINCT FROM true OR drv.is_active IS DISTINCT FROM true
     OR drv.status IS DISTINCT FROM 'online' THEN
    RETURN jsonb_build_object('success', false, 'reason', 'driver_ineligible');
  END IF;$a$;
  v_r2 constant text := $r$  -- 1175: eligibility, lock and the remittance window come from the one
  -- predicate instead of being re-derived here. /* 1175 */
  v_accept := public._driver_accept_state(p_driver_id);
  IF (v_accept->>'ok') IS DISTINCT FROM 'true' THEN
    RETURN jsonb_build_object('success', false,
      'reason', CASE WHEN v_accept->>'code' = 'DRIVER_INELIGIBLE' THEN 'driver_ineligible'
                     ELSE v_accept->>'code' END,
      'detail', v_accept);
  END IF;$r$;
BEGIN
  v_def := pg_get_functiondef(v_sig::regprocedure);
  IF position('/* 1175 */' in v_def) > 0 THEN RAISE NOTICE '1175: accept_ride_request already gated'; RETURN; END IF;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure(v_sig);
  IF v_src IS NULL OR md5(v_src) <> v_md5 OR length(v_src) <> v_len THEN
    RAISE EXCEPTION '1175: % is not the body this patch was written against (expected % / %, found % / %). Nothing has been changed by this part',
      v_sig, v_md5, v_len, coalesce(md5(v_src), 'absent'), coalesce(length(v_src), 0);
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1 THEN
    RAISE EXCEPTION '1175: accept_ride_request declare anchor not found exactly once';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a2, ''))) / length(v_a2) <> 1 THEN
    RAISE EXCEPTION '1175: accept_ride_request eligibility anchor not found exactly once';
  END IF;
  v_def := replace(replace(v_def, v_a1, v_r1), v_a2, v_r2);
  EXECUTE v_def;
  v_def := pg_get_functiondef(v_sig::regprocedure);
  IF position('_driver_accept_state(p_driver_id)' in v_def) = 0 THEN
    RAISE EXCEPTION '1175: accept_ride_request patch did not take';
  END IF;
END $p1175b$;

-- ── 4. driver_accept_batch (749) ───────────────────────────────────────────
DO $p1175c$
DECLARE
  v_def text;
  v_sig constant text := 'public.driver_accept_batch(uuid)';
  v_src text;
  v_md5 constant text := 'd884d113c98ba50e4d07d1e1b4848ae6';
  v_len constant int := 2766;
  v_a1 constant text := $a$v_code text; v_tries integer;$a$;
  v_r1 constant text := $r$v_code text; v_tries integer; v_accept jsonb; /* 1175 */$r$;
  -- The anchor is the guard's PREFIX, not its payload. 1171 changed what this line
  -- returns (ok=false, code=CAPTAIN_INSURANCE_OFF), and a payload anchor stops
  -- matching on any tree that carries it, which is what happened when 1171 landed
  -- after 1175 was written. What 1175 depends on is that the insurance guard exists
  -- and runs after the gate, not what it answers.
  v_a2 constant text := $a$  IF NOT public._insurance_enabled() THEN RETURN jsonb_build_object($a$;
  v_r2 constant text := $r$  -- 1175: the gate, before any insurance arithmetic. /* 1175 */
  v_accept := public._driver_accept_state(v_d);
  IF (v_accept->>'ok') IS DISTINCT FROM 'true' THEN
    RETURN jsonb_build_object('ok', false, 'code', v_accept->>'code', 'detail', v_accept);
  END IF;
  IF NOT public._insurance_enabled() THEN RETURN jsonb_build_object($r$;
BEGIN
  v_def := pg_get_functiondef(v_sig::regprocedure);
  IF position('/* 1175 */' in v_def) > 0 THEN RAISE NOTICE '1175: driver_accept_batch already gated'; RETURN; END IF;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure(v_sig);
  IF v_src IS NULL OR md5(v_src) <> v_md5 OR length(v_src) <> v_len THEN
    RAISE EXCEPTION '1175: % is not the body this patch was written against (expected % / %, found % / %). Nothing has been changed by this part',
      v_sig, v_md5, v_len, coalesce(md5(v_src), 'absent'), coalesce(length(v_src), 0);
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1 THEN
    RAISE EXCEPTION '1175: driver_accept_batch declare anchor not found exactly once';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a2, ''))) / length(v_a2) <> 1 THEN
    RAISE EXCEPTION '1175: driver_accept_batch body anchor not found exactly once';
  END IF;
  v_def := replace(replace(v_def, v_a1, v_r1), v_a2, v_r2);
  EXECUTE v_def;
  v_def := pg_get_functiondef(v_sig::regprocedure);
  IF position('_driver_accept_state(v_d)' in v_def) = 0 THEN
    RAISE EXCEPTION '1175: driver_accept_batch patch did not take';
  END IF;
END $p1175c$;

-- ── 5. driver_reserve_for_order (749) ──────────────────────────────────────
DO $p1175d$
DECLARE
  v_def text;
  v_sig constant text := 'public.driver_reserve_for_order(uuid)';
  v_src text;
  v_md5 constant text := 'f71ca08ea12e43e3a14ae084c5c7fd55';
  v_len constant int := 1735;
  v_a1 constant text := $a$v_code text; v_tries integer := 0;$a$;
  v_r1 constant text := $r$v_code text; v_tries integer := 0; v_accept jsonb; /* 1175 */$r$;
  -- Same rule as driver_accept_batch: anchor on the guard's first line, never on the
  -- payload 1171 rewrote. This guard is the multi-line form, so the prefix is the IF
  -- line alone.
  v_a2 constant text := $a$  IF NOT public._insurance_enabled() THEN$a$;
  v_r2 constant text := $r$  -- 1175: the gate, before the reservation is attempted. /* 1175 */
  v_accept := public._driver_accept_state(v_d);
  IF (v_accept->>'ok') IS DISTINCT FROM 'true' THEN
    RETURN jsonb_build_object('ok', false, 'code', v_accept->>'code', 'detail', v_accept);
  END IF;
  IF NOT public._insurance_enabled() THEN$r$;
BEGIN
  v_def := pg_get_functiondef(v_sig::regprocedure);
  IF position('/* 1175 */' in v_def) > 0 THEN RAISE NOTICE '1175: driver_reserve_for_order already gated'; RETURN; END IF;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure(v_sig);
  IF v_src IS NULL OR md5(v_src) <> v_md5 OR length(v_src) <> v_len THEN
    RAISE EXCEPTION '1175: % is not the body this patch was written against (expected % / %, found % / %). Nothing has been changed by this part',
      v_sig, v_md5, v_len, coalesce(md5(v_src), 'absent'), coalesce(length(v_src), 0);
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1 THEN
    RAISE EXCEPTION '1175: driver_reserve_for_order declare anchor not found exactly once';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a2, ''))) / length(v_a2) <> 1 THEN
    RAISE EXCEPTION '1175: driver_reserve_for_order body anchor not found exactly once';
  END IF;
  v_def := replace(replace(v_def, v_a1, v_r1), v_a2, v_r2);
  EXECUTE v_def;
  v_def := pg_get_functiondef(v_sig::regprocedure);
  IF position('_driver_accept_state(v_d)' in v_def) = 0 THEN
    RAISE EXCEPTION '1175: driver_reserve_for_order patch did not take';
  END IF;
END $p1175d$;

-- ── 6. postcheck: all four ask, and the trigger is still the backstop ──────
DO $p1175p$
DECLARE
  v_missing text := '';
  v_sig text;
  v_def text;
  v_gate integer;
  v_ins integer;
BEGIN
  FOREACH v_sig IN ARRAY ARRAY[
    'public.accept_order(uuid,uuid)',
    'public.accept_ride_request(uuid,uuid)',
    'public.driver_accept_batch(uuid)',
    'public.driver_reserve_for_order(uuid)'
  ] LOOP
    IF position('_driver_accept_state' in pg_get_functiondef(v_sig::regprocedure)) = 0 THEN
      v_missing := v_missing || v_sig || '; ';
    END IF;
  END LOOP;
  IF v_missing <> '' THEN
    RAISE EXCEPTION '1175 postcheck: these accept paths do not ask the gate: %', v_missing;
  END IF;
  -- Asserting 1175's own outcome rather than another file's text: in the two functions
  -- that carry an insurance guard, the gate has to run BEFORE it. After it, a captain
  -- with no cover is told the insurance is off instead of why he is actually refused,
  -- which is the defect this file exists to close. This is a property of the body 1175
  -- produces, so it stays true whatever the guard goes on to return.
  FOREACH v_sig IN ARRAY ARRAY[
    'public.driver_accept_batch(uuid)',
    'public.driver_reserve_for_order(uuid)'
  ] LOOP
    v_def := pg_get_functiondef(v_sig::regprocedure);
    v_gate := position('_driver_accept_state' in v_def);
    v_ins := position('IF NOT public._insurance_enabled()' in v_def);
    IF v_ins = 0 THEN
      RAISE EXCEPTION '1175 postcheck: % no longer carries the insurance guard this file inserts the gate before', v_sig;
    END IF;
    IF v_gate > v_ins THEN
      RAISE EXCEPTION '1175 postcheck: % asks the gate after the insurance guard, so a captain without cover is told the wrong reason', v_sig;
    END IF;
  END LOOP;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname IN ('aa_driver_lock_rides','aa_driver_lock_orders')) THEN
    RAISE EXCEPTION '1175 postcheck: the lock triggers are missing, so the gate has no backstop';
  END IF;
  RAISE NOTICE '1175: four accept paths gated, lock triggers still present';
END $p1175p$;
