-- 806 (v4): door refusal, absent customer, goods return, redelivery to a
-- second customer, and the captain's compensation.
--
-- THE REFUSAL MONEY RULE (owner, Dec 5 2026, relayed by his delegate):
--   * A customer who refuses to receive an order pays the DELIVERY FEE ONLY
--     (15 EGP), paid at the door. No incident fee, no fine, no second charge,
--     nothing on top of it. This file creates NO customer charge of any kind.
--   * The consequence of a refusal for the customer is جدارة points, not money.
--     Recovery is counted 30 days from the incident date.
--   * The captain's QR/handoff screen shows that 15 EGP so the customer pays it
--     at the door (Dart copy only; no money moves in this migration).
--   * The captain's own compensation is a PLATFORM expense (his number,
--     platform_settings.refusal_comp_amount, default 10). It is not charged to
--     the customer.
--
-- جدارة IS NOT IMPLEMENTED IN THIS CODEBASE. There is no table, column or
-- function for points anywhere in the repo (checked over the full file tree of
-- master, 3701 paths). So 806 does NOT invent a points ledger: the customer's
-- consequence today is still the suspension sanction that 393's
-- report_delivery_refusal issues after the third monthly refusal, and this
-- migration leaves that branch untouched. Building جدارة is its own migration.
--
-- STILL OPEN, deliberately not guessed:
--   A. which platform-wallet compartment pays the platform-funded compensation.
--      refusal_comp_bucket ships with the delegate's recommended value
--      'assurance' (تأمين); 'operating' (تشغيل) is one set_refusal_settings
--      call. While the column is NULL the guard raises BUCKET_NOT_DECIDED, so
--      no silent default can decide money.
--   B. RETENTION IS BUILT, but not inside the shared finalizer: the refusal
--      path calls _finalize_order_cancel with p_refund := false and then
--      _refusal_refund_retaining_fee credits total_amount - delivery_fee. The
--      finalizer's default is untouched, so every other cancel path still
--      refunds in full. payment_status becomes 'refunded' so
--      admin_review_refund cannot refund the same order a second time.
--   C. whether the 10 replaces the 5-day suspension: untouched (393's branch).
--   D. whether an unpaid amount blocks the next checkout: no customer charge
--      exists any more, so D is moot.
--
-- Owner's model (Dec 5 2026, voice), in his terms:
--  * no customer cancel once the order left the shop (already true: 393
--    cancel_order returns OUT_FOR_DELIVERY once the ride is inTrip);
--  * captain reached the customer (shown on the system), or the customer
--    refused the goods / the code / was not there: the captain is compensated;
--  * goods return to the merchant, or the captain delivers them to another
--    nearby customer (merchant opens a new order with the same items);
--  * returned: the captain keeps the compensation. Redelivered: no compensation,
--    he is paid for the new delivery.
-- No new fee or penalty is added anywhere. The 150 m radius and the 120 s
-- location freshness are TECHNICAL checks, not fees.
--
-- DECISIONS MADE BY THE OWNER'S DELEGATE (main), recorded here:
--   * absent = refusal (reached the location, or refused the goods or the code),
--     one counter for both, 5 minute minimum wait with a logged call attempt,
--     door photo on the refusal path;
--   * three buttons in the captain app: scan / code does not work (a completion)
--     / refused or absent (this path);
--   * the captain gets the full amount, no commission taken from it;
--   * one RETURNED per physical goods, so the captain is paid once, on the order
--     that ends returned.
--
-- MONEY SHAPE (what moves when):
--   refusal: row captain_refusal_compensation 'accrued' (UNIQUE per order);
--            order.return_status='returning'. NOTHING is paid, refunded or
--            restocked yet. The customer's wallet refund, coupon release and
--            restock all happen ONCE at closure, through the existing
--            _finalize_order_cancel (terminal-state guarded).
--   RETURNED (merchant_confirm_return): finalizer (restock, refund) ->
--            comp row 'paid' and ONE driver_earnings row (type 'adjustment',
--            order_id NULL on purpose, see below).
--   REDELIVERED (link_redelivery): B's already-taken stock for the shared goods
--            is put back once (the goods are physically one set), A is finalized
--            without restock (refund still), comp row 'voided'.
--   No customer_charges table exists in v4 and no code path can bill a customer
--   for a refusal.
--
-- WHY driver_earnings.order_id IS NULL ON THE COMPENSATION ROW (do not "fix"):
--   _record_order_settlement treats "a driver_earnings row exists for this
--   order_id" as "already settled" and returns. A refused order never settles,
--   but a redelivery chain or a later admin repair could still reach that check;
--   a row carrying order_id would silently suppress a real settlement. The link
--   to the order lives on captain_refusal_compensation.earning_id instead.
--   type 'adjustment' is already allowed by the type check.
--
-- PART B TOUCHES ONLY report_delivery_refusal(uuid,text). _finalize_order_cancel
--   is only CALLED, with its existing 7-argument signature; this file never
--   rewrites it, so 785/787/801 and 805 cannot collide with 806.
--
-- AUTO-CLOSE: a return the merchant never confirms closes itself as returned
--   after platform_settings.refusal_return_window_hours (default 12): restock
--   once, refund the customer, pay the captain, and the merchant is told it
--   closed on time.
--
-- RIDE COMPLETION GUARD: trigger rides_block_complete_while_returning raises
--   ORDER_RETURNING if any path (no-code completion, QR scan, admin) tries to
--   complete a ride whose order is 'returning'.
--
-- MERGE ORDER: 792 (PR #643) before 806. The precheck aborts with
--   '806 precheck: rides.driver_at_dropoff_at is missing; 792 (PR #643) must
--   merge before 806' when it is not. That is the dependency working.
--
-- UNTESTED: written without Postgres. Fixtures in the test file use minimal
-- columns; a missing NOT NULL fixes the fixture, not the assertion.
-- Rollback: supabase/rollback/806_refusal_return_redelivery_rollback.sql.

DO $pre$
BEGIN
  IF to_regprocedure('public._finalize_order_cancel(uuid,text,text,boolean,boolean,boolean,text)') IS NULL
     OR to_regprocedure('public._wallet_credit(uuid,numeric,text,text,uuid)') IS NULL
     OR to_regprocedure('public.wallet_pay(uuid,numeric,text,text,uuid)') IS NULL
     OR to_regprocedure('public.is_merchant_owner(uuid)') IS NULL
     OR to_regprocedure('public._is_owner_uid(uuid)') IS NULL
     OR to_regprocedure('public.write_audit(text,text,text,jsonb)') IS NULL
     OR to_regprocedure('public.haversine_km(double precision,double precision,double precision,double precision)') IS NULL THEN
    RAISE EXCEPTION '806 precheck: a helper this migration calls is missing or has another signature; review by hand';
  END IF;
  IF to_regclass('public.refusal_events') IS NULL THEN
    RAISE EXCEPTION '806 precheck: refusal_events missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'rides'
                    AND column_name = 'driver_at_dropoff_at') THEN
    RAISE EXCEPTION '806 precheck: rides.driver_at_dropoff_at is missing; 792 (PR #643) must merge before 806';
  END IF;
END
$pre$;

-- 1. settings (all editable only through set_refusal_settings, owner only)
ALTER TABLE public.platform_settings
  ADD COLUMN IF NOT EXISTS refusal_comp_amount numeric NOT NULL DEFAULT 10 CHECK (refusal_comp_amount > 0),
  ADD COLUMN IF NOT EXISTS refusal_comp_bucket text DEFAULT 'assurance' CHECK (refusal_comp_bucket IN ('assurance','operating')),
  ADD COLUMN IF NOT EXISTS refusal_absent_min_wait_min integer NOT NULL DEFAULT 5 CHECK (refusal_absent_min_wait_min BETWEEN 1 AND 60),
  ADD COLUMN IF NOT EXISTS arrival_radius_m integer NOT NULL DEFAULT 150 CHECK (arrival_radius_m BETWEEN 30 AND 1000),
  ADD COLUMN IF NOT EXISTS arrival_location_max_age_s integer NOT NULL DEFAULT 120 CHECK (arrival_location_max_age_s BETWEEN 15 AND 900),
  ADD COLUMN IF NOT EXISTS refusal_return_window_hours integer NOT NULL DEFAULT 12 CHECK (refusal_return_window_hours BETWEEN 1 AND 168);

-- 2. columns on rides and orders
-- rides.driver_at_dropoff_at is 792's arrival fact; 806 does not add one.
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS return_status text
  CHECK (return_status IN ('returning','returned','redelivered'));
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS redelivery_of uuid REFERENCES public.orders(id);
CREATE UNIQUE INDEX IF NOT EXISTS orders_redelivery_of_uidx
  ON public.orders (redelivery_of) WHERE redelivery_of IS NOT NULL;

-- 3. compensation rows: one per refused order, ever
CREATE TABLE IF NOT EXISTS public.captain_refusal_compensation (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id uuid NOT NULL UNIQUE REFERENCES public.orders(id),
  driver_id uuid NOT NULL REFERENCES public.drivers(id),
  ride_id uuid REFERENCES public.rides(id),
  customer_id uuid NOT NULL,
  amount numeric NOT NULL CHECK (amount > 0),
  status text NOT NULL DEFAULT 'accrued' CHECK (status IN ('accrued','paid','voided')),
  -- 'customer' is deliberately NOT allowed: a refusal never bills a customer
  -- (owner, Dec 5 2026). If that rule ever changes it is a new value here, on
  -- purpose, not a code path that quietly starts charging people.
  funded_by text NOT NULL CHECK (funded_by = 'platform'),
  funding_bucket text CHECK (funding_bucket IN ('assurance','operating')),
  strike_no integer NOT NULL CHECK (strike_no >= 1),
  earning_id uuid,
  reason text,
  created_at timestamptz NOT NULL DEFAULT now(),
  resolved_at timestamptz,
  CHECK (funded_by = 'customer' OR funding_bucket IS NOT NULL),
  CHECK (funded_by = 'platform' OR funding_bucket IS NULL)
);

-- 4b. wait log: the captain's call attempt, required before "مش موجود".
--     Its own table on purpose: it is written by the captain app only, it is
--     never money, and it must not depend on another migration's chat schema.
CREATE TABLE IF NOT EXISTS public.refusal_wait_log (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id uuid NOT NULL REFERENCES public.orders(id),
  ride_id uuid REFERENCES public.rides(id),
  driver_id uuid NOT NULL REFERENCES public.drivers(id),
  kind text NOT NULL DEFAULT 'call_attempt' CHECK (kind IN ('call_attempt')),
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS refusal_wait_log_order_idx ON public.refusal_wait_log (order_id, created_at DESC);
ALTER TABLE public.refusal_wait_log ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS refusal_wait_log_own_read ON public.refusal_wait_log;
CREATE POLICY refusal_wait_log_own_read ON public.refusal_wait_log FOR SELECT
  USING (EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = driver_id AND d.user_id = auth.uid()));
REVOKE ALL ON public.refusal_wait_log FROM anon, authenticated;
GRANT SELECT ON public.refusal_wait_log TO authenticated;

CREATE OR REPLACE FUNCTION public.captain_log_call_attempt(p_order_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public','pg_temp' AS $$
DECLARE v_uid uuid := auth.uid(); o public.orders%ROWTYPE; r public.rides%ROWTYPE; v_id uuid;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id;
  IF o.id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF NOT EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = o.driver_id AND d.user_id = v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF o.status <> 'delivering' THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_OUT_FOR_DELIVERY'); END IF;
  SELECT * INTO r FROM public.rides
   WHERE order_id = p_order_id AND driver_id = o.driver_id AND status NOT IN ('completed','cancelled')
   ORDER BY created_at DESC LIMIT 1;
  INSERT INTO public.refusal_wait_log (order_id, ride_id, driver_id)
  VALUES (p_order_id, r.id, o.driver_id) RETURNING id INTO v_id;
  RETURN jsonb_build_object('ok', true, 'id', v_id);
END $$;

-- 4c. door photo: mandatory on the refusal path (owner's delegate, Dec 5).
--     The bytes go to the existing 'delivery-proofs' bucket through the same
--     delivery_proof_api upload the no-code proof uses; 806 only records the
--     path, so no new bucket and no new storage policy.
CREATE TABLE IF NOT EXISTS public.refusal_evidence (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id uuid NOT NULL UNIQUE REFERENCES public.orders(id),
  ride_id uuid REFERENCES public.rides(id),
  driver_id uuid NOT NULL REFERENCES public.drivers(id),
  photo_path text NOT NULL CHECK (btrim(photo_path) <> ''),
  note text,
  created_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.refusal_evidence ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS refusal_evidence_own_read ON public.refusal_evidence;
CREATE POLICY refusal_evidence_own_read ON public.refusal_evidence FOR SELECT
  USING (EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = driver_id AND d.user_id = auth.uid()));
REVOKE ALL ON public.refusal_evidence FROM anon, authenticated;
GRANT SELECT ON public.refusal_evidence TO authenticated;

CREATE OR REPLACE FUNCTION public.captain_attach_refusal_photo(
  p_order_id uuid, p_photo_path text, p_note text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public','pg_temp' AS $$
DECLARE v_uid uuid := auth.uid(); o public.orders%ROWTYPE; r public.rides%ROWTYPE;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  IF p_photo_path IS NULL OR btrim(p_photo_path) = '' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'DOOR_PHOTO_REQUIRED');
  END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id;
  IF o.id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF NOT EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = o.driver_id AND d.user_id = v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF o.status <> 'delivering' THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_OUT_FOR_DELIVERY'); END IF;
  IF EXISTS (SELECT 1 FROM public.captain_refusal_compensation WHERE order_id = p_order_id) THEN
    RETURN jsonb_build_object('ok', true, 'already', true);
  END IF;
  SELECT * INTO r FROM public.rides
   WHERE order_id = p_order_id AND driver_id = o.driver_id AND status NOT IN ('completed','cancelled')
   ORDER BY created_at DESC LIMIT 1;
  INSERT INTO public.refusal_evidence (order_id, ride_id, driver_id, photo_path, note)
  VALUES (p_order_id, r.id, o.driver_id, btrim(p_photo_path), nullif(btrim(coalesce(p_note,'')), ''))
  ON CONFLICT (order_id) DO UPDATE
    SET photo_path = excluded.photo_path, note = coalesce(excluded.note, public.refusal_evidence.note);
  RETURN jsonb_build_object('ok', true, 'already', false);
END $$;

-- 5. incident number for this customer: ONE counter, refusals and absences
--    alike. It is a record, not a money switch: the customer is never charged
--    on a refusal (owner's rule, Dec 5 2026), so nothing here decides money.
CREATE OR REPLACE FUNCTION public._refusal_strike_no(p_user_id uuid, p_order_id uuid)
RETURNS integer LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public','pg_temp' AS $$
DECLARE v_n integer;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.refusal_events WHERE user_id = p_user_id AND order_id = p_order_id) THEN
    RAISE EXCEPTION 'REFUSAL_EVENT_MISSING';
  END IF;
  SELECT count(*) INTO v_n FROM public.refusal_events WHERE user_id = p_user_id;
  RETURN v_n;
END $$;

-- 6. accrual: called by the anchored report_delivery_refusal (PART B), after it
--    wrote the refusal_events row. Idempotent: a retry returns the same row.
CREATE OR REPLACE FUNCTION public._refusal_accrue(p_order_id uuid, p_reason text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public','pg_temp' AS $$
DECLARE
  o public.orders%ROWTYPE; r public.rides%ROWTYPE; s public.platform_settings%ROWTYPE;
  c public.captain_refusal_compensation%ROWTYPE; l public.driver_locations%ROWTYPE;
  v_strike integer; v_funded text; v_bucket text; v_cid uuid; v_m numeric;
BEGIN
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF o.id IS NULL THEN RAISE EXCEPTION 'ORDER_NOT_FOUND'; END IF;
  SELECT * INTO c FROM public.captain_refusal_compensation WHERE order_id = p_order_id;
  IF c.id IS NOT NULL THEN
    RETURN jsonb_build_object('ok', true, 'already', true, 'compensation_id', c.id,
                              'funded_by', c.funded_by, 'amount', c.amount, 'strike_no', c.strike_no);
  END IF;
  IF o.status <> 'delivering' OR o.driver_id IS NULL THEN RAISE EXCEPTION 'NOT_OUT_FOR_DELIVERY'; END IF;
  SELECT * INTO r FROM public.rides
   WHERE order_id = p_order_id AND driver_id = o.driver_id AND status NOT IN ('completed','cancelled')
   ORDER BY created_at DESC LIMIT 1;
  -- arrival is 792's fact, never ours
  IF r.id IS NULL OR r.driver_at_dropoff_at IS NULL THEN RAISE EXCEPTION 'ARRIVAL_NOT_RECORDED'; END IF;
  -- door photo is mandatory on every refusal, both reasons
  IF NOT EXISTS (SELECT 1 FROM public.refusal_evidence e
                  WHERE e.order_id = p_order_id AND btrim(e.photo_path) <> '') THEN
    RAISE EXCEPTION 'DOOR_PHOTO_REQUIRED';
  END IF;
  SELECT * INTO s FROM public.platform_settings WHERE id = 'default';
  -- geofence AT REFUSAL TIME: a fresh fix inside the radius. 792 owns arrival;
  -- this only checks the captain is still at the door when he files.
  SELECT * INTO l FROM public.driver_locations WHERE driver_id = o.driver_id;
  IF l.driver_id IS NULL OR l.updated_at IS NULL
     OR l.updated_at < now() - make_interval(secs => s.arrival_location_max_age_s) THEN
    RAISE EXCEPTION 'LOCATION_STALE';
  END IF;
  IF o.delivery_latitude IS NULL OR o.delivery_longitude IS NULL THEN
    RAISE EXCEPTION 'NO_DELIVERY_POINT';
  END IF;
  v_m := public.haversine_km(l.latitude::float8, l.longitude::float8,
                             o.delivery_latitude::float8, o.delivery_longitude::float8)::numeric * 1000;
  IF v_m > s.arrival_radius_m THEN RAISE EXCEPTION 'TOO_FAR'; END IF;
  -- 'customer_absent' is a refusal with two extra guards: the customer had the
  -- minimum wait to answer, and the captain logged a call attempt meanwhile.
  IF p_reason = 'customer_absent' THEN
    IF now() < r.driver_at_dropoff_at + make_interval(mins => s.refusal_absent_min_wait_min) THEN
      RAISE EXCEPTION 'ABSENT_TOO_EARLY';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM public.refusal_wait_log w
                    WHERE w.order_id = p_order_id AND w.kind = 'call_attempt'
                      AND w.created_at >= r.driver_at_dropoff_at) THEN
      RAISE EXCEPTION 'CALL_ATTEMPT_NOT_LOGGED';
    END IF;
  END IF;
  v_strike := public._refusal_strike_no(o.user_id, p_order_id);
  -- The customer is NEVER charged on a refusal (owner, Dec 5 2026): he pays the
  -- delivery fee at the door, nothing else. Every compensation here is a
  -- platform expense; the only open question is which compartment pays it.
  v_funded := 'platform'; v_bucket := s.refusal_comp_bucket;
  IF v_bucket IS NULL THEN RAISE EXCEPTION 'BUCKET_NOT_DECIDED'; END IF;
  INSERT INTO public.captain_refusal_compensation
    (order_id, driver_id, ride_id, customer_id, amount, funded_by, funding_bucket, strike_no, reason)
  VALUES (p_order_id, o.driver_id, r.id, o.user_id, s.refusal_comp_amount, v_funded, v_bucket, v_strike, p_reason)
  RETURNING id INTO v_cid;
  -- no charge row for the customer, ever. He is told what the refusal costs
  -- him: the delivery fee he pays at the door, and جدارة points.
  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (o.user_id, 'رفض الاستلام رقم ' || v_strike::text,
          'اتسجل رفض استلام للطلب. مش هتدفع غير رسوم التوصيل ' || coalesce(o.delivery_fee::text, '15') ||
          ' ج. اللي بيتأثر هو نقاط الجدارة.',
          'order', jsonb_build_object('order_id', p_order_id, 'event', 'refusal_recorded', 'strike_no', v_strike), true);
  UPDATE public.orders SET return_status = 'returning', updated_at = now() WHERE id = p_order_id;
  PERFORM public.write_audit('REFUSAL_COMP_ACCRUED', 'orders', p_order_id::text,
    jsonb_build_object('compensation_id', v_cid, 'funded_by', v_funded, 'bucket', v_bucket,
                       'strike_no', v_strike, 'amount', s.refusal_comp_amount));
  RETURN jsonb_build_object('ok', true, 'already', false, 'compensation_id', v_cid,
                            'funded_by', v_funded, 'amount', s.refusal_comp_amount, 'strike_no', v_strike);
END $$;
REVOKE ALL ON FUNCTION public._refusal_strike_no(uuid,uuid), public._refusal_accrue(uuid,text) FROM PUBLIC, anon, authenticated;

-- 7b. the refusing customer pays the delivery fee (owner, Dec 5 2026), so the
--     refund on this path is total_amount - delivery_fee. This is 806's own
--     step, not a change to the shared finalizer: _finalize_order_cancel is
--     called with p_refund := false on the refusal path only, every other
--     cancel path (shop cancel, ops cancel, timeout) keeps a full refund.
--     payment_status moves to 'refunded' so admin_review_refund, which only
--     credits an order still at 'paid', cannot refund the same order twice.
CREATE OR REPLACE FUNCTION public._refusal_refund_retaining_fee(p_order_id uuid)
RETURNS numeric LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public','pg_temp' AS $$
DECLARE o public.orders%ROWTYPE; v_fee numeric; v_amt numeric;
BEGIN
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF o.id IS NULL THEN RETURN 0; END IF;
  IF o.payment_status <> 'paid' THEN RETURN 0; END IF;  -- cash: nothing to refund
  v_fee := greatest(coalesce(o.delivery_fee, 0), 0);
  v_amt := greatest(coalesce(o.total_amount, 0) - v_fee, 0);
  IF v_amt > 0 THEN
    PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);
    PERFORM public._wallet_credit(
      o.user_id, v_amt,
      'Refund for refused order ' || p_order_id::text || ' (delivery fee ' || v_fee::text || ' retained)',
      'refund', p_order_id);
  END IF;
  -- v_amt = 0 means the fee is the whole total (bad data, or a discount bigger
  -- than the goods). Credit NOTHING: a negative credit would take money from
  -- the customer, and the order must not get stuck half-closed. It still closes
  -- as refunded, and the audit says the whole total was the fee.
  UPDATE public.orders SET payment_status = 'refunded', updated_at = now() WHERE id = p_order_id;
  PERFORM public.write_audit('REFUSAL_REFUND_RETAINED_FEE', 'orders', p_order_id::text,
    jsonb_build_object('refunded', v_amt, 'delivery_fee_retained', v_fee, 'total', o.total_amount,
                       'whole_total_was_fee', (v_amt = 0)));
  RETURN v_amt;
END $$;
REVOKE ALL ON FUNCTION public._refusal_refund_retaining_fee(uuid) FROM PUBLIC, anon, authenticated;

-- 8. closing a return: one core, two callers (merchant confirms / 12 h sweep)
CREATE OR REPLACE FUNCTION public._refusal_close_returned(p_order_id uuid, p_auto boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public','pg_temp' AS $$
DECLARE
  o public.orders%ROWTYPE; c public.captain_refusal_compensation%ROWTYPE; v_eid uuid; v_duid uuid; v_muid uuid;
BEGIN
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF o.id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF o.return_status = 'returned' THEN RETURN jsonb_build_object('ok', true, 'already', true); END IF;
  IF o.return_status IS DISTINCT FROM 'returning' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_RETURNING', 'return_status', o.return_status);
  END IF;
  SELECT * INTO c FROM public.captain_refusal_compensation WHERE order_id = p_order_id FOR UPDATE;
  IF c.id IS NULL OR c.status <> 'accrued' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'COMPENSATION_STATE', 'status', c.status);
  END IF;
  -- p_refund := false: the refusing customer keeps paying the delivery fee, so
  -- the refund is done by _refusal_refund_retaining_fee right after this call.
  PERFORM public._finalize_order_cancel(p_order_id, 'customer_refusal',
    coalesce(c.reason, 'رفض الاستلام - رجع للتاجر'), true, false, true, 'system');
  PERFORM public._refusal_refund_retaining_fee(p_order_id);
  INSERT INTO public.driver_earnings (driver_id, ride_id, type, amount, currency, description)
  VALUES (c.driver_id, c.ride_id, 'adjustment', c.amount, 'EGP',
          'refusal_compensation order ' || p_order_id::text)
  RETURNING id INTO v_eid;
  UPDATE public.captain_refusal_compensation
     SET status = 'paid', earning_id = v_eid, resolved_at = now() WHERE id = c.id;
  UPDATE public.orders SET return_status = 'returned', updated_at = now() WHERE id = p_order_id;
  SELECT user_id INTO v_duid FROM public.drivers WHERE id = c.driver_id;
  IF v_duid IS NOT NULL THEN
    INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
    VALUES (v_duid, 'تعويضك ' || c.amount::text || ' ج اتضاف',
            CASE WHEN p_auto THEN 'الطلب اتقفل كمرتجع بعد انتهاء مهلة تأكيد التاجر.' ELSE 'التاجر استلم البضاعة المرتجعة.' END,
            'settlement', jsonb_build_object('order_id', p_order_id, 'amount', c.amount), true);
  END IF;
  IF p_auto THEN
    SELECT owner_user_id INTO v_muid FROM public.merchants WHERE id = o.merchant_id;
    IF v_muid IS NOT NULL THEN
      INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
      VALUES (v_muid, 'اتقفل طلب مرتجع تلقائي',
              'الطلب رقم ' || right(p_order_id::text, 6) || ' اتقفل كمرتجع لأنك ما أكدتش الاستلام في المهلة. البضاعة رجعت للمخزون واتحسب التعويض للكابتن.',
              'order', jsonb_build_object('order_id', p_order_id, 'event', 'return_autoclosed'), true);
    END IF;
  END IF;
  PERFORM public.write_audit(CASE WHEN p_auto THEN 'REFUSAL_RETURN_AUTOCLOSED' ELSE 'REFUSAL_COMP_PAID' END,
    'orders', p_order_id::text,
    jsonb_build_object('compensation_id', c.id, 'earning_id', v_eid, 'amount', c.amount));
  RETURN jsonb_build_object('ok', true, 'already', false, 'paid', c.amount);
END $$;
REVOKE ALL ON FUNCTION public._refusal_close_returned(uuid,boolean) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.merchant_confirm_return(p_order_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public','pg_temp' AS $$
DECLARE v_uid uuid := auth.uid(); v_m uuid;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT merchant_id INTO v_m FROM public.orders WHERE id = p_order_id;
  IF v_m IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF NOT (public.is_merchant_owner(v_m) OR public._is_owner_uid(v_uid)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  RETURN public._refusal_close_returned(p_order_id, false);
END $$;

CREATE OR REPLACE FUNCTION public.refusal_return_autoclose_sweep()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public','pg_temp' AS $$
DECLARE v_h integer; r record; v_ok integer := 0; v_fail integer := 0;
BEGIN
  SELECT refusal_return_window_hours INTO v_h FROM public.platform_settings WHERE id = 'default';
  FOR r IN SELECT c.order_id FROM public.captain_refusal_compensation c
            JOIN public.orders o ON o.id = c.order_id
           WHERE c.status = 'accrued' AND o.return_status = 'returning'
             AND c.created_at < now() - make_interval(hours => coalesce(v_h, 12))
           ORDER BY c.created_at LIMIT 200
  LOOP
    BEGIN
      PERFORM public._refusal_close_returned(r.order_id, true);
      v_ok := v_ok + 1;
    EXCEPTION WHEN OTHERS THEN
      v_fail := v_fail + 1;  -- retried next run; the rest still close
    END;
  END LOOP;
  RETURN jsonb_build_object('closed', v_ok, 'failed', v_fail);
END $$;
REVOKE ALL ON FUNCTION public.refusal_return_autoclose_sweep() FROM PUBLIC, anon, authenticated;

DO $cron$
BEGIN
  IF to_regnamespace('cron') IS NOT NULL THEN
    PERFORM cron.unschedule(jobid) FROM cron.job WHERE jobname = 'refusal_return_autoclose';
    PERFORM cron.schedule('refusal_return_autoclose', '7 * * * *', 'select public.refusal_return_autoclose_sweep()');
  END IF;
END $cron$;

-- 9. merchant links the new order B (customer 2, created the normal way) to A
CREATE OR REPLACE FUNCTION public.link_redelivery(p_order_a uuid, p_order_b uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public','pg_temp' AS $$
DECLARE
  v_uid uuid := auth.uid(); a public.orders%ROWTYPE; b public.orders%ROWTYPE;
  c public.captain_refusal_compensation%ROWTYPE;
  v_first uuid; v_second uuid;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  IF p_order_a IS NULL OR p_order_b IS NULL OR p_order_a = p_order_b THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_REQUEST');
  END IF;
  -- lock in id order so two concurrent links cannot deadlock
  v_first := least(p_order_a, p_order_b); v_second := greatest(p_order_a, p_order_b);
  PERFORM 1 FROM public.orders WHERE id = v_first FOR UPDATE;
  PERFORM 1 FROM public.orders WHERE id = v_second FOR UPDATE;
  SELECT * INTO a FROM public.orders WHERE id = p_order_a;
  SELECT * INTO b FROM public.orders WHERE id = p_order_b;
  IF a.id IS NULL OR b.id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF NOT (public.is_merchant_owner(a.merchant_id) OR public._is_owner_uid(v_uid)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF a.merchant_id IS DISTINCT FROM b.merchant_id THEN
    RETURN jsonb_build_object('ok', false, 'code', 'DIFFERENT_MERCHANT');
  END IF;
  IF b.redelivery_of = a.id AND a.return_status = 'redelivered' THEN
    RETURN jsonb_build_object('ok', true, 'already', true);
  END IF;
  IF a.return_status IS DISTINCT FROM 'returning' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_RETURNING', 'return_status', a.return_status);
  END IF;
  IF b.redelivery_of IS NOT NULL OR b.status IN ('cancelled','delivered') OR b.user_id = a.user_id THEN
    RETURN jsonb_build_object('ok', false, 'code', 'B_NOT_ELIGIBLE');
  END IF;
  -- B may only ask for goods A actually carries
  IF EXISTS (
    SELECT 1 FROM (SELECT product_id, sum(quantity) q FROM public.order_items WHERE order_id = b.id GROUP BY 1) bi
    LEFT JOIN (SELECT product_id, sum(quantity) q FROM public.order_items WHERE order_id = a.id GROUP BY 1) ai
      USING (product_id)
    WHERE ai.q IS NULL OR bi.q > ai.q) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ITEMS_NOT_COVERED_BY_A');
  END IF;
  SELECT * INTO c FROM public.captain_refusal_compensation WHERE order_id = a.id FOR UPDATE;
  IF c.id IS NULL OR c.status <> 'accrued' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'COMPENSATION_STATE', 'status', c.status);
  END IF;
  -- stock: B already took its quantities; the goods are physically one set, so
  -- give B's quantities back once. A is never restocked (finalized below
  -- with restock=false).
  IF b.stock_decremented THEN
    UPDATE public.products p SET stock_quantity = p.stock_quantity + s.qty
      FROM (SELECT product_id, sum(quantity) qty FROM public.order_items WHERE order_id = b.id GROUP BY 1) s
     WHERE p.id = s.product_id AND p.stock_quantity IS NOT NULL;
  END IF;
  PERFORM public._finalize_order_cancel(a.id, 'customer_refusal',
    'رفض الاستلام - اتسلم لعميل تاني', false, false, true, 'system');
  PERFORM public._refusal_refund_retaining_fee(a.id);
  UPDATE public.orders SET redelivery_of = a.id, updated_at = now() WHERE id = b.id;
  UPDATE public.orders SET return_status = 'redelivered', updated_at = now() WHERE id = a.id;
  UPDATE public.captain_refusal_compensation SET status = 'voided', resolved_at = now() WHERE id = c.id;
  PERFORM public.write_audit('REFUSAL_REDELIVERED', 'orders', a.id::text,
    jsonb_build_object('order_b', b.id, 'compensation_id', c.id));
  RETURN jsonb_build_object('ok', true, 'already', false, 'order_a', a.id, 'order_b', b.id);
END $$;

-- 10. read helpers (apps cannot select the new columns directly)
CREATE OR REPLACE FUNCTION public.get_refusal_status(p_order_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public','pg_temp' AS $$
DECLARE v_uid uuid := auth.uid(); o public.orders%ROWTYPE; c public.captain_refusal_compensation%ROWTYPE;
BEGIN
  SELECT * INTO o FROM public.orders WHERE id = p_order_id;
  IF o.id IS NULL OR v_uid IS NULL THEN RETURN NULL; END IF;
  IF NOT (o.user_id = v_uid OR public.is_merchant_owner(o.merchant_id) OR public._is_owner_uid(v_uid)
          OR EXISTS (SELECT 1 FROM public.drivers d WHERE d.user_id = v_uid AND d.id = o.driver_id)
          OR EXISTS (SELECT 1 FROM public.captain_refusal_compensation x JOIN public.drivers d ON d.id = x.driver_id
                      WHERE x.order_id = o.id AND d.user_id = v_uid)) THEN
    RETURN NULL;
  END IF;
  SELECT * INTO c FROM public.captain_refusal_compensation WHERE order_id = p_order_id;
  RETURN jsonb_build_object('order_id', o.id, 'return_status', o.return_status, 'redelivery_of', o.redelivery_of,
    'compensation', CASE WHEN c.id IS NULL THEN NULL ELSE jsonb_build_object(
        'amount', c.amount, 'status', c.status, 'funded_by', c.funded_by, 'strike_no', c.strike_no,
        'bucket', CASE WHEN public._is_owner_uid(v_uid) THEN c.funding_bucket END) END,
    'delivery_fee', o.delivery_fee);
END $$;


-- 12b. reads for the apps (column-level grants on rides/orders make direct
--      selects of the new columns unsafe, so the apps go through these)
CREATE OR REPLACE FUNCTION public.get_door_state(p_ride_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public','pg_temp' AS $$
DECLARE v_uid uuid := auth.uid(); r public.rides%ROWTYPE; s public.platform_settings%ROWTYPE;
        v_wait integer; v_call timestamptz;
BEGIN
  IF v_uid IS NULL THEN RETURN NULL; END IF;
  SELECT * INTO r FROM public.rides WHERE id = p_ride_id;
  IF r.id IS NULL OR r.order_id IS NULL THEN RETURN NULL; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = r.driver_id AND d.user_id = v_uid)
     AND NOT EXISTS (SELECT 1 FROM public.captain_refusal_compensation x JOIN public.drivers d ON d.id = x.driver_id
                      WHERE x.order_id = r.order_id AND d.user_id = v_uid) THEN
    RETURN NULL;
  END IF;
  SELECT * INTO s FROM public.platform_settings WHERE id = 'default';
  v_wait := s.refusal_absent_min_wait_min;
  SELECT max(w.created_at) INTO v_call FROM public.refusal_wait_log w
   WHERE w.order_id = r.order_id AND w.kind = 'call_attempt'
     AND w.created_at >= coalesce(r.driver_at_dropoff_at, 'epoch'::timestamptz);
  RETURN jsonb_build_object(
    'order_id', r.order_id,
    'arrived', r.driver_at_dropoff_at IS NOT NULL,
    'arrived_at', r.driver_at_dropoff_at,
    'min_wait_min', v_wait,
    'absent_allowed_at', CASE WHEN r.driver_at_dropoff_at IS NULL THEN NULL
                              ELSE r.driver_at_dropoff_at + make_interval(mins => v_wait) END,
    'call_attempt_at', v_call,
    'absent_ready', r.driver_at_dropoff_at IS NOT NULL
                    AND now() >= r.driver_at_dropoff_at + make_interval(mins => v_wait)
                    AND v_call IS NOT NULL);
END $$;

CREATE OR REPLACE FUNCTION public.list_redelivery_candidates(p_order_a uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public','pg_temp' AS $$
DECLARE v_uid uuid := auth.uid(); a public.orders%ROWTYPE;
BEGIN
  IF v_uid IS NULL THEN RETURN '[]'::jsonb; END IF;
  SELECT * INTO a FROM public.orders WHERE id = p_order_a;
  IF a.id IS NULL OR NOT (public.is_merchant_owner(a.merchant_id) OR public._is_owner_uid(v_uid)) THEN
    RETURN '[]'::jsonb;
  END IF;
  RETURN coalesce((SELECT jsonb_agg(jsonb_build_object('id', b.id, 'total_amount', b.total_amount) ORDER BY b.created_at DESC)
    FROM (SELECT id, total_amount, created_at FROM public.orders
           WHERE merchant_id = a.merchant_id AND user_id <> a.user_id AND redelivery_of IS NULL
             AND status IN ('pending','confirmed','preparing','ready')
           ORDER BY created_at DESC LIMIT 20) b), '[]'::jsonb);
END $$;

-- 12c. a returning order must not complete as delivered through any path
CREATE OR REPLACE FUNCTION public._rides_block_complete_while_returning()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public','pg_temp' AS $$
BEGIN
  IF NEW.status = 'completed' AND OLD.status IS DISTINCT FROM 'completed' AND NEW.order_id IS NOT NULL
     AND EXISTS (SELECT 1 FROM public.orders o WHERE o.id = NEW.order_id AND o.return_status = 'returning') THEN
    RAISE EXCEPTION 'ORDER_RETURNING';
  END IF;
  RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS rides_block_complete_while_returning ON public.rides;
CREATE TRIGGER rides_block_complete_while_returning BEFORE UPDATE OF status ON public.rides
  FOR EACH ROW EXECUTE FUNCTION public._rides_block_complete_while_returning();

-- 13. owner-only settings; NULL window/bucket stay NULL until he decides
CREATE OR REPLACE FUNCTION public.set_refusal_settings(
  p_comp_amount numeric DEFAULT NULL,
  p_bucket text DEFAULT NULL, p_radius_m integer DEFAULT NULL, p_location_max_age_s integer DEFAULT NULL,
  p_reason text DEFAULT NULL, p_return_window_hours integer DEFAULT NULL, p_absent_wait_min integer DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public','pg_temp' AS $$
DECLARE v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL OR NOT public._is_owner_uid(v_uid) THEN RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN'); END IF;
  IF p_reason IS NULL OR btrim(p_reason) = '' THEN RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED'); END IF;
  UPDATE public.platform_settings SET
    refusal_comp_amount = coalesce(p_comp_amount, refusal_comp_amount),
    refusal_comp_bucket = coalesce(p_bucket, refusal_comp_bucket),
    arrival_radius_m = coalesce(p_radius_m, arrival_radius_m),
    arrival_location_max_age_s = coalesce(p_location_max_age_s, arrival_location_max_age_s),
    refusal_return_window_hours = coalesce(p_return_window_hours, refusal_return_window_hours),
    refusal_absent_min_wait_min = coalesce(p_absent_wait_min, refusal_absent_min_wait_min)
  WHERE id = 'default';
  PERFORM public.write_audit('REFUSAL_SETTINGS_CHANGED', 'platform_settings', 'default',
    jsonb_build_object('reason', btrim(p_reason), 'comp', p_comp_amount, 'bucket', p_bucket,
                       'radius_m', p_radius_m,
                       'max_age_s', p_location_max_age_s, 'return_window_hours', p_return_window_hours,
                       'absent_wait_min', p_absent_wait_min));
  RETURN jsonb_build_object('ok', true);
END $$;

REVOKE ALL ON FUNCTION
  public.captain_log_call_attempt(uuid), public.captain_attach_refusal_photo(uuid,text,text),
  public.merchant_confirm_return(uuid), public.link_redelivery(uuid,uuid),
  public.get_refusal_status(uuid),
  public.get_door_state(uuid), public.list_redelivery_candidates(uuid),
  public.set_refusal_settings(numeric,text,integer,integer,text,integer,integer)
FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION
  public.captain_log_call_attempt(uuid), public.captain_attach_refusal_photo(uuid,text,text),
  public.merchant_confirm_return(uuid), public.link_redelivery(uuid,uuid),
  public.get_refusal_status(uuid),
  public.get_door_state(uuid), public.list_redelivery_candidates(uuid),
  public.set_refusal_settings(numeric,text,integer,integer,text,integer,integer)
TO authenticated;

NOTIFY pgrst, 'reload schema';

-- 14. PART B: anchored patch of report_delivery_refusal(uuid,text)
DO $b$
DECLARE
  v_oid oid := to_regprocedure('public.report_delivery_refusal(uuid,text)');
  v_def text; v_new text; v_n integer;
  a1 text := $a$  -- Lifetime stat kept for records; the policy window is MONTHLY (mig 185),$a$;
  a2 text := $a$  -- 194: shared finalizer (coupon release included since 193's policy).
  perform public._finalize_order_cancel(
    p_order_id, 'customer_refusal', coalesce(p_reason, 'رفض الاستلام'),
    true, true, true, 'system');
$a$;
  a3 text := $a$    return jsonb_build_object('ok', true, 'action', 'account_suspended',$a$;
  a4 text := $a$            'العميل رفض استلام الطلب',
            'تم إلغاء الطلب رقم ' || v_short || ' بسبب رفض العميل الاستلام.',$a$;
  n1 text := $a$  -- 806: a refusal needs 792's recorded arrival at the customer.
  if not exists (select 1 from public.rides rr
                  where rr.order_id = p_order_id and rr.driver_id = v_order.driver_id
                    and rr.status not in ('completed','cancelled')
                    and rr.driver_at_dropoff_at is not null) then
    raise exception 'ARRIVAL_NOT_RECORDED';
  end if;

$a$ || a1;
  n2 text := $a$  -- 806: the goods are with the captain. No refund, restock or cancel here:
  -- the order goes to 'returning' and closes through merchant_confirm_return
  -- or link_redelivery, each of which calls the finalizer once.
  perform public._refusal_accrue(p_order_id, p_reason);
$a$;
  n3 text := $a$    perform public._refusal_accrue(p_order_id, p_reason);
$a$ || a3;
  n4 text := $a$            'الطلب راجع للمحل',
            'العميل رفض استلام الطلب رقم ' || v_short || '. الكابتن راجع بالبضاعة، أكد استلامها لما توصل.',$a$;
BEGIN
  IF v_oid IS NULL THEN RAISE EXCEPTION '806 B A0: report_delivery_refusal(uuid,text) missing'; END IF;
  v_def := pg_get_functiondef(v_oid);
  IF position('806 B' in v_def) > 0 OR position('_refusal_accrue' in v_def) > 0 THEN
    RAISE EXCEPTION '806 B A0: report_delivery_refusal is already the 806 body';
  END IF;
  v_new := v_def;
  v_n := (length(v_new) - length(replace(v_new, a1, ''))) / length(a1);
  IF v_n <> 1 THEN RAISE EXCEPTION '806 B: anchor 1 (policy window comment) found % times, expected 1; body drifted', v_n; END IF;
  v_new := replace(v_new, a1, n1);
  v_n := (length(v_def) - length(replace(v_def, a2, ''))) / length(a2);
  IF v_n <> 1 THEN RAISE EXCEPTION '806 B: anchor 2 (finalize at refusal) found % times, expected 1; body drifted', v_n; END IF;
  v_new := replace(v_new, a2, n2);
  v_n := (length(v_def) - length(replace(v_def, a3, ''))) / length(a3);
  IF v_n <> 1 THEN RAISE EXCEPTION '806 B: anchor 3 (account_suspended return) found % times, expected 1; body drifted', v_n; END IF;
  v_new := replace(v_new, a3, n3);
  v_n := (length(v_def) - length(replace(v_def, a4, ''))) / length(a4);
  IF v_n <> 1 THEN RAISE EXCEPTION '806 B: anchor 4 (merchant warning text) found % times, expected 1; body drifted', v_n; END IF;
  v_new := replace(v_new, a4, n4);
  EXECUTE v_new;
  v_def := pg_get_functiondef(v_oid);
  IF (length(v_def) - length(replace(v_def, '_refusal_accrue', ''))) / length('_refusal_accrue') <> 2
     OR position('ARRIVAL_NOT_RECORDED' in v_def) = 0
     OR position('_finalize_order_cancel' in v_def) > 0
     OR position($q$'public', 'pg_temp'$q$ in v_def) = 0 THEN
    RAISE EXCEPTION '806 B postcheck: report_delivery_refusal is not the expected 806 body (need 2 accrual calls, arrival check, no finalizer call, 550 search_path kept)';
  END IF;
END
$b$;
NOTIFY pgrst, 'reload schema';
