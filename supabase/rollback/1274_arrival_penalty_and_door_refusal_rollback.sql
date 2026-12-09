-- 1274_arrival_penalty_and_door_refusal_rollback.sql
--
-- Puts back the four bodies exactly as 1274 found them - which is NOT the body of
-- the migration that first wrote each function. accept_ride_request comes back as
-- 217 + 706 + 1175 (a6b3b59f / 4580) and cancel_order as 503 + 652 + 655
-- (b4e561ad / 4490), because those later anchor patches are the live bodies: 706's
-- same-merchant multi-order gate, 1175's _driver_accept_state gate, 652's region
-- threading and 655's admin_has_row_permission. Restoring 217's or 503's own body
-- would delete all four - a security downgrade delivered by the undo path, which
-- is what this file did before it was corrected. driver_arrive comes back as 614
-- wrote it and the 2-arg captain_report_customer_refused as 1234 leaves it (1260eca8 /
-- 7928) - NOT as 849 first wrote it (39ef09af / 6068). 1234 rewrote that function's
-- refund path: it subtracts what the order was already credited and keeps an order
-- paid when the goods-only refund was already made. Restoring 849's body would
-- refund the same money twice and flip a paid order to refunded - a money bug
-- delivered by the undo path, the same shape as restoring 217's or 503's body.
--
-- Then it drops what 1274 added: the fee-aware 3-arg refusal report, the merchant
-- penalty table and its two functions, the five ride evidence columns, and the
-- merchant value on rides.cancelled_by.
--
-- It refuses when an installed body is not the one 1274 wrote, and it proves what
-- it restored rather than assuming it: the two anchor-patched bodies are reversed
-- and then checked against the chain-left hash, and the two bodies 1274 re-emits
-- in full are pinned by md5 and length on the way in.
--
-- Restore first, drop last: a rollback that drops and then fails leaves less than
-- it started with.
-- Agent: arrival-penalty lane

DO $drift$
DECLARE v_md5 text; v_len integer; v_def text;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.driver_arrive(uuid,uuid)'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'ff38b8c24f635e7a9a1b1107402066c2' OR v_len IS DISTINCT FROM 2203 THEN
    RAISE EXCEPTION '1274 rollback: the installed driver_arrive body is md5 % length %, not the one 1274 wrote; refusing to overwrite a body this file did not install', v_md5, v_len;
  END IF;
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.captain_report_customer_refused(uuid,text)'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'c7435759a1f1db6e941cb60fdd42d69a' OR v_len IS DISTINCT FROM 317 THEN
    RAISE EXCEPTION '1274 rollback: the installed 2-arg captain_report_customer_refused body is md5 % length %, not the one 1274 wrote; refusing to overwrite a body this file did not install', v_md5, v_len;
  END IF;
  -- No marker check for the two anchor-patched bodies here. A marker proves the
  -- insert is present; it says nothing about the body behind it, and a rollback
  -- that trusted it is how this file came to restore 217's and 503's bodies over
  -- 706/1175 and 652/655. Each restore block below checks the full installed hash
  -- before it touches anything and the full restored hash after.
END $drift$;

-- ─────────── restore the four bodies ───────────
--
-- accept_ride_request: the body the chain leaves, not 217's
-- NOT 217's body. 706 gave accept_ride_request the same-merchant multi-order gate
-- and 1175 gave it _driver_accept_state; a rollback that wrote 217's body back
-- would delete both - a security downgrade delivered by the undo path. So this
-- removes the block 1274 inserted and proves, by hash, that what is left is the
-- body the chain leaves: a6b3b59f / 4580, the same hash the forward file pins on
-- the way in. e16e97c0 / 5513 is what 1274 installs, which is the guard below.
DO $rba$
DECLARE
  v_sig constant text := 'public.accept_ride_request(uuid,uuid)';
  v_installed_md5 constant text := 'e16e97c02fde7ec7d2de3fe219554bc6';
  v_installed_len constant int := 5513;
  v_restored_md5 constant text := 'a6b3b59feda18c684d1e26b8b80d1e23';
  v_restored_len constant int := 4580;
  v_anchor constant text := $q$  UPDATE ride_requests SET status = 'accepted', responded_at = NOW()$q$;
  v_add constant text := $w$  /* 1274 A: where he was when he accepted, and how far the shop was from it. */
  UPDATE public.rides
     SET accepted_lat = COALESCE(drv.current_latitude, dl.latitude),
         accepted_lon = COALESCE(drv.current_longitude, dl.longitude),
         accepted_distance_km = CASE
           WHEN COALESCE(drv.current_latitude, dl.latitude) IS NOT NULL
            AND COALESCE(drv.current_longitude, dl.longitude) IS NOT NULL
           THEN ROUND((1.4 * public.haversine_km(
                  COALESCE(drv.current_latitude, dl.latitude)::float8,
                  COALESCE(drv.current_longitude, dl.longitude)::float8,
                  r0.pickup_latitude::float8, r0.pickup_longitude::float8))::numeric, 3)
         END
    FROM (SELECT r.pickup_latitude, r.pickup_longitude FROM public.rides r WHERE r.id = p_ride_id) r0
    LEFT JOIN public.driver_locations dl ON dl.driver_id = p_driver_id
   WHERE public.rides.id = p_ride_id;
$w$;
  v_def text;
  v_md5 text;
  v_len int;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = v_sig::regprocedure;
  IF v_md5 IS DISTINCT FROM v_installed_md5 OR v_len IS DISTINCT FROM v_installed_len THEN
    RAISE EXCEPTION '1274 rollback: accept_ride_request is md5 % length %, not the body 1274 installed (% / %); refusing to touch a body this file did not write',
      v_md5, v_len, v_installed_md5, v_installed_len;
  END IF;
  v_def := pg_get_functiondef(v_sig::regprocedure);
  EXECUTE replace(v_def, v_add || v_anchor, v_anchor);
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = v_sig::regprocedure;
  IF v_md5 IS DISTINCT FROM v_restored_md5 OR v_len IS DISTINCT FROM v_restored_len THEN
    RAISE EXCEPTION '1274 rollback: accept_ride_request came back as md5 % length %, not the chain-left body % / %; restoring an older body would delete 706 and 1175',
      v_md5, v_len, v_restored_md5, v_restored_len;
  END IF;
END $rba$;

CREATE OR REPLACE FUNCTION public.driver_arrive(p_ride_id uuid, p_driver_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  r rides%ROWTYPE;
  v_owner UUID;
BEGIN
  SELECT user_id INTO v_owner FROM drivers WHERE id = p_driver_id;
  IF v_owner IS DISTINCT FROM auth.uid() THEN
    RETURN jsonb_build_object('success', false, 'reason', 'forbidden');
  END IF;
  -- 614: a suspended or deactivated captain cannot progress a trip.
  IF NOT public._driver_operational(p_driver_id) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'driver_not_operational');
  END IF;
  SELECT * INTO r FROM rides WHERE id = p_ride_id FOR UPDATE;
  IF r.driver_id IS DISTINCT FROM p_driver_id THEN
    RETURN jsonb_build_object('success', false, 'reason', 'not_your_ride');
  END IF;
  IF r.status <> 'matched' THEN
    RETURN jsonb_build_object('success', false, 'reason', 'invalid_transition');
  END IF;
  UPDATE rides SET status = 'arrived', arrived_at = NOW(),
    driver_arrived_confirmed = true WHERE id = p_ride_id;
  INSERT INTO trip_events (ride_id, event_type, actor) VALUES (p_ride_id, 'driver_arrived', 'driver');
  RETURN jsonb_build_object('success', true, 'status', 'arrived');
END;
$function$;

REVOKE ALL ON FUNCTION public.driver_arrive(p_ride_id uuid, p_driver_id uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.driver_arrive(p_ride_id uuid, p_driver_id uuid) TO authenticated, postgres, service_role;

-- ─────────── restore cancel_order to the body the chain left ────────────────
-- NOT 503's body. 652 threaded the row's region into both ORDER_CANCEL calls and
-- 655 replaced them with admin_has_row_permission, which is the NULL-region
-- unscoped-grant ruling; a rollback that wrote 503's body back would revert that
-- ruling inside the cancel path. Same shape as the block above: remove 1274's
-- insert, then prove the result is the chain-left body (d27b06ea / 4818).
DO $rbc$
DECLARE
  v_sig constant text := 'public.cancel_order(uuid,text)';
  v_installed_md5 constant text := 'd27b06ea3cc143580385d4b2719958e5';
  v_installed_len constant int := 4818;
  v_restored_md5 constant text := 'b4e561ad9eb7b66bd6f9fabbaa81b6e0';
  v_restored_len constant int := 4490;
  v_anchor constant text := $q$    if v_order.status = 'delivering' then
      return jsonb_build_object('ok', false, 'code', 'OUT_FOR_DELIVERY', 'status', v_order.status);
    end if;$q$;
  v_add constant text := $w$    /* 1274 C */
    if exists (select 1 from public.rides r
                where r.order_id = v_order.id
                  and r.arrived_at is not null
                  and r.status in ('arrived', 'inTrip')) then
      return jsonb_build_object('ok', false, 'code', 'CAPTAIN_ARRIVED', 'status', v_order.status);
    end if;
$w$;
  v_def text;
  v_md5 text;
  v_len int;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = v_sig::regprocedure;
  IF v_md5 IS DISTINCT FROM v_installed_md5 OR v_len IS DISTINCT FROM v_installed_len THEN
    RAISE EXCEPTION '1274 rollback: cancel_order is md5 % length %, not the body 1274 installed (% / %); refusing to touch a body this file did not write',
      v_md5, v_len, v_installed_md5, v_installed_len;
  END IF;
  v_def := pg_get_functiondef(v_sig::regprocedure);
  EXECUTE replace(v_def, v_anchor || E'\n' || v_add, v_anchor);
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = v_sig::regprocedure;
  IF v_md5 IS DISTINCT FROM v_restored_md5 OR v_len IS DISTINCT FROM v_restored_len THEN
    RAISE EXCEPTION '1274 rollback: cancel_order came back as md5 % length %, not the chain-left body % / %; restoring an older body would revert 652 and 655',
      v_md5, v_len, v_restored_md5, v_restored_len;
  END IF;
END $rbc$;

CREATE OR REPLACE FUNCTION public.captain_report_customer_refused(p_order_id uuid,
  p_note text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_order public.orders%rowtype;
  v_ride uuid;
  v_driver uuid;
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
  v_fee numeric := 0;
  v_refund numeric := 0;
  v_already numeric := 0;
  v_credited numeric := 0;
  v_paid boolean := false;
  v_incident uuid;
  v_credit jsonb;
  v_existing uuid;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  IF p_order_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_REQUEST');
  END IF;
  IF v_note IS NOT NULL AND char_length(v_note) > 300 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOTE_TOO_LONG', 'max', 300);
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;

  -- Only the captain carrying this order may report it. The shared finalizer
  -- clears orders.driver_id when it closes the order, so a second tap from the
  -- same captain arrives with no driver left on the order: the incident's own
  -- reporter is what authorizes that repeat, and nobody else gets it.
  v_driver := v_order.driver_id;
  IF v_driver IS NULL OR NOT EXISTS (
       SELECT 1 FROM public.drivers d
        WHERE d.user_id = v_uid AND d.id = v_driver) THEN
    SELECT i.id INTO v_existing
      FROM public.delivery_incidents i
     WHERE i.order_id = p_order_id AND i.kind = 'customer_refused'
       AND i.reporter_user_id = v_uid
     LIMIT 1;
    IF v_existing IS NOT NULL THEN
      RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_REPORTED',
                                'duplicate', true, 'incident_id', v_existing,
                                'status', v_order.status);
    END IF;
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;

  SELECT r.id INTO v_ride
    FROM public.rides r
   WHERE r.order_id = p_order_id
   ORDER BY r.created_at DESC
   LIMIT 1;
  IF v_ride IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_RIDE');
  END IF;

  -- Idempotent: a second tap answers the first report instead of paying twice.
  SELECT i.id INTO v_existing
    FROM public.delivery_incidents i
   WHERE i.order_id = p_order_id AND i.kind = 'customer_refused'
   LIMIT 1;
  IF v_existing IS NOT NULL THEN
    RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_REPORTED',
                              'duplicate', true, 'incident_id', v_existing,
                              'status', v_order.status);
  END IF;

  IF v_order.status IN ('delivered', 'cancelled') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_REFUSABLE', 'status', v_order.status);
  END IF;
  IF v_order.status <> 'delivering' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE', 'status', v_order.status);
  END IF;

  -- The customer's scan is the only proof of delivery. If it already happened,
  -- the delivery happened: this path must not close the order as a refusal.
  IF EXISTS (SELECT 1 FROM public.delivery_handoff_challenges c
              WHERE c.ride_id = v_ride AND c.stage = 'dropoff'
                AND c.verified_at IS NOT NULL) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'DELIVERY_PROVEN',
                              'status', v_order.status);
  END IF;

  v_fee := greatest(coalesce(v_order.delivery_fee, 0), 0);
  v_refund := greatest(coalesce(v_order.total_amount, 0) - v_fee, 0);
  v_paid := v_order.payment_status = 'paid';

  INSERT INTO public.delivery_incidents
    (ride_id, order_id, reporter_user_id, reporter_role, kind, note, status)
  VALUES (v_ride, p_order_id, v_uid, 'driver', 'customer_refused',
          coalesce(v_note, 'Customer did not take the delivery'), 'open')
  RETURNING id INTO v_incident;

  -- The goods do not come back to the shop's shelf: they left with the captain.
  -- So no restock, and no automatic refund: the delivery fee stays behind.
  -- The return of the goods to the shop is not modelled yet (no return trip, no
  -- restock, no shop credit): that absence is a known gap, not an oversight.
  --
  -- Both sides record the cause as the customer, the ride included: a report
  -- that counts a captain's cancellation rate must not charge him for a
  -- customer's refusal, and he is the one person in this flow who did nothing
  -- wrong.
  PERFORM public._finalize_order_cancel(
    p_order_id, 'customer',
    coalesce(v_note, 'Customer did not take the delivery'),
    false, false, true, 'customer');

  -- 1229: what is still owed after every door's refunds, under this path's
  -- own ceiling - it keeps the delivery fee, so it can refund at most
  -- total - fee. The cap is summed over the order; the duplicate guard is per
  -- wallet, because 558:57's uniqueness key (user_id, type, reference_id) is
  -- one row per customer per order and a row another customer holds cannot
  -- collide with this one. When this customer's row exists this path credits
  -- nothing and says so instead of reporting a refund.
  v_already := public._order_refund_credited(p_order_id);
  v_refund := greatest(round(coalesce(v_order.total_amount, 0) - v_fee - v_already, 2), 0);
  IF v_paid AND v_refund > 0 AND v_order.user_id IS NULL THEN
    -- The same state the cancel documents: no path produces it, a legacy row
    -- can still be one, and the money stays visibly owed rather than the
    -- captain's report failing on an order he cannot close. Nothing is
    -- credited, and 'refunded' below reports 0.
    PERFORM public.write_audit(
      'REFUND_OWED_NO_CUSTOMER', 'orders', p_order_id::text,
      jsonb_build_object('reason', 'customer_refused', 'amount_owed', v_refund));
  ELSIF v_paid AND v_refund > 0
     AND NOT EXISTS (SELECT 1
                       FROM public.wallet_transactions wt
                       JOIN public.wallets w ON w.id = wt.wallet_id
                      WHERE wt.reference_type = 'refund' AND wt.reference_id = p_order_id
                        AND wt.type = 'credit'
                        AND w.user_id = v_order.user_id) THEN
    PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);
    v_credit := public._wallet_credit(
      p_user_id := v_order.user_id,
      p_amount := v_refund,
      p_description := 'Refund for order ' || p_order_id::text
                       || ' not taken (delivery fee ' || v_fee::text || ' kept)',
      p_reference_type := 'refund',
      p_reference_id := p_order_id
    );
    IF coalesce((v_credit ->> 'ok')::boolean, false) IS NOT TRUE
       OR coalesce((v_credit ->> 'duplicate')::boolean, false) THEN
      RAISE EXCEPTION 'REFUND_CREDIT_FAILED: %', v_credit;
    END IF;
    v_credited := v_refund;
    v_already := round(v_already + v_refund, 2);
    -- 1229: refunded only when the customer has everything except the fee.
    IF v_already >= round(coalesce(v_order.total_amount, 0) - v_fee, 2) THEN
      UPDATE public.orders
         SET payment_status = 'refunded', updated_at = now()
       WHERE id = p_order_id;
    END IF;
  END IF;

  -- The captain is paid the fee by the platform, and it is a ledger row so the
  -- cost can be totalled: SUM(amount) over this type is what the platform bore.
  IF v_fee > 0 THEN
    INSERT INTO public.driver_earnings
      (driver_id, ride_id, order_id, type, amount, currency, description)
    VALUES (v_driver, v_ride, p_order_id, 'cancellation_compensation', v_fee, 'EGP',
            'Platform-borne trip compensation: the customer did not take the delivery (order '
            || left(p_order_id::text, 8) || ')');
  END IF;

  RETURN jsonb_build_object(
    'ok', true, 'code', 'OK', 'status', 'cancelled',
    'incident_id', v_incident,
    'fee_collected', v_paid,
    'refunded', v_credited,
    'delivery_fee_kept', case when v_paid then v_fee else 0 end,
    'captain_compensation', v_fee,
    'driver_id', v_driver);
END;
$function$;

REVOKE ALL ON FUNCTION public.captain_report_customer_refused(p_order_id uuid,
  p_note text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.captain_report_customer_refused(p_order_id uuid,
  p_note text) TO authenticated, postgres, service_role;

-- ─────────── the constraint back to the values 849 set ───────────
ALTER TABLE public.rides DROP CONSTRAINT IF EXISTS rides_cancelled_by_check;
ALTER TABLE public.rides ADD CONSTRAINT rides_cancelled_by_check
  CHECK ((cancelled_by = ANY (ARRAY['rider'::text, 'driver'::text, 'system'::text,
                                    'admin'::text, 'customer'::text])));

-- ─────────── drop what 1274 added ───────────
DROP FUNCTION IF EXISTS public.captain_report_customer_refused(uuid, text, boolean);
DROP FUNCTION IF EXISTS public.merchant_cancel_order_after_arrival(uuid, text);
DROP FUNCTION IF EXISTS public.merchant_my_penalties(integer);
DROP TABLE IF EXISTS public.merchant_penalties;
ALTER TABLE public.rides
  DROP COLUMN IF EXISTS arrival_location_verified,
  DROP COLUMN IF EXISTS arrival_distance_m,
  DROP COLUMN IF EXISTS accepted_distance_km,
  DROP COLUMN IF EXISTS accepted_lon,
  DROP COLUMN IF EXISTS accepted_lat;

-- ─────────── postcheck: the pre-state came back ───────────
DO $post$
DECLARE v_n integer; v_md5 text; v_len integer;
BEGIN
  SELECT count(*) INTO v_n FROM information_schema.columns
   WHERE table_schema = 'public' AND table_name = 'rides'
     AND column_name IN ('accepted_lat','accepted_lon','accepted_distance_km',
                         'arrival_distance_m','arrival_location_verified');
  IF v_n <> 0 THEN
    RAISE EXCEPTION '1274 rollback postcheck: % ride evidence column(s) are still present', v_n;
  END IF;
  IF to_regclass('public.merchant_penalties') IS NOT NULL THEN
    RAISE EXCEPTION '1274 rollback postcheck: merchant_penalties is still present';
  END IF;
  IF to_regprocedure('public.captain_report_customer_refused(uuid,text,boolean)') IS NOT NULL THEN
    RAISE EXCEPTION '1274 rollback postcheck: the 3-arg refusal report is still present';
  END IF;
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.captain_report_customer_refused(uuid,text)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '1260eca8284cfbf61708b88f71557887' OR v_len IS DISTINCT FROM 7928 THEN
    RAISE EXCEPTION '1274 rollback postcheck: the 2-arg captain_report_customer_refused came back as md5 % length %, not the body 1234 leaves (1260eca8 / 7928)',
      v_md5, v_len;
  END IF;
  IF position('1274' in pg_get_functiondef(to_regprocedure('public.accept_ride_request(uuid,uuid)'))) > 0 THEN
    RAISE EXCEPTION '1274 rollback postcheck: accept_ride_request still carries a 1274 marker';
  END IF;
  IF position('1274' in pg_get_functiondef(to_regprocedure('public.cancel_order(uuid,text)'))) > 0 THEN
    RAISE EXCEPTION '1274 rollback postcheck: cancel_order still carries a 1274 marker';
  END IF;
END $post$;
