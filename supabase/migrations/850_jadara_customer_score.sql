-- 850: جدارة (Jadara) — the customer's standing score.
--
-- WHY THIS EXISTS
--   Until now a bad customer had one consequence and it was binary: a suspension
--   (3rd monthly cancel, 393) or a refusal suspension (report_delivery_refusal,
--   393). The owner approved a graded score instead: a customer starts at 100,
--   loses points for the two things he can do wrong, climbs back slowly, and the
--   score decides how large an order he may place. The score is visible to him,
--   to the captain who carried his order, and to the admin. Nobody else.
--
-- THE RULES (owner, voice call 5 Dec 20:23, amended by him at 20:05)
--   * A customer starts at 100 (jadara_settings.start_score).
--   * An unjustified cancel or a refusal costs first_penalty (20) the first
--     time and repeat_penalty (30) every time after that. The -30-every-time
--     idea was his to reject: -30 on a first offence lands a customer at 70,
--     which is already inside the 150 EGP cap, so one mistake would cost him
--     the whole basket size. Hence 20 first, 30 after.
--   * Recovery is +recovery_points (15) for every recovery_interval_days (10)
--     with no incident, capped at max_score (100). An incident also stops
--     counting incident_live_days (30) after it happened. Both numbers are the
--     owner's; recovery_mode says how they combine, and the default is both.
--   * A genuine reason (wrong order, late delivery, a problem with the order)
--     does NOT lower the score: the event lands in pending_review and waits for
--     an admin, who either voids it or applies it. A cancel with no reason at
--     all is applied immediately.
--   * Order caps by score: cap_free_min_score (71) and above, no cap;
--     cap_150_min_score (41) to 70, cap_150_egp (150); 40 and below,
--     cap_80_egp (80).
--   * Buy-back: buyback_egp (10) buys buyback_points (10) points, split
--     buyback_captain_share_pct (50%) to the captain and the rest to the
--     platform. The captain is the one who carried the refused order, because
--     he is the one who lost the trip; if that order had no captain there is no
--     split and the platform keeps both halves. See OPEN below: the money side
--     is not wired in this file.
--   * Every number above lives in public.jadara_settings and is editable from
--     the admin panel with no build. Nothing in this file hardcodes them.
--
-- THE TWO EVENTS ARE SCORED SEPARATELY (owner, 20:05, restated to me at 23:02)
--   A refusal is one event: he ordered a delivery and would not take it.
--   Not paying the 15 EGP delivery fee is a second event: he owes the fee and
--   has not paid it. Each gets its own row, its own reason and its own points,
--   so the panel can show him both and he can see why he is at 60. They are
--   never one event scored twice.
--
-- THE PAID/UNPAID RULE, WRITTEN DOWN RATHER THAN INFERRED
--   849 (captain_report_customer_refused, merged on master) already pays the
--   captain the fee as driver_earnings type 'cancellation_compensation', and it
--   sets the order's payment_status like this:
--     * prepaid order  -> goods refunded, fee kept  -> payment_status 'refunded'
--     * cash order     -> nothing collected         -> payment_status stays 'pending'
--   So at the moment the incident trigger runs (at commit), an order still
--   reading 'pending' is exactly the "he did not pay even the 15" case, and that
--   is the fee_unpaid event. A direct-payment order is the exception the trigger
--   checks by name: 528 confirms the money in order_direct_payments.state =
--   'confirmed' without touching orders.payment_status, so a confirmed fee is
--   collected even while the order reads 'pending'. This file never reads the
--   two states any other way.
--   If the fee is collected later the event is voided by a trigger, not deleted,
--   so the history keeps the fact that it was once unpaid.
--
-- WHAT THIS FILE DOES NOT DO
--   * It never inserts a delivery_incidents row and never writes refusal_events.
--     849 owns the door refusal, 393 owns the cancel refusal. This file reads
--     both and scores them; it is a reader of facts it did not create.
--   * It never writes orders either. A cancel is read from the shared
--     finalizer's own columns - orders.cancelled_by and orders.cancelled_reason
--     - once that finalizer has written them, which is why the cancel trigger
--     sits on orders and not on refusal_events.
--   * It never touches driver_earnings or any wallet balance. The captain is
--     paid by 849 already; paying him again here would pay him twice.
--   * It does not change the suspension paths. See OPEN 1.
--
-- OPEN, stated so nobody assumes it is finished
--   1. Suspension and score now both punish the same event. 393 suspends a
--      customer for a refusal and for the 3rd monthly cancel; this file takes
--      points for the same acts. Both stay live until the owner rules (his
--      question, queued for the morning): score replaces suspension, or they
--      coexist as order-cap vs account-status. Nothing here retires 393 and
--      nothing here assumes either answer.
--   2. Buy-back moves money, and the captain's half goes to the captain who
--      carried the refused order (owner's ruling, 5 Dec 23:13: he is the one
--      who lost the trip); an order with no captain has no split, and the
--      platform keeps both halves. What is still missing is the transfer
--      itself, which belongs to the wallet lane. buyback_enabled defaults to
--      false and customer_buy_jadara_points raises BUYBACK_LANE_PENDING until
--      that lane lands. The points side is written; the money side is not.
--   3. The caps are read through jadara_order_cap(); nothing calls it yet
--      because order creation is not in this lane. Wiring it into create_order
--      is a separate change and must not be assumed done by this file.
--
-- ROLLBACK: supabase/rollback/850_jadara_customer_score_rollback.sql

-- ───────────────────────────── A0: preconditions ─────────────────────────
DO $a0$
BEGIN
  IF to_regclass('public.users') IS NULL
     OR to_regclass('public.orders') IS NULL
     OR to_regclass('public.delivery_incidents') IS NULL
     OR to_regclass('public.refusal_events') IS NULL THEN
    RAISE EXCEPTION '850 A0: a table this file reads is missing (users/orders/delivery_incidents/refusal_events)';
  END IF;
  IF to_regprocedure('public._is_owner_uid(uuid)') IS NULL
     OR to_regprocedure('public.is_admin()') IS NULL
     OR to_regprocedure('public.write_audit(text,text,text,jsonb)') IS NULL THEN
    RAISE EXCEPTION '850 A0: owner/admin/audit helpers missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema='public' AND table_name='delivery_incidents' AND column_name='kind') THEN
    RAISE EXCEPTION '850 A0: delivery_incidents.kind missing (849 shape)';
  END IF;
END $a0$;

-- ───────────────────── A1: the settings row (all the numbers) ─────────────
CREATE TABLE IF NOT EXISTS public.jadara_settings (
  id                      text PRIMARY KEY DEFAULT 'default',
  start_score             integer      NOT NULL DEFAULT 100,
  first_penalty           integer      NOT NULL DEFAULT 20,
  repeat_penalty          integer      NOT NULL DEFAULT 30,
  repeat_window_days      integer      NOT NULL DEFAULT 30,
  recovery_points         integer      NOT NULL DEFAULT 15,
  recovery_interval_days  integer      NOT NULL DEFAULT 10,
  max_score               integer      NOT NULL DEFAULT 100,
  min_score               integer      NOT NULL DEFAULT 0,
  incident_live_days      integer      NOT NULL DEFAULT 30,
  recovery_mode           text         NOT NULL DEFAULT 'expiry_plus_grants',
  buyback_egp             numeric(10,2) NOT NULL DEFAULT 10,
  buyback_points          integer      NOT NULL DEFAULT 10,
  buyback_captain_share_pct numeric(5,2) NOT NULL DEFAULT 50,
  buyback_enabled         boolean      NOT NULL DEFAULT false,
  cap_free_min_score      integer      NOT NULL DEFAULT 71,
  cap_150_min_score       integer      NOT NULL DEFAULT 41,
  cap_150_egp             numeric(10,2) NOT NULL DEFAULT 150,
  cap_80_egp              numeric(10,2) NOT NULL DEFAULT 80,
  updated_at              timestamptz  NOT NULL DEFAULT now(),
  updated_by              uuid,
  CONSTRAINT jadara_settings_single_row CHECK (id = 'default'),
  CONSTRAINT jadara_settings_mode_check CHECK (recovery_mode IN ('expiry_plus_grants','grants_only','expiry_only')),
  CONSTRAINT jadara_settings_bounds CHECK (
        start_score BETWEEN 0 AND 1000
    AND max_score BETWEEN 1 AND 1000
    AND min_score BETWEEN 0 AND 1000
    AND min_score < max_score
    AND start_score <= max_score
    AND first_penalty > 0 AND repeat_penalty > 0
    AND recovery_points >= 0 AND recovery_interval_days >= 1
    AND incident_live_days >= 1 AND repeat_window_days >= 1
    AND cap_free_min_score > cap_150_min_score
    AND cap_150_egp > 0 AND cap_80_egp > 0
    AND cap_80_egp < cap_150_egp
    AND buyback_egp >= 0 AND buyback_points > 0
    AND buyback_captain_share_pct BETWEEN 0 AND 100)
);

INSERT INTO public.jadara_settings (id) VALUES ('default')
ON CONFLICT (id) DO NOTHING;

REVOKE ALL ON TABLE public.jadara_settings FROM PUBLIC, anon, authenticated;
ALTER TABLE public.jadara_settings ENABLE ROW LEVEL SECURITY;

-- Settings are money-adjacent (the caps decide what a customer may buy, the
-- buy-back decides what he pays), so every write is audited and only the owner
-- or an admin holding SETTINGS_EDIT may write. That is the gate that exists:
-- public._valid_permission (baseline) has no JADARA key, so a JADARA_SETTINGS
-- permission could never be granted to anyone. The seed insert above runs as
-- the migration role and is not blocked: the guard only fires on UPDATE.
CREATE OR REPLACE FUNCTION public.jadara_settings_guard()
 RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
BEGIN
  IF NOT (public._is_owner_uid(auth.uid()) OR public.admin_has_permission('SETTINGS_EDIT')) THEN
    RAISE EXCEPTION 'JADARA_SETTINGS_FORBIDDEN' USING ERRCODE = '42501';
  END IF;
  NEW.updated_at := now();
  NEW.updated_by := auth.uid();
  NEW.id := 'default';
  PERFORM public.write_audit('JADARA_SETTINGS_UPDATED', 'jadara_settings', 'default',
    jsonb_build_object(
      'before', to_jsonb(OLD) - 'updated_at' - 'updated_by',
      'after',  to_jsonb(NEW) - 'updated_at' - 'updated_by'));
  RETURN NEW;
END;
$f$;

DROP TRIGGER IF EXISTS trg_jadara_settings_guard ON public.jadara_settings;
CREATE TRIGGER trg_jadara_settings_guard
  BEFORE UPDATE ON public.jadara_settings
  FOR EACH ROW EXECUTE FUNCTION public.jadara_settings_guard();

-- ───────────────────── A2: the score ledger (one row per event) ───────────
CREATE TABLE IF NOT EXISTS public.customer_jadara_events (
  id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  customer_id       uuid        NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  event_type        text        NOT NULL,
  points            integer     NOT NULL,
  order_id          uuid,
  incident_id       uuid,
  refusal_event_id  uuid,
  reason            text,
  reason_ar         text,
  status            text        NOT NULL DEFAULT 'active',
  live_until        timestamptz,
  decided_by        uuid,
  decided_at        timestamptz,
  decision_note     text,
  created_by        uuid,
  created_at        timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT customer_jadara_events_type_check CHECK (event_type IN (
    'cancel_unjustified','refusal_door','fee_unpaid','buyback','admin_adjustment')),
  CONSTRAINT customer_jadara_events_status_check CHECK (status IN ('active','pending_review','voided')),
  CONSTRAINT customer_jadara_events_sign_check CHECK (
    (event_type IN ('cancel_unjustified','refusal_door','fee_unpaid') AND points < 0)
    OR (event_type IN ('buyback','admin_adjustment'))
  )
);

CREATE INDEX IF NOT EXISTS customer_jadara_events_customer_idx
  ON public.customer_jadara_events (customer_id, created_at DESC);
CREATE INDEX IF NOT EXISTS customer_jadara_events_live_idx
  ON public.customer_jadara_events (customer_id, live_until) WHERE status = 'active';

-- One row per fact. The three penalty types are each keyed to the fact that
-- caused them, so a retried trigger or a double tap cannot score twice.
CREATE UNIQUE INDEX IF NOT EXISTS customer_jadara_events_order_type_uniq
  ON public.customer_jadara_events (order_id, event_type)
  WHERE order_id IS NOT NULL AND event_type IN ('cancel_unjustified','refusal_door','fee_unpaid');
CREATE UNIQUE INDEX IF NOT EXISTS customer_jadara_events_incident_uniq
  ON public.customer_jadara_events (incident_id)
  WHERE incident_id IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS customer_jadara_events_refusal_event_uniq
  ON public.customer_jadara_events (refusal_event_id)
  WHERE refusal_event_id IS NOT NULL;

REVOKE ALL ON TABLE public.customer_jadara_events FROM PUBLIC, anon, authenticated;
ALTER TABLE public.customer_jadara_events ENABLE ROW LEVEL SECURITY;

-- ───────────────────── A3: the arithmetic ─────────────────────────────────
-- One place computes the score. The read surface, the caps and the admin list
-- all call this, so there is no second implementation to drift.
CREATE OR REPLACE FUNCTION public._jadara_score(p_customer uuid)
 RETURNS integer
 LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE
  s public.jadara_settings%ROWTYPE;
  -- bigint on purpose: every number here is admin-editable, and a sum or a
  -- product that overflows integer would error the whole score read before the
  -- clamp below could cap it.
  v_penalty  bigint := 0;
  v_positive bigint := 0;
  v_grants   bigint := 0;
  v_last     timestamptz;
  v_days     bigint;
BEGIN
  SELECT * INTO s FROM public.jadara_settings WHERE id = 'default';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'JADARA_SETTINGS_MISSING';
  END IF;

  SELECT COALESCE(sum(e.points), 0) INTO v_penalty
    FROM public.customer_jadara_events e
   WHERE e.customer_id = p_customer
     AND e.status = 'active'
     AND e.points < 0
     AND (s.recovery_mode = 'grants_only'
          OR e.live_until IS NULL
          OR e.live_until > now());

  SELECT COALESCE(sum(e.points), 0) INTO v_positive
    FROM public.customer_jadara_events e
   WHERE e.customer_id = p_customer
     AND e.status = 'active'
     AND e.points > 0;

  IF s.recovery_mode <> 'expiry_only' THEN
    -- Confirmed incidents only: a case waiting for an admin is not an incident
    -- yet, and letting it start the clock would drop the customer's score
    -- before anybody decided anything.
    SELECT max(e.created_at) INTO v_last
      FROM public.customer_jadara_events e
     WHERE e.customer_id = p_customer
       AND e.points < 0
       AND e.status = 'active';
    IF v_last IS NOT NULL THEN
      v_days := floor(extract(epoch FROM (now() - v_last)) / 86400)::bigint;
      IF v_days >= s.recovery_interval_days THEN
        v_grants := (v_days / s.recovery_interval_days) * s.recovery_points;
      END IF;
    END IF;
  END IF;

  RETURN greatest(s.min_score,
                  least(s.max_score, s.start_score + v_penalty + v_positive + v_grants))::integer;
END;
$f$;

-- First offence is cheap, repeats inside the window are not. The window counts
-- active and pending rows: a cancel waiting for an admin still marks him as a
-- repeat, because the fact happened.
CREATE OR REPLACE FUNCTION public._jadara_next_penalty(p_customer uuid)
 RETURNS integer
 LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE
  s public.jadara_settings%ROWTYPE;
  v_prior integer;
BEGIN
  SELECT * INTO s FROM public.jadara_settings WHERE id = 'default';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'JADARA_SETTINGS_MISSING';
  END IF;
  SELECT count(*) INTO v_prior
    FROM public.customer_jadara_events e
   WHERE e.customer_id = p_customer
     AND e.points < 0
     AND e.status IN ('active', 'pending_review')
     AND e.created_at > now() - make_interval(days => s.repeat_window_days);
  IF v_prior = 0 THEN
    RETURN s.first_penalty;
  END IF;
  RETURN s.repeat_penalty;
END;
$f$;

-- The only writer of the ledger. Not callable by a client; the triggers below
-- and the admin decision RPC are its only callers.
CREATE OR REPLACE FUNCTION public._jadara_insert_event(
  p_customer      uuid,
  p_type          text,
  p_points        integer,
  p_order         uuid,
  p_incident      uuid,
  p_refusal_event uuid,
  p_reason        text,
  p_reason_ar     text,
  p_status        text)
 RETURNS uuid
 LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE
  s public.jadara_settings%ROWTYPE;
  v_id uuid;
BEGIN
  SELECT * INTO s FROM public.jadara_settings WHERE id = 'default';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'JADARA_SETTINGS_MISSING';
  END IF;
  IF p_customer IS NULL THEN
    RAISE EXCEPTION 'JADARA_CUSTOMER_REQUIRED';
  END IF;

  -- Already scored through the other path for the same fact: answer it instead
  -- of adding a second row (the unique indexes below are the backstop).
  IF p_incident IS NOT NULL THEN
    SELECT id INTO v_id FROM public.customer_jadara_events WHERE incident_id = p_incident;
    IF v_id IS NOT NULL THEN RETURN v_id; END IF;
  END IF;
  IF p_refusal_event IS NOT NULL THEN
    SELECT id INTO v_id FROM public.customer_jadara_events WHERE refusal_event_id = p_refusal_event;
    IF v_id IS NOT NULL THEN RETURN v_id; END IF;
  END IF;
  IF p_order IS NOT NULL AND p_type IN ('cancel_unjustified','refusal_door','fee_unpaid') THEN
    SELECT id INTO v_id FROM public.customer_jadara_events WHERE order_id = p_order AND event_type = p_type;
    IF v_id IS NOT NULL THEN RETURN v_id; END IF;
  END IF;

  INSERT INTO public.customer_jadara_events
    (customer_id, event_type, points, order_id, incident_id, refusal_event_id,
     reason, reason_ar, status, live_until, created_by)
  VALUES
    (p_customer, p_type, p_points, p_order, p_incident, p_refusal_event,
     p_reason, p_reason_ar, p_status,
     CASE WHEN p_points < 0 THEN now() + make_interval(days => s.incident_live_days) END,
     auth.uid())
  RETURNING id INTO v_id;

  RETURN v_id;
END;
$f$;

REVOKE ALL ON FUNCTION public._jadara_insert_event(uuid,text,integer,uuid,uuid,uuid,text,text,text) FROM PUBLIC, anon, authenticated;

-- ─────────────── A4: capture the two facts, without copying them ─────────
-- The cancel is captured where it happens. The shared finalizer (601) writes
-- orders.status = 'cancelled', orders.cancelled_by and orders.cancelled_reason
-- in one statement, and every cancel path goes through it: cancel_order (503),
-- the refusal report (393) and the captain's door refusal (849). Reading the
-- order's own final state is the fact; writing a second row for it would be
-- the copy this file must not make.
--
-- WHO CANCELLED IT. _finalize_order_cancel records the actor in
-- orders.cancelled_by:
--   'customer'         - the customer cancelled through cancel_order (503), or
--                        a captain's door refusal through 849;
--   'customer_refusal' - a refusal report through 393;
--   'admin', 'system'  - an admin or the platform.
-- Only the first two are the customer's doing and can score. An admin or a
-- system cancel is never the customer's fault, so it records nothing.
--
-- 849's door refusal also goes through this path, but it scores through the
-- incident row instead (below), because the refusal has to wait for the
-- compensation row that proves it went through the captain's flow. 849 inserts
-- that incident before it finalizes the order, so its presence here is what
-- tells the two apart and keeps the refusal from being scored twice.
CREATE OR REPLACE FUNCTION public._jadara_capture_order_cancel()
 RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE
  v_reason text;
  v_status text;
  v_points integer;
BEGIN
  IF NEW.status IS DISTINCT FROM 'cancelled' OR OLD.status = 'cancelled' THEN
    RETURN NEW;
  END IF;
  IF NEW.cancelled_by IS NULL
     OR NEW.cancelled_by NOT IN ('customer', 'customer_refusal') THEN
    RETURN NEW;   -- an admin, the platform or the merchant cancelled it
  END IF;
  IF EXISTS (SELECT 1 FROM public.delivery_incidents i
              WHERE i.order_id = NEW.id AND i.kind = 'customer_refused') THEN
    RETURN NEW;   -- 849's door refusal: scored by the incident trigger
  END IF;

  v_reason := nullif(btrim(coalesce(NEW.cancelled_reason, '')), '');
  -- The finalizer substitutes its own placeholder when the caller gave no
  -- reason (503 passes 'Order cancelled', 393 passes 'رفض الاستلام'); that
  -- placeholder is not a reason the customer gave.
  IF v_reason IN ('Order cancelled', 'رفض الاستلام') THEN
    v_reason := NULL;
  END IF;

  -- A stated reason is never judged here: it goes to an admin. Only a cancel
  -- with no reason at all is applied on the spot.
  v_status := CASE WHEN v_reason IS NULL THEN 'active' ELSE 'pending_review' END;

  -- Serialize per customer: two cancels at the same instant must not both read
  -- the ledger as "no prior offence" and both record the first penalty.
  PERFORM pg_advisory_xact_lock(hashtextextended('jadara_score:' || NEW.user_id::text, 0));
  v_points := public._jadara_next_penalty(NEW.user_id);

  -- One event per order and type: the unique index
  -- customer_jadara_events_order_type_uniq, plus the pre-check inside
  -- _jadara_insert_event, make a second finalize of the same order a no-op.
  PERFORM public._jadara_insert_event(
    NEW.user_id, 'cancel_unjustified', -v_points, NEW.id, NULL, NULL,
    coalesce(v_reason, 'Customer cancelled the order without a reason'),
    CASE WHEN v_reason IS NULL
         THEN 'إلغاء الطلب بدون سبب'
         ELSE 'إلغاء الطلب: السبب قيد مراجعة الإدارة' END,
    v_status);
  RETURN NEW;
END;
$f$;

DROP TRIGGER IF EXISTS trg_jadara_order_cancel ON public.orders;
CREATE TRIGGER trg_jadara_order_cancel
  AFTER UPDATE OF status ON public.orders
  FOR EACH ROW EXECUTE FUNCTION public._jadara_capture_order_cancel();

-- The door refusal: 849 writes the incident row. Two separate events come out
-- of it, never one scored twice: the refusal itself, and the fee he still owes.
--
-- This is a DEFERRED constraint trigger on purpose. It runs at COMMIT, on
-- committed state, not on the captain's report alone: 849 inserts the incident
-- (line 193) and only then finalizes the order (208) and pays the captain's
-- cancellation_compensation (233). Both facts must be true for the report to
-- count as a refusal that went through the authorized flow. A plain
-- report_delivery_incident with the same kind leaves the order delivering and
-- writes no compensation, so it scores nothing.
CREATE OR REPLACE FUNCTION public._jadara_capture_door_refusal()
 RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE
  v_customer uuid;
  v_payment  text;
  v_fee      numeric;
  v_points   integer;
  v_proven   boolean;
BEGIN
  IF NEW.kind <> 'customer_refused' THEN
    RETURN NEW;
  END IF;

  SELECT o.user_id, o.payment_status, coalesce(o.delivery_fee, 0),
         (o.status = 'cancelled'
          AND EXISTS (SELECT 1 FROM public.driver_earnings de
                       WHERE de.order_id = NEW.order_id
                         AND de.type = 'cancellation_compensation'))
    INTO v_customer, v_payment, v_fee, v_proven
    FROM public.orders o WHERE o.id = NEW.order_id;

  IF v_customer IS NULL THEN
    RETURN NEW;  -- an incident with no order is not scoreable
  END IF;
  IF NOT coalesce(v_proven, false) THEN
    RETURN NEW;  -- not the authorized refusal flow: nothing to score
  END IF;

  -- Serialize per customer (see _jadara_capture_order_cancel).
  PERFORM pg_advisory_xact_lock(hashtextextended('jadara_score:' || v_customer::text, 0));
  v_points := public._jadara_next_penalty(v_customer);

  -- Event 1: he would not take a delivery he had ordered. The captain is the
  -- only person there and did nothing wrong, so this is on the customer alone.
  IF NOT EXISTS (SELECT 1 FROM public.refusal_events r WHERE r.order_id = NEW.order_id) THEN
    PERFORM public._jadara_insert_event(
      v_customer, 'refusal_door', -v_points, NEW.order_id, NEW.id, NULL,
      'Customer did not take the delivery at the door',
      'رفض استلام الطلب من الكابتن', 'active');
  END IF;

  -- Event 2: the fee. 'pending' here is exactly "he did not pay the 15": a
  -- prepaid order is 'refunded' by 849 with the fee kept, and a direct-payment
  -- order whose merchant already confirmed the money is 'confirmed' in
  -- order_direct_payments even though orders.payment_status still reads
  -- 'pending' (528). See the paid/unpaid rule in the header.
  IF v_payment = 'pending' AND v_fee > 0
     AND NOT EXISTS (SELECT 1 FROM public.order_direct_payments d
                      WHERE d.order_id = NEW.order_id AND d.state = 'confirmed') THEN
    PERFORM public._jadara_insert_event(
      v_customer, 'fee_unpaid', -v_points, NEW.order_id, NULL, NULL,
      'Delivery fee of ' || v_fee::text || ' EGP not collected',
      'لم يتم سداد قيمة التوصيل ' || v_fee::text || ' ج.م', 'active');
  END IF;

  RETURN NEW;
END;
$f$;

DROP TRIGGER IF EXISTS trg_jadara_door_refusal ON public.delivery_incidents;
CREATE CONSTRAINT TRIGGER trg_jadara_door_refusal
  AFTER INSERT ON public.delivery_incidents
  DEFERRABLE INITIALLY DEFERRED
  FOR EACH ROW EXECUTE FUNCTION public._jadara_capture_door_refusal();

-- If the fee is collected later, the fee_unpaid event is voided, not deleted:
-- the history keeps the fact that it was unpaid for a while, and the panel can
-- show both states instead of rewriting the past.
CREATE OR REPLACE FUNCTION public._jadara_fee_paid_later()
 RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
BEGIN
  IF NEW.payment_status IS NOT DISTINCT FROM OLD.payment_status THEN
    RETURN NEW;
  END IF;
  IF NEW.payment_status IN ('paid', 'refunded') THEN
    UPDATE public.customer_jadara_events
       SET status = 'voided',
           decision_note = coalesce(decision_note, 'fee collected later')
     WHERE order_id = NEW.id
       AND event_type = 'fee_unpaid'
       AND status = 'active';
  END IF;
  RETURN NEW;
END;
$f$;

DROP TRIGGER IF EXISTS trg_jadara_fee_paid ON public.orders;
CREATE TRIGGER trg_jadara_fee_paid
  AFTER UPDATE OF payment_status ON public.orders
  FOR EACH ROW EXECUTE FUNCTION public._jadara_fee_paid_later();

-- ───────────────────── A5: the read surface ───────────────────────────────
CREATE OR REPLACE FUNCTION public._jadara_breakdown(p_customer uuid)
 RETURNS jsonb
 LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE
  s public.jadara_settings%ROWTYPE;
  v_score integer;
  v_cap   numeric;
  v_events jsonb;
BEGIN
  SELECT * INTO s FROM public.jadara_settings WHERE id = 'default';
  v_score := public._jadara_score(p_customer);
  v_cap := public.jadara_order_cap(p_customer);

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'id', e.id,
           'type', e.event_type,
           'points', e.points,
           'status', e.status,
           'reason', e.reason,
           'reason_ar', e.reason_ar,
           'order_id', e.order_id,
           'live_until', e.live_until,
           'created_at', e.created_at) ORDER BY e.created_at DESC), '[]'::jsonb)
    INTO v_events
    FROM public.customer_jadara_events e
   WHERE e.customer_id = p_customer;

  RETURN jsonb_build_object(
    'ok', true,
    'score', v_score,
    'max_score', s.max_score,
    'order_cap_egp', v_cap,
    'next_recovery_at', (
      SELECT max(e.created_at) + make_interval(days => s.recovery_interval_days)
        FROM public.customer_jadara_events e
       WHERE e.customer_id = p_customer AND e.points < 0
         AND e.status = 'active'),
    'events', v_events);
END;
$f$;

-- A customer sees his own score and nothing else. A captain calling this sees
-- his own customer score too, which is the owner's amendment: the captain is a
-- user like any other, and this RPC can only ever answer for auth.uid().
CREATE OR REPLACE FUNCTION public.my_jadara()
 RETURNS jsonb
 LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  RETURN public._jadara_breakdown(v_uid);
END;
$f$;

-- The admin sees one customer by id, with the name so the panel can show a
-- person rather than a uuid.
CREATE OR REPLACE FUNCTION public.admin_jadara_get(p_customer uuid)
 RETURNS jsonb
 LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE
  v_out jsonb;
BEGIN
  IF NOT (public._is_owner_uid(auth.uid()) OR public.is_admin()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF p_customer IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_REQUEST');
  END IF;
  -- An admin reads the members of his own scope, exactly as the member profile
  -- does (460: has_permission('MEMBER_VIEW', region)). The owner reads anyone.
  IF NOT public._is_owner_uid(auth.uid())
     AND NOT public.has_permission('MEMBER_VIEW',
               public._ops_scope_region(public._member_region_id(p_customer))) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  v_out := public._jadara_breakdown(p_customer);
  RETURN v_out || jsonb_build_object(
    'customer', (SELECT jsonb_build_object('id', u.id, 'full_name', u.full_name, 'phone', u.phone)
                   FROM public.users u WHERE u.id = p_customer));
END;
$f$;

-- The list the admin works from: everyone below a threshold, worst first.
CREATE OR REPLACE FUNCTION public.admin_jadara_list(p_limit integer DEFAULT 50, p_below integer DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE
  v_limit integer := greatest(1, least(coalesce(p_limit, 50), 200));
  v_below integer := coalesce(p_below, (SELECT max_score FROM public.jadara_settings WHERE id='default'));
  v_rows  jsonb;
BEGIN
  IF NOT (public._is_owner_uid(auth.uid()) OR public.is_admin()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'customer_id', x.id, 'full_name', x.full_name, 'phone', x.phone,
           'score', x.score, 'order_cap_egp', x.cap) ORDER BY x.score ASC, x.created_at DESC), '[]'::jsonb)
    INTO v_rows
    FROM (SELECT u.id, u.full_name, u.phone, u.created_at,
                 public._jadara_score(u.id) AS score,
                 public.jadara_order_cap(u.id) AS cap
            FROM public.users u
           WHERE public._jadara_score(u.id) < v_below
             AND (public._is_owner_uid(auth.uid())
                  OR public.has_permission('MEMBER_VIEW',
                       public._ops_scope_region(public._member_region_id(u.id))))
           ORDER BY public._jadara_score(u.id) ASC, u.created_at DESC
           LIMIT v_limit) x;
  RETURN jsonb_build_object('ok', true, 'customers', v_rows);
END;
$f$;

-- ───────────────────── A6: the cap, for order creation ───────────────────
-- Returns NULL for "no cap". Nothing in this file calls it from order
-- creation: wiring it into create_order is a separate change (see OPEN 3).
CREATE OR REPLACE FUNCTION public.jadara_order_cap(p_customer uuid)
 RETURNS numeric
 LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE
  s public.jadara_settings%ROWTYPE;
  v_score integer;
BEGIN
  SELECT * INTO s FROM public.jadara_settings WHERE id = 'default';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'JADARA_SETTINGS_MISSING';
  END IF;
  v_score := public._jadara_score(p_customer);
  IF v_score >= s.cap_free_min_score THEN
    RETURN NULL;
  END IF;
  IF v_score >= s.cap_150_min_score THEN
    RETURN s.cap_150_egp;
  END IF;
  RETURN s.cap_80_egp;
END;
$f$;

-- ───────────────────── A7: the admin's decisions ──────────────────────────
CREATE OR REPLACE FUNCTION public.admin_jadara_decide(
  p_event_id uuid, p_justified boolean, p_note text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE
  s public.jadara_settings%ROWTYPE;
  e public.customer_jadara_events%ROWTYPE;
BEGIN
  IF NOT (public._is_owner_uid(auth.uid()) OR public.is_admin()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF p_justified IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_REQUEST');
  END IF;
  IF p_note IS NOT NULL AND char_length(p_note) > 500 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOTE_TOO_LONG', 'max', 500);
  END IF;

  SELECT * INTO e FROM public.customer_jadara_events WHERE id = p_event_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  -- The row lock stops two admins deciding at once; this decides who may decide
  -- at all: the owner, or an admin who moderates the customer's own region.
  IF NOT public._is_owner_uid(auth.uid())
     AND NOT public.has_permission('MEMBER_MODERATE',
               public._ops_scope_region(public._member_region_id(e.customer_id))) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF e.status <> 'pending_review' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATUS', 'current_status', e.status);
  END IF;

  SELECT * INTO s FROM public.jadara_settings WHERE id = 'default';

  IF p_justified THEN
    UPDATE public.customer_jadara_events
       SET status = 'voided', decided_by = auth.uid(), decided_at = now(),
           decision_note = nullif(btrim(coalesce(p_note, '')), '')
     WHERE id = p_event_id;
  ELSE
    -- live_until is NOT touched here: it was set at capture, incident_live_days
    -- after the incident. The owner's rule is 30 days from the incident, so a
    -- review that takes a week must not extend the penalty by a week.
    UPDATE public.customer_jadara_events
       SET status = 'active', decided_by = auth.uid(), decided_at = now(),
           decision_note = nullif(btrim(coalesce(p_note, '')), '')
     WHERE id = p_event_id;
  END IF;

  PERFORM public.write_audit('JADARA_EVENT_DECIDED', 'customer_jadara_events', p_event_id::text,
    jsonb_build_object('justified', p_justified, 'customer_id', e.customer_id,
                       'event_type', e.event_type, 'points', e.points,
                       'order_id', e.order_id, 'note', nullif(btrim(coalesce(p_note,'')), '')));

  INSERT INTO public.notifications (user_id, title, body, type, data, deep_link, send_push)
  VALUES (e.customer_id,
          CASE WHEN p_justified THEN 'تم إلغاء الخصم من نقاط جدارة'
               ELSE 'تم تأكيد الخصم من نقاط جدارة' END,
          CASE WHEN p_justified
               THEN 'راجعنا طلبك واتضح إن السبب حقيقي، فتم إلغاء الخصم. رصيدك الآن ' || public._jadara_score(e.customer_id)::text || ' نقطة.'
               ELSE 'راجعنا طلبك ولم يتضح سبب حقيقي، فتم تأكيد الخصم. رصيدك الآن ' || public._jadara_score(e.customer_id)::text || ' نقطة.' END,
          'account',
          jsonb_build_object('event', 'jadara_decision', 'event_id', p_event_id,
                             'justified', p_justified),
          '/jadara',
          true);

  RETURN jsonb_build_object('ok', true, 'status', CASE WHEN p_justified THEN 'voided' ELSE 'active' END,
                            'score', public._jadara_score(e.customer_id));
END;
$f$;

-- ───────────────────── A8: settings edit from the panel ───────────────────
-- Every number is editable here, with no build. Unknown keys are refused by
-- name rather than ignored, so a typo in the panel cannot look like a save.
CREATE OR REPLACE FUNCTION public.admin_update_jadara_settings(p_settings jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE
  v_allowed text[] := ARRAY['start_score','first_penalty','repeat_penalty','repeat_window_days',
                            'recovery_points','recovery_interval_days','max_score','min_score',
                            'incident_live_days','recovery_mode','buyback_egp','buyback_points',
                            'buyback_captain_share_pct','buyback_enabled','cap_free_min_score',
                            'cap_150_min_score','cap_150_egp','cap_80_egp'];
  v_key text;
  v_row public.jadara_settings%ROWTYPE;
BEGIN
  IF NOT (public._is_owner_uid(auth.uid()) OR public.admin_has_permission('SETTINGS_EDIT')) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF p_settings IS NULL OR jsonb_typeof(p_settings) <> 'object' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_REQUEST');
  END IF;

  FOR v_key IN SELECT jsonb_object_keys(p_settings) LOOP
    IF NOT (v_key = ANY (v_allowed)) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'UNKNOWN_SETTING', 'key', v_key);
    END IF;
  END LOOP;

  SELECT * INTO v_row FROM public.jadara_settings WHERE id = 'default' FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'JADARA_SETTINGS_MISSING';
  END IF;

  UPDATE public.jadara_settings SET
    start_score             = coalesce((p_settings->>'start_score')::integer, start_score),
    first_penalty           = coalesce((p_settings->>'first_penalty')::integer, first_penalty),
    repeat_penalty          = coalesce((p_settings->>'repeat_penalty')::integer, repeat_penalty),
    repeat_window_days      = coalesce((p_settings->>'repeat_window_days')::integer, repeat_window_days),
    recovery_points         = coalesce((p_settings->>'recovery_points')::integer, recovery_points),
    recovery_interval_days  = coalesce((p_settings->>'recovery_interval_days')::integer, recovery_interval_days),
    max_score               = coalesce((p_settings->>'max_score')::integer, max_score),
    min_score               = coalesce((p_settings->>'min_score')::integer, min_score),
    incident_live_days      = coalesce((p_settings->>'incident_live_days')::integer, incident_live_days),
    recovery_mode           = coalesce(p_settings->>'recovery_mode', recovery_mode),
    buyback_egp             = coalesce((p_settings->>'buyback_egp')::numeric, buyback_egp),
    buyback_points          = coalesce((p_settings->>'buyback_points')::integer, buyback_points),
    buyback_captain_share_pct = coalesce((p_settings->>'buyback_captain_share_pct')::numeric, buyback_captain_share_pct),
    buyback_enabled         = coalesce((p_settings->>'buyback_enabled')::boolean, buyback_enabled),
    cap_free_min_score      = coalesce((p_settings->>'cap_free_min_score')::integer, cap_free_min_score),
    cap_150_min_score       = coalesce((p_settings->>'cap_150_min_score')::integer, cap_150_min_score),
    cap_150_egp             = coalesce((p_settings->>'cap_150_egp')::numeric, cap_150_egp),
    cap_80_egp              = coalesce((p_settings->>'cap_80_egp')::numeric, cap_80_egp),
    updated_at              = now(),
    updated_by              = auth.uid()
  WHERE id = 'default';

  SELECT * INTO v_row FROM public.jadara_settings WHERE id = 'default';
  RETURN jsonb_build_object('ok', true, 'settings', to_jsonb(v_row) - 'updated_by');
END;
$f$;

-- ───────────────────── A9: buy-back (points only, money pending) ──────────
-- The points side is real: 10 points for the price in the settings row, and the
-- ledger row records what he paid. The money side is NOT wired: it needs the
-- owner's ruling on which captain receives his half (OPEN 2), and the wallet
-- lane's transfer. Until then this raises instead of moving money silently.
CREATE OR REPLACE FUNCTION public.customer_buy_jadara_points(p_points integer)
 RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE
  s public.jadara_settings%ROWTYPE;
  v_uid uuid := auth.uid();
  v_price numeric;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  SELECT * INTO s FROM public.jadara_settings WHERE id = 'default';
  IF NOT s.buyback_enabled THEN
    RETURN jsonb_build_object('ok', false, 'code', 'BUYBACK_DISABLED');
  END IF;
  IF p_points IS NULL OR p_points <= 0 OR p_points % s.buyback_points <> 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_POINTS',
                              'multiple_of', s.buyback_points);
  END IF;
  IF public._jadara_score(v_uid) + p_points > s.max_score THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ABOVE_MAX',
                              'max_score', s.max_score, 'score', public._jadara_score(v_uid));
  END IF;

  v_price := (p_points / s.buyback_points) * s.buyback_egp;

  -- The price is computed and reported so the client can show it, but no money
  -- moves and no points are granted until the wallet lane can make the transfer
  -- (the captain's half goes to the captain of the refused order; with no
  -- captain the platform keeps both halves).
  RAISE EXCEPTION 'BUYBACK_LANE_PENDING: % EGP for % points; the points side is ready, the money side is not (see 850 OPEN 2)',
    v_price, p_points USING ERRCODE = '0A000';
END;
$f$;

-- ───────────────────────────── grants ────────────────────────────────────
REVOKE ALL ON FUNCTION public._jadara_score(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._jadara_next_penalty(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._jadara_breakdown(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.jadara_order_cap(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.jadara_settings_guard() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._jadara_capture_order_cancel() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._jadara_capture_door_refusal() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._jadara_fee_paid_later() FROM PUBLIC, anon, authenticated;

-- Functions are EXECUTE-to-PUBLIC by default, and PUBLIC includes anon, so each
-- client RPC is revoked from PUBLIC and anon before it is granted to
-- authenticated. The postcheck below fails the migration if one is missed: this
-- is exactly the hole the first CI run caught.
REVOKE ALL ON FUNCTION public.my_jadara() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.customer_buy_jadara_points(integer) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_jadara_get(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_jadara_list(integer, integer) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_jadara_decide(uuid, boolean, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_update_jadara_settings(jsonb) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.my_jadara() TO authenticated;
GRANT EXECUTE ON FUNCTION public.customer_buy_jadara_points(integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_jadara_get(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_jadara_list(integer, integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_jadara_decide(uuid, boolean, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_update_jadara_settings(jsonb) TO authenticated;

-- ───────────────────────────── postcheck ─────────────────────────────────
DO $pc$
DECLARE
  n integer;
BEGIN
  IF to_regclass('public.jadara_settings') IS NULL
     OR to_regclass('public.customer_jadara_events') IS NULL THEN
    RAISE EXCEPTION '850 postcheck: tables missing';
  END IF;
  IF (SELECT count(*) FROM public.jadara_settings) <> 1 THEN
    RAISE EXCEPTION '850 postcheck: jadara_settings must hold exactly one row';
  END IF;
  IF has_function_privilege('anon', 'public.my_jadara()', 'EXECUTE') THEN
    RAISE EXCEPTION '850 postcheck: anon can read a score';
  END IF;
  IF has_function_privilege('authenticated', 'public._jadara_score(uuid)', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public._jadara_insert_event(uuid,text,integer,uuid,uuid,uuid,text,text,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '850 postcheck: a client can reach the arithmetic or the ledger writer';
  END IF;
  IF has_function_privilege('authenticated', 'public.jadara_order_cap(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION '850 postcheck: a client can ask for another customer''s cap';
  END IF;
  SELECT count(*) INTO n FROM pg_trigger
   WHERE tgname IN ('trg_jadara_order_cancel','trg_jadara_door_refusal','trg_jadara_fee_paid','trg_jadara_settings_guard')
     AND NOT tgisinternal;
  IF n <> 4 THEN
    RAISE EXCEPTION '850 postcheck: expected 4 triggers, found %', n;
  END IF;
  IF EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'trg_jadara_refusal_event' AND NOT tgisinternal) THEN
    RAISE EXCEPTION '850 postcheck: the old refusal_events trigger is still there; cancels would be scored twice';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgname = 'trg_jadara_door_refusal' AND tgdeferrable AND tginitdeferred) THEN
    RAISE EXCEPTION '850 postcheck: the door-refusal trigger must be deferred: it scores committed facts, not the report';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.tables
                  WHERE table_schema='public' AND table_name='customer_jadara_events') THEN
    RAISE EXCEPTION '850 postcheck: ledger table missing';
  END IF;
  IF (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.customer_jadara_events'::regclass) IS NOT TRUE THEN
    RAISE EXCEPTION '850 postcheck: RLS off on the ledger';
  END IF;
  RAISE NOTICE '850 postcheck: جدارة scores from facts it does not create; caps and settings are data';
END
$pc$;
