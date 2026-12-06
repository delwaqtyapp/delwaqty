-- Rollback for 915: the pull record and the evidence table go, and 896's
-- confirm path comes back exactly as it was.
--
-- Order matters: the confirm function is restored first, so there is no window
-- in which a live confirm path writes to a table this file is about to drop.

CREATE OR REPLACE FUNCTION public.captain_confirm_delivery_code(p_order_id uuid, p_code text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  o public.orders%ROWTYPE;
  v_d uuid; v_d_user uuid;
  v_scanned boolean;
  v_code text := btrim(COALESCE(p_code, ''));
  v_attempts integer;
  v_lock constant interval := interval '15 minutes';   -- 896: the lock duration, in one place
  v_secs integer; v_minutes integer; v_msg text;       -- 896: what the locked screen shows
  v_ob_id uuid; v_ob_amount numeric; v_already boolean := false;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT id, user_id INTO v_d, v_d_user FROM public.drivers WHERE user_id = auth.uid();
  IF v_d IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_DRIVER'); END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR o.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;

  -- 896: the lock answers before the code does. A locked order refuses the
  -- right code as well, so the answer never leaks whether the guess was close.
  IF o.delivery_code_locked_until IS NOT NULL AND o.delivery_code_locked_until > now() THEN
    v_secs := ceil(extract(epoch FROM (o.delivery_code_locked_until - now())))::int;
    v_minutes := GREATEST(1, ceil(v_secs / 60.0)::int);
    RETURN jsonb_build_object('ok', false, 'code', 'LOCKED',
      'locked_until', o.delivery_code_locked_until,
      'retry_after_seconds', v_secs,
      'minutes_left', v_minutes,
      'message_ar', public._896_lock_message_ar(v_minutes));
  END IF;

  IF o.delivery_code IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_CODE');
  END IF;
  IF o.delivery_code_used_at IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'CODE_ALREADY_USED');
  END IF;

  -- 896: every wrong attempt counts, and the fifth one is the one that locks.
  IF o.delivery_code <> v_code THEN
    v_attempts := COALESCE(o.delivery_code_attempts, 0) + 1;
    IF v_attempts >= 5 THEN
      UPDATE public.orders
         SET delivery_code_attempts = v_attempts,
             delivery_code_locked_until = now() + v_lock
       WHERE id = p_order_id;
      v_secs := extract(epoch FROM v_lock)::int;
      v_minutes := GREATEST(1, ceil(v_secs / 60.0)::int);
      RETURN jsonb_build_object('ok', false, 'code', 'LOCKED', 'attempts', v_attempts,
        'locked_until', now() + v_lock,
        'retry_after_seconds', v_secs,
        'minutes_left', v_minutes,
        'message_ar', public._896_lock_message_ar(v_minutes));
    END IF;
    UPDATE public.orders SET delivery_code_attempts = v_attempts WHERE id = p_order_id;
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_CODE', 'attempts', v_attempts,
      'attempts_left', 5 - v_attempts);
  END IF;

  UPDATE public.orders
     SET delivery_code_used_at = now(), delivery_code_attempts = 0, delivery_code_locked_until = NULL
   WHERE id = p_order_id;
  -- Penalty: no trip-start scan for this batch.
  v_scanned := false;
  IF o.batch_id IS NOT NULL THEN
    v_scanned := EXISTS (SELECT 1 FROM public.merchant_trip_tokens
                          WHERE batch_id = o.batch_id AND used_at IS NOT NULL);
  END IF;
  -- The charge itself lives in _749_no_scan_penalty, shared with the two ride
  -- completion routes: confirming the code is not the only way a delivery
  -- closes, and the photo route never reaches this function. penalty_applied
  -- keeps its meaning - a penalty is due for this order - whether or not this
  -- call was the one that charged it.
  IF o.batch_id IS NOT NULL AND NOT v_scanned THEN
    PERFORM public._749_no_scan_penalty(p_order_id);
  END IF;

  -- 896: the code is the customer's own confirmation that the goods arrived,
  -- so it settles the same obligation the handoff and the remittance QR settle.
  -- The amount is the full obligation amount: a code accepted is not a claim
  -- about a shortfall, and a shortfall stays with merchant_stop_remittance,
  -- which carries the amount and the mode.
  SELECT id, amount INTO v_ob_id, v_ob_amount
    FROM public.driver_obligations
   WHERE order_id = p_order_id AND kind = 'goods' AND status = 'open'
   FOR UPDATE;
  IF v_ob_id IS NOT NULL THEN
    -- 896: the insurance account lock is taken before the settlement takes the
    -- commission account. That is the order the QR path uses (the insurance
    -- consume at 749:2174 and the release at 749:2197, then the commissions at
    -- 749:2206) and the order 894's hook now takes; two settlements for the same
    -- captain in opposite orders deadlock on those two rows.
    IF o.driver_id IS NOT NULL THEN
      PERFORM 1 FROM public.driver_insurance_accounts WHERE driver_id = o.driver_id FOR UPDATE;
    END IF;
    PERFORM public._749_settle_obligation(v_ob_id, 'delivery_code_confirmed', v_ob_amount, v_ob_amount, 0, 0);
    -- The hold is the captain's money, and an order that is settled must not keep
    -- holding it. The QR path releases it in the same breath and so does 894's
    -- handoff hook; this path settles the same obligation, so it releases it too.
    -- Without this the reservation stays 'held' for good and the captain's
    -- available insurance shrinks by that amount every time a code settles a cash
    -- order - a leak with no error and no screen. _driver_insurance_release is
    -- idempotent.
    IF o.driver_id IS NOT NULL THEN
      PERFORM public._driver_insurance_release(o.driver_id, p_order_id);
    END IF;
    -- The shop's side of the handoff, the way the QR path confirms it
    -- (749:2198). The goods obligation this code just settled is the same one
    -- the shop answers for, and a handoff left open on a settled order is a row
    -- the shop is asked to answer with no money behind it: the obligation is
    -- already closed, so neither confirmation can settle anything from here.
    -- The guard is the QR path's, so a complaint or a resolved dispute is not
    -- overwritten.
    UPDATE public.direct_handoffs
       SET merchant_confirmed_at = COALESCE(merchant_confirmed_at, now()),
           driver_confirmed_at = COALESCE(driver_confirmed_at, now()),
           state = 'both_confirmed'
     WHERE order_id = p_order_id AND state NOT IN ('both_confirmed', 'complaint', 'resolved');
    RETURN jsonb_build_object('ok', true,
      'penalty_applied', (o.batch_id IS NOT NULL AND NOT v_scanned),
      'settled', true, 'settled_amount', v_ob_amount);
  END IF;
  -- Nothing open: either another confirmation settled it first, or this order
  -- never carried a goods obligation. The two are different answers, so the
  -- response distinguishes them instead of reporting already for both.
  v_already := EXISTS (SELECT 1 FROM public.driver_obligations
                        WHERE order_id = p_order_id AND kind = 'goods');
  RETURN jsonb_build_object('ok', true,
    'penalty_applied', (o.batch_id IS NOT NULL AND NOT v_scanned),
    'settled', false, 'already', v_already);
END;

$function$;
REVOKE ALL ON FUNCTION public.captain_confirm_delivery_code(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.captain_confirm_delivery_code(uuid, text) TO authenticated;

DROP FUNCTION IF EXISTS public.captain_confirm_delivery_code_for_ride(uuid, text);
DROP FUNCTION IF EXISTS public.captain_attach_qr_photo(uuid, text, numeric, numeric, numeric);
DROP FUNCTION IF EXISTS public.captain_record_qr_pull(uuid, text, numeric, numeric, numeric);

-- Evidence is what a dispute is settled with, and the files live in storage
-- where dropping the rows leaves them orphaned and unreachable. So this
-- rollback refuses to run while either table holds a row: exporting or deleting
-- evidence is a decision for a person, not a side effect of a migration coming
-- out. When both are empty, the tables go and nothing is abandoned.
DO $rbev$
DECLARE
  v_evidence bigint;
  v_pulls bigint;
BEGIN
  SELECT count(*) INTO v_evidence FROM public.delivery_evidence;
  SELECT count(*) INTO v_pulls FROM public.order_delivery_pulls;
  IF v_evidence > 0 OR v_pulls > 0 THEN
    RAISE EXCEPTION
      '915 rollback refused: % evidence row(s) and % pull row(s) exist. Evidence settles disputes and its files live in storage. Export them, and delete the objects with: DELETE FROM storage.objects WHERE bucket_id = ''delivery-proofs'' AND name IN (SELECT storage_path FROM public.delivery_evidence); then empty both tables and re-run.',
      v_evidence, v_pulls;
  END IF;
END
$rbev$;

DROP TABLE IF EXISTS public.delivery_evidence;
DROP TABLE IF EXISTS public.order_delivery_pulls;

DROP FUNCTION IF EXISTS public._915_log_pull(uuid, uuid, uuid, text, text, integer);

-- The restore is checked, not assumed. The body that came back must be 896's
-- without the pull logging, and it must keep the assignment guard that refuses
-- an unassigned order: a rollback that quietly reinstates the hole is the same
-- defect as a migration that quietly reverts a fix.
DO $rbev_check$
DECLARE
  v_bad text[] := ARRAY[]::text[];
  v_def text;
BEGIN
  IF to_regprocedure('public.captain_confirm_delivery_code(uuid,text)') IS NULL THEN
    v_bad := array_append(v_bad, 'the confirm path was not restored');
  ELSE
    v_def := pg_get_functiondef('public.captain_confirm_delivery_code(uuid,text)'::regprocedure);
    IF position('o.driver_id IS DISTINCT FROM v_d' in v_def) = 0 THEN
      v_bad := array_append(v_bad, 'the restored confirm path does not refuse an unassigned order');
    END IF;
    IF position('o.driver_id <> v_d' in v_def) > 0 THEN
      v_bad := array_append(v_bad, 'the restored confirm path compares the assignment with <>');
    END IF;
    IF position('order_delivery_pulls' in v_def) > 0 THEN
      v_bad := array_append(v_bad, 'the restored confirm path still writes pulls');
    END IF;
    IF position('_749_settle_obligation' in v_def) = 0 THEN
      v_bad := array_append(v_bad, 'the restored confirm path lost its settlement');
    END IF;
  END IF;
  IF to_regprocedure('public.captain_confirm_delivery_code_for_ride(uuid,text)') IS NOT NULL THEN
    v_bad := array_append(v_bad, 'the ride-addressed wrapper survived the rollback');
  END IF;
  IF to_regprocedure('public._915_log_pull(uuid,uuid,uuid,text,text,integer)') IS NOT NULL THEN
    v_bad := array_append(v_bad, 'the internal pull writer survived the rollback');
  END IF;
  IF to_regclass('public.order_delivery_pulls') IS NOT NULL
     OR to_regclass('public.delivery_evidence') IS NOT NULL THEN
    v_bad := array_append(v_bad, 'an evidence table survived the rollback');
  END IF;
  IF array_length(v_bad, 1) > 0 THEN
    RAISE EXCEPTION '915 rollback postcheck: %', array_to_string(v_bad, '; ');
  END IF;
END
$rbev_check$;
