-- 896: the delivery code settles the order, and a wrong code costs an attempt.
--
-- Owner decision 2026-12-06 00:34: keep the QR working, and add the six-digit
-- code - numbers only - to the delivery confirmation, so a captain whose phone
-- has no working camera can take the code from the customer instead, and the
-- commission starts there. The owner also asked for the proof: delivery code
-- first then handoff, and handoff first then delivery code, each posting
-- exactly one commission.
--
-- Main's decision, taken under the owner's 01:39 instruction to decide with
-- the team: every wrong attempt counts, and after five the order locks for a
-- time. The count and the lock are main's, not the owner's; he never saw or
-- signed off on them.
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
-- The lock: five wrong attempts lock the order for 15 minutes. Main's decision
-- named the lock but not the duration; 15 minutes is long enough that guessing a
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
  -- 896 (review): IS DISTINCT FROM, never `<>`. driver_id is NULL on an order
  -- with no captain, and NULL <> v_d evaluates to NULL, so the `<>` form never
  -- fired for the one case it most had to refuse: any authenticated captain
  -- holding a ride id and a code could confirm an unassigned order, spend the
  -- code and write a pull against it.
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

DO $check896$
DECLARE
  v_bad text[] := ARRAY[]::text[];
  v_def text := pg_get_functiondef('public.captain_confirm_delivery_code(uuid,text)'::regprocedure);
BEGIN
  IF position('public._749_settle_obligation' in v_def) = 0 THEN
    v_bad := array_append(v_bad, 'the delivery code does not settle through _749_settle_obligation');
  END IF;
  -- The assignment guard has to compare with IS DISTINCT FROM. `<>` against a
  -- NULL driver is NULL, so the refusal branch never fires on an unassigned
  -- order; a later whole-body rewrite must not be able to put it back.
  IF position('o.driver_id IS DISTINCT FROM v_d' in v_def) = 0 THEN
    v_bad := array_append(v_bad, 'the assignment guard does not use IS DISTINCT FROM');
  END IF;
  IF position('o.driver_id <> v_d' in v_def) > 0 THEN
    v_bad := array_append(v_bad, 'the assignment guard compares with <> and cannot refuse an unassigned order');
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

-- ═══ the two locks a settlement touches, and the order they are taken ═══════
-- A settlement takes the captain's commission account (through _dwallet_post,
-- called by _749_settle_obligation) and his insurance account (through
-- _driver_insurance_release). The QR path takes the insurance account first
-- (749:2174, _driver_insurance_consume) and the commission account second
-- (749:2193). 894's hook settled first and released after, so one short-paid QR
-- scan and one handoff for the same captain could each hold what the other
-- wanted: a deadlock on those two rows, with the merchants playing no part in it.
-- 877 already set this discipline one layer down, the insurance account before
-- the reservation. This is the next layer of the same problem, and the answer is
-- a canonical order rather than a retry: the insurance account first.
DO $handoff_lock_order$
DECLARE
  v_def text; v_n integer;
  v_a constant text := $q$    IF v_ob_id IS NOT NULL THEN
      PERFORM public._749_settle_obligation(v_ob_id, 'handoff_confirmed', v_ob_amount, v_ob_amount, 0, 0);$q$;
  v_b constant text := $q$    IF v_ob_id IS NOT NULL THEN
      IF v_drv IS NOT NULL THEN
        PERFORM 1 FROM public.driver_insurance_accounts WHERE driver_id = v_drv FOR UPDATE;
      END IF;
      PERFORM public._749_settle_obligation(v_ob_id, 'handoff_confirmed', v_ob_amount, v_ob_amount, 0, 0);$q$;
BEGIN
  v_def := pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure);
  IF position('driver_insurance_accounts WHERE driver_id = v_drv FOR UPDATE' in v_def) > 0 THEN
    RAISE NOTICE '896: confirm_handoff already takes the insurance account first';
    RETURN;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '896: confirm_handoff settle anchor found % times, expected 1', v_n;
  END IF;
  EXECUTE replace(v_def, v_a, v_b);
END $handoff_lock_order$;

-- ═══ the QR scan: lock the set, then read it, then validate, then consume ═══
-- The scan used to read the open total without a lock, validate the token
-- against that read, consume the token, and only then lock the rows. With a
-- second settler in the system - 894's handoff hook and this file's code path
-- both close the same obligations - rows can settle between the read and the
-- lock. The token is then spent against a set that no longer exists, and the
-- cash that cannot be applied goes nowhere. Lock first, read from the locked
-- set, then validate, then consume.
DO $qr_lock_first$
DECLARE
  v_def text; v_n integer;
  v_a constant text := $q$  SELECT COALESCE(sum(amount), 0) INTO v_total FROM public.driver_obligations
   WHERE driver_id = v_d AND merchant_id = v_m AND kind = 'goods' AND status = 'open';$q$;
  v_b constant text := $q$  -- 896: lock the obligation set BEFORE reading the total, so the total the
  -- token is validated against is the set this transaction holds. Read first and
  -- lock second, and a concurrent confirmation can settle rows in between: the
  -- token is then consumed against a set that no longer exists. Same rows, same
  -- order as the loop below.
  PERFORM 1 FROM public.driver_obligations
   WHERE driver_id = v_d AND merchant_id = v_m AND kind = 'goods' AND status = 'open'
   ORDER BY due_at ASC, created_at ASC, id ASC
   FOR UPDATE;
  SELECT COALESCE(sum(amount), 0) INTO v_total FROM public.driver_obligations
   WHERE driver_id = v_d AND merchant_id = v_m AND kind = 'goods' AND status = 'open';$q$;
BEGIN
  v_def := pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure);
  IF position('lock the obligation set BEFORE reading the total' in v_def) > 0 THEN
    RAISE NOTICE '896: captain_confirm_remittance_qr already locks before it reads';
    RETURN;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '896: QR total-read anchor found % times, expected 1', v_n;
  END IF;
  EXECUTE replace(v_def, v_a, v_b);
END $qr_lock_first$;

-- ═══ the QR scan refuses to keep cash it could not apply ════════════════════
-- v_cash_left is the part of the token that found no obligation to land on. It
-- used to be decremented in the loop and never read again: the scan returned ok,
-- the token was spent, and the difference was recorded nowhere. A silent partial
-- application of a customer's cash is worse than a refusal, so it is a refusal:
-- the exception rolls the scan back, token included, and the captain can scan
-- again once the set has stopped moving.
DO $qr_leftover$
DECLARE
  v_def text; v_n integer;
  v_a constant text := $q$  END LOOP;

  SELECT owner_user_id INTO v_m_user FROM public.merchants WHERE id = v_m;$q$;
  v_b constant text := $q$  END LOOP;

  IF v_cash_left > 0 THEN
    RAISE EXCEPTION '896: % of the remittance token applied to nothing; the scan is refused and the token is not consumed', v_cash_left;
  END IF;

  SELECT owner_user_id INTO v_m_user FROM public.merchants WHERE id = v_m;$q$;
BEGIN
  v_def := pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure);
  IF position('applied to nothing; the scan is refused' in v_def) > 0 THEN
    RAISE NOTICE '896: captain_confirm_remittance_qr already refuses a leftover';
    RETURN;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '896: QR loop-end anchor found % times, expected 1', v_n;
  END IF;
  EXECUTE replace(v_def, v_a, v_b);
END $qr_leftover$;

-- ═══ postchecks ═════════════════════════════════════════════════════════════
DO $check896locks$
DECLARE
  v_bad text[] := ARRAY[]::text[];
  v_qr text := pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure);
  v_h text := pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure);
  v_c text := pg_get_functiondef('public.captain_confirm_delivery_code(uuid,text)'::regprocedure);
BEGIN
  -- QR: the lock comes before the token is spent, and a leftover is refused.
  -- The token row itself is locked at the top of the function, so the check has
  -- to name the obligation-set lock, not just any FOR UPDATE.
  IF position('lock the obligation set BEFORE reading the total' in v_qr) = 0
     OR position('lock the obligation set BEFORE reading the total' in v_qr)
        > position('UPDATE public.merchant_remittance_tokens SET used_at' in v_qr) THEN
    v_bad := array_append(v_bad, 'the QR scan spends the token before it locks the obligations');
  END IF;
  IF position('applied to nothing; the scan is refused' in v_qr) = 0 THEN
    v_bad := array_append(v_bad, 'the QR scan does not refuse a leftover');
  END IF;
  -- The pre-lock has to take the rows in the order the body locks them, and
  -- due_at with created_at is not unique: two obligations can share both, and a
  -- sort is not stable, so the id is what pins their relative order.
  IF position('ORDER BY due_at ASC, created_at ASC, id ASC' in v_qr) = 0 THEN
    v_bad := array_append(v_bad, 'the QR scan locks its obligation set without the id tiebreaker');
  END IF;

  -- handoff: insurance account before commission account.
  IF position('driver_insurance_accounts WHERE driver_id = v_drv FOR UPDATE' in v_h) = 0
     OR position('driver_insurance_accounts WHERE driver_id = v_drv FOR UPDATE' in v_h)
        > position('public._749_settle_obligation' in v_h) THEN
    v_bad := array_append(v_bad, 'confirm_handoff takes the commission account before the insurance account');
  END IF;

  -- the code path: insurance account first, and the hold released afterwards.
  IF position('driver_insurance_accounts WHERE driver_id = o.driver_id FOR UPDATE' in v_c) = 0
     OR position('driver_insurance_accounts WHERE driver_id = o.driver_id FOR UPDATE' in v_c)
        > position('public._749_settle_obligation' in v_c) THEN
    v_bad := array_append(v_bad, 'the code path takes the commission account before the insurance account');
  END IF;
  IF position('public._driver_insurance_release' in v_c) = 0
     OR position('public._driver_insurance_release' in v_c) < position('public._749_settle_obligation' in v_c) THEN
    v_bad := array_append(v_bad, 'the code path does not release the insurance hold after it settles');
  END IF;

  IF array_length(v_bad, 1) > 0 THEN
    RAISE EXCEPTION '896 postcheck: %', array_to_string(v_bad, '; ');
  END IF;
END $check896locks$;
