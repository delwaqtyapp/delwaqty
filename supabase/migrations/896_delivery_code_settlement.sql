-- 896: the delivery code settles the order, and a wrong code costs an attempt.
--
-- Owner decision 2026-12-06 00:34 (relayed by main): keep the QR working, and
-- add the six-digit code - numbers only - to the delivery confirmation. Every
-- wrong attempt counts, and after five the order locks for a time. The owner
-- also asked for the proof: delivery code first then handoff, and handoff
-- first then delivery code, each posting exactly one commission.
--
-- 749 already generated a six-digit numeric code per order (§4t), unique and
-- one-time. What it did not do is settle: captain_confirm_delivery_code
-- consumed the code and charged the no-scan penalty, and the order's goods
-- obligation stayed open until someone scanned a remittance QR. That made the
-- code a weaker confirmation than the handoff, and 894 gave the handoff the
-- settlement. This gives the code the same settlement through the same
-- primitive, _749_settle_obligation, so whichever confirmation lands first
-- posts the commission and the second one finds nothing left to settle.
--
-- Idempotency is structural, not a flag: _749_settle_obligation acts only on
-- an obligation whose status is still open, and _749_post_remittance_commissions
-- is idempotent per (order, kind) on driver_commission_ledger's unique index.
-- Two confirmations in either order therefore post one captain row and one
-- merchant row.
--
-- The lock: five wrong attempts lock the order for 15 minutes. The owner said
-- "for a time" without naming one; 15 minutes is long enough that guessing a
-- six-digit code is hopeless (five tries per quarter hour) and short enough
-- that a captain who mistyped five times is not stuck for the shift. It is a
-- single constant in the function below and changes without touching anything
-- else. The lock is checked before the code is compared, so it refuses the
-- right code too - otherwise it would only stop a captain who keeps guessing
-- wrong, which is not what a lock is for.

ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS delivery_code_attempts integer NOT NULL DEFAULT 0;
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS delivery_code_locked_until timestamptz;

COMMENT ON COLUMN public.orders.delivery_code_attempts IS
  '896: consecutive wrong delivery-code entries for this order; reset when the code is accepted.';
COMMENT ON COLUMN public.orders.delivery_code_locked_until IS
  '896: while this is in the future the order refuses delivery-code entries, right code included.';

-- The lock has to say what happened and how long, in Arabic, on the screen the
-- captain is looking at. A captain who typed the code wrong five times and sees
-- only "locked" reads it as a broken app and rings somebody; a countdown reads
-- as "wait". The second half of the sentence matters as much: the QR path is
-- still open, so a captain with a working camera does not have to wait at all.
CREATE OR REPLACE FUNCTION public._896_lock_message_ar(p_minutes integer)
 RETURNS text LANGUAGE sql IMMUTABLE
AS $function$
  SELECT 'الطلب مقفول مؤقتًا. فاضل ' ||
         CASE WHEN COALESCE(p_minutes, 1) <= 1 THEN 'دقيقة واحدة'
              ELSE COALESCE(p_minutes, 1)::text || ' دقايق' END ||
         '. جرّب تاني بعدها، أو امسح كود الـ QR بتاع العميل لو الموبايل فيه كاميرا.';
$function$;
REVOKE ALL ON FUNCTION public._896_lock_message_ar(integer) FROM PUBLIC, anon, authenticated;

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
  IF NOT FOUND OR o.driver_id <> v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;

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
    PERFORM public._749_settle_obligation(v_ob_id, 'delivery_code_confirmed', v_ob_amount, v_ob_amount, 0, 0);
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

DO $check896$
DECLARE
  v_bad text[] := ARRAY[]::text[];
  v_def text := pg_get_functiondef('public.captain_confirm_delivery_code(uuid,text)'::regprocedure);
BEGIN
  IF position('public._749_settle_obligation' in v_def) = 0 THEN
    v_bad := array_append(v_bad, 'the delivery code does not settle through _749_settle_obligation');
  END IF;
  IF position('delivery_code_confirmed' in v_def) = 0 THEN
    v_bad := array_append(v_bad, 'the delivery code does not mark the settlement path');
  END IF;
  IF position('delivery_code_attempts' in v_def) = 0 THEN
    v_bad := array_append(v_bad, 'the delivery code does not count attempts');
  END IF;
  IF position('LOCKED' in v_def) = 0 THEN
    v_bad := array_append(v_bad, 'the delivery code does not lock the order');
  END IF;
  IF position('_896_lock_message_ar' in v_def) = 0 THEN
    v_bad := array_append(v_bad, 'the locked answer carries no Arabic message');
  END IF;
  -- The lock has to answer before the comparison, or it stops nothing.
  IF position('delivery_code_locked_until' in v_def) = 0
     OR position('delivery_code_locked_until' in v_def) > position('IF o.delivery_code <> v_code' in v_def) THEN
    v_bad := array_append(v_bad, 'the lock is not checked before the code is compared');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema='public' AND table_name='orders'
                    AND column_name='delivery_code_attempts') THEN
    v_bad := array_append(v_bad, 'orders.delivery_code_attempts is missing');
  END IF;
  IF array_length(v_bad, 1) > 0 THEN
    RAISE EXCEPTION '896 postcheck: %', array_to_string(v_bad, '; ');
  END IF;
END $check896$;
