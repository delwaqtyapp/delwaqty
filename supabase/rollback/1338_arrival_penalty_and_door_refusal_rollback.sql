-- 1338_arrival_penalty_and_door_refusal_rollback.sql
--
-- Puts back the four bodies exactly as 1338 found them - which is NOT the body of
-- the migration that first wrote each function. accept_ride_request comes back as
-- 217 + 706 + 1175 (a6b3b59f / 4580) and cancel_order as 503 + 652 + 655
-- (b4e561ad / 4490), because those later anchor patches are the live bodies: 706's
-- same-merchant multi-order gate, 1175's _driver_accept_state gate, 652's region
-- threading and 655's admin_has_row_permission. Restoring 217's or 503's own body
-- would delete all four - a security downgrade delivered by the undo path, which
-- is what this file did before it was corrected. driver_arrive comes back as 614
-- wrote it. It DOES restore the 2-arg captain_report_customer_refused to 1234's
-- body (1260eca8 / 7928), because 1338 replaces that body: the 2-arg path must not
-- pay the fee, and it records the fee collection as unrecorded. The restore is
-- pinned to the body 1338 installed (5ce33def / 7978), so an undo cannot overwrite
-- a body it did not write.
--
-- Then it drops what 1338 added: the fee-aware 3-arg refusal report, the fee
-- collection column on delivery_incidents, the merchant
-- penalty table and its six functions (the cancel, the merchant's list, the
-- acknowledgement and objection doors, the captain's claim list, and the
-- execution helper behind them), the five ride evidence columns, and the
-- merchant value on rides.cancelled_by.
--
-- It refuses when an installed body is not the one 1338 wrote, and it proves what
-- it restored rather than assuming it: the two anchor-patched bodies are reversed
-- and then checked against the chain-left hash, and the two bodies 1338 re-emits
-- in full are pinned by md5 and length on the way in.
--
-- 1339 lands on top of this file, and it is detected first, before anything is
-- restored. The drops below refuse a 3-arg body that is not 1338's, but by the
-- time they are reached four bodies have already been reverted, so on a
-- 1339-landed database this undo would do most of its work and then fail. Inside
-- the runner's single transaction that was harmless; invoked outside one it left
-- a database that is neither 1338 nor 1339. A guard whose protection depends on
-- how the file is invoked is not a guard, so the precondition is the first
-- statement in the file.
--
-- Restore first, drop last: a rollback that drops and then fails leaves less than
-- it started with.
--
-- Fail closed after ordinary use (security HOLD on #1613, finding 4): one
-- merchant cancellation writes rides.cancelled_by = 'merchant', so restoring
-- the 849 constraint without that value used to fail mid-file, after bodies
-- had already been restored - and the drops below would have destroyed
-- merchant_penalties (outstanding debts, while the captain's 15 stays
-- credited) and refusal_fee_collection with no guard and no archive. The
-- data guard is therefore the second statement in the file, before anything
-- is restored or dropped: if any row this file would destroy or strand
-- exists, it refuses loudly with the counts and changes nothing. The rows
-- are preserved in place; archiving/exporting them and settling or writing
-- off the debts is an operator decision this file does not make silently.
-- Agent: arrival-penalty lane

-- 1339's rollback has to run first, and this is where that is decided. 1339 patches
-- the 3-arg refusal report in place and adds two objects this file names nowhere
-- (the merchant_penalties_outstanding view and _merchant_penalty_debit), so either
-- is proof it has landed.
DO $pre$
DECLARE v_md5 text; v_len integer;
BEGIN
  -- 1384 lands on top of 1339, and it is detected first, before anything is
  -- restored: it patches merchant_cancel_order_after_arrival in place and
  -- re-emits four bodies this file pins by md5 on the way in, so on a
  -- 1384-landed database this undo would restore most bodies and then
  -- refuse at a pin - the half-undone state the 1339 detection exists to
  -- prevent, one layer up. 1384's sweep is proof it has landed.
  IF EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
              WHERE n.nspname = 'public' AND p.proname = '_merchant_penalty_ack_sweep') THEN
    RAISE EXCEPTION '1338 rollback: 1384 is still installed (_merchant_penalty_ack_sweep); run 1384''s rollback first';
  END IF;
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = to_regprocedure('public.captain_report_customer_refused(uuid,text,boolean)');
  IF v_md5 IS NULL THEN
    -- Absent splits in two, because "1338 is not applied" is a lie about a database
    -- where half of it is: the action (refuse) is the same, but the sentence decides
    -- what an operator goes looking for in a money rollback.
    IF to_regclass('public.merchant_penalties') IS NULL THEN
      RAISE EXCEPTION '1338 rollback: neither merchant_penalties nor the 3-arg refusal report is installed, so 1338 is not applied; there is nothing to undo';
    END IF;
    RAISE EXCEPTION '1338 rollback: merchant_penalties is installed but the 3-arg refusal report is missing, so 1338 is only partly applied - the missing part is captain_report_customer_refused(uuid,text,boolean); refusing to finish an undo whose other half is gone';
  END IF;
  IF v_md5 IS DISTINCT FROM 'a5937e2bfa458e31938ee7e3867689a7' OR v_len IS DISTINCT FROM 12312 THEN
    RAISE EXCEPTION '1338 rollback: the installed 3-arg refusal report is md5 % length %, not the body 1338 wrote (a5937e2b / 12312); 1339 patches that body in place, so run 1339''s rollback first', v_md5, v_len;
  END IF;
  IF to_regclass('public.merchant_penalties_outstanding') IS NOT NULL
     OR EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
                 WHERE n.nspname = 'public' AND p.proname = '_merchant_penalty_debit') THEN
    RAISE EXCEPTION '1338 rollback: 1339 is still installed (merchant_penalties_outstanding or _merchant_penalty_debit); run 1339''s rollback first';
  END IF;
END $pre$;

-- The data guard: refuse before restoring or dropping anything if ordinary
-- use has written rows this undo would destroy or strand.
DO $data_guard$
DECLARE
  v_merchant_cancelled bigint := 0;
  v_penalties bigint := 0;
  v_penalties_outstanding bigint := 0;
  v_penalties_undecided bigint := 0;
  v_collection bigint := 0;
  v_evidence bigint := 0;
BEGIN
  SELECT count(*) INTO v_merchant_cancelled
    FROM public.rides WHERE cancelled_by = 'merchant';
  IF to_regclass('public.merchant_penalties') IS NOT NULL THEN
    SELECT count(*), count(*) FILTER (WHERE state = 'outstanding'),
           count(*) FILTER (WHERE state IN ('pending_ack', 'disputed'))
      INTO v_penalties, v_penalties_outstanding, v_penalties_undecided
      FROM public.merchant_penalties;
  END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public' AND table_name = 'delivery_incidents'
                AND column_name = 'refusal_fee_collection') THEN
    SELECT count(*) INTO v_collection
      FROM public.delivery_incidents WHERE refusal_fee_collection IS NOT NULL;
  END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public' AND table_name = 'rides'
                AND column_name = 'accepted_distance_km') THEN
    -- Only true evidence counts. arrival_location_verified is NOT NULL
    -- DEFAULT false, so `IS NOT NULL` counted every ride in the system as
    -- evidence and this rollback could never run on a system that has
    -- rides (code-review HOLD H6 on #1899).
    SELECT count(*) INTO v_evidence
      FROM public.rides
     WHERE accepted_lat IS NOT NULL OR accepted_lon IS NOT NULL
        OR accepted_distance_km IS NOT NULL OR arrival_distance_m IS NOT NULL
        OR arrival_location_verified = true;
  END IF;
  IF v_merchant_cancelled > 0 OR v_penalties > 0 OR v_collection > 0 OR v_evidence > 0 THEN
    RAISE EXCEPTION '1338 rollback: refusing before changing anything - ordinary use has written data this undo would destroy or strand: % ride(s) cancelled_by=''merchant'' (the restored constraint has no such value), % merchant_penalties row(s) (% outstanding, % still pending or disputed; dropping the table would erase the debt while the captain''s credit stays, and would strand claims no merchant or admin has decided), % delivery_incidents row(s) with a recorded refusal_fee_collection, % ride(s) with arrival/acceptance evidence. Archive/export and settle or write off these rows first, then re-run; nothing has been restored or dropped.',
      v_merchant_cancelled, v_penalties, v_penalties_outstanding, v_penalties_undecided, v_collection, v_evidence;
  END IF;
END $data_guard$;

DO $drift$
DECLARE v_md5 text; v_len integer; v_def text;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.driver_arrive(uuid,uuid)'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'e9ba6d4b947bcc05db2eeac0505aa7a9' OR v_len IS DISTINCT FROM 2282 THEN
    RAISE EXCEPTION '1338 rollback: the installed driver_arrive body is md5 % length %, not the one 1338 wrote; refusing to overwrite a body this file did not install', v_md5, v_len;
  END IF;
END $drift$;

-- ─────────── restore the four bodies ───────────
--
-- accept_ride_request: the body the chain leaves, not 217's
-- NOT 217's body. 706 gave accept_ride_request the same-merchant multi-order gate
-- and 1175 gave it _driver_accept_state; a rollback that wrote 217's body back
-- would delete both - a security downgrade delivered by the undo path. So this
-- removes the block 1338 inserted and proves, by hash, that what is left is the
-- body the chain leaves: a6b3b59f / 4580, the same hash the forward file pins on
-- the way in. 9d82e537 / 5513 is what 1338 installs, which is the guard below.
DO $rba$
DECLARE
  v_sig constant text := 'public.accept_ride_request(uuid,uuid)';
  v_installed_md5 constant text := '9d82e537e8844f56ad3471fcc8e440bc';
  v_installed_len constant int := 5513;
  v_restored_md5 constant text := 'a6b3b59feda18c684d1e26b8b80d1e23';
  v_restored_len constant int := 4580;
  v_anchor constant text := $q$  UPDATE ride_requests SET status = 'accepted', responded_at = NOW()$q$;
  v_add constant text := $w$  /* 1338 A: where he was when he accepted, and how far the shop was from it. */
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
    RAISE EXCEPTION '1338 rollback: accept_ride_request is md5 % length %, not the body 1338 installed (% / %); refusing to touch a body this file did not write',
      v_md5, v_len, v_installed_md5, v_installed_len;
  END IF;
  v_def := pg_get_functiondef(v_sig::regprocedure);
  EXECUTE replace(v_def, v_add || v_anchor, v_anchor);
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = v_sig::regprocedure;
  IF v_md5 IS DISTINCT FROM v_restored_md5 OR v_len IS DISTINCT FROM v_restored_len THEN
    RAISE EXCEPTION '1338 rollback: accept_ride_request came back as md5 % length %, not the chain-left body % / %; restoring an older body would delete 706 and 1175',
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

-- The restored body is asserted, not assumed. 614's driver_arrive is a known value
-- (a7b602b6 / 1077) and it is the same value 1338's own patch block pins on the way
-- in (1338:151-153). Without this line the restore above is a literal nobody checks.
DO $rbd$
DECLARE v_md5 text; v_len integer;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.driver_arrive(uuid,uuid)'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'a7b602b63d49649cd1b9933b96cd9e4d' OR v_len IS DISTINCT FROM 1077 THEN
    RAISE EXCEPTION '1338 rollback: driver_arrive came back as md5 % length %, not the body 614 leaves (a7b602b6 / 1077)', v_md5, v_len;
  END IF;
END $rbd$;

-- ─────────── restore cancel_order to the body the chain left ────────────────
-- NOT 503's body. 652 threaded the row's region into both ORDER_CANCEL calls and
-- 655 replaced them with admin_has_row_permission, which is the NULL-region
-- unscoped-grant ruling; a rollback that wrote 503's body back would revert that
-- ruling inside the cancel path. Same shape as the block above: remove 1338's
-- insert, then prove the result is the chain-left body (b4e561ad / 4490).
DO $rbc$
DECLARE
  v_sig constant text := 'public.cancel_order(uuid,text)';
  v_installed_md5 constant text := 'c9bdd28cc06f7bf5e42940e51d061a5b';
  v_installed_len constant int := 5277;
  v_restored_md5 constant text := 'b4e561ad9eb7b66bd6f9fabbaa81b6e0';
  v_restored_len constant int := 4490;
  v_anchor constant text := $q$    if v_order.status = 'delivering' then
      return jsonb_build_object('ok', false, 'code', 'OUT_FOR_DELIVERY', 'status', v_order.status);
    end if;$q$;
  v_add constant text := $w$    /* 1338 C */
    -- The rides are locked before arrival is read: driver_arrive takes the
    -- ride row FOR UPDATE, so locking here serialises this cancel against an
    -- arrival in flight. A plain EXISTS read 'matched', the arrival then
    -- committed, and the finalizer cancelled a ride that had arrived - with a
    -- refund - because nothing made the two wait for each other.
    perform 1 from public.rides r
     where r.order_id = v_order.id
     for update;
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
    RAISE EXCEPTION '1338 rollback: cancel_order is md5 % length %, not the body 1338 installed (% / %); refusing to touch a body this file did not write',
      v_md5, v_len, v_installed_md5, v_installed_len;
  END IF;
  v_def := pg_get_functiondef(v_sig::regprocedure);
  EXECUTE replace(v_def, v_anchor || E'\n' || v_add, v_anchor);
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = v_sig::regprocedure;
  IF v_md5 IS DISTINCT FROM v_restored_md5 OR v_len IS DISTINCT FROM v_restored_len THEN
    RAISE EXCEPTION '1338 rollback: cancel_order came back as md5 % length %, not the chain-left body % / %; restoring an older body would revert 652 and 655',
      v_md5, v_len, v_restored_md5, v_restored_len;
  END IF;
END $rbc$;


-- ─────────── the 2-arg refusal report goes back to 1234's body ────────────
-- 1338 replaces it (it must not pay, and it must record the third state), so the
-- undo restores the body the chain leaves, pinned to the body 1338 installed.
DO $r2pin$
DECLARE v_md5 text; v_len integer;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.captain_report_customer_refused(uuid,text)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '5ce33defba6b7e229cd0595197799c09' OR v_len IS DISTINCT FROM 7978 THEN
    RAISE EXCEPTION '1338 rollback: the installed 2-arg captain_report_customer_refused body is md5 % length %, not the one 1338 wrote; refusing to overwrite a body this file did not install', v_md5, v_len;
  END IF;
END $r2pin$;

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

REVOKE ALL ON FUNCTION public.captain_report_customer_refused(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.captain_report_customer_refused(uuid, text) TO authenticated, postgres, service_role;

ALTER TABLE public.delivery_incidents
  DROP CONSTRAINT IF EXISTS delivery_incidents_refusal_fee_collection_check;

ALTER TABLE public.delivery_incidents
  DROP COLUMN IF EXISTS refusal_fee_collection;

-- ─────────── the constraint back to the values 849 set ───────────
-- Including any value still in use: the data guard above already refuses
-- while a 'merchant' row exists, so this is defence in depth - if a row
-- appears between the guard and here, the restored constraint keeps
-- 'merchant' rather than failing mid-file on live data.
DO $constraint$
BEGIN
  ALTER TABLE public.rides DROP CONSTRAINT IF EXISTS rides_cancelled_by_check;
  IF EXISTS (SELECT 1 FROM public.rides WHERE cancelled_by = 'merchant') THEN
    ALTER TABLE public.rides ADD CONSTRAINT rides_cancelled_by_check
      CHECK ((cancelled_by = ANY (ARRAY['rider'::text, 'driver'::text, 'system'::text,
                                        'admin'::text, 'customer'::text, 'merchant'::text])));
    RAISE WARNING '1338 rollback: rides_cancelled_by_check restored WITH ''merchant'' because rows still carry it';
  ELSE
    ALTER TABLE public.rides ADD CONSTRAINT rides_cancelled_by_check
      CHECK ((cancelled_by = ANY (ARRAY['rider'::text, 'driver'::text, 'system'::text,
                                        'admin'::text, 'customer'::text])));
  END IF;
END $constraint$;

-- ─────────── drop what 1338 added ───────────
-- ─────────── refuse to drop a body this file did not leave ───────────
-- The drops below were unpinned, and DROP FUNCTION IF EXISTS does not care whose
-- body it removes. For the 3-arg that is not cosmetic: 1339 patches that body in
-- place and this file names 1339 nowhere, so running this undo on a database where
-- 1339 has landed would delete 1339's work and report success. Each drop is now
-- preceded by the hash of the body 1338 leaves; a body that is absent is skipped,
-- which keeps the IF EXISTS behaviour without making the drop blind.
DO $drops$
DECLARE v_md5 text; v_len integer;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = to_regprocedure('public.captain_report_customer_refused(uuid,text,boolean)');
  IF v_md5 IS NOT NULL AND (v_md5 IS DISTINCT FROM 'a5937e2bfa458e31938ee7e3867689a7' OR v_len IS DISTINCT FROM 12312) THEN
    RAISE EXCEPTION '1338 rollback: captain_report_customer_refused(uuid,text,boolean) is md5 % length %, not the body 1338 left (a5937e2b / 12312); refusing to drop a body this file did not write', v_md5, v_len;
  END IF;

  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = to_regprocedure('public.merchant_cancel_order_after_arrival(uuid,text)');
  IF v_md5 IS NOT NULL AND (v_md5 IS DISTINCT FROM 'a72cc2408a3fd935178da5b59ca82aa7' OR v_len IS DISTINCT FROM 6759) THEN
    RAISE EXCEPTION '1338 rollback: merchant_cancel_order_after_arrival(uuid,text) is md5 % length %, not the body 1338 left (a72cc240 / 6759); refusing to drop a body this file did not write', v_md5, v_len;
  END IF;

  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = to_regprocedure('public.merchant_my_penalties(integer)');
  IF v_md5 IS NOT NULL AND (v_md5 IS DISTINCT FROM '8ff1c30bddb372d922588336ad12021a' OR v_len IS DISTINCT FROM 706) THEN
    RAISE EXCEPTION '1338 rollback: merchant_my_penalties(integer) is md5 % length %, not the body 1338 left (8ff1c30b / 706); refusing to drop a body this file did not write', v_md5, v_len;
  END IF;

  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = to_regprocedure('public.merchant_ack_merchant_penalty(uuid)');
  IF v_md5 IS NOT NULL AND (v_md5 IS DISTINCT FROM '7e05a3be4f20b8436232e186ebadecb3' OR v_len IS DISTINCT FROM 1700) THEN
    RAISE EXCEPTION '1338 rollback: merchant_ack_merchant_penalty(uuid) is md5 % length %, not the body 1338 left (7e05a3be / 1700); refusing to drop a body this file did not write', v_md5, v_len;
  END IF;

  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = to_regprocedure('public.merchant_object_merchant_penalty(uuid,text)');
  IF v_md5 IS NOT NULL AND (v_md5 IS DISTINCT FROM '212d0de072741de37058bc86c9379219' OR v_len IS DISTINCT FROM 2859) THEN
    RAISE EXCEPTION '1338 rollback: merchant_object_merchant_penalty(uuid,text) is md5 % length %, not the body 1338 left (212d0de0 / 2859); refusing to drop a body this file did not write', v_md5, v_len;
  END IF;

  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = to_regprocedure('public.captain_my_penalty_claims(integer)');
  IF v_md5 IS NOT NULL AND (v_md5 IS DISTINCT FROM '9fa6264d0cd1f380fe1200398b458892' OR v_len IS DISTINCT FROM 528) THEN
    RAISE EXCEPTION '1338 rollback: captain_my_penalty_claims(integer) is md5 % length %, not the body 1338 left (9fa6264d / 528); refusing to drop a body this file did not write', v_md5, v_len;
  END IF;

  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = to_regprocedure('public._execute_merchant_penalty(uuid,uuid,text,text)');
  IF v_md5 IS NOT NULL AND (v_md5 IS DISTINCT FROM '0df4a4e5a3943a767b1606113f5f624b' OR v_len IS DISTINCT FROM 6279) THEN
    RAISE EXCEPTION '1338 rollback: _execute_merchant_penalty(uuid,uuid,text,text) is md5 % length %, not the body 1338 left (0df4a4e5 / 6279); refusing to drop a body this file did not write', v_md5, v_len;
  END IF;
END $drops$;

DROP FUNCTION IF EXISTS public.captain_report_customer_refused(uuid, text, boolean);
DROP FUNCTION IF EXISTS public.merchant_cancel_order_after_arrival(uuid, text);
DROP FUNCTION IF EXISTS public.merchant_my_penalties(integer);
DROP FUNCTION IF EXISTS public.merchant_ack_merchant_penalty(uuid);
DROP FUNCTION IF EXISTS public.merchant_object_merchant_penalty(uuid, text);
DROP FUNCTION IF EXISTS public.captain_my_penalty_claims(integer);
DROP FUNCTION IF EXISTS public._execute_merchant_penalty(uuid, uuid, text, text);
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
    RAISE EXCEPTION '1338 rollback postcheck: % ride evidence column(s) are still present', v_n;
  END IF;
  IF to_regclass('public.merchant_penalties') IS NOT NULL THEN
    RAISE EXCEPTION '1338 rollback postcheck: merchant_penalties is still present';
  END IF;
  IF to_regprocedure('public.captain_report_customer_refused(uuid,text,boolean)') IS NOT NULL THEN
    RAISE EXCEPTION '1338 rollback postcheck: the 3-arg refusal report is still present';
  END IF;
  IF to_regprocedure('public.merchant_ack_merchant_penalty(uuid)') IS NOT NULL
     OR to_regprocedure('public.merchant_object_merchant_penalty(uuid,text)') IS NOT NULL
     OR to_regprocedure('public.captain_my_penalty_claims(integer)') IS NOT NULL
     OR to_regprocedure('public._execute_merchant_penalty(uuid,uuid,text,text)') IS NOT NULL THEN
    RAISE EXCEPTION '1338 rollback postcheck: a penalty acknowledgement door is still present';
  END IF;
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.captain_report_customer_refused(uuid,text)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '1260eca8284cfbf61708b88f71557887' OR v_len IS DISTINCT FROM 7928 THEN
    RAISE EXCEPTION '1338 rollback postcheck: the 2-arg captain_report_customer_refused came back as md5 % length %, not the body 1234 leaves (1260eca8 / 7928)',
      v_md5, v_len;
  END IF;
  IF position('1338' in pg_get_functiondef(to_regprocedure('public.accept_ride_request(uuid,uuid)'))) > 0 THEN
    RAISE EXCEPTION '1338 rollback postcheck: accept_ride_request still carries a 1338 marker';
  END IF;
  IF position('1338' in pg_get_functiondef(to_regprocedure('public.cancel_order(uuid,text)'))) > 0 THEN
    RAISE EXCEPTION '1338 rollback postcheck: cancel_order still carries a 1338 marker';
  END IF;
END $post$;
