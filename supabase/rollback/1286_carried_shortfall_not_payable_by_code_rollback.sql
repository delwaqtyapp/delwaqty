-- 1286 rollback: the delivery code settles every open obligation again, and the
-- marker goes.
--
-- Order matters. The bodies are restored first, because the delivery-code body this file
-- installs is the only thing that reads `carried_at`; dropping the column first would
-- leave a body referring to a column that no longer exists.
--
-- The BACKFILL IS NOT REVERSED, and it cannot be: this file cannot tell a row it marked
-- from a row 1256 created after it. Dropping the column discards the marker for both,
-- which is the state before this file. Nothing about an amount changes either way.
--
-- Each restore is pinned to the body this file installed, so the undo refuses to
-- overwrite a body it did not write.

-- ─────────── the delivery code goes back to 896's body ────────────────────
DO $r1pin$
DECLARE v_md5 text; v_len integer;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.captain_confirm_delivery_code(uuid,text)'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'fad6812d46e61e0792ba2f61f1021797' OR v_len IS DISTINCT FROM 7871 THEN
    RAISE EXCEPTION '1286 rollback: the installed captain_confirm_delivery_code body is md5 % length %, not the one this file wrote; refusing to overwrite a body it did not install', v_md5, v_len;
  END IF;
END $r1pin$;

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

-- ─────────── 1256's carry insert loses the marker ─────────────────────────
DO $r2$
DECLARE v_def text;
  v_new constant text := $q$        IF ob.order_id IS NOT NULL THEN
          -- 1286: the marker. This row is a debt the delivery code must not settle:
          -- it holds cash that did not arrive, and only a cash route can close it.
          INSERT INTO public.driver_obligations (driver_id, order_id, merchant_id, kind, amount, owed_to, due_at, carried_at)
          SELECT v_d, ob.order_id, v_m, 'goods', v_short, 'merchant', now() + interval '24 hours', now()
           WHERE NOT EXISTS (SELECT 1 FROM public.driver_obligations d
                              WHERE d.order_id = ob.order_id AND d.kind = 'goods' AND d.status = 'open')
          ON CONFLICT DO NOTHING;
        END IF;$q$;
  v_old constant text := $q$        IF ob.order_id IS NOT NULL THEN
          INSERT INTO public.driver_obligations (driver_id, order_id, merchant_id, kind, amount, owed_to, due_at)
          SELECT v_d, ob.order_id, v_m, 'goods', v_short, 'merchant', now() + interval '24 hours'
           WHERE NOT EXISTS (SELECT 1 FROM public.driver_obligations d
                              WHERE d.order_id = ob.order_id AND d.kind = 'goods' AND d.status = 'open')
          ON CONFLICT DO NOTHING;
        END IF;$q$;
BEGIN
  v_def := pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure);
  IF (length(v_def) - length(replace(v_def, v_new, ''))) / length(v_new) <> 1 THEN
    RAISE EXCEPTION '1286 rollback: the carry insert this file installed does not appear exactly once in the live captain_confirm_remittance_qr; refusing to reverse a body it did not write';
  END IF;
  EXECUTE replace(v_def, v_new, v_old);
END
$r2$;

ALTER TABLE public.driver_obligations
  DROP COLUMN IF EXISTS carried_at;

-- ─────────── the postcheck reads it back ─────────────────────────────────
DO $rpost$
DECLARE v_src text; v_md5 text; v_len integer;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len FROM pg_proc
   WHERE oid = 'public.captain_confirm_delivery_code(uuid,text)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '81b657d8a0e20d65a445a8da5228ae27' OR v_len IS DISTINCT FROM 6927 THEN
    RAISE EXCEPTION '1286 rollback postcheck: the delivery code came back as md5 % length %, not 896''s body (81b657d8a0e20d65a445a8da5228ae27 / 6927)', v_md5, v_len;
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public.captain_confirm_delivery_code(uuid,text)'::regprocedure;
  IF position('CARRIED_SHORTFALL' in v_src) > 0 THEN
    RAISE EXCEPTION '1286 rollback postcheck: the refusal is still in the delivery-code body';
  END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public' AND table_name = 'driver_obligations'
                AND column_name = 'carried_at') THEN
    RAISE EXCEPTION '1286 rollback postcheck: driver_obligations.carried_at is still there';
  END IF;
  IF position('carried_at' in pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '1286 rollback postcheck: the carry insert still stamps a column that no longer exists';
  END IF;
  RAISE NOTICE '1286 rollback: the delivery code settles open obligations again; the marker is gone';
END $rpost$;
