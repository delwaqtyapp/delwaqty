-- 806: door refusal, goods return, redelivery to a second customer, and the
-- captain's 10 EGP compensation.  PART A: everything that does NOT anchor on
-- an existing function body.  Part B (three anchored patches) is NOT in this
-- file yet; see "NOT IN THIS FILE" below.
--
-- Owner's model (Dec 5 2026, voice), in his terms:
--  * no customer cancel once the order left the shop (already true: 393
--    cancel_order returns OUT_FOR_DELIVERY once the ride is inTrip);
--  * captain reached the customer (shown on the system) and the customer
--    refuses to receive / refuses to give the QR: captain gets 10 EGP;
--  * first two times the platform pays the 10, from the third on the customer;
--  * goods return to the merchant, or the captain delivers them to another
--    nearby customer (merchant opens a new order with the same items);
--  * returned: captain keeps the 10. Redelivered: no 10, he is paid for B.
-- No new fee or penalty is added. The 10 is his number (platform_settings,
-- editable). The 150 m arrival radius and the 120 s location freshness are
-- TECHNICAL checks, not fees, adjustable in platform_settings.
--
-- STILL OPEN WITH THE OWNER, deliberately NOT guessed:
--   A. which platform-wallet compartment pays the platform-funded 10:
--      platform_settings.refusal_comp_bucket is NULL until he answers; while
--      NULL, a platform-funded accrual raises BUCKET_NOT_DECIDED. His answer
--      is one owner call to set_refusal_settings, no code change. This file
--      records the bucket on the row and in the audit; moving money between
--      wallet compartments is wired when he names the table.
--   B. free cancels per customer per month or lifetime:
--      platform_settings.refusal_window is NULL until he answers; while NULL,
--      the strike count raises WINDOW_NOT_DECIDED. Same: one owner call.
--   C. whether the 10 replaces the 5-day suspension: not touched here.
--   D. whether an unpaid 10 blocks the next checkout: this file only
--      provides customer_open_refusal_charge(); the create_order block is not
--      written.
--
-- DECISIONS MADE BY THE OWNER'S DELEGATE (main), recorded here:
--   * customer's 10 is voided when goods are redelivered, refunded if already
--     collected; the strike still counts;
--   * B refused follows the same rules, own row; one RETURNED per physical
--     goods, so the captain gets the 10 once, on the order that ends returned;
--   * the captain gets the full 10, no commission taken from it.
--
-- MONEY SHAPE (what moves when):
--   refusal: row captain_refusal_compensation 'accrued' (UNIQUE per order);
--            order.return_status='returning'. NOTHING is paid, refunded or
--            restocked yet. The customer's wallet refund, coupon release and
--            restock all happen ONCE at closure, through the existing
--            _finalize_order_cancel (terminal-state guarded), so no step can
--            repeat. TRADEOFF: a wallet-paid customer's refund waits for the
--            merchant to confirm the goods back or for a redelivery link; the
--            admin follow-up list covers a stuck return.
--   RETURNED (merchant_confirm_return): finalizer (restock, refund) ->
--            comp row 'paid' and ONE driver_earnings row (type 'adjustment',
--            order_id NULL on purpose, so _record_order_settlement's
--            "earning exists for order" idempotency check is never tripped).
--   REDELIVERED (link_redelivery): B's already-taken stock for the shared
--            goods is put back once (the goods are physically one set), A is
--            finalized without restock (refund still), comp row 'voided',
--            customer charge 'voided' (+ wallet refund if it was settled).
--   Customer-funded 10 (strike >= 3): customer_charges row 'open'. It is
--            collected only by the customer himself (settle_my_refusal_charge)
--            because wallet_pay refuses any caller that is not the payer.
--            Customer-funded never creates a platform expense.
--
-- FUNCTION OWNERSHIP once the whole 806 stack lands:
--   new here, owned by 806: _refusal_strike_no, _refusal_accrue,
--     captain_arrived_customer, merchant_confirm_return, link_redelivery,
--     settle_my_refusal_charge, owner_waive_refusal_charge,
--     customer_open_refusal_charge, get_refusal_status, set_refusal_settings.
--   to be anchor-patched in PART B (owner stays the earlier migration, 806
--     only patches by exact anchor): report_delivery_refusal (393/effective),
--     _finalize_order_cancel (601/effective), cancel_order (393/effective).
--
-- PART B (section 14, anchored, one exact hit per fragment or the whole
--   migration aborts): report_delivery_refusal. Effective body = 393 CREATE
--   plus 550 (search_path) and 658 (grants), identical on master, 749 and 801
--   tips (anchor dossier, pushing agent, Dec 5). Edits: require arrival;
--   replace the unconditional finalize-at-refusal (restock + refund while the
--   goods are with the captain) with _refusal_accrue; also accrue on the
--   "3rd monthly refusal" branch, which used to leave the order stuck in
--   'delivering'. The 5-day suspension on that branch is UNTOUCHED (decision C
--   open). _finalize_order_cancel needs NO patch: 806 only calls it, with the
--   existing signature; 785/787/801 rewrites do not change that signature.
--   cancel_order needs no patch. accept_ride_request (805) is not touched.
--   Merge order: 801 and 805 may land before or after 806; 806 anchors on none
--   of the text they rewrite.
--   KNOWN SIDE EFFECT until the owner answers A and B: reporting a refusal
--   raises BUCKET_NOT_DECIDED / WINDOW_NOT_DECIDED, so a captain cannot file a
--   door refusal. Set both with set_refusal_settings before this ships.
--   Two counters: the existing warning text counts refusal_events per Cairo
--   month; the 10 EGP strike uses refusal_window. If he picks lifetime they
--   differ; the warning wording is then decision B's follow-up.
--
-- UNTESTED: written without Postgres. Fixtures in the pgTAP file use minimal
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
END
$pre$;

-- 1. settings (all editable only through set_refusal_settings, owner only)
ALTER TABLE public.platform_settings
  ADD COLUMN IF NOT EXISTS refusal_comp_amount numeric NOT NULL DEFAULT 10 CHECK (refusal_comp_amount > 0),
  ADD COLUMN IF NOT EXISTS refusal_free_strikes integer NOT NULL DEFAULT 2 CHECK (refusal_free_strikes >= 0),
  ADD COLUMN IF NOT EXISTS refusal_window text CHECK (refusal_window IN ('month','lifetime')),
  ADD COLUMN IF NOT EXISTS refusal_comp_bucket text CHECK (refusal_comp_bucket IN ('assurance','operating')),
  ADD COLUMN IF NOT EXISTS arrival_radius_m integer NOT NULL DEFAULT 150 CHECK (arrival_radius_m BETWEEN 30 AND 1000),
  ADD COLUMN IF NOT EXISTS arrival_location_max_age_s integer NOT NULL DEFAULT 120 CHECK (arrival_location_max_age_s BETWEEN 15 AND 900);

-- 2. columns on rides and orders
ALTER TABLE public.rides  ADD COLUMN IF NOT EXISTS arrived_customer_at timestamptz;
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
  funded_by text NOT NULL CHECK (funded_by IN ('platform','customer')),
  funding_bucket text CHECK (funding_bucket IN ('assurance','operating')),
  strike_no integer NOT NULL CHECK (strike_no >= 1),
  earning_id uuid,
  reason text,
  created_at timestamptz NOT NULL DEFAULT now(),
  resolved_at timestamptz,
  CHECK (funded_by = 'customer' OR funding_bucket IS NOT NULL),
  CHECK (funded_by = 'platform' OR funding_bucket IS NULL)
);

-- 4. customer charge: only for funded_by='customer'; one per refused order
CREATE TABLE IF NOT EXISTS public.customer_charges (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL,
  order_id uuid NOT NULL UNIQUE REFERENCES public.orders(id),
  compensation_id uuid NOT NULL UNIQUE REFERENCES public.captain_refusal_compensation(id),
  amount numeric NOT NULL CHECK (amount > 0),
  reason text NOT NULL DEFAULT 'refusal_compensation',
  status text NOT NULL DEFAULT 'open' CHECK (status IN ('open','settled','waived','voided')),
  refunded boolean NOT NULL DEFAULT false,
  waived_by uuid, waive_reason text,
  created_at timestamptz NOT NULL DEFAULT now(),
  resolved_at timestamptz
);

ALTER TABLE public.captain_refusal_compensation ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.customer_charges ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS refusal_comp_driver_read ON public.captain_refusal_compensation;
CREATE POLICY refusal_comp_driver_read ON public.captain_refusal_compensation FOR SELECT
  USING (EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = driver_id AND d.user_id = auth.uid()));
DROP POLICY IF EXISTS customer_charges_own_read ON public.customer_charges;
CREATE POLICY customer_charges_own_read ON public.customer_charges FOR SELECT
  USING (user_id = auth.uid());
REVOKE ALL ON public.captain_refusal_compensation, public.customer_charges FROM anon, authenticated;
GRANT SELECT ON public.captain_refusal_compensation, public.customer_charges TO authenticated;

-- 5. strike count: window comes from settings, NULL = not decided = loud error
CREATE OR REPLACE FUNCTION public._refusal_strike_no(p_user_id uuid, p_order_id uuid)
RETURNS integer LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public','pg_temp' AS $$
DECLARE v_window text; v_n integer;
BEGIN
  SELECT refusal_window INTO v_window FROM public.platform_settings WHERE id = 'default';
  IF v_window IS NULL THEN RAISE EXCEPTION 'WINDOW_NOT_DECIDED'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.refusal_events WHERE user_id = p_user_id AND order_id = p_order_id) THEN
    RAISE EXCEPTION 'REFUSAL_EVENT_MISSING';
  END IF;
  SELECT count(*) INTO v_n FROM public.refusal_events
   WHERE user_id = p_user_id
     AND (v_window = 'lifetime'
          OR created_at >= date_trunc('month', now() AT TIME ZONE 'Africa/Cairo') AT TIME ZONE 'Africa/Cairo');
  RETURN v_n;
END $$;

-- 6. accrual: called by the anchored report_delivery_refusal (PART B), after it
--    wrote the refusal_events row. Idempotent: a retry returns the same row.
CREATE OR REPLACE FUNCTION public._refusal_accrue(p_order_id uuid, p_reason text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public','pg_temp' AS $$
DECLARE
  o public.orders%ROWTYPE; r public.rides%ROWTYPE; s public.platform_settings%ROWTYPE;
  c public.captain_refusal_compensation%ROWTYPE;
  v_strike integer; v_funded text; v_bucket text; v_cid uuid;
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
  IF r.id IS NULL OR r.arrived_customer_at IS NULL THEN RAISE EXCEPTION 'ARRIVAL_NOT_RECORDED'; END IF;
  SELECT * INTO s FROM public.platform_settings WHERE id = 'default';
  v_strike := public._refusal_strike_no(o.user_id, p_order_id);
  IF v_strike > s.refusal_free_strikes THEN
    v_funded := 'customer'; v_bucket := NULL;
  ELSE
    v_funded := 'platform'; v_bucket := s.refusal_comp_bucket;
    IF v_bucket IS NULL THEN RAISE EXCEPTION 'BUCKET_NOT_DECIDED'; END IF;
  END IF;
  INSERT INTO public.captain_refusal_compensation
    (order_id, driver_id, ride_id, customer_id, amount, funded_by, funding_bucket, strike_no, reason)
  VALUES (p_order_id, o.driver_id, r.id, o.user_id, s.refusal_comp_amount, v_funded, v_bucket, v_strike, p_reason)
  RETURNING id INTO v_cid;
  IF v_funded = 'customer' THEN
    INSERT INTO public.customer_charges (user_id, order_id, compensation_id, amount)
    VALUES (o.user_id, p_order_id, v_cid, s.refusal_comp_amount);
    INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
    VALUES (o.user_id, 'تعويض الكابتن ' || s.refusal_comp_amount::text || ' ج',
            'ده رفض الاستلام رقم ' || v_strike::text || ' منك. المرتين الأوليين على المنصة، من الثالثة التعويض على العميل.',
            'order', jsonb_build_object('order_id', p_order_id, 'event', 'refusal_charge', 'strike_no', v_strike), true);
  END IF;
  UPDATE public.orders SET return_status = 'returning', updated_at = now() WHERE id = p_order_id;
  PERFORM public.write_audit('REFUSAL_COMP_ACCRUED', 'orders', p_order_id::text,
    jsonb_build_object('compensation_id', v_cid, 'funded_by', v_funded, 'bucket', v_bucket,
                       'strike_no', v_strike, 'amount', s.refusal_comp_amount));
  RETURN jsonb_build_object('ok', true, 'already', false, 'compensation_id', v_cid,
                            'funded_by', v_funded, 'amount', s.refusal_comp_amount, 'strike_no', v_strike);
END $$;
REVOKE ALL ON FUNCTION public._refusal_strike_no(uuid,uuid), public._refusal_accrue(uuid,text) FROM PUBLIC, anon, authenticated;

-- 7. captain: "I reached the customer", verified against his last location
CREATE OR REPLACE FUNCTION public.captain_arrived_customer(p_order_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public','pg_temp' AS $$
DECLARE
  v_uid uuid := auth.uid(); o public.orders%ROWTYPE; r public.rides%ROWTYPE; s public.platform_settings%ROWTYPE;
  l public.driver_locations%ROWTYPE; v_m numeric;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF o.id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF NOT EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = o.driver_id AND d.user_id = v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF o.status <> 'delivering' THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_OUT_FOR_DELIVERY'); END IF;
  IF o.delivery_latitude IS NULL OR o.delivery_longitude IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_DELIVERY_POINT');
  END IF;
  SELECT * INTO r FROM public.rides
   WHERE order_id = p_order_id AND driver_id = o.driver_id AND status NOT IN ('completed','cancelled')
   ORDER BY created_at DESC LIMIT 1;
  IF r.id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NO_ACTIVE_RIDE'); END IF;
  IF r.arrived_customer_at IS NOT NULL THEN
    RETURN jsonb_build_object('ok', true, 'already', true, 'arrived_customer_at', r.arrived_customer_at);
  END IF;
  SELECT * INTO s FROM public.platform_settings WHERE id = 'default';
  SELECT * INTO l FROM public.driver_locations WHERE driver_id = o.driver_id;
  IF l.driver_id IS NULL OR l.updated_at IS NULL
     OR l.updated_at < now() - make_interval(secs => s.arrival_location_max_age_s) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'LOCATION_STALE');
  END IF;
  v_m := public.haversine_km(l.latitude::float8, l.longitude::float8,
                             o.delivery_latitude::float8, o.delivery_longitude::float8)::numeric * 1000;
  IF v_m > s.arrival_radius_m THEN
    RETURN jsonb_build_object('ok', false, 'code', 'TOO_FAR', 'distance_m', round(v_m), 'radius_m', s.arrival_radius_m);
  END IF;
  UPDATE public.rides SET arrived_customer_at = now() WHERE id = r.id;
  RETURN jsonb_build_object('ok', true, 'already', false, 'distance_m', round(v_m));
END $$;

-- 8. merchant: goods are back -> close A, pay the captain's 10 once
CREATE OR REPLACE FUNCTION public.merchant_confirm_return(p_order_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public','pg_temp' AS $$
DECLARE
  v_uid uuid := auth.uid(); o public.orders%ROWTYPE; c public.captain_refusal_compensation%ROWTYPE;
  v_eid uuid; v_duid uuid;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF o.id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF NOT (public.is_merchant_owner(o.merchant_id) OR public._is_owner_uid(v_uid)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF o.return_status = 'returned' THEN RETURN jsonb_build_object('ok', true, 'already', true); END IF;
  IF o.return_status IS DISTINCT FROM 'returning' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_RETURNING', 'return_status', o.return_status);
  END IF;
  SELECT * INTO c FROM public.captain_refusal_compensation WHERE order_id = p_order_id FOR UPDATE;
  IF c.id IS NULL OR c.status <> 'accrued' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'COMPENSATION_STATE', 'status', c.status);
  END IF;
  PERFORM public._finalize_order_cancel(p_order_id, 'customer_refusal',
    coalesce(c.reason, 'رفض الاستلام - رجع للتاجر'), true, true, true, 'system');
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
            'التاجر استلم البضاعة المرتجعة.', 'settlement',
            jsonb_build_object('order_id', p_order_id, 'amount', c.amount), true);
  END IF;
  PERFORM public.write_audit('REFUSAL_COMP_PAID', 'orders', p_order_id::text,
    jsonb_build_object('compensation_id', c.id, 'earning_id', v_eid, 'amount', c.amount));
  RETURN jsonb_build_object('ok', true, 'already', false, 'paid', c.amount);
END $$;

-- 9. merchant links the new order B (customer 2, created the normal way) to A
CREATE OR REPLACE FUNCTION public.link_redelivery(p_order_a uuid, p_order_b uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public','pg_temp' AS $$
DECLARE
  v_uid uuid := auth.uid(); a public.orders%ROWTYPE; b public.orders%ROWTYPE;
  c public.captain_refusal_compensation%ROWTYPE; ch public.customer_charges%ROWTYPE;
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
    'رفض الاستلام - اتسلم لعميل تاني', false, true, true, 'system');
  UPDATE public.orders SET redelivery_of = a.id, updated_at = now() WHERE id = b.id;
  UPDATE public.orders SET return_status = 'redelivered', updated_at = now() WHERE id = a.id;
  UPDATE public.captain_refusal_compensation SET status = 'voided', resolved_at = now() WHERE id = c.id;
  SELECT * INTO ch FROM public.customer_charges WHERE compensation_id = c.id FOR UPDATE;
  IF ch.id IS NOT NULL THEN
    IF ch.status = 'settled' AND NOT ch.refunded THEN
      PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);
      PERFORM public._wallet_credit(ch.user_id, ch.amount, 'Refund refusal compensation (goods redelivered)',
                                    'refund', ch.id);
      UPDATE public.customer_charges SET refunded = true WHERE id = ch.id;
    END IF;
    IF ch.status IN ('open','settled') THEN
      UPDATE public.customer_charges SET status = 'voided', resolved_at = now() WHERE id = ch.id;
    END IF;
  END IF;
  PERFORM public.write_audit('REFUSAL_REDELIVERED', 'orders', a.id::text,
    jsonb_build_object('order_b', b.id, 'compensation_id', c.id, 'charge_id', ch.id));
  RETURN jsonb_build_object('ok', true, 'already', false, 'order_a', a.id, 'order_b', b.id);
END $$;

-- 10. customer pays his own open charge (wallet_pay only accepts the payer)
CREATE OR REPLACE FUNCTION public.settle_my_refusal_charge(p_charge_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public','pg_temp' AS $$
DECLARE v_uid uuid := auth.uid(); ch public.customer_charges%ROWTYPE; v_res jsonb;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT * INTO ch FROM public.customer_charges WHERE id = p_charge_id FOR UPDATE;
  IF ch.id IS NULL OR ch.user_id <> v_uid THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF ch.status = 'settled' THEN RETURN jsonb_build_object('ok', true, 'already', true); END IF;
  IF ch.status <> 'open' THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_OPEN', 'status', ch.status); END IF;
  v_res := public.wallet_pay(p_user_id := v_uid, p_amount := ch.amount,
             p_description := 'Captain compensation (refused delivery)',
             p_reference_type := 'refusal_comp', p_reference_id := ch.id);
  IF coalesce((v_res ->> 'ok')::boolean, false) IS NOT TRUE THEN
    RETURN jsonb_build_object('ok', false, 'code', coalesce(v_res ->> 'code', 'INSUFFICIENT_WALLET_BALANCE'));
  END IF;
  UPDATE public.customer_charges SET status = 'settled', resolved_at = now() WHERE id = ch.id;
  RETURN jsonb_build_object('ok', true, 'already', false, 'amount', ch.amount);
END $$;

-- 11. owner waives an OPEN charge (audited, reason required)
CREATE OR REPLACE FUNCTION public.owner_waive_refusal_charge(p_charge_id uuid, p_reason text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public','pg_temp' AS $$
DECLARE v_uid uuid := auth.uid(); ch public.customer_charges%ROWTYPE;
BEGIN
  IF v_uid IS NULL OR NOT public._is_owner_uid(v_uid) THEN RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN'); END IF;
  IF p_reason IS NULL OR btrim(p_reason) = '' THEN RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED'); END IF;
  SELECT * INTO ch FROM public.customer_charges WHERE id = p_charge_id FOR UPDATE;
  IF ch.id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF ch.status = 'waived' THEN RETURN jsonb_build_object('ok', true, 'already', true); END IF;
  IF ch.status <> 'open' THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_OPEN', 'status', ch.status); END IF;
  UPDATE public.customer_charges SET status = 'waived', waived_by = v_uid, waive_reason = btrim(p_reason), resolved_at = now()
   WHERE id = ch.id;
  PERFORM public.write_audit('REFUSAL_CHARGE_WAIVED', 'customer_charges', ch.id::text,
    jsonb_build_object('reason', btrim(p_reason), 'order_id', ch.order_id));
  RETURN jsonb_build_object('ok', true, 'already', false);
END $$;

-- 12. read helpers (the checkout block, if he wants it, calls the first one)
CREATE OR REPLACE FUNCTION public.customer_open_refusal_charge(p_user_id uuid DEFAULT NULL)
RETURNS numeric LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public','pg_temp' AS $$
  SELECT coalesce(sum(amount), 0) FROM public.customer_charges
   WHERE user_id = coalesce(p_user_id, auth.uid()) AND status = 'open'
     AND (p_user_id IS NULL OR p_user_id = auth.uid() OR public._is_owner_uid(auth.uid()));
$$;

CREATE OR REPLACE FUNCTION public.get_refusal_status(p_order_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public','pg_temp' AS $$
DECLARE v_uid uuid := auth.uid(); o public.orders%ROWTYPE; c public.captain_refusal_compensation%ROWTYPE; ch public.customer_charges%ROWTYPE;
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
  SELECT * INTO ch FROM public.customer_charges WHERE order_id = p_order_id;
  RETURN jsonb_build_object('order_id', o.id, 'return_status', o.return_status, 'redelivery_of', o.redelivery_of,
    'compensation', CASE WHEN c.id IS NULL THEN NULL ELSE jsonb_build_object(
        'amount', c.amount, 'status', c.status, 'funded_by', c.funded_by, 'strike_no', c.strike_no,
        'bucket', CASE WHEN public._is_owner_uid(v_uid) THEN c.funding_bucket END) END,
    'customer_charge', CASE WHEN ch.id IS NULL OR NOT (o.user_id = v_uid OR public._is_owner_uid(v_uid)) THEN NULL
        ELSE jsonb_build_object('id', ch.id, 'amount', ch.amount, 'status', ch.status) END);
END $$;

-- 13. owner-only settings; NULL window/bucket stay NULL until he decides
CREATE OR REPLACE FUNCTION public.set_refusal_settings(
  p_comp_amount numeric DEFAULT NULL, p_free_strikes integer DEFAULT NULL, p_window text DEFAULT NULL,
  p_bucket text DEFAULT NULL, p_radius_m integer DEFAULT NULL, p_location_max_age_s integer DEFAULT NULL,
  p_reason text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public','pg_temp' AS $$
DECLARE v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL OR NOT public._is_owner_uid(v_uid) THEN RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN'); END IF;
  IF p_reason IS NULL OR btrim(p_reason) = '' THEN RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED'); END IF;
  UPDATE public.platform_settings SET
    refusal_comp_amount = coalesce(p_comp_amount, refusal_comp_amount),
    refusal_free_strikes = coalesce(p_free_strikes, refusal_free_strikes),
    refusal_window = coalesce(p_window, refusal_window),
    refusal_comp_bucket = coalesce(p_bucket, refusal_comp_bucket),
    arrival_radius_m = coalesce(p_radius_m, arrival_radius_m),
    arrival_location_max_age_s = coalesce(p_location_max_age_s, arrival_location_max_age_s)
  WHERE id = 'default';
  PERFORM public.write_audit('REFUSAL_SETTINGS_CHANGED', 'platform_settings', 'default',
    jsonb_build_object('reason', btrim(p_reason), 'comp', p_comp_amount, 'free', p_free_strikes,
                       'window', p_window, 'bucket', p_bucket, 'radius_m', p_radius_m, 'max_age_s', p_location_max_age_s));
  RETURN jsonb_build_object('ok', true);
END $$;

REVOKE ALL ON FUNCTION
  public.captain_arrived_customer(uuid), public.merchant_confirm_return(uuid), public.link_redelivery(uuid,uuid),
  public.settle_my_refusal_charge(uuid), public.owner_waive_refusal_charge(uuid,text),
  public.customer_open_refusal_charge(uuid), public.get_refusal_status(uuid),
  public.set_refusal_settings(numeric,integer,text,text,integer,integer,text)
FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION
  public.captain_arrived_customer(uuid), public.merchant_confirm_return(uuid), public.link_redelivery(uuid,uuid),
  public.settle_my_refusal_charge(uuid), public.owner_waive_refusal_charge(uuid,text),
  public.customer_open_refusal_charge(uuid), public.get_refusal_status(uuid),
  public.set_refusal_settings(numeric,integer,text,text,integer,integer,text)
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
  n1 text := $a$  -- 806: a refusal needs a recorded arrival at the customer (captain_arrived_customer).
  if not exists (select 1 from public.rides rr
                  where rr.order_id = p_order_id and rr.driver_id = v_order.driver_id
                    and rr.status not in ('completed','cancelled')
                    and rr.arrived_customer_at is not null) then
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
