-- 780: a delivery closed without the customer's code is visible to an admin and
-- explained to the customer.
--
-- The hole: complete_delivery_no_code() (614) sets proof_method =
-- 'photo_no_code' with a reason and returns flagged=true to the captain who
-- called it, and then nothing. No notification reaches the customer, and there
-- is no admin view of flagged completions, so a captain who repeatedly skips
-- the code is invisible unless somebody queries rides by hand.
--
-- Merchant visibility already exists (get_merchant_deliveries is SELECT * FROM
-- rides and carries proof_method, no_code_reason, delivery_proof_url), so this
-- migration does not touch it.
--
-- Two parts:
--   1. the customer is told how the delivery was closed, at the moment it is
--      closed, with the captain's reason;
--   2. admin_flagged_no_code_completions() lists flagged completions over a
--      period and counts them per captain, so a repeat offender is visible.
--
-- No top-level BEGIN/COMMIT (the applier wraps the batch).

-- ------------------------------------------------------------------ preflight --
DO $g780$
DECLARE
  v_def text;
BEGIN
  IF to_regprocedure('public.complete_delivery_no_code(uuid,uuid,text,text,numeric)') IS NULL THEN
    RAISE EXCEPTION '780 aborted: complete_delivery_no_code(uuid,uuid,text,text,numeric) is missing';
  END IF;
  v_def := pg_get_functiondef(to_regprocedure('public.complete_delivery_no_code(uuid,uuid,text,text,numeric)'));
  IF position('delivered_no_code' in v_def) = 0
     OR position('''photo_no_code''' in v_def) = 0 THEN
    RAISE EXCEPTION '780 aborted: complete_delivery_no_code is not the 614 body - reconcile drift before replacing it';
  END IF;
  IF EXISTS (
    SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public' AND p.proname = 'admin_flagged_no_code_completions'
  ) THEN
    RAISE EXCEPTION '780 aborted: admin_flagged_no_code_completions already exists - reconcile first';
  END IF;
END
$g780$;

-- ------------------------- 1. the customer learns how the delivery was closed --
CREATE OR REPLACE FUNCTION public.complete_delivery_no_code(
  p_ride_id uuid,
  p_driver_id uuid,
  p_photo_path text,
  p_reason text,
  p_final_distance numeric DEFAULT NULL::numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  r public.rides%ROWTYPE;
  v_reason text := btrim(COALESCE(p_reason, ''));
  v_customer uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT EXISTS (
       SELECT 1 FROM public.drivers WHERE id = p_driver_id AND user_id = auth.uid()) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'forbidden');
  END IF;
  IF NOT public._driver_operational(p_driver_id) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'driver_not_operational');
  END IF;
  IF char_length(v_reason) < 3 OR char_length(v_reason) > 300 THEN
    RETURN jsonb_build_object('success', false, 'reason', 'REASON_REQUIRED');
  END IF;
  IF p_photo_path IS NULL
     OR p_photo_path !~ ('^' || p_ride_id::text || '/' || auth.uid()::text || '/[A-Za-z0-9._-]+$') THEN
    RETURN jsonb_build_object('success', false, 'reason', 'PHOTO_REQUIRED');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM storage.objects
                  WHERE bucket_id = 'delivery-proofs' AND name = p_photo_path) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'PHOTO_NOT_UPLOADED');
  END IF;
  SELECT * INTO r FROM public.rides WHERE id = p_ride_id FOR UPDATE;
  IF NOT FOUND OR r.driver_id IS DISTINCT FROM p_driver_id THEN
    RETURN jsonb_build_object('success', false, 'reason', 'not_your_delivery');
  END IF;
  IF r.service_type IS NULL OR r.service_type = 'ride' OR r.status IS DISTINCT FROM 'inTrip' THEN
    RETURN jsonb_build_object('success', false, 'reason', 'invalid_transition');
  END IF;
  UPDATE public.rides
     SET status = 'completed', completed_at = now(), delivered_at = now(),
         delivery_proof_url = p_photo_path,
         proof_method = 'photo_no_code', no_code_reason = v_reason
   WHERE id = p_ride_id;
  UPDATE public.driver_locations SET ride_id = NULL
   WHERE driver_id = p_driver_id AND ride_id = p_ride_id;
  INSERT INTO public.trip_events(ride_id, event_type, actor)
  VALUES (p_ride_id, 'delivered_no_code', 'driver');

  -- 780: the customer is told, at the moment it happens, with the reason the
  -- captain gave. Rides with no order have no customer to tell.
  IF r.order_id IS NOT NULL THEN
    SELECT o.user_id INTO v_customer FROM public.orders o WHERE o.id = r.order_id;
    IF v_customer IS NOT NULL THEN
      INSERT INTO public.notifications
        (user_id, title, body, type, data, deep_link, idempotency_key,
         sender_id, priority, send_push)
      VALUES (
        v_customer,
        'Your delivery was closed with a photo',
        'The captain completed your delivery without the door code and recorded: ' || v_reason
          || '. If that is not what happened, you can open a complaint from the order.',
        'delivery_no_code',
        jsonb_build_object('entity_type', 'order', 'entity_id', r.order_id::text,
                           'ride_id', p_ride_id::text, 'action', 'completed_no_code',
                           'reason', v_reason),
        '/orders/' || r.order_id::text,
        'delivery-no-code-' || p_ride_id::text,
        auth.uid(), 'normal', true)
      ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
    END IF;
  END IF;

  PERFORM public._record_delivery_earnings(p_ride_id);
  RETURN jsonb_build_object('success', true, 'ride_id', p_ride_id, 'fare', r.fare, 'flagged', true);
END;
$function$;

-- ------------------------------------------ 2. the admin list by captain --
CREATE OR REPLACE FUNCTION public.admin_flagged_no_code_completions(
  p_from timestamp with time zone,
  p_to timestamp with time zone DEFAULT NULL::timestamp with time zone,
  p_limit integer DEFAULT 200)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_to timestamp with time zone := COALESCE(p_to, now());
  v_limit integer := LEAST(GREATEST(COALESCE(p_limit, 200), 1), 1000);
  v_out jsonb;
BEGIN
  IF p_from IS NULL THEN
    RAISE EXCEPTION 'A start of period is required' USING ERRCODE = '22023';
  END IF;
  IF v_to <= p_from THEN
    RAISE EXCEPTION 'The period ends before it starts' USING ERRCODE = '22023';
  END IF;
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;

  -- Region scope follows the ride: the merchant's region when there is one,
  -- otherwise the pickup point (the resolution 547 uses for its KPI counts).
  WITH flagged AS (
    SELECT r.id AS ride_id, r.order_id, r.driver_id,
           COALESCE(d.full_name, r.driver_name) AS driver_name,
           r.completed_at, r.no_code_reason, r.delivery_proof_url,
           COALESCE(public._merchant_region_id(r.merchant_id),
                    public._point_region_id(r.pickup_latitude, r.pickup_longitude)) AS region_id
      FROM public.rides r
      LEFT JOIN public.drivers d ON d.id = r.driver_id
     WHERE r.proof_method = 'photo_no_code'
       AND r.completed_at >= p_from
       AND r.completed_at <= v_to
  ), scoped AS (
    SELECT f.*
      FROM flagged f
     WHERE public.has_permission('DRIVER_VIEW', f.region_id)
  )
  SELECT jsonb_build_object(
           'from', p_from,
           'to', v_to,
           'total', (SELECT count(*) FROM scoped),
           'captains', (
             SELECT COALESCE(jsonb_agg(to_jsonb(g) ORDER BY g.flag_count DESC, g.driver_name), '[]'::jsonb)
               FROM (SELECT driver_id, driver_name, count(*)::int AS flag_count,
                            max(completed_at) AS last_flagged_at
                       FROM scoped
                      GROUP BY driver_id, driver_name) g),
           'completions', (
             SELECT COALESCE(jsonb_agg(to_jsonb(s) ORDER BY s.completed_at DESC), '[]'::jsonb)
               FROM (SELECT * FROM scoped ORDER BY completed_at DESC LIMIT v_limit) s))
    INTO v_out;

  RETURN v_out;
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_flagged_no_code_completions(timestamp with time zone, timestamp with time zone, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_flagged_no_code_completions(timestamp with time zone, timestamp with time zone, integer) TO authenticated, service_role;
