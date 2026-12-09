-- 1280 rollback: the refusal carries no reason again, and the merchant is charged
-- nothing for one.
--
-- It refuses to run while any incident carries a reason. Dropping the column drops
-- the only record of why a delivery was refused, and of the merchant charge that
-- followed from it; unwinding that data is a deliberate act, not a side effect of a
-- rollback. Nothing is deleted here while a row would lose its reason.
--
-- No BEGIN/COMMIT: the applier owns the transaction.
DO $g$
BEGIN
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public' AND table_name = 'delivery_incidents'
                AND column_name = 'refusal_reason_code')
     AND EXISTS (SELECT 1 FROM public.delivery_incidents WHERE refusal_reason_code IS NOT NULL) THEN
    RAISE EXCEPTION '1280 rollback refused: an incident carries a refusal_reason_code, and dropping the column would lose it';
  END IF;
END
$g$;

DROP FUNCTION IF EXISTS public.captain_report_customer_refused(uuid, text, text);

CREATE OR REPLACE FUNCTION public.captain_report_customer_refused(
  p_order_id uuid,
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

  IF v_paid AND v_refund > 0 THEN
    PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);
    v_credit := public._wallet_credit(
      p_user_id := v_order.user_id,
      p_amount := v_refund,
      p_description := 'Refund for order ' || p_order_id::text
                       || ' not taken (delivery fee ' || v_fee::text || ' kept)',
      p_reference_type := 'refund',
      p_reference_id := p_order_id
    );
    IF coalesce((v_credit ->> 'ok')::boolean, false) IS NOT TRUE THEN
      RAISE EXCEPTION 'REFUND_CREDIT_FAILED: %', v_credit;
    END IF;
    UPDATE public.orders
       SET payment_status = 'refunded', updated_at = now()
     WHERE id = p_order_id;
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
    'refunded', case when v_paid then v_refund else 0 end,
    'delivery_fee_kept', case when v_paid then v_fee else 0 end,
    'captain_compensation', v_fee,
    'driver_id', v_driver);
END;
$function$;

ALTER TABLE public.delivery_incidents
  DROP CONSTRAINT IF EXISTS delivery_incidents_refusal_reason_code_check;

ALTER TABLE public.delivery_incidents
  DROP COLUMN IF EXISTS refusal_fee_held,
  DROP COLUMN IF EXISTS refusal_fee_held_reason,
  DROP COLUMN IF EXISTS refusal_reason_code;

DROP FUNCTION IF EXISTS public.admin_release_held_refusal_fee(uuid);

DROP FUNCTION IF EXISTS public._refusal_fee_at_door(uuid, uuid);

ALTER TABLE public.platform_settings
  DROP COLUMN IF EXISTS refusal_arrival_radius_m,
  DROP COLUMN IF EXISTS refusal_location_max_age_s;
