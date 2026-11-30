-- 528: merchant direct payment (flow 2: the customer transfers to the MERCHANT's own payee).
-- An overlay on existing orders: create_order, the order status machine, payment_status and
-- the settlement functions are NOT touched. Only orders.delivery_fee / total_amount change,
-- and only when the customer accepts a driver-accepted delivery fee quote.
-- Flow 1 (merchant -> platform top-up) and flow 3 (cash to driver) are separate and unchanged.
-- Direct transfer is OFF platform-wide (platform_settings.direct_payment_live = false) and no merchant
-- can enable it until the owner flips it, which happens only after 529 (dues ledger) is applied.
-- Owner decisions (2026-11-30): direct transfer is opt-in per merchant; owner-set fee min/max
-- (not set = no quote possible); fee fixed once the driver accepts; no merchant confirmation
-- within the window -> dispute for the owner (sweep in 529); a false "I paid" is only a
-- dispute record; disputes are resolved by the owner only.
-- Wire details (payee values) are merchant data in a table with no client grants. They are
-- shown only to the order's customer, only while payment is due, and never logged.

ALTER TABLE public.platform_settings
  ADD COLUMN IF NOT EXISTS direct_fee_min numeric CHECK (direct_fee_min IS NULL OR direct_fee_min >= 0),
  ADD COLUMN IF NOT EXISTS direct_fee_max numeric CHECK (direct_fee_max IS NULL OR direct_fee_max >= 0),
  ADD COLUMN IF NOT EXISTS direct_confirm_minutes integer NOT NULL DEFAULT 30
    CHECK (direct_confirm_minutes BETWEEN 5 AND 1440),
  ADD COLUMN IF NOT EXISTS direct_quote_ttl_minutes integer NOT NULL DEFAULT 10
    CHECK (direct_quote_ttl_minutes BETWEEN 1 AND 120),
  ADD COLUMN IF NOT EXISTS direct_payment_live boolean NOT NULL DEFAULT false;

CREATE TABLE IF NOT EXISTS public.merchant_payment_methods (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  merchant_id uuid NOT NULL REFERENCES public.merchants(id) ON DELETE CASCADE,
  kind text NOT NULL CHECK (kind IN ('instapay', 'wallet')),
  payee_ref text NOT NULL CHECK (length(payee_ref) BETWEEN 3 AND 80),
  label text CHECK (label IS NULL OR length(label) <= 60),
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS merchant_payment_methods_active_uidx
  ON public.merchant_payment_methods (merchant_id, kind, payee_ref) WHERE is_active;
CREATE INDEX IF NOT EXISTS merchant_payment_methods_merchant_idx
  ON public.merchant_payment_methods (merchant_id);

CREATE TABLE IF NOT EXISTS public.merchant_payment_settings (
  merchant_id uuid PRIMARY KEY REFERENCES public.merchants(id) ON DELETE CASCADE,
  direct_enabled boolean NOT NULL DEFAULT false,
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.order_direct_payments (
  order_id uuid PRIMARY KEY REFERENCES public.orders(id) ON DELETE CASCADE,
  merchant_id uuid NOT NULL REFERENCES public.merchants(id),
  method_id uuid REFERENCES public.merchant_payment_methods(id) ON DELETE SET NULL,
  method_kind text NOT NULL CHECK (method_kind IN ('instapay', 'wallet')),
  payee_snapshot text NOT NULL,
  state text NOT NULL DEFAULT 'awaiting_quote' CHECK (state IN
    ('awaiting_quote', 'awaiting_payment', 'paid_marked', 'confirmed', 'disputed', 'closed_unpaid', 'cancelled')),
  agreed_fee numeric CHECK (agreed_fee IS NULL OR agreed_fee >= 0),
  agreed_total numeric CHECK (agreed_total IS NULL OR agreed_total >= 0),
  paid_marked_at timestamptz,
  confirm_deadline timestamptz,
  confirmed_at timestamptz,
  dispute_reason text CHECK (dispute_reason IS NULL OR length(dispute_reason) <= 300),
  resolved_by uuid,
  resolved_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS order_direct_payments_state_idx
  ON public.order_direct_payments (state, confirm_deadline);
CREATE INDEX IF NOT EXISTS order_direct_payments_merchant_idx
  ON public.order_direct_payments (merchant_id);

CREATE TABLE IF NOT EXISTS public.order_delivery_quotes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id uuid NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
  proposed_by uuid NOT NULL,
  driver_id uuid NOT NULL,
  fee numeric NOT NULL CHECK (fee >= 0),
  status text NOT NULL DEFAULT 'proposed' CHECK (status IN
    ('proposed', 'driver_accepted', 'accepted', 'rejected', 'superseded', 'expired')),
  expires_at timestamptz NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS order_delivery_quotes_open_uidx
  ON public.order_delivery_quotes (order_id) WHERE status IN ('proposed', 'driver_accepted');
CREATE UNIQUE INDEX IF NOT EXISTS order_delivery_quotes_accepted_uidx
  ON public.order_delivery_quotes (order_id) WHERE status = 'accepted';

-- Append-only audit trail. Never holds payee values.
CREATE TABLE IF NOT EXISTS public.direct_payment_events (
  id bigserial PRIMARY KEY,
  order_id uuid,
  merchant_id uuid,
  actor uuid,
  action text NOT NULL,
  meta jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS direct_payment_events_order_idx ON public.direct_payment_events (order_id);
CREATE INDEX IF NOT EXISTS direct_payment_events_actor_idx
  ON public.direct_payment_events (actor, created_at);

ALTER TABLE public.merchant_payment_methods ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.merchant_payment_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.order_direct_payments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.order_delivery_quotes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.direct_payment_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.merchant_payment_methods, public.merchant_payment_settings,
  public.order_direct_payments, public.order_delivery_quotes, public.direct_payment_events
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON SEQUENCE public.direct_payment_events_id_seq FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._direct_log(p_order uuid, p_merchant uuid, p_action text, p_meta jsonb DEFAULT '{}'::jsonb)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  INSERT INTO public.direct_payment_events (order_id, merchant_id, actor, action, meta)
  VALUES (p_order, p_merchant, auth.uid(), p_action, COALESCE(p_meta, '{}'::jsonb));
$function$;
REVOKE ALL ON FUNCTION public._direct_log(uuid, uuid, text, jsonb) FROM PUBLIC, anon, authenticated;

-- Which store a merchant-side call is about. An owner with one store needs no id; with several
-- the id is required, and it must be a store this user owns.
CREATE OR REPLACE FUNCTION public._direct_resolve_merchant(p_merchant uuid, OUT m_id uuid, OUT m_code text)
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_n integer;
BEGIN
  IF auth.uid() IS NULL THEN m_code := 'UNAUTHENTICATED'; RETURN; END IF;
  IF p_merchant IS NOT NULL THEN
    SELECT id INTO m_id FROM public.merchants WHERE id = p_merchant AND owner_user_id = auth.uid();
    IF m_id IS NULL THEN m_code := 'NO_MERCHANT'; END IF;
    RETURN;
  END IF;
  SELECT count(*) INTO v_n FROM public.merchants WHERE owner_user_id = auth.uid();
  IF v_n = 0 THEN m_code := 'NO_MERCHANT'; RETURN; END IF;
  IF v_n > 1 THEN m_code := 'MERCHANT_REQUIRED'; RETURN; END IF;
  SELECT id INTO m_id FROM public.merchants WHERE owner_user_id = auth.uid();
END;
$function$;
REVOKE ALL ON FUNCTION public._direct_resolve_merchant(uuid) FROM PUBLIC, anon, authenticated;

-- Only the owner changes the direct payment settings, even for admins who may edit other
-- platform settings. DEFINER owner RPCs run as the table owner and pass.
CREATE OR REPLACE FUNCTION public._trg_direct_settings_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF current_user IN ('authenticated', 'anon')
     AND (NEW.direct_fee_min, NEW.direct_fee_max, NEW.direct_confirm_minutes, NEW.direct_quote_ttl_minutes, NEW.direct_payment_live)
         IS DISTINCT FROM
         (OLD.direct_fee_min, OLD.direct_fee_max, OLD.direct_confirm_minutes, OLD.direct_quote_ttl_minutes, OLD.direct_payment_live)
     AND NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'direct payment settings are owner only';
  END IF;
  RETURN NEW;
END;
$function$;
DROP TRIGGER IF EXISTS direct_settings_guard ON public.platform_settings;
CREATE TRIGGER direct_settings_guard BEFORE UPDATE ON public.platform_settings
  FOR EACH ROW EXECUTE FUNCTION public._trg_direct_settings_guard();

-- The audit trail is append-only.
CREATE OR REPLACE FUNCTION public._trg_direct_events_append_only()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  RAISE EXCEPTION 'direct_payment_events is append-only';
END;
$function$;
DROP TRIGGER IF EXISTS direct_events_append_only ON public.direct_payment_events;
CREATE TRIGGER direct_events_append_only BEFORE UPDATE OR DELETE ON public.direct_payment_events
  FOR EACH ROW EXECUTE FUNCTION public._trg_direct_events_append_only();

-- A cancelled order closes its direct row and open quotes. If the customer had already paid
-- (state confirmed), the merchant refunds the customer directly and the platform only records it:
-- the previous state is kept in the event.
CREATE OR REPLACE FUNCTION public._trg_direct_order_cancelled()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE d public.order_direct_payments%ROWTYPE;
BEGIN
  SELECT * INTO d FROM public.order_direct_payments WHERE order_id = NEW.id FOR UPDATE;
  IF FOUND AND d.state <> 'cancelled' THEN
    UPDATE public.order_direct_payments SET state = 'cancelled', updated_at = now() WHERE order_id = NEW.id;
    UPDATE public.order_delivery_quotes SET status = 'superseded'
     WHERE order_id = NEW.id AND status IN ('proposed', 'driver_accepted');
    INSERT INTO public.direct_payment_events (order_id, merchant_id, actor, action, meta)
    VALUES (NEW.id, d.merchant_id, auth.uid(), 'order_cancelled',
            jsonb_build_object('previous_state', d.state, 'refund_by_merchant', d.state IN ('paid_marked', 'confirmed', 'disputed')));
  END IF;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._trg_direct_order_cancelled() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS direct_after_order_cancelled ON public.orders;
CREATE TRIGGER direct_after_order_cancelled AFTER UPDATE OF status ON public.orders
  FOR EACH ROW WHEN (NEW.status = 'cancelled' AND OLD.status IS DISTINCT FROM 'cancelled')
  EXECUTE FUNCTION public._trg_direct_order_cancelled();

-- The reverse direction: once direct payment is started for an order, the older order_payments flow
-- cannot add a payment to it.
CREATE OR REPLACE FUNCTION public._trg_order_payments_one_flow()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF EXISTS (SELECT 1 FROM public.order_direct_payments WHERE order_id = NEW.order_id) THEN
    RAISE EXCEPTION 'DIRECT_PAYMENT_IN_USE';
  END IF;
  RETURN NEW;
END;
$function$;
DROP TRIGGER IF EXISTS order_payments_one_flow ON public.order_payments;
CREATE TRIGGER order_payments_one_flow BEFORE INSERT ON public.order_payments
  FOR EACH ROW EXECUTE FUNCTION public._trg_order_payments_one_flow();

-- ---------------------------------------------------------------- merchant settings
CREATE OR REPLACE FUNCTION public.merchant_set_payment_method(p_kind text, p_payee text, p_label text DEFAULT NULL, p_merchant_id uuid DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_m uuid;
  v_payee text := btrim(COALESCE(p_payee, ''));
  v_label text := NULLIF(btrim(COALESCE(p_label, '')), '');
  v_id uuid;
  v_code text;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT m_id, m_code INTO v_m, v_code FROM public._direct_resolve_merchant(p_merchant_id);
  IF v_m IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', v_code); END IF;
  IF p_kind IS NULL OR p_kind NOT IN ('instapay', 'wallet') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_KIND');
  END IF;
  IF length(v_payee) NOT BETWEEN 3 AND 80 OR v_payee !~ '^[A-Za-z0-9@._+ -]+$' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_PAYEE');
  END IF;
  IF v_label IS NOT NULL AND length(v_label) > 60 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_LABEL');
  END IF;
  IF (SELECT count(*) FROM public.direct_payment_events
       WHERE actor = v_uid AND action LIKE 'method_%' AND created_at > now() - interval '1 hour') >= 10 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'RATE_LIMITED');
  END IF;
  PERFORM 1 FROM public.merchants WHERE id = v_m FOR UPDATE;
  IF (SELECT count(*) FROM public.merchant_payment_methods WHERE merchant_id = v_m AND is_active) >= 3 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'TOO_MANY_METHODS');
  END IF;
  BEGIN
    INSERT INTO public.merchant_payment_methods (merchant_id, kind, payee_ref, label)
    VALUES (v_m, p_kind, v_payee, v_label) RETURNING id INTO v_id;
  EXCEPTION WHEN unique_violation THEN
    RETURN jsonb_build_object('ok', false, 'code', 'DUPLICATE');
  END;
  PERFORM public._direct_log(NULL, v_m, 'method_added', jsonb_build_object('kind', p_kind, 'method_id', v_id));
  RETURN jsonb_build_object('ok', true, 'id', v_id);
END;
$function$;

CREATE OR REPLACE FUNCTION public.merchant_remove_payment_method(p_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_m uuid;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT m.id INTO v_m FROM public.merchants m
    JOIN public.merchant_payment_methods pm ON pm.merchant_id = m.id
   WHERE pm.id = p_id AND m.owner_user_id = v_uid;
  IF v_m IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  UPDATE public.merchant_payment_methods SET is_active = false
   WHERE id = p_id AND merchant_id = v_m AND is_active;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  -- No active method left: direct transfer switches itself off. Orders already started keep
  -- the payee they were shown (snapshot).
  IF NOT EXISTS (SELECT 1 FROM public.merchant_payment_methods WHERE merchant_id = v_m AND is_active) THEN
    UPDATE public.merchant_payment_settings SET direct_enabled = false, updated_at = now() WHERE merchant_id = v_m;
  END IF;
  PERFORM public._direct_log(NULL, v_m, 'method_removed', jsonb_build_object('method_id', p_id));
  RETURN jsonb_build_object('ok', true);
END;
$function$;

CREATE OR REPLACE FUNCTION public.merchant_set_direct_enabled(p_enabled boolean, p_merchant_id uuid DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_m uuid;
  v_code text;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  IF p_enabled IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_INPUT'); END IF;
  SELECT m_id, m_code INTO v_m, v_code FROM public._direct_resolve_merchant(p_merchant_id);
  IF v_m IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', v_code); END IF;
  IF p_enabled AND NOT COALESCE((SELECT direct_payment_live FROM public._settlement_settings()), false) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_LIVE');
  END IF;
  IF p_enabled AND NOT EXISTS (
       SELECT 1 FROM public.merchant_payment_methods WHERE merchant_id = v_m AND is_active) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_METHOD');
  END IF;
  INSERT INTO public.merchant_payment_settings (merchant_id, direct_enabled)
  VALUES (v_m, p_enabled)
  ON CONFLICT (merchant_id) DO UPDATE SET direct_enabled = EXCLUDED.direct_enabled, updated_at = now();
  PERFORM public._direct_log(NULL, v_m, 'direct_enabled_set', jsonb_build_object('enabled', p_enabled));
  RETURN jsonb_build_object('ok', true, 'direct_enabled', p_enabled);
END;
$function$;

-- Masked list: the payee is never returned in full to anyone except the paying customer.
CREATE OR REPLACE FUNCTION public.merchant_list_payment_methods(p_merchant_id uuid DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_m uuid;
  v_code text;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT m_id, m_code INTO v_m, v_code FROM public._direct_resolve_merchant(p_merchant_id);
  IF v_m IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', v_code); END IF;
  RETURN jsonb_build_object(
    'ok', true,
    'direct_enabled', COALESCE((SELECT direct_enabled FROM public.merchant_payment_settings WHERE merchant_id = v_m), false),
    'methods', COALESCE((SELECT jsonb_agg(jsonb_build_object(
        'id', id, 'kind', kind, 'label', label, 'payee_masked', '•••' || right(payee_ref, 3))
        ORDER BY created_at) FROM public.merchant_payment_methods WHERE merchant_id = v_m AND is_active), '[]'::jsonb));
END;
$function$;

-- ---------------------------------------------------------------- customer starts
CREATE OR REPLACE FUNCTION public.start_direct_payment(p_order_id uuid, p_method_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  o public.orders%ROWTYPE;
  v_method public.merchant_payment_methods%ROWTYPE;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR o.user_id IS DISTINCT FROM v_uid THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF o.payment_method NOT IN ('instapay', 'vodafone_cash') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'WRONG_PAYMENT_METHOD');
  END IF;
  IF o.status NOT IN ('pending', 'confirmed', 'preparing', 'ready') OR o.payment_status NOT IN ('unpaid', 'pending') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ORDER_NOT_PAYABLE');
  END IF;
  IF EXISTS (SELECT 1 FROM public.order_direct_payments WHERE order_id = p_order_id) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_STARTED');
  END IF;
  -- One payment flow per order: the older order_payments flow must not be in use on this order.
  IF EXISTS (SELECT 1 FROM public.order_payments WHERE order_id = p_order_id) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'OTHER_FLOW_IN_USE');
  END IF;
  IF NOT COALESCE((SELECT direct_payment_live FROM public._settlement_settings()), false) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_LIVE');
  END IF;
  IF NOT COALESCE((SELECT direct_enabled FROM public.merchant_payment_settings WHERE merchant_id = o.merchant_id), false) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'DIRECT_NOT_ENABLED');
  END IF;
  SELECT * INTO v_method FROM public.merchant_payment_methods
   WHERE id = p_method_id AND merchant_id = o.merchant_id AND is_active;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_METHOD'); END IF;
  -- An InstaPay order pays an InstaPay handle. A Vodafone Cash order may pay a wallet number or an
  -- InstaPay handle (InstaPay also accepts the Vodafone number).
  IF o.payment_method = 'instapay' AND v_method.kind <> 'instapay' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'METHOD_MISMATCH');
  END IF;
  INSERT INTO public.order_direct_payments (order_id, merchant_id, method_id, method_kind, payee_snapshot)
  VALUES (p_order_id, o.merchant_id, v_method.id, v_method.kind, v_method.payee_ref);
  PERFORM public._direct_log(p_order_id, o.merchant_id, 'started', jsonb_build_object('kind', v_method.kind));
  RETURN jsonb_build_object('ok', true, 'state', 'awaiting_quote');
END;
$function$;

-- ---------------------------------------------------------------- delivery fee quote
CREATE OR REPLACE FUNCTION public.merchant_propose_delivery_fee(p_order_id uuid, p_fee numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  o public.orders%ROWTYPE;
  d public.order_direct_payments%ROWTYPE;
  s public.platform_settings%ROWTYPE;
  v_fee numeric;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR NOT EXISTS (
       SELECT 1 FROM public.merchants m WHERE m.id = o.merchant_id AND m.owner_user_id = v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  SELECT * INTO d FROM public.order_direct_payments WHERE order_id = p_order_id FOR UPDATE;
  IF NOT FOUND OR d.state <> 'awaiting_quote' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  IF o.status NOT IN ('pending', 'confirmed', 'preparing', 'ready') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ORDER_NOT_PAYABLE');
  END IF;
  IF o.driver_id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'DRIVER_NOT_ASSIGNED'); END IF;
  SELECT * INTO s FROM public._settlement_settings();
  IF s.direct_fee_min IS NULL OR s.direct_fee_max IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FEE_LIMITS_NOT_SET');
  END IF;
  IF p_fee IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_FEE'); END IF;
  v_fee := round(p_fee, 2);
  IF v_fee < s.direct_fee_min OR v_fee > s.direct_fee_max THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FEE_OUT_OF_RANGE', 'min', s.direct_fee_min, 'max', s.direct_fee_max);
  END IF;
  UPDATE public.order_delivery_quotes SET status = 'superseded'
   WHERE order_id = p_order_id AND status IN ('proposed', 'driver_accepted');
  INSERT INTO public.order_delivery_quotes (order_id, proposed_by, driver_id, fee, expires_at)
  VALUES (p_order_id, v_uid, o.driver_id, v_fee, now() + make_interval(mins => s.direct_quote_ttl_minutes));
  PERFORM public._direct_log(p_order_id, o.merchant_id, 'fee_proposed', jsonb_build_object('fee', v_fee));
  RETURN jsonb_build_object('ok', true, 'fee', v_fee);
END;
$function$;

CREATE OR REPLACE FUNCTION public.driver_respond_delivery_fee(p_order_id uuid, p_accept boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  o public.orders%ROWTYPE;
  q public.order_delivery_quotes%ROWTYPE;
  s public.platform_settings%ROWTYPE;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  IF p_accept IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_INPUT'); END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR o.driver_id IS NULL OR NOT EXISTS (
       SELECT 1 FROM public.drivers dr WHERE dr.id = o.driver_id AND dr.user_id = v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  SELECT * INTO q FROM public.order_delivery_quotes
   WHERE order_id = p_order_id AND status = 'proposed' FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NO_OPEN_QUOTE'); END IF;
  IF q.driver_id IS DISTINCT FROM o.driver_id THEN
    UPDATE public.order_delivery_quotes SET status = 'superseded' WHERE id = q.id;
    RETURN jsonb_build_object('ok', false, 'code', 'DRIVER_CHANGED');
  END IF;
  IF q.expires_at < now() THEN
    UPDATE public.order_delivery_quotes SET status = 'expired' WHERE id = q.id;
    RETURN jsonb_build_object('ok', false, 'code', 'EXPIRED');
  END IF;
  IF p_accept THEN
    SELECT * INTO s FROM public._settlement_settings();
    UPDATE public.order_delivery_quotes
       SET status = 'driver_accepted', expires_at = now() + make_interval(mins => s.direct_quote_ttl_minutes)
     WHERE id = q.id;
  ELSE
    UPDATE public.order_delivery_quotes SET status = 'rejected' WHERE id = q.id;
  END IF;
  PERFORM public._direct_log(p_order_id, o.merchant_id, CASE WHEN p_accept THEN 'fee_driver_accepted' ELSE 'fee_driver_rejected' END,
                             jsonb_build_object('fee', q.fee));
  RETURN jsonb_build_object('ok', true, 'accepted', p_accept);
END;
$function$;

-- The customer accepts the final total. This is the only place orders money columns change:
-- delivery_fee becomes the quoted fee, total_amount keeps its discount and credit and only
-- swaps the old fee for the new one.
CREATE OR REPLACE FUNCTION public.customer_respond_delivery_total(p_order_id uuid, p_accept boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  o public.orders%ROWTYPE;
  d public.order_direct_payments%ROWTYPE;
  q public.order_delivery_quotes%ROWTYPE;
  v_total numeric;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  IF p_accept IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_INPUT'); END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR o.user_id IS DISTINCT FROM v_uid THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  SELECT * INTO d FROM public.order_direct_payments WHERE order_id = p_order_id FOR UPDATE;
  IF NOT FOUND OR d.state <> 'awaiting_quote' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  IF o.status NOT IN ('pending', 'confirmed', 'preparing', 'ready') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ORDER_NOT_PAYABLE');
  END IF;
  SELECT * INTO q FROM public.order_delivery_quotes
   WHERE order_id = p_order_id AND status = 'driver_accepted' FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NO_ACCEPTED_QUOTE'); END IF;
  IF q.driver_id IS DISTINCT FROM o.driver_id THEN
    UPDATE public.order_delivery_quotes SET status = 'superseded' WHERE id = q.id;
    RETURN jsonb_build_object('ok', false, 'code', 'DRIVER_CHANGED');
  END IF;
  IF q.expires_at < now() THEN
    UPDATE public.order_delivery_quotes SET status = 'expired' WHERE id = q.id;
    RETURN jsonb_build_object('ok', false, 'code', 'EXPIRED');
  END IF;
  IF NOT p_accept THEN
    UPDATE public.order_delivery_quotes SET status = 'rejected' WHERE id = q.id;
    PERFORM public._direct_log(p_order_id, o.merchant_id, 'total_rejected', jsonb_build_object('fee', q.fee));
    RETURN jsonb_build_object('ok', true, 'accepted', false);
  END IF;
  v_total := GREATEST(COALESCE(o.total_amount, 0) - COALESCE(o.delivery_fee, 0) + q.fee, 0);
  UPDATE public.orders SET delivery_fee = q.fee, total_amount = v_total, updated_at = now()
   WHERE id = p_order_id;
  UPDATE public.order_delivery_quotes SET status = 'accepted' WHERE id = q.id;
  UPDATE public.order_direct_payments
     SET state = 'awaiting_payment', agreed_fee = q.fee, agreed_total = v_total, updated_at = now()
   WHERE order_id = p_order_id;
  PERFORM public._direct_log(p_order_id, o.merchant_id, 'total_accepted',
                             jsonb_build_object('fee', q.fee, 'total', v_total));
  RETURN jsonb_build_object('ok', true, 'accepted', true, 'delivery_fee', q.fee, 'total', v_total);
END;
$function$;

-- ---------------------------------------------------------------- payment
-- Release gate: the payee and total shown must match the stored order. The total returned is
-- read from orders and refused when it differs from the agreed total.
CREATE OR REPLACE FUNCTION public.direct_payment_payee(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  o public.orders%ROWTYPE;
  d public.order_direct_payments%ROWTYPE;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id;
  IF NOT FOUND OR o.user_id IS DISTINCT FROM v_uid THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF o.status = 'cancelled' OR o.payment_status = 'refunded' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ORDER_CANCELLED');
  END IF;
  SELECT * INTO d FROM public.order_direct_payments WHERE order_id = p_order_id;
  IF NOT FOUND OR d.state NOT IN ('awaiting_payment', 'paid_marked') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  IF o.total_amount IS DISTINCT FROM d.agreed_total THEN
    RETURN jsonb_build_object('ok', false, 'code', 'TOTAL_CHANGED');
  END IF;
  RETURN jsonb_build_object('ok', true, 'kind', d.method_kind, 'payee', d.payee_snapshot,
                            'total', o.total_amount, 'delivery_fee', o.delivery_fee, 'state', d.state);
END;
$function$;

CREATE OR REPLACE FUNCTION public.customer_mark_paid(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  o public.orders%ROWTYPE;
  d public.order_direct_payments%ROWTYPE;
  s public.platform_settings%ROWTYPE;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR o.user_id IS DISTINCT FROM v_uid THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  SELECT * INTO d FROM public.order_direct_payments WHERE order_id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  IF o.status = 'cancelled' OR o.payment_status = 'refunded' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ORDER_CANCELLED');
  END IF;
  IF d.state = 'paid_marked' THEN RETURN jsonb_build_object('ok', true, 'state', 'paid_marked', 'already', true); END IF;
  IF d.state <> 'awaiting_payment' THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  IF o.total_amount IS DISTINCT FROM d.agreed_total THEN
    RETURN jsonb_build_object('ok', false, 'code', 'TOTAL_CHANGED');
  END IF;
  SELECT * INTO s FROM public._settlement_settings();
  UPDATE public.order_direct_payments
     SET state = 'paid_marked', paid_marked_at = now(),
         confirm_deadline = now() + make_interval(mins => s.direct_confirm_minutes), updated_at = now()
   WHERE order_id = p_order_id;
  PERFORM public._direct_log(p_order_id, o.merchant_id, 'customer_marked_paid', '{}'::jsonb);
  RETURN jsonb_build_object('ok', true, 'state', 'paid_marked');
END;
$function$;

CREATE OR REPLACE FUNCTION public.merchant_confirm_payment_received(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  o public.orders%ROWTYPE;
  d public.order_direct_payments%ROWTYPE;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR NOT EXISTS (
       SELECT 1 FROM public.merchants m WHERE m.id = o.merchant_id AND m.owner_user_id = v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  SELECT * INTO d FROM public.order_direct_payments WHERE order_id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  IF o.status = 'cancelled' OR o.payment_status = 'refunded' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ORDER_CANCELLED');
  END IF;
  IF d.state = 'confirmed' THEN RETURN jsonb_build_object('ok', true, 'state', 'confirmed', 'already', true); END IF;
  IF d.state NOT IN ('awaiting_payment', 'paid_marked') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  UPDATE public.order_direct_payments
     SET state = 'confirmed', confirmed_at = now(), updated_at = now()
   WHERE order_id = p_order_id;
  PERFORM public._direct_log(p_order_id, o.merchant_id, 'merchant_confirmed', jsonb_build_object('total', d.agreed_total));
  RETURN jsonb_build_object('ok', true, 'state', 'confirmed');
END;
$function$;

CREATE OR REPLACE FUNCTION public.merchant_report_payment_not_received(p_order_id uuid, p_reason text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  o public.orders%ROWTYPE;
  d public.order_direct_payments%ROWTYPE;
  v_reason text := NULLIF(btrim(COALESCE(p_reason, '')), '');
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  IF v_reason IS NOT NULL AND length(v_reason) > 300 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_REASON');
  END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR NOT EXISTS (
       SELECT 1 FROM public.merchants m WHERE m.id = o.merchant_id AND m.owner_user_id = v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  SELECT * INTO d FROM public.order_direct_payments WHERE order_id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  IF d.state = 'disputed' THEN RETURN jsonb_build_object('ok', true, 'state', 'disputed', 'already', true); END IF;
  IF d.state <> 'paid_marked' THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  UPDATE public.order_direct_payments
     SET state = 'disputed', dispute_reason = v_reason, updated_at = now()
   WHERE order_id = p_order_id;
  PERFORM public._direct_log(p_order_id, o.merchant_id, 'merchant_reported_not_received', '{}'::jsonb);
  RETURN jsonb_build_object('ok', true, 'state', 'disputed');
END;
$function$;

-- Owner only. The order itself is not cancelled here; the owner uses the order tools.
CREATE OR REPLACE FUNCTION public.owner_resolve_direct_dispute(p_order_id uuid, p_outcome text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  d public.order_direct_payments%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  IF p_outcome IS NULL OR p_outcome NOT IN ('confirmed', 'closed_unpaid') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_OUTCOME');
  END IF;
  SELECT * INTO d FROM public.order_direct_payments WHERE order_id = p_order_id FOR UPDATE;
  IF NOT FOUND OR d.state <> 'disputed' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  UPDATE public.order_direct_payments
     SET state = p_outcome, resolved_by = auth.uid(), resolved_at = now(),
         confirmed_at = CASE WHEN p_outcome = 'confirmed' THEN now() ELSE confirmed_at END,
         updated_at = now()
   WHERE order_id = p_order_id;
  PERFORM public._direct_log(p_order_id, d.merchant_id, 'owner_resolved', jsonb_build_object('outcome', p_outcome));
  RETURN jsonb_build_object('ok', true, 'state', p_outcome);
END;
$function$;

CREATE OR REPLACE FUNCTION public.owner_set_direct_payment_limits(p_fee_min numeric, p_fee_max numeric,
    p_confirm_minutes integer DEFAULT NULL, p_quote_ttl_minutes integer DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  IF p_fee_min IS NULL OR p_fee_max IS NULL OR p_fee_min < 0 OR p_fee_max < p_fee_min THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_LIMITS');
  END IF;
  IF p_confirm_minutes IS NOT NULL AND p_confirm_minutes NOT BETWEEN 5 AND 1440 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_CONFIRM_MINUTES');
  END IF;
  IF p_quote_ttl_minutes IS NOT NULL AND p_quote_ttl_minutes NOT BETWEEN 1 AND 120 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_QUOTE_TTL');
  END IF;
  UPDATE public.platform_settings
     SET direct_fee_min = round(p_fee_min, 2), direct_fee_max = round(p_fee_max, 2),
         direct_confirm_minutes = COALESCE(p_confirm_minutes, direct_confirm_minutes),
         direct_quote_ttl_minutes = COALESCE(p_quote_ttl_minutes, direct_quote_ttl_minutes),
         updated_at = now()
   WHERE id = (SELECT id FROM public.platform_settings ORDER BY id LIMIT 1);
  PERFORM public._direct_log(NULL, NULL, 'limits_set',
          jsonb_build_object('min', p_fee_min, 'max', p_fee_max));
  RETURN jsonb_build_object('ok', true);
END;
$function$;

CREATE OR REPLACE FUNCTION public.owner_set_direct_payment_live(p_live boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF p_live IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_INPUT'); END IF;
  IF p_live AND (SELECT direct_fee_min IS NULL OR direct_fee_max IS NULL FROM public._settlement_settings()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FEE_LIMITS_NOT_SET');
  END IF;
  UPDATE public.platform_settings SET direct_payment_live = p_live, updated_at = now()
   WHERE id = (SELECT id FROM public.platform_settings ORDER BY id LIMIT 1);
  PERFORM public._direct_log(NULL, NULL, 'live_set', jsonb_build_object('live', p_live));
  RETURN jsonb_build_object('ok', true, 'live', p_live);
END;
$function$;

-- Status for the parties of the order. No payee in here; that comes from direct_payment_payee.
CREATE OR REPLACE FUNCTION public.get_direct_payment(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  o public.orders%ROWTYPE;
  d public.order_direct_payments%ROWTYPE;
  q public.order_delivery_quotes%ROWTYPE;
  v_is_customer boolean;
  v_is_merchant boolean;
  v_is_driver boolean;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  v_is_customer := o.user_id = v_uid;
  v_is_merchant := EXISTS (SELECT 1 FROM public.merchants m WHERE m.id = o.merchant_id AND m.owner_user_id = v_uid);
  v_is_driver := o.driver_id IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.drivers dr WHERE dr.id = o.driver_id AND dr.user_id = v_uid);
  IF NOT (v_is_customer OR v_is_merchant OR v_is_driver OR public._is_owner_uid(v_uid)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  SELECT * INTO d FROM public.order_direct_payments WHERE order_id = p_order_id;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', true, 'direct', false); END IF;
  SELECT * INTO q FROM public.order_delivery_quotes
   WHERE order_id = p_order_id AND status IN ('proposed', 'driver_accepted') ORDER BY created_at DESC LIMIT 1;
  RETURN jsonb_build_object(
    'ok', true, 'direct', true, 'state', d.state, 'method_kind', d.method_kind,
    'agreed_fee', d.agreed_fee, 'agreed_total', d.agreed_total,
    'confirm_deadline', d.confirm_deadline,
    'open_quote', CASE WHEN q.id IS NULL THEN NULL
                       ELSE jsonb_build_object('fee', q.fee, 'status', q.status, 'expires_at', q.expires_at) END);
END;
$function$;

-- Execute grants: signed-in users and the backend only; the functions check who may act.
REVOKE ALL ON FUNCTION public.merchant_set_payment_method(text, text, text, uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.merchant_remove_payment_method(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.merchant_set_direct_enabled(boolean, uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.merchant_list_payment_methods(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.start_direct_payment(uuid, uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.merchant_propose_delivery_fee(uuid, numeric) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.driver_respond_delivery_fee(uuid, boolean) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.customer_respond_delivery_total(uuid, boolean) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.direct_payment_payee(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.customer_mark_paid(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.merchant_confirm_payment_received(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.merchant_report_payment_not_received(uuid, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.owner_resolve_direct_dispute(uuid, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.owner_set_direct_payment_limits(numeric, numeric, integer, integer) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.get_direct_payment(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_set_payment_method(text, text, text, uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.merchant_remove_payment_method(uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.merchant_set_direct_enabled(boolean, uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.merchant_list_payment_methods(uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.start_direct_payment(uuid, uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.merchant_propose_delivery_fee(uuid, numeric) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.driver_respond_delivery_fee(uuid, boolean) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.customer_respond_delivery_total(uuid, boolean) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.direct_payment_payee(uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.customer_mark_paid(uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.merchant_confirm_payment_received(uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.merchant_report_payment_not_received(uuid, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.owner_resolve_direct_dispute(uuid, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.owner_set_direct_payment_limits(numeric, numeric, integer, integer) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.get_direct_payment(uuid) TO authenticated, service_role;
REVOKE ALL ON FUNCTION public.owner_set_direct_payment_live(boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.owner_set_direct_payment_live(boolean) TO authenticated, service_role;
