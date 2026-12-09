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
-- wrote it. It does NOT restore the 2-arg captain_report_customer_refused: 1274 no
-- longer replaces that body, so the rollback must not touch it, and the postcheck
-- proves it is still 1234's (1260eca8 / 7928) rather than restoring over it.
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
