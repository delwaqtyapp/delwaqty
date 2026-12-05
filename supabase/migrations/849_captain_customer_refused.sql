-- 849: the captain is at the door and the customer does not take the delivery.
--
-- WHY THIS EXISTS
--   Today that moment has no write path. The order sits in 'delivering', the
--   captain stands in the street, and nothing records what happened, charges
--   anyone, or pays him for the trip. delivery_incidents exists but only admins
--   read and resolve it, and there is no captain-facing action at all.
--
-- THE RULE (owner's ruling, 5 Dec)
--   The captain is never out of pocket, the platform carries the cost, and the
--   customer's refusal is a جدارة event rather than a collection problem:
--     * the captain reports it at the door. He is the only person there, so an
--       admin-resolution path would leave him waiting.
--     * the customer pays the delivery fee and nothing else: the goods are
--       refunded, the fee stays.
--     * if the customer never paid the fee either, nothing is collected and the
--       fact is recorded. جدارة is NOT built here: the design is still with the
--       owner, so this file records the facts (the delivery_incidents row and
--       the order's own payment_status) and lets the points system read them
--       later. No table is created and nothing is scored. The incident row is
--       the marker, deliberately: orders.cancel_code belongs to 787, which is a
--       different lane, and this file must not need it to land.
--     * the captain is paid the delivery fee by the platform, recorded as a
--       driver_earnings row of type 'cancellation_compensation'. That type is
--       what makes the platform's absorbed cost one SUM over one value.
--
-- THE DELIVERY-PROOF INVARIANT
--   The customer's scan is the only thing that proves a delivery. This function
--   never sets status = 'delivered' and refuses outright when the ride already
--   has a verified 'dropoff' handoff challenge, because then the customer did
--   scan and the order was delivered. A captain cannot use this to close a
--   delivered order, and cannot use it to earn more than the fee he would have
--   earned by delivering: the compensation is the delivery fee, never the goods.
--
-- ROLLBACK: supabase/rollback/849_captain_customer_refused_rollback.sql

-- ───────────────────────────── A0: preconditions ─────────────────────────
DO $a0$
BEGIN
  IF to_regprocedure('public._finalize_order_cancel(uuid,text,text,boolean,boolean,boolean,text)') IS NULL THEN
    RAISE EXCEPTION '849 A0: _finalize_order_cancel is missing (601)';
  END IF;
  IF to_regprocedure('public._wallet_credit(uuid,numeric,text,text,uuid)') IS NULL THEN
    RAISE EXCEPTION '849 A0: _wallet_credit is missing (601)';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.tables
                  WHERE table_schema = 'public' AND table_name = 'delivery_incidents') THEN
    RAISE EXCEPTION '849 A0: delivery_incidents is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'delivery_incidents'
                    AND column_name = 'kind') THEN
    RAISE EXCEPTION '849 A0: delivery_incidents.kind is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.tables
                  WHERE table_schema = 'public' AND table_name = 'delivery_handoff_challenges') THEN
    RAISE EXCEPTION '849 A0: delivery_handoff_challenges is missing';
  END IF;
END $a0$;

-- ─────────── the captain's compensation is its own ledger type ────────────
-- One named value, so the platform's absorbed cost is one SUM. If another lane
-- already widened this check, re-adding the same set is a no-op.
ALTER TABLE public.driver_earnings DROP CONSTRAINT IF EXISTS driver_earnings_type_check;
ALTER TABLE public.driver_earnings ADD CONSTRAINT driver_earnings_type_check
  CHECK (type = ANY (ARRAY['trip'::text, 'bonus'::text, 'tip'::text,
                           'withdrawal'::text, 'adjustment'::text,
                           'cancellation_compensation'::text]));

-- ─────────── the ride's cancellation is recorded against the customer ─────
-- 602 last set this check to rider/driver/system/admin. A refusal at the door
-- is none of those: the ride ends because the customer would not take the
-- goods, and a captain's cancellation rate must not carry it. Same loud
-- pre-check as 602 used: re-adding the CHECK validates the whole table, so
-- name the offending values instead of failing with a bare constraint error.
DO $c849$
DECLARE
  v_bad text;
BEGIN
  SELECT string_agg(DISTINCT cancelled_by, ',') INTO v_bad
    FROM public.rides
   WHERE cancelled_by IS NOT NULL
     AND cancelled_by NOT IN ('rider', 'driver', 'system', 'admin', 'customer');
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '849 aborted: rides.cancelled_by has unexpected values: %', v_bad;
  END IF;
END
$c849$;

ALTER TABLE public.rides DROP CONSTRAINT IF EXISTS rides_cancelled_by_check;
ALTER TABLE public.rides ADD CONSTRAINT rides_cancelled_by_check
  CHECK ((cancelled_by = ANY (ARRAY['rider'::text, 'driver'::text, 'system'::text,
                                    'admin'::text, 'customer'::text])));

-- ─────────── the captain reports that the customer refused ────────────────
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
REVOKE ALL ON FUNCTION public.captain_report_customer_refused(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.captain_report_customer_refused(uuid, text) TO authenticated;

-- ───────────────────────────── postcheck ─────────────────────────────────
DO $post$
BEGIN
  IF to_regprocedure('public.captain_report_customer_refused(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '849 postcheck: captain_report_customer_refused missing';
  END IF;
  IF has_function_privilege('anon', 'public.captain_report_customer_refused(uuid,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '849 postcheck: anon can execute captain_report_customer_refused';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.captain_report_customer_refused(uuid,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '849 postcheck: authenticated cannot execute captain_report_customer_refused';
  END IF;
  IF position('_finalize_order_cancel' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public.captain_report_customer_refused(uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '849 postcheck: the refusal does not go through the shared finalizer';
  END IF;
  IF position('cancellation_compensation' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public.captain_report_customer_refused(uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '849 postcheck: the captain compensation is not recorded in the ledger';
  END IF;
  IF position('DELIVERY_PROVEN' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public.captain_report_customer_refused(uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '849 postcheck: the delivery-proof invariant is not enforced';
  END IF;
  -- The proof invariant also means this path can never close an order as
  -- delivered. If a future edit adds that, this file is wrong.
  IF (SELECT prosrc FROM pg_proc
       WHERE oid = 'public.captain_report_customer_refused(uuid,text)'::regprocedure)
     ~* 'status\s*=\s*''delivered''' THEN
    RAISE EXCEPTION '849 postcheck: the refusal path marks an order delivered';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.driver_earnings'::regclass
                    AND conname = 'driver_earnings_type_check'
                    AND pg_get_constraintdef(oid) LIKE '%cancellation_compensation%') THEN
    RAISE EXCEPTION '849 postcheck: driver_earnings_type_check does not allow cancellation_compensation';
  END IF;
  IF EXISTS (SELECT 1 FROM public.cashier_policy_pin_drift()) THEN
    RAISE EXCEPTION '849 postcheck: a 471 pin drifted (this file changes no policy or grant): %',
      (SELECT string_agg(d, ', ') FROM public.cashier_policy_pin_drift() AS d);
  END IF;
  RAISE NOTICE '849 postcheck: the captain can report a refused delivery; the platform pays the fee';
END $post$;
