-- 1286: the delivery code cannot settle a debt that was carried after a shortfall.
--
-- THE DOOR. `captain_confirm_delivery_code` settles an order's open goods obligation at
-- the full obligation amount. 896 wrote that deliberately - the code is the customer's
-- own confirmation that the goods arrived, so it settles what the handoff and the
-- remittance QR settle - and its own comment says what a code is not: "a code accepted
-- is not a claim about a shortfall".
--
-- 1256 is the first change that leaves an open goods obligation on an order whose
-- delivery has already happened. While the insurance switch is closed, a QR shortfall
-- is carried as a new OPEN goods obligation for the same order. That row is a shortfall
-- by construction: it holds the cash that did NOT arrive. Settling it at its full
-- amount records a debt as collected when nothing was collected - the captain's
-- open-debt screen stops showing it, the due-soon and overdue reminders stop, and the
-- merchant's receipts read it as settled. A money record that describes an intention
-- rather than an event, in the direction that matters.
--
-- SCOPE, so nobody chases a door that is already shut. In the normal order the code is
-- single-use: the delivery consumes it and a second call answers CODE_ALREADY_USED. The
-- door is open only when the delivery was confirmed by a route that does not consume
-- the code - the photo/handoff settlement, the merchant's confirmation - and a shortfall
-- was carried afterwards. The only two writers of `orders.delivery_code_used_at` in the
-- whole chain are 749:3488 and 896:123, and neither is reached on that path.
--
-- THE FIX, and it is one half of the two that were available. The carried row is marked
-- where 1256 creates it, and the delivery-code route refuses to settle a row it did not
-- create.
--
-- Why not the other half - settle only an amount equal to the cash the order actually
-- collected. On a carried row that cash was already credited against the ORIGINAL
-- obligation, so settling the carried row for it would mark the debt paid with money
-- that is accounted for somewhere else: the debt would be understated by exactly the
-- shortfall, which is the same lie in a smaller number. It would also write
-- actual_amount, settled_amount and shortfall on a row no cash ever touched. The code's
-- meaning is "the goods arrived", not "here is cash".
--
-- The refusal sits after the code comparison and before the code is consumed, so a
-- refusal moves nothing at all: no `delivery_code_used_at`, no no-scan penalty, no
-- settlement, no insurance release, no handoff confirmation. The row stays open and
-- stays on the captain's debt screen until a cash route closes it.
--
-- Rollback: supabase/rollback/1286_carried_shortfall_not_payable_by_code_rollback.sql
-- DEPENDENCIES.txt: 1286 requires 749 896 1256 (it patches the bodies those files leave).

-- ─────────── A0: the shapes this file patches ─────────────────────────────
DO $a0$
BEGIN
  IF to_regprocedure('public.captain_confirm_delivery_code(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '1286 A0: captain_confirm_delivery_code(uuid,text) is missing; 896 must land first';
  END IF;
  IF to_regprocedure('public.captain_confirm_remittance_qr(text)') IS NULL THEN
    RAISE EXCEPTION '1286 A0: captain_confirm_remittance_qr(text) is missing; 1256 must land first';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'driver_obligations'
                    AND column_name = 'status') THEN
    RAISE EXCEPTION '1286 A0: public.driver_obligations is not the table this file was written against';
  END IF;
END $a0$;

-- ─────────── the marker ───────────────────────────────────────────────────
-- NULL means "the delivery created this row". A timestamp means "this row was carried
-- after a settlement, and the delivery code did not create it".
ALTER TABLE public.driver_obligations
  ADD COLUMN IF NOT EXISTS carried_at timestamptz;

COMMENT ON COLUMN public.driver_obligations.carried_at IS
  'Set when the row is a shortfall carried after a settlement (1256), not the obligation the delivery created. The delivery code refuses to settle a marked row; a cash route must close it.';

-- ─────────── the rows already in that shape ───────────────────────────────
-- The marker is set where 1256 creates the row from here on, but rows created before
-- this file existed carry no marker, and a door that is only shut for future rows is
-- still a door.
--
-- The predicate is the shape 1256 creates and nothing else: an OPEN goods obligation on
-- an order that already has a non-open goods obligation. No other writer produces that
-- pair - `_record_order_settlement` inserts only when the order has no goods obligation
-- at any status (1256's own guard, added because this index stopped being strict), and
-- none of 1234's refund doors touch driver_obligations.
--
-- It marks; it never moves an amount. `carried_at` changes which door may close the row.
--
-- THE COUNT IS THE FINDING, so it is printed rather than assumed. Zero means no order on
-- this database has ever had a shortfall carried, which says something about 1256's
-- reach rather than that the backfill was unnecessary. Whoever applies this should read
-- that line.
DO $bf$
DECLARE v_n integer; v_marked integer;
BEGIN
  SELECT count(*) INTO v_n
    FROM public.driver_obligations d
   WHERE d.carried_at IS NULL
     AND d.kind = 'goods'
     AND d.status = 'open'
     AND d.ride_id IS NULL
     AND d.order_id IS NOT NULL
     AND EXISTS (SELECT 1 FROM public.driver_obligations g
                  WHERE g.order_id = d.order_id AND g.kind = 'goods' AND g.status <> 'open');
  RAISE NOTICE '1286 backfill: % open goods obligation(s) already in the carried-shortfall shape', v_n;
  IF v_n = 0 THEN
    RAISE NOTICE '1286 backfill: nothing to mark. That is a finding about 1256''s reach on this database, not a clean result.';
    RETURN;
  END IF;
  UPDATE public.driver_obligations d
     SET carried_at = d.created_at
   WHERE d.carried_at IS NULL
     AND d.kind = 'goods'
     AND d.status = 'open'
     AND d.ride_id IS NULL
     AND d.order_id IS NOT NULL
     AND EXISTS (SELECT 1 FROM public.driver_obligations g
                  WHERE g.order_id = d.order_id AND g.kind = 'goods' AND g.status <> 'open');
  SELECT count(*) INTO v_marked
    FROM public.driver_obligations d
   WHERE d.carried_at IS NOT NULL
     AND d.kind = 'goods'
     AND d.status = 'open'
     AND d.ride_id IS NULL;
  RAISE NOTICE '1286 backfill: % row(s) now carry the marker', v_marked;
END $bf$;

-- ─────────── 1256's carry insert stamps the marker ────────────────────────
-- The anchor is 1256's own carry block, character for character, and it must appear
-- exactly once in the installed body. If 1256 is not what is installed, this file stops
-- with the reason instead of patching a body it was not written against.
DO $m$
DECLARE v_def text;
  v_old constant text := $q$        IF ob.order_id IS NOT NULL THEN
          INSERT INTO public.driver_obligations (driver_id, order_id, merchant_id, kind, amount, owed_to, due_at)
          SELECT v_d, ob.order_id, v_m, 'goods', v_short, 'merchant', now() + interval '24 hours'
           WHERE NOT EXISTS (SELECT 1 FROM public.driver_obligations d
                              WHERE d.order_id = ob.order_id AND d.kind = 'goods' AND d.status = 'open')
          ON CONFLICT DO NOTHING;
        END IF;$q$;
  v_new constant text := $q$        IF ob.order_id IS NOT NULL THEN
          -- 1286: the marker. This row is a debt the delivery code must not settle:
          -- it holds cash that did not arrive, and only a cash route can close it.
          INSERT INTO public.driver_obligations (driver_id, order_id, merchant_id, kind, amount, owed_to, due_at, carried_at)
          SELECT v_d, ob.order_id, v_m, 'goods', v_short, 'merchant', now() + interval '24 hours', now()
           WHERE NOT EXISTS (SELECT 1 FROM public.driver_obligations d
                              WHERE d.order_id = ob.order_id AND d.kind = 'goods' AND d.status = 'open')
          ON CONFLICT DO NOTHING;
        END IF;$q$;
BEGIN
  v_def := pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure);
  IF (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old) <> 1 THEN
    RAISE EXCEPTION '1286: the carry insert 1256 leaves does not appear exactly once in the live captain_confirm_remittance_qr, so this file will not guess at a body it does not recognise';
  END IF;
  EXECUTE replace(v_def, v_old, v_new);
END
$m$;

-- ─────────── the delivery-code route refuses it ───────────────────────────
-- The body below is 896's, unchanged except for the refusal. Pinned by md5 and length
-- first, so a later body is refused rather than overwritten.
DO $pin$
DECLARE v_md5 text; v_len integer;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.captain_confirm_delivery_code(uuid,text)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '81b657d8a0e20d65a445a8da5228ae27' OR v_len IS DISTINCT FROM 6927 THEN
    RAISE EXCEPTION '1286 pins the captain_confirm_delivery_code body at md5 81b657d8a0e20d65a445a8da5228ae27 length 6927 (896''s, and nothing after it); the installed body is md5 % length %. Read the difference and re-pin before applying.', v_md5, v_len;
  END IF;
END $pin$;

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

  -- 1286: the code settles the obligation the delivery created. A row 1256 carried
  -- after a shortfall was settled is a different thing: it holds the cash that did not
  -- arrive, and only the routes that take cash can close it - the remittance QR, or
  -- the merchant's own confirmation. The code's meaning is "the goods arrived", not
  -- "here is cash", so it has nothing to say about a debt created after the delivery
  -- was already confirmed. Refused before the code is consumed and before the no-scan
  -- penalty, so a refusal moves nothing at all.
  IF EXISTS (SELECT 1 FROM public.driver_obligations ob
              WHERE ob.order_id = p_order_id AND ob.kind = 'goods'
                AND ob.status = 'open' AND ob.carried_at IS NOT NULL) THEN
    RETURN jsonb_build_object('ok', false,
                              'code', 'CARRIED_SHORTFALL_NOT_PAYABLE_BY_CODE',
                              'settled', false);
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

-- ─────────── postcheck ────────────────────────────────────────────────────
DO $post$
DECLARE v_src text; v_md5 text; v_len integer; v_qr text;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'driver_obligations'
                    AND column_name = 'carried_at') THEN
    RAISE EXCEPTION '1286 postcheck: driver_obligations.carried_at was not added';
  END IF;

  v_qr := pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure);
  IF position('carried_at' in v_qr) = 0 THEN
    RAISE EXCEPTION '1286 postcheck: 1256''s carry insert does not stamp the marker, so every carried row would look like one the delivery created';
  END IF;

  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public.captain_confirm_delivery_code(uuid,text)'::regprocedure;
  IF position('CARRIED_SHORTFALL_NOT_PAYABLE_BY_CODE' in v_src) = 0 THEN
    RAISE EXCEPTION '1286 postcheck: the delivery code does not refuse a carried shortfall';
  END IF;
  -- the refusal has to answer before the code is consumed, or it refuses after taking
  -- the one thing the caller cannot get back
  IF position('CARRIED_SHORTFALL_NOT_PAYABLE_BY_CODE' in v_src)
     > position('delivery_code_used_at = now()' in v_src) THEN
    RAISE EXCEPTION '1286 postcheck: the refusal is placed after the code is consumed, so it has a side effect';
  END IF;
  -- and the ordinary path must still settle: a guard that refuses everything passes a
  -- check for the refusal
  IF position('delivery_code_confirmed' in v_src) = 0
     OR position('_749_settle_obligation' in v_src) = 0 THEN
    RAISE EXCEPTION '1286 postcheck: the delivery code no longer settles an ordinary obligation';
  END IF;
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len FROM pg_proc
   WHERE oid = 'public.captain_confirm_delivery_code(uuid,text)'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'fad6812d46e61e0792ba2f61f1021797' OR v_len IS DISTINCT FROM 7871 THEN
    RAISE EXCEPTION '1286 postcheck: the installed delivery-code body is md5 % length %, not the body this file wrote (fad6812d46e61e0792ba2f61f1021797 / 7871)', v_md5, v_len;
  END IF;
  RAISE NOTICE '1286: a carried shortfall is not payable by the delivery code; the ordinary obligation still settles';
END $post$;
