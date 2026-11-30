-- 533: merchant commission account (prepaid, signed balance), lock, driver handoff. Replaces the
-- 529 monthly merchant_fee_dues model. Owner decisions are in the PR description (relayed by main).
-- Number 533 was reserved when 534 and 537 were applied; the registry gets a 533 row only at apply time.
-- Scope: one account per merchant (EGP, SIGNED balance, append-only ledger), no link to wallets.
--   * Commission: 3% of orders.subtotal (before discounts) + 5% of the accepted delivery quote, posted
--     at delivery for every direct-transfer order whose payment row is not cancelled or closed_unpaid.
--   * Lock: balance below 0 starts a grace clock (12h) or a debt cap (500 EGP), whichever comes first;
--     computed live by _merchant_lock_state; orders placed before the lock finish normally.
--   * Overlay: the three driver-credit writers get a first-line guard for direct orders.
-- Settings live in owner-only tables (platform_settings is readable by every signed-in user).

-- ---------- settings (owner-only, no client grants) ----------
CREATE TABLE IF NOT EXISTS public.merchant_wallet_settings (
  id smallint PRIMARY KEY DEFAULT 1 CHECK (id = 1),
  merchant_commission_pct numeric(5,2) NOT NULL DEFAULT 3 CHECK (merchant_commission_pct BETWEEN 0 AND 50),
  delivery_commission_pct numeric(5,2) NOT NULL DEFAULT 5 CHECK (delivery_commission_pct BETWEEN 0 AND 50),
  unlock_buffer numeric(10,2) NOT NULL DEFAULT 0 CHECK (unlock_buffer >= 0),
  warn_lead_hours integer NOT NULL DEFAULT 2 CHECK (warn_lead_hours BETWEEN 0 AND 48),
  lock_enabled boolean NOT NULL DEFAULT true,
  override_hours integer NOT NULL DEFAULT 24 CHECK (override_hours BETWEEN 1 AND 168),
  reconcile_from timestamptz NOT NULL DEFAULT now(),
  updated_by uuid,
  updated_at timestamptz NOT NULL DEFAULT now()
);
INSERT INTO public.merchant_wallet_settings (id) VALUES (1) ON CONFLICT (id) DO NOTHING;

CREATE TABLE IF NOT EXISTS public.merchant_wallet_limits (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  region_id uuid REFERENCES public.regions(id) ON DELETE CASCADE,
  grace_hours integer NOT NULL CHECK (grace_hours BETWEEN 1 AND 168),
  debt_cap numeric(10,2) NOT NULL CHECK (debt_cap BETWEEN 0 AND 100000),
  updated_by uuid,
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS merchant_wallet_limits_region_uidx
  ON public.merchant_wallet_limits ((COALESCE(region_id, '00000000-0000-0000-0000-000000000000'::uuid)));
INSERT INTO public.merchant_wallet_limits (region_id, grace_hours, debt_cap)
SELECT NULL, 12, 500 WHERE NOT EXISTS (SELECT 1 FROM public.merchant_wallet_limits WHERE region_id IS NULL);

CREATE TABLE IF NOT EXISTS public.merchant_wallet_changes (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  actor_id uuid,
  area text NOT NULL,
  region_id uuid,
  merchant_id uuid,
  detail jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now()
);

-- Rule change vs the first draft: zero debt never locks, and an exact cover (balance >= buffer, buffer default 0) ends the episode.
-- Known accepted gap: the lock binds the merchant's own owner uid; cashier/staff uids are not blocked.
-- ---------- account, ledger, top-ups ----------
-- No foreign keys to merchants/orders/drivers: the ledger is append-only history and must outlive deletes.
CREATE TABLE IF NOT EXISTS public.merchant_commission_accounts (
  merchant_id uuid PRIMARY KEY,
  balance numeric(12,2) NOT NULL DEFAULT 0,
  grace_started_at timestamptz,
  locked_at timestamptz,
  lock_count integer NOT NULL DEFAULT 0,
  override_until timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS public.merchant_commission_ledger (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  merchant_id uuid NOT NULL,
  kind text NOT NULL CHECK (kind IN ('topup','commission','delivery_commission','commission_reversal','delivery_commission_reversal','adjust')),
  order_id uuid,
  amount numeric(12,2) NOT NULL CHECK (amount <> 0),
  balance_after numeric(12,2) NOT NULL,
  reason text,
  actor_id uuid,
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK ((kind IN ('topup','adjust')) OR order_id IS NOT NULL)
);
CREATE UNIQUE INDEX IF NOT EXISTS merchant_commission_ledger_order_kind_uidx
  ON public.merchant_commission_ledger (order_id, kind) WHERE order_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS merchant_commission_ledger_merchant_idx
  ON public.merchant_commission_ledger (merchant_id, created_at DESC);

CREATE TABLE IF NOT EXISTS public.merchant_commission_topups (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  merchant_id uuid NOT NULL,
  amount numeric(12,2) NOT NULL CHECK (amount > 0 AND amount <= 1000000),
  reference text CHECK (reference IS NULL OR length(reference) <= 120),
  proof_path text CHECK (proof_path IS NULL OR length(proof_path) <= 300),
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','approved','rejected')),
  requested_by uuid NOT NULL,
  reviewed_by uuid,
  reviewed_at timestamptz,
  review_reason text CHECK (review_reason IS NULL OR length(review_reason) <= 300),
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS merchant_commission_topups_status_idx ON public.merchant_commission_topups (status, created_at);

CREATE TABLE IF NOT EXISTS public.merchant_wallet_notices (
  merchant_id uuid NOT NULL,
  episode_start timestamptz NOT NULL,
  state text NOT NULL,
  sent_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (merchant_id, episode_start, state)
);

CREATE TABLE IF NOT EXISTS public.direct_handoffs (
  order_id uuid PRIMARY KEY REFERENCES public.orders(id) ON DELETE CASCADE,
  merchant_id uuid NOT NULL,
  driver_id uuid NOT NULL,
  amount numeric(10,2) NOT NULL CHECK (amount >= 0),
  state text NOT NULL DEFAULT 'pending' CHECK (state IN ('pending','merchant_confirmed','driver_confirmed','both_confirmed','complaint','resolved')),
  merchant_confirmed_at timestamptz,
  driver_confirmed_at timestamptz,
  complaint_reason text CHECK (complaint_reason IS NULL OR length(complaint_reason) BETWEEN 3 AND 300),
  complaint_at timestamptz,
  resolved_by uuid,
  resolved_at timestamptz,
  resolve_notes text CHECK (resolve_notes IS NULL OR length(resolve_notes) <= 300),
  delivered_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS direct_handoffs_state_idx ON public.direct_handoffs (state, delivered_at);

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['merchant_wallet_settings','merchant_wallet_limits','merchant_wallet_changes',
    'merchant_commission_accounts','merchant_commission_ledger','merchant_commission_topups',
    'merchant_wallet_notices','direct_handoffs'] LOOP
    EXECUTE format('REVOKE ALL ON TABLE public.%I FROM PUBLIC, anon, authenticated', t);
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
  END LOOP;
END $$;

-- Append-only: ledger, change log (update, delete, truncate).
CREATE OR REPLACE FUNCTION public._mwallet_append_only()
 RETURNS trigger LANGUAGE plpgsql SET search_path TO 'public','pg_temp'
AS $function$
BEGIN
  RAISE EXCEPTION 'merchant wallet history is append-only';
END;
$function$;
REVOKE ALL ON FUNCTION public._mwallet_append_only() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS mcl_append_only ON public.merchant_commission_ledger;
CREATE TRIGGER mcl_append_only BEFORE UPDATE OR DELETE ON public.merchant_commission_ledger
  FOR EACH ROW EXECUTE FUNCTION public._mwallet_append_only();
DROP TRIGGER IF EXISTS mcl_no_truncate ON public.merchant_commission_ledger;
CREATE TRIGGER mcl_no_truncate BEFORE TRUNCATE ON public.merchant_commission_ledger
  FOR EACH STATEMENT EXECUTE FUNCTION public._mwallet_append_only();
DROP TRIGGER IF EXISTS mwc_append_only ON public.merchant_wallet_changes;
CREATE TRIGGER mwc_append_only BEFORE UPDATE OR DELETE ON public.merchant_wallet_changes
  FOR EACH ROW EXECUTE FUNCTION public._mwallet_append_only();
DROP TRIGGER IF EXISTS mwc_no_truncate ON public.merchant_wallet_changes;
CREATE TRIGGER mwc_no_truncate BEFORE TRUNCATE ON public.merchant_wallet_changes
  FOR EACH STATEMENT EXECUTE FUNCTION public._mwallet_append_only();

-- ---------- helpers ----------
CREATE OR REPLACE FUNCTION public._is_direct_order(p_order_id uuid)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
  SELECT EXISTS (SELECT 1 FROM public.order_direct_payments WHERE order_id = p_order_id);
$function$;
REVOKE ALL ON FUNCTION public._is_direct_order(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._mwallet_limits(p_merchant uuid, OUT o_grace_hours integer, OUT o_debt_cap numeric)
 LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE v_region uuid;
BEGIN
  SELECT u.region_id INTO v_region FROM public.merchants m JOIN public.users u ON u.id = m.owner_user_id WHERE m.id = p_merchant;
  SELECT l.grace_hours, l.debt_cap INTO o_grace_hours, o_debt_cap
    FROM public.merchant_wallet_limits l WHERE l.region_id = v_region;
  IF o_grace_hours IS NULL THEN
    SELECT l.grace_hours, l.debt_cap INTO o_grace_hours, o_debt_cap
      FROM public.merchant_wallet_limits l WHERE l.region_id IS NULL;
  END IF;
  o_grace_hours := COALESCE(o_grace_hours, 12);
  o_debt_cap := COALESCE(o_debt_cap, 500);
END;
$function$;
REVOKE ALL ON FUNCTION public._mwallet_limits(uuid) FROM PUBLIC, anon, authenticated;

-- One state function for the orders trigger, storefront, status RPC and the sweep.
-- state: open | grace | warning | locked. An episode starts when the balance goes below 0 and
-- ends when a top-up lifts the balance above the unlock buffer.
CREATE OR REPLACE FUNCTION public._merchant_lock_state(p_merchant uuid)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE
  a public.merchant_commission_accounts%ROWTYPE;
  s public.merchant_wallet_settings%ROWTYPE;
  v_grace integer; v_cap numeric; v_debt numeric; v_end timestamptz; v_state text;
BEGIN
  SELECT * INTO a FROM public.merchant_commission_accounts WHERE merchant_id = p_merchant;
  IF NOT FOUND OR a.grace_started_at IS NULL THEN
    RETURN jsonb_build_object('state', 'open', 'balance', COALESCE(a.balance, 0), 'debt', 0);
  END IF;
  SELECT * INTO s FROM public.merchant_wallet_settings WHERE id = 1;
  SELECT o_grace_hours, o_debt_cap INTO v_grace, v_cap FROM public._mwallet_limits(p_merchant);
  v_debt := GREATEST(-a.balance, 0);
  v_end := a.grace_started_at + make_interval(hours => v_grace);
  IF s.lock_enabled IS NOT TRUE OR (a.override_until IS NOT NULL AND a.override_until > now()) THEN
    v_state := 'grace';
  ELSIF v_debt <= 0 THEN
    v_state := 'grace'; -- zero debt never locks, whatever the buffer says
  ELSIF now() >= v_end OR v_debt >= v_cap THEN
    v_state := 'locked';
  ELSIF now() >= v_end - make_interval(hours => s.warn_lead_hours) OR v_debt >= 0.8 * v_cap THEN
    v_state := 'warning';
  ELSE
    v_state := 'grace';
  END IF;
  RETURN jsonb_build_object('state', v_state, 'balance', a.balance, 'debt', v_debt,
    'grace_ends_at', v_end, 'debt_cap', v_cap, 'grace_hours', v_grace, 'episode_start', a.grace_started_at);
END;
$function$;
REVOKE ALL ON FUNCTION public._merchant_lock_state(uuid) FROM PUBLIC, anon, authenticated;

-- Posts one ledger entry under the account row lock; idempotent per (order, kind).
-- Returns the new balance, or NULL when the entry already existed.
CREATE OR REPLACE FUNCTION public._mwallet_post(p_merchant uuid, p_kind text, p_amount numeric, p_order uuid, p_reason text, p_actor uuid)
 RETURNS numeric LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE a public.merchant_commission_accounts%ROWTYPE; v_new numeric; v_buf numeric; v_id bigint;
BEGIN
  IF p_amount IS NULL OR p_amount = 0 THEN RETURN NULL; END IF;
  INSERT INTO public.merchant_commission_accounts (merchant_id) VALUES (p_merchant) ON CONFLICT (merchant_id) DO NOTHING;
  SELECT * INTO a FROM public.merchant_commission_accounts WHERE merchant_id = p_merchant FOR UPDATE;
  v_new := a.balance + p_amount;
  INSERT INTO public.merchant_commission_ledger (merchant_id, kind, order_id, amount, balance_after, reason, actor_id)
  VALUES (p_merchant, p_kind, p_order, p_amount, v_new, p_reason, p_actor)
  ON CONFLICT (order_id, kind) WHERE order_id IS NOT NULL DO NOTHING
  RETURNING id INTO v_id;
  IF v_id IS NULL THEN RETURN NULL; END IF;
  SELECT unlock_buffer INTO v_buf FROM public.merchant_wallet_settings WHERE id = 1;
  UPDATE public.merchant_commission_accounts SET
    balance = v_new,
    grace_started_at = CASE WHEN v_new < 0 AND grace_started_at IS NULL THEN now()
                            WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_started_at END,
    locked_at = CASE WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE locked_at END,
    override_until = CASE WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE override_until END,
    updated_at = now()
  WHERE merchant_id = p_merchant;
  RETURN v_new;
END;
$function$;
REVOKE ALL ON FUNCTION public._mwallet_post(uuid, text, numeric, uuid, text, uuid) FROM PUBLIC, anon, authenticated;

-- ---------- commission at delivery, reversal ----------
CREATE OR REPLACE FUNCTION public._direct_commission_post(p_order_id uuid)
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE
  o public.orders%ROWTYPE; d public.order_direct_payments%ROWTYPE; s public.merchant_wallet_settings%ROWTYPE;
  v_m numeric; v_d numeric; v_base numeric;
BEGIN
  -- Lock order everywhere: orders row first, then the account row (inside _mwallet_post).
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR o.status <> 'delivered' OR o.merchant_id IS NULL THEN RETURN; END IF;
  SELECT * INTO d FROM public.order_direct_payments WHERE order_id = p_order_id;
  IF NOT FOUND OR d.state IN ('cancelled', 'closed_unpaid') THEN RETURN; END IF;
  SELECT * INTO s FROM public.merchant_wallet_settings WHERE id = 1;
  v_m := round(COALESCE(o.subtotal, 0) * s.merchant_commission_pct / 100, 2);
  PERFORM public._mwallet_post(o.merchant_id, 'commission', -v_m, p_order_id, 'order delivered', NULL);
  IF o.driver_id IS NOT NULL THEN
    SELECT q.fee INTO v_base FROM public.order_delivery_quotes q WHERE q.order_id = p_order_id AND q.status = 'accepted';
    v_base := COALESCE(v_base, o.delivery_fee, 0);
    v_d := round(v_base * s.delivery_commission_pct / 100, 2);
    PERFORM public._mwallet_post(o.merchant_id, 'delivery_commission', -v_d, p_order_id, 'order delivered', NULL);
  END IF;
END;
$function$;
REVOKE ALL ON FUNCTION public._direct_commission_post(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._direct_commission_reverse(p_order_id uuid, p_reason text, p_actor uuid)
 RETURNS integer LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE r RECORD; v_n integer := 0;
BEGIN
  PERFORM 1 FROM public.orders WHERE id = p_order_id FOR UPDATE;
  FOR r IN SELECT merchant_id, kind, amount FROM public.merchant_commission_ledger
            WHERE order_id = p_order_id AND kind IN ('commission', 'delivery_commission') LOOP
    IF public._mwallet_post(r.merchant_id, r.kind || '_reversal', -r.amount, p_order_id, p_reason, p_actor) IS NOT NULL THEN
      v_n := v_n + 1;
    END IF;
  END LOOP;
  RETURN v_n;
END;
$function$;
REVOKE ALL ON FUNCTION public._direct_commission_reverse(uuid, text, uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._trg_direct_commission_order()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
BEGIN
  IF public._is_direct_order(NEW.id) THEN
    PERFORM public._direct_commission_post(NEW.id);
    IF NEW.driver_id IS NOT NULL AND NEW.merchant_id IS NOT NULL THEN
      INSERT INTO public.direct_handoffs (order_id, merchant_id, driver_id, amount)
      VALUES (NEW.id, NEW.merchant_id, NEW.driver_id,
              COALESCE((SELECT q.fee FROM public.order_delivery_quotes q WHERE q.order_id = NEW.id AND q.status = 'accepted'), NEW.delivery_fee, 0))
      ON CONFLICT (order_id) DO NOTHING;
    END IF;
  END IF;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._trg_direct_commission_order() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS direct_commission_after_delivered ON public.orders;
CREATE TRIGGER direct_commission_after_delivered AFTER UPDATE OF status ON public.orders
  FOR EACH ROW WHEN (NEW.status = 'delivered' AND OLD.status IS DISTINCT FROM 'delivered')
  EXECUTE FUNCTION public._trg_direct_commission_order();

CREATE OR REPLACE FUNCTION public._trg_direct_commission_payment()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
BEGIN
  IF NEW.state IN ('cancelled', 'closed_unpaid') THEN
    PERFORM public._direct_commission_reverse(NEW.order_id, 'direct payment ' || NEW.state, auth.uid());
  ELSE
    PERFORM public._direct_commission_post(NEW.order_id);
  END IF;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._trg_direct_commission_payment() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS direct_commission_after_payment ON public.order_direct_payments;
CREATE TRIGGER direct_commission_after_payment AFTER UPDATE OF state ON public.order_direct_payments
  FOR EACH ROW WHEN (NEW.state IS DISTINCT FROM OLD.state)
  EXECUTE FUNCTION public._trg_direct_commission_payment();

-- ---------- lock effects ----------
CREATE OR REPLACE FUNCTION public._trg_wallet_lock_orders()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
BEGIN
  IF NEW.merchant_id IS NOT NULL
     AND (public._merchant_lock_state(NEW.merchant_id)->>'state') = 'locked' THEN
    RAISE EXCEPTION 'WALLET_LOCKED';
  END IF;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._trg_wallet_lock_orders() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS aa_wallet_lock_orders ON public.orders;
CREATE TRIGGER aa_wallet_lock_orders BEFORE INSERT ON public.orders
  FOR EACH ROW EXECUTE FUNCTION public._trg_wallet_lock_orders();

-- Menu, storefront and payment settings of a merchant in debt (or locked). Platform owner and
-- server jobs (auth.uid() NULL) pass; orders UPDATE triggers never check the lock.
CREATE OR REPLACE FUNCTION public._trg_wallet_lock_merchant_write()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE v_m uuid; v_row jsonb; v_old jsonb; v_state text; v_in_debt boolean;
BEGIN
  IF auth.uid() IS NULL OR public._is_owner_uid(auth.uid()) THEN
    RETURN COALESCE(NEW, OLD);
  END IF;
  v_row := to_jsonb(COALESCE(NEW, OLD));
  IF TG_TABLE_NAME = 'merchants' THEN v_m := (v_row->>'id')::uuid; ELSE v_m := (v_row->>'merchant_id')::uuid; END IF;
  IF v_m IS NULL THEN RETURN COALESCE(NEW, OLD); END IF;
  -- Only the merchant's own owner is restricted. Admins, customers (stock restore on cancel),
  -- cashier and POS definer paths acting under another uid pass.
  IF NOT EXISTS (SELECT 1 FROM public.merchants mm WHERE mm.id = v_m AND (mm.owner_user_id = auth.uid() OR mm.id = auth.uid())) THEN
    RETURN COALESCE(NEW, OLD);
  END IF;
  -- Stock-only product changes (POS sale, void, restock) always pass.
  IF TG_TABLE_NAME = 'products' AND TG_OP = 'UPDATE'
     AND (to_jsonb(NEW) - 'stock_quantity' - 'updated_at') IS NOT DISTINCT FROM (to_jsonb(OLD) - 'stock_quantity' - 'updated_at') THEN
    RETURN NEW;
  END IF;
  v_state := public._merchant_lock_state(v_m)->>'state';
  v_in_debt := COALESCE((SELECT balance < 0 FROM public.merchant_commission_accounts WHERE merchant_id = v_m), false);
  IF TG_TABLE_NAME = 'merchants' THEN
    IF TG_OP = 'UPDATE' THEN
      v_old := to_jsonb(OLD);
      IF v_in_debt AND NEW.settlement_model IS DISTINCT FROM OLD.settlement_model THEN
        RAISE EXCEPTION 'WALLET_DEBT';
      END IF;
      IF v_state = 'locked' AND (to_jsonb(NEW) - 'updated_at' - 'busy_until' - 'rating' - 'total_reviews' - 'total_orders')
           IS DISTINCT FROM (v_old - 'updated_at' - 'busy_until' - 'rating' - 'total_reviews' - 'total_orders') THEN
        RAISE EXCEPTION 'WALLET_LOCKED';
      END IF;
    END IF;
  ELSIF TG_TABLE_NAME IN ('merchant_payment_methods', 'merchant_payment_settings') THEN
    IF v_in_debt THEN RAISE EXCEPTION 'WALLET_DEBT'; END IF;
  ELSE
    IF v_state = 'locked' THEN RAISE EXCEPTION 'WALLET_LOCKED'; END IF;
  END IF;
  RETURN COALESCE(NEW, OLD);
END;
$function$;
REVOKE ALL ON FUNCTION public._trg_wallet_lock_merchant_write() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS zz_wallet_lock_merchants ON public.merchants;
CREATE TRIGGER zz_wallet_lock_merchants BEFORE UPDATE ON public.merchants
  FOR EACH ROW EXECUTE FUNCTION public._trg_wallet_lock_merchant_write();
DROP TRIGGER IF EXISTS zz_wallet_lock_products ON public.products;
CREATE TRIGGER zz_wallet_lock_products BEFORE INSERT OR UPDATE OR DELETE ON public.products
  FOR EACH ROW EXECUTE FUNCTION public._trg_wallet_lock_merchant_write();
DROP TRIGGER IF EXISTS zz_wallet_lock_catalog_categories ON public.catalog_categories;
CREATE TRIGGER zz_wallet_lock_catalog_categories BEFORE INSERT OR UPDATE OR DELETE ON public.catalog_categories
  FOR EACH ROW EXECUTE FUNCTION public._trg_wallet_lock_merchant_write();
DROP TRIGGER IF EXISTS zz_wallet_lock_pay_methods ON public.merchant_payment_methods;
CREATE TRIGGER zz_wallet_lock_pay_methods BEFORE INSERT OR UPDATE OR DELETE ON public.merchant_payment_methods
  FOR EACH ROW EXECUTE FUNCTION public._trg_wallet_lock_merchant_write();
DROP TRIGGER IF EXISTS zz_wallet_lock_pay_settings ON public.merchant_payment_settings;
CREATE TRIGGER zz_wallet_lock_pay_settings BEFORE INSERT OR UPDATE OR DELETE ON public.merchant_payment_settings
  FOR EACH ROW EXECUTE FUNCTION public._trg_wallet_lock_merchant_write();

CREATE OR REPLACE FUNCTION public.merchant_accepting_orders(p_merchant_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT COALESCE((SELECT m.status = 'active' AND m.is_open IS TRUE
                          AND (m.busy_until IS NULL OR m.busy_until <= now())
                          AND (public._merchant_lock_state(m.id)->>'state') IS DISTINCT FROM 'locked'
                     FROM public.merchants m WHERE m.id = p_merchant_id), false);
$function$;

-- ---------- merchant side RPCs ----------
CREATE OR REPLACE FUNCTION public.merchant_wallet_status(p_merchant_id uuid DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE v_m uuid; v_code text; v_state jsonb;
BEGIN
  SELECT m_id, m_code INTO v_m, v_code FROM public._direct_resolve_merchant(p_merchant_id);
  IF v_m IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', v_code); END IF;
  v_state := public._merchant_lock_state(v_m);
  RETURN jsonb_build_object('ok', true, 'merchant_id', v_m, 'currency', 'EGP', 'status', v_state,
    'ledger', COALESCE((SELECT jsonb_agg(jsonb_build_object('kind', kind, 'order_ref', left(order_id::text, 8),
        'amount', amount, 'balance_after', balance_after, 'created_at', created_at) ORDER BY id DESC)
      FROM (SELECT * FROM public.merchant_commission_ledger WHERE merchant_id = v_m ORDER BY id DESC LIMIT 100) t), '[]'::jsonb),
    'topups', COALESCE((SELECT jsonb_agg(jsonb_build_object('id', id, 'amount', amount, 'status', status, 'created_at', created_at) ORDER BY created_at DESC)
      FROM (SELECT * FROM public.merchant_commission_topups WHERE merchant_id = v_m ORDER BY created_at DESC LIMIT 20) t), '[]'::jsonb));
END;
$function$;

CREATE OR REPLACE FUNCTION public.merchant_request_commission_topup(p_amount numeric, p_reference text DEFAULT NULL, p_proof_path text DEFAULT NULL, p_merchant_id uuid DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE v_m uuid; v_code text; v_id uuid;
BEGIN
  SELECT m_id, m_code INTO v_m, v_code FROM public._direct_resolve_merchant(p_merchant_id);
  IF v_m IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', v_code); END IF;
  IF p_amount IS NULL OR p_amount <= 0 OR p_amount > 1000000 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT');
  END IF;
  IF p_proof_path IS NOT NULL AND p_proof_path <> '' AND split_part(p_proof_path, '/', 1) IS DISTINCT FROM auth.uid()::text THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_PROOF');
  END IF;
  PERFORM 1 FROM public.merchants WHERE id = v_m FOR UPDATE;
  IF (SELECT count(*) FROM public.merchant_commission_topups WHERE merchant_id = v_m AND status = 'pending') >= 5 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'TOO_MANY_PENDING');
  END IF;
  INSERT INTO public.merchant_commission_topups (merchant_id, amount, reference, proof_path, requested_by)
  VALUES (v_m, round(p_amount, 2), left(p_reference, 120), left(p_proof_path, 300), auth.uid())
  RETURNING id INTO v_id;
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT u.id, 'طلب شحن رصيد عمولة من تاجر', 'تاجر طلب شحن رصيد العمولة ' || round(p_amount, 2)::text || ' جنيه.',
         'commission_topup_request', jsonb_build_object('topup_id', v_id), 'normal', true
    FROM public.users u WHERE u.role = 'owner';
  RETURN jsonb_build_object('ok', true, 'id', v_id);
END;
$function$;

-- Both sides of a handoff. The platform only records; it never moves the driver's money.
CREATE OR REPLACE FUNCTION public.confirm_handoff(p_order_id uuid)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE h public.direct_handoffs%ROWTYPE; v_uid uuid := auth.uid(); v_is_m boolean; v_is_d boolean;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT * INTO h FROM public.direct_handoffs WHERE order_id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  v_is_m := EXISTS (SELECT 1 FROM public.merchants m WHERE m.id = h.merchant_id AND m.owner_user_id = v_uid);
  v_is_d := EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = h.driver_id AND d.user_id = v_uid);
  IF NOT v_is_m AND NOT v_is_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF h.state IN ('complaint', 'resolved') THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  UPDATE public.direct_handoffs SET
    merchant_confirmed_at = CASE WHEN v_is_m THEN COALESCE(merchant_confirmed_at, now()) ELSE merchant_confirmed_at END,
    driver_confirmed_at = CASE WHEN v_is_d THEN COALESCE(driver_confirmed_at, now()) ELSE driver_confirmed_at END
   WHERE order_id = p_order_id
  RETURNING * INTO h;
  UPDATE public.direct_handoffs SET state = CASE
      WHEN h.merchant_confirmed_at IS NOT NULL AND h.driver_confirmed_at IS NOT NULL THEN 'both_confirmed'
      WHEN h.merchant_confirmed_at IS NOT NULL THEN 'merchant_confirmed' ELSE 'driver_confirmed' END
   WHERE order_id = p_order_id;
  RETURN jsonb_build_object('ok', true);
END;
$function$;

CREATE OR REPLACE FUNCTION public.driver_file_handoff_complaint(p_order_id uuid, p_reason text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE h public.direct_handoffs%ROWTYPE; v_uid uuid := auth.uid(); v_reason text := btrim(COALESCE(p_reason, ''));
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  IF char_length(v_reason) < 3 OR char_length(v_reason) > 300 THEN RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED'); END IF;
  SELECT * INTO h FROM public.direct_handoffs WHERE order_id = p_order_id FOR UPDATE;
  IF NOT FOUND OR NOT EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = h.driver_id AND d.user_id = v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF h.state IN ('both_confirmed', 'resolved') OR h.driver_confirmed_at IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  IF h.state = 'complaint' THEN RETURN jsonb_build_object('ok', true, 'already', true); END IF;
  IF (SELECT count(*) FROM public.direct_handoffs x JOIN public.drivers d ON d.id = x.driver_id
       WHERE d.user_id = v_uid AND x.complaint_at > now() - interval '24 hours') >= 5 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'RATE_LIMITED');
  END IF;
  UPDATE public.direct_handoffs SET state = 'complaint', complaint_reason = v_reason, complaint_at = now() WHERE order_id = p_order_id;
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT u.id, 'شكوى سائق: لم يستلم أجرة التوصيل', 'الطلب ' || left(p_order_id::text, 8) || ' عليه شكوى من السائق.',
         'handoff_complaint', jsonb_build_object('order_id', p_order_id), 'normal', true
    FROM public.users u WHERE u.role = 'owner';
  RETURN jsonb_build_object('ok', true);
END;
$function$;

-- ---------- owner RPCs ----------
CREATE OR REPLACE FUNCTION public.owner_get_wallet_settings()
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  RETURN jsonb_build_object('ok', true,
    'settings', (SELECT to_jsonb(s) - 'id' FROM public.merchant_wallet_settings s WHERE id = 1),
    'limits', COALESCE((SELECT jsonb_agg(jsonb_build_object('region_id', region_id, 'grace_hours', grace_hours, 'debt_cap', debt_cap) ORDER BY region_id NULLS FIRST)
                          FROM public.merchant_wallet_limits), '[]'::jsonb));
END;
$function$;

CREATE OR REPLACE FUNCTION public.owner_update_wallet_settings(p_settings jsonb)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE k text; allowed text[] := ARRAY['merchant_commission_pct','delivery_commission_pct','unlock_buffer','warn_lead_hours','lock_enabled','override_hours'];
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF p_settings IS NULL OR jsonb_typeof(p_settings) <> 'object' THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID'); END IF;
  FOR k IN SELECT jsonb_object_keys(p_settings) LOOP
    IF NOT (k = ANY (allowed)) THEN RETURN jsonb_build_object('ok', false, 'code', 'UNKNOWN_KEY'); END IF;
  END LOOP;
  UPDATE public.merchant_wallet_settings SET
    merchant_commission_pct = COALESCE((p_settings->>'merchant_commission_pct')::numeric, merchant_commission_pct),
    delivery_commission_pct = COALESCE((p_settings->>'delivery_commission_pct')::numeric, delivery_commission_pct),
    unlock_buffer = COALESCE((p_settings->>'unlock_buffer')::numeric, unlock_buffer),
    warn_lead_hours = COALESCE((p_settings->>'warn_lead_hours')::integer, warn_lead_hours),
    lock_enabled = COALESCE((p_settings->>'lock_enabled')::boolean, lock_enabled),
    override_hours = COALESCE((p_settings->>'override_hours')::integer, override_hours),
    updated_by = auth.uid(), updated_at = now()
   WHERE id = 1;
  INSERT INTO public.merchant_wallet_changes (actor_id, area, detail) VALUES (auth.uid(), 'settings', p_settings);
  RETURN jsonb_build_object('ok', true);
END;
$function$;

-- Owner only until the delegation migration adds WALLET_LIMITS_EDIT with region scope.
CREATE OR REPLACE FUNCTION public.owner_set_wallet_limits(p_region_id uuid, p_grace_hours integer, p_debt_cap numeric)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF p_grace_hours IS NULL OR p_grace_hours NOT BETWEEN 1 AND 168 OR p_debt_cap IS NULL OR p_debt_cap NOT BETWEEN 0 AND 100000 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'OUT_OF_RANGE');
  END IF;
  IF p_region_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.regions WHERE id = p_region_id) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_REGION');
  END IF;
  INSERT INTO public.merchant_wallet_limits (region_id, grace_hours, debt_cap, updated_by)
  VALUES (p_region_id, p_grace_hours, round(p_debt_cap, 2), auth.uid())
  ON CONFLICT ((COALESCE(region_id, '00000000-0000-0000-0000-000000000000'::uuid)))
  DO UPDATE SET grace_hours = EXCLUDED.grace_hours, debt_cap = EXCLUDED.debt_cap, updated_by = auth.uid(), updated_at = now();
  INSERT INTO public.merchant_wallet_changes (actor_id, area, region_id, detail)
  VALUES (auth.uid(), 'limits', p_region_id, jsonb_build_object('grace_hours', p_grace_hours, 'debt_cap', p_debt_cap));
  RETURN jsonb_build_object('ok', true);
END;
$function$;

CREATE OR REPLACE FUNCTION public.owner_delete_wallet_limits(p_region_id uuid)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF p_region_id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'GLOBAL_REQUIRED'); END IF;
  DELETE FROM public.merchant_wallet_limits WHERE region_id = p_region_id;
  INSERT INTO public.merchant_wallet_changes (actor_id, area, region_id, detail) VALUES (auth.uid(), 'limits_removed', p_region_id, '{}'::jsonb);
  RETURN jsonb_build_object('ok', true);
END;
$function$;

-- Approver is never the merchant (including his owner account). Owner only for now.
CREATE OR REPLACE FUNCTION public.admin_review_commission_topup(p_topup_id uuid, p_approve boolean, p_reason text DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE t public.merchant_commission_topups%ROWTYPE; v_new numeric; v_owner uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  SELECT * INTO t FROM public.merchant_commission_topups WHERE id = p_topup_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  SELECT owner_user_id INTO v_owner FROM public.merchants WHERE id = t.merchant_id;
  IF v_owner = auth.uid() THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF t.status <> 'pending' THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  UPDATE public.merchant_commission_topups SET status = CASE WHEN p_approve THEN 'approved' ELSE 'rejected' END,
    reviewed_by = auth.uid(), reviewed_at = now(), review_reason = left(p_reason, 300) WHERE id = p_topup_id;
  IF p_approve THEN
    v_new := public._mwallet_post(t.merchant_id, 'topup', t.amount, NULL, 'topup ' || left(t.id::text, 8), auth.uid());
  END IF;
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  VALUES (v_owner, CASE WHEN p_approve THEN 'تم شحن رصيد العمولة' ELSE 'تم رفض طلب شحن الرصيد' END,
          CASE WHEN p_approve THEN 'اتضاف ' || t.amount::text || ' جنيه لرصيد العمولة.' ELSE 'طلب الشحن اترفض.' END,
          'commission_topup', jsonb_build_object('topup_id', t.id, 'approved', p_approve), 'normal', true);
  RETURN jsonb_build_object('ok', true, 'balance', v_new);
END;
$function$;

CREATE OR REPLACE FUNCTION public.owner_list_commission_topups(p_status text DEFAULT 'pending', p_limit integer DEFAULT 100)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  RETURN jsonb_build_object('ok', true, 'topups', COALESCE((SELECT jsonb_agg(jsonb_build_object('id', id, 'merchant_id', merchant_id,
     'merchant_name', (SELECT name FROM public.merchants m WHERE m.id = t.merchant_id), 'amount', amount, 'reference', reference,
     'proof_path', proof_path, 'status', status, 'created_at', created_at) ORDER BY created_at DESC)
    FROM (SELECT * FROM public.merchant_commission_topups WHERE p_status IS NULL OR status = p_status ORDER BY created_at DESC
          LIMIT LEAST(GREATEST(COALESCE(p_limit, 100), 1), 200)) t), '[]'::jsonb));
END;
$function$;

-- Unused prepay is not refundable by default; any exception is this audited adjust entry.
CREATE OR REPLACE FUNCTION public.owner_adjust_commission_account(p_merchant_id uuid, p_amount numeric, p_reason text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE v_new numeric;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF p_amount IS NULL OR p_amount = 0 OR abs(p_amount) > 1000000 OR char_length(btrim(COALESCE(p_reason, ''))) < 3 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.merchants WHERE id = p_merchant_id) THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  v_new := public._mwallet_post(p_merchant_id, 'adjust', round(p_amount, 2), NULL, left(btrim(p_reason), 300), auth.uid());
  RETURN jsonb_build_object('ok', true, 'balance', v_new);
END;
$function$;

-- Owner override: opens a window (settings.override_hours); it does NOT reset the grace clock.
CREATE OR REPLACE FUNCTION public.owner_unlock_merchant(p_merchant_id uuid, p_reason text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE v_h integer;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF char_length(btrim(COALESCE(p_reason, ''))) < 3 THEN RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED'); END IF;
  SELECT override_hours INTO v_h FROM public.merchant_wallet_settings WHERE id = 1;
  UPDATE public.merchant_commission_accounts SET override_until = now() + make_interval(hours => v_h), updated_at = now()
   WHERE merchant_id = p_merchant_id AND grace_started_at IS NOT NULL;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_IN_DEBT'); END IF;
  INSERT INTO public.merchant_wallet_changes (actor_id, area, merchant_id, detail)
  VALUES (auth.uid(), 'unlock_override', p_merchant_id, jsonb_build_object('reason', left(btrim(p_reason), 300), 'hours', v_h));
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT m.owner_user_id, 'المنصة فتحت محلك مؤقتاً', 'سدّد رصيد العمولة خلال ' || v_h::text || ' ساعة علشان المحل يفضل مفتوح.', 'wallet_unlocked',
         jsonb_build_object('merchant_id', m.id), 'high', true FROM public.merchants m WHERE m.id = p_merchant_id AND m.owner_user_id IS NOT NULL;
  RETURN jsonb_build_object('ok', true, 'hours', v_h);
END;
$function$;

-- Reversal only by the owner, with a reason (never merchant-raised).
CREATE OR REPLACE FUNCTION public.owner_reverse_direct_commission(p_order_id uuid, p_reason text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE v_n integer;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF char_length(btrim(COALESCE(p_reason, ''))) < 3 THEN RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED'); END IF;
  v_n := public._direct_commission_reverse(p_order_id, left(btrim(p_reason), 300), auth.uid());
  RETURN jsonb_build_object('ok', true, 'reversed_entries', v_n);
END;
$function$;

CREATE OR REPLACE FUNCTION public.admin_list_handoff_followups(p_limit integer DEFAULT 100)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  RETURN jsonb_build_object('ok', true, 'items', COALESCE((SELECT jsonb_agg(jsonb_build_object('order_id', order_id, 'merchant_id', merchant_id,
    'driver_id', driver_id, 'amount', amount, 'state', state, 'complaint_reason', complaint_reason, 'delivered_at', delivered_at) ORDER BY delivered_at DESC)
    FROM (SELECT * FROM public.direct_handoffs
           WHERE state = 'complaint' OR (state IN ('pending', 'merchant_confirmed', 'driver_confirmed') AND delivered_at < now() - interval '24 hours')
           ORDER BY delivered_at DESC LIMIT LEAST(GREATEST(COALESCE(p_limit, 100), 1), 200)) t), '[]'::jsonb));
END;
$function$;

-- A complaint never reopens commission or driver credit; this only closes the follow-up.
CREATE OR REPLACE FUNCTION public.owner_resolve_handoff(p_order_id uuid, p_notes text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  UPDATE public.direct_handoffs SET state = 'resolved', resolved_by = auth.uid(), resolved_at = now(), resolve_notes = left(btrim(COALESCE(p_notes, '')), 300)
   WHERE order_id = p_order_id AND state <> 'resolved';
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  RETURN jsonb_build_object('ok', true);
END;
$function$;

-- Hourly reconciliation: delivered direct orders (payment not cancelled or closed_unpaid) with no commission entry.
CREATE OR REPLACE FUNCTION public.owner_wallet_reconciliation()
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  RETURN jsonb_build_object('ok', true, 'missing', COALESCE((SELECT jsonb_agg(o.id) FROM public.orders o
    JOIN public.order_direct_payments p ON p.order_id = o.id
   WHERE o.status = 'delivered' AND o.created_at >= (SELECT reconcile_from FROM public.merchant_wallet_settings WHERE id = 1) AND p.state NOT IN ('cancelled', 'closed_unpaid')
     AND NOT EXISTS (SELECT 1 FROM public.merchant_commission_ledger l WHERE l.order_id = o.id AND l.kind = 'commission')), '[]'::jsonb));
END;
$function$;

-- ---------- sweep: notices, lock stamp, reconcile ----------
CREATE OR REPLACE FUNCTION public._wallet_notify_sweep()
 RETURNS integer LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE r RECORD; v_state jsonb; v_s text; v_owner uuid; v_n integer := 0; v_ins integer;
BEGIN
  FOR r IN SELECT a.merchant_id, a.grace_started_at FROM public.merchant_commission_accounts a WHERE a.grace_started_at IS NOT NULL LOOP
   BEGIN
    v_state := public._merchant_lock_state(r.merchant_id);
    v_s := v_state->>'state';
    SELECT owner_user_id INTO v_owner FROM public.merchants WHERE id = r.merchant_id;
    IF v_s IN ('grace', 'warning', 'locked') THEN
      INSERT INTO public.merchant_wallet_notices (merchant_id, episode_start, state) VALUES (r.merchant_id, r.grace_started_at, v_s)
      ON CONFLICT DO NOTHING;
      GET DIAGNOSTICS v_ins = ROW_COUNT;
      IF v_ins > 0 THEN
        v_n := v_n + 1;
        INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
        VALUES (v_owner,
          CASE v_s WHEN 'grace' THEN 'رصيد العمولة تحت الصفر' WHEN 'warning' THEN 'المحل هيتقفل قريب' ELSE 'المحل اتقفل لنقص رصيد العمولة' END,
          CASE v_s WHEN 'locked' THEN 'اشحن رصيد العمولة عشان المحل يفتح تاني. الطلبات الجارية بتكمل عادي.'
                   ELSE 'اشحن رصيد العمولة قبل ' || to_char((v_state->>'grace_ends_at')::timestamptz AT TIME ZONE 'Africa/Cairo', 'DD/MM HH24:MI') END,
          'wallet_' || v_s, jsonb_build_object('merchant_id', r.merchant_id), 'high', true);
        IF v_s = 'locked' THEN
          INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
          SELECT u.id, 'تاجر اتقفل لنقص رصيد العمولة', 'مديونية ' || (v_state->>'debt') || ' جنيه.', 'wallet_locked_owner',
                 jsonb_build_object('merchant_id', r.merchant_id), 'normal', true FROM public.users u WHERE u.role = 'owner';
        END IF;
      END IF;
      IF v_s = 'locked' THEN
        UPDATE public.merchant_commission_accounts SET locked_at = COALESCE(locked_at, now()),
               lock_count = lock_count + CASE WHEN locked_at IS NULL THEN 1 ELSE 0 END WHERE merchant_id = r.merchant_id;
        UPDATE public.merchants SET is_open = false WHERE id = r.merchant_id AND is_open IS TRUE;
      END IF;
    END IF;
   EXCEPTION WHEN OTHERS THEN
    RAISE WARNING 'wallet sweep merchant %: %', r.merchant_id, SQLERRM;
   END;
  END LOOP;
  -- Reconcile: delivered direct orders missing their commission entry.
  FOR r IN SELECT o.id FROM public.orders o JOIN public.order_direct_payments p ON p.order_id = o.id
            WHERE o.status = 'delivered' AND o.created_at >= (SELECT reconcile_from FROM public.merchant_wallet_settings WHERE id = 1)
              AND p.state NOT IN ('cancelled', 'closed_unpaid')
              AND NOT EXISTS (SELECT 1 FROM public.merchant_commission_ledger l WHERE l.order_id = o.id AND l.kind = 'commission') LIMIT 200 LOOP
    BEGIN
      PERFORM public._direct_commission_post(r.id);
    EXCEPTION WHEN OTHERS THEN
      RAISE WARNING 'wallet reconcile order %: %', r.id, SQLERRM;
    END;
  END LOOP;
  RETURN v_n;
END;
$function$;
REVOKE ALL ON FUNCTION public._wallet_notify_sweep() FROM PUBLIC, anon, authenticated;

-- ---------- retire the 529 dues model ----------
DROP TRIGGER IF EXISTS direct_dues_after_delivered ON public.orders;
DROP TRIGGER IF EXISTS direct_dues_after_confirmed ON public.order_direct_payments;
DROP FUNCTION IF EXISTS public._trg_direct_dues_order();
DROP FUNCTION IF EXISTS public._trg_direct_dues_payment();
DROP FUNCTION IF EXISTS public._direct_dues_ensure(uuid);
DROP FUNCTION IF EXISTS public.merchant_mark_fee_due_paid(uuid);
DROP FUNCTION IF EXISTS public.owner_resolve_fee_due(uuid, text);
DROP FUNCTION IF EXISTS public.merchant_list_fee_dues(uuid);
-- merchant_fee_dues stays (0 rows on prod when written), no client grants, kept for history.

CREATE OR REPLACE FUNCTION public._direct_payment_sweep()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  r RECORD;
  v_count integer := 0;
BEGIN
  FOR r IN
    SELECT order_id, merchant_id FROM public.order_direct_payments
     WHERE state = 'paid_marked' AND confirm_deadline < now() FOR UPDATE SKIP LOCKED
  LOOP
    UPDATE public.order_direct_payments
       SET state = 'disputed', dispute_reason = 'timeout', updated_at = now()
     WHERE order_id = r.order_id AND state = 'paid_marked';
    INSERT INTO public.direct_payment_events (order_id, merchant_id, actor, action, meta)
    VALUES (r.order_id, r.merchant_id, NULL, 'timeout_disputed', '{}'::jsonb);
    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    SELECT u.id, 'تحويل مباشر بدون رد من التاجر',
           'الطلب ' || left(r.order_id::text, 8) || ' اتحول لنزاع بعد انتهاء مهلة تأكيد التاجر.',
           'direct_payment_dispute', jsonb_build_object('order_id', r.order_id), 'normal', true
      FROM public.users u WHERE u.role = 'owner';
    v_count := v_count + 1;
  END LOOP;
  RETURN v_count;
END;
$function$;

CREATE OR REPLACE FUNCTION public._direct_and_warning_sweep()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  RETURN public._direct_payment_sweep() + public._cash_warning_sweep() + public._wallet_notify_sweep();
END;
$function$;

-- ---------- grants for client RPCs ----------
DO $$
DECLARE f text;
BEGIN
  FOREACH f IN ARRAY ARRAY[
    'merchant_wallet_status(uuid)','merchant_request_commission_topup(numeric,text,text,uuid)','confirm_handoff(uuid)',
    'driver_file_handoff_complaint(uuid,text)','owner_get_wallet_settings()','owner_update_wallet_settings(jsonb)',
    'owner_set_wallet_limits(uuid,integer,numeric)','owner_delete_wallet_limits(uuid)',
    'admin_review_commission_topup(uuid,boolean,text)','owner_list_commission_topups(text,integer)',
    'owner_adjust_commission_account(uuid,numeric,text)','owner_unlock_merchant(uuid,text)',
    'owner_reverse_direct_commission(uuid,text)','admin_list_handoff_followups(integer)',
    'owner_resolve_handoff(uuid,text)','owner_wallet_reconciliation()'] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%s FROM PUBLIC, anon', f);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%s TO authenticated', f);
  END LOOP;
END $$;
REVOKE ALL ON FUNCTION public._direct_payment_sweep() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._direct_and_warning_sweep() FROM PUBLIC, anon, authenticated;

-- ---------- driver-credit guards (live pre-images patched with one early return each) ----------
CREATE OR REPLACE FUNCTION public._record_order_settlement(p_order_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  o public.orders%ROWTYPE;
  v_driver_uid uuid;
  v_merchant_uid uuid;
  v_merchant_type text;
  v_merchant_model text;
  v_rate numeric;
  v_gross numeric;
  v_commission numeric;
  v_driver_commission numeric;
  v_currency text := 'EGP';
  v_due_hours integer;
  v_goods numeric;
  v_goods_pre numeric;
  v_credit numeric := 0;
  v_is_cash boolean;
BEGIN
  SELECT * INTO o FROM public.orders WHERE id = p_order_id;
  IF NOT FOUND OR o.status <> 'delivered' OR o.driver_id IS NULL THEN
    RETURN;
  END IF;
  -- 533: direct-transfer orders: the merchant pays the driver at handoff; the platform credits nothing.
  IF public._is_direct_order(p_order_id) THEN
    RETURN;
  END IF;
  -- Idempotent: one accrual per order, regardless of path.
  IF EXISTS (SELECT 1 FROM public.driver_earnings WHERE order_id = p_order_id) THEN
    RETURN;
  END IF;
  -- A linked ride already accrued for this order (147/161 ride path).
  IF EXISTS (
    SELECT 1 FROM public.driver_earnings de
    JOIN public.rides r ON r.id = de.ride_id
    WHERE r.order_id = p_order_id
  ) THEN
    RETURN;
  END IF;

  SELECT user_id INTO v_driver_uid FROM public.drivers WHERE id = o.driver_id;
  v_is_cash := lower(COALESCE(o.payment_method, '')) = 'cash';
  -- 395: platform gift credit consumed at checkout (0 for most orders).
  v_credit := COALESCE(o.platform_credit_applied, 0);

  -- Driver: earns the delivery fee minus the driver-rate commission.
  v_gross := COALESCE(o.delivery_fee, 0);
  v_rate := COALESCE(public.get_commission_rate('driver', NULL, v_driver_uid), 0);
  v_commission := public.calculate_commission(v_gross, v_rate);
  -- 188: driver-delay waiver - the platform takes NO commission from the
  -- replacement driver on an order that was redispatched for a delay.
  if p_order_id is not null and exists (
    select 1 from public.driver_delay_events de where de.order_id = p_order_id
  ) then
    v_commission := 0;
  end if;
  v_driver_commission := v_commission;

  INSERT INTO public.driver_earnings (driver_id, order_id, type, amount, currency, description)
  VALUES (o.driver_id, p_order_id, 'trip', v_gross - v_commission, v_currency,
          'Order delivery fee ' || v_gross::text || ' less ' || v_rate::text || '% platform commission');

  INSERT INTO public.platform_commissions
    (member_id, reference_type, reference_id, gross_amount, commission_rate,
     commission_amount, net_amount, currency, status)
  VALUES (v_driver_uid, 'order_driver', p_order_id, v_gross, v_rate, v_commission,
          v_gross - v_commission, v_currency, 'computed')
  ON CONFLICT (reference_type, reference_id) DO NOTHING;

  -- Merchant: commission on the goods subtotal.
  IF o.merchant_id IS NOT NULL THEN
    SELECT owner_user_id, type, settlement_model
      INTO v_merchant_uid, v_merchant_type, v_merchant_model
      FROM public.merchants WHERE id = o.merchant_id;
    IF v_merchant_uid IS NOT NULL THEN
      v_gross := COALESCE(o.subtotal, 0);
      v_rate := COALESCE(public.get_commission_rate('merchant', v_merchant_type, v_merchant_uid), 0);
      v_commission := public.calculate_commission(v_gross, v_rate);
      INSERT INTO public.platform_commissions
        (member_id, reference_type, reference_id, gross_amount, commission_rate,
         commission_amount, net_amount, currency, status)
      VALUES (v_merchant_uid, 'order', p_order_id, v_gross, v_rate, v_commission,
              v_gross - v_commission, v_currency, 'computed')
      ON CONFLICT (reference_type, reference_id) DO NOTHING;

      IF v_is_cash THEN
        SELECT settlement_remittance_due_hours INTO v_due_hours
          FROM public._settlement_settings();
        v_due_hours := COALESCE(v_due_hours, 24);

        -- Goods money owed by the driver (order value minus the delivery fee).
        -- 395 (owner decision 2026-11-23): the gift is netted INTO
        -- the remittance at settlement time. The driver owes
        -- pre-credit goods minus the gift (never below zero), so
        -- the escalation, overdue and dispatch cash-ceiling checks
        -- all read the net amount straight from the obligation.
        -- The platform_subsidies row records the split: remittance
        -- reduction, a payable to the driver when the gift eats
        -- into his fare, and (direct model) a payable to the
        -- merchant, who must still receive full goods.
        v_goods_pre := GREATEST(
          COALESCE(o.total_amount, 0) + COALESCE(o.platform_credit_applied, 0)
          - COALESCE(o.delivery_fee, 0), 0);
        v_goods := GREATEST(v_goods_pre - v_credit, 0);
        IF v_goods > 0 THEN
          INSERT INTO public.driver_obligations
            (driver_id, ride_id, order_id, merchant_id, kind, amount, currency,
             owed_to, due_at)
          VALUES
            (o.driver_id, NULL, p_order_id, o.merchant_id, 'goods',
             v_goods, v_currency,
             CASE WHEN v_merchant_model = 'direct' THEN 'merchant' ELSE 'platform' END,
             now() + make_interval(hours => v_due_hours))
          ON CONFLICT (order_id, kind) WHERE ride_id IS NULL AND order_id IS NOT NULL DO NOTHING;

          INSERT INTO public.notifications
            (user_id, title, body, type, data, send_push)
          SELECT v_driver_uid,
                 'تسوية كاش مستحقة',
                 CASE WHEN v_credit > 0 THEN
                     'التوريد ' || v_goods::text || ' ' || v_currency ||
                       ' مستحق خلال ' || v_due_hours::text || ' ساعة. المنصة بتغطي ' ||
                       trim(to_char(v_credit, 'FM999990.##')) ||
                       ' من قيمة البضاعة (هدية العميل مننا).'
                 ELSE
                     'قبضت ' || v_goods::text || ' ' || v_currency ||
                       ' من الطلب. التوريد مستحق خلال ' || v_due_hours::text || ' ساعة.'
                 END,
                 'settlement',
                 jsonb_build_object('order_id', p_order_id, 'amount', v_goods),
                 true
          WHERE NOT EXISTS (
            SELECT 1 FROM public.notifications n
             WHERE n.user_id = v_driver_uid AND n.type = 'settlement'
               AND (n.data->>'order_id' = p_order_id::text
                    OR n.data->>'ride_id' IN (
                      SELECT r2.id::text FROM public.rides r2
                       WHERE r2.order_id = p_order_id))
          );
        ELSIF v_credit > 0 THEN
          -- The gift covered every pound of goods: no remittance is due.
          INSERT INTO public.notifications
            (user_id, title, body, type, data, send_push)
          SELECT v_driver_uid,
                 'مفيش توريد على الطلب ده',
                 'المنصة بتغطي ' || trim(to_char(v_credit, 'FM999990.##')) || ' ' || v_currency ||
                   ' (هدية العميل مننا). مفيش توريد بضاعة مستحق عليك للطلب ده.',
                 'settlement',
                 jsonb_build_object('order_id', p_order_id, 'amount', 0),
                 true
          WHERE NOT EXISTS (
            SELECT 1 FROM public.notifications n
             WHERE n.user_id = v_driver_uid AND n.type = 'settlement'
               AND (n.data->>'order_id' = p_order_id::text)
          );
        END IF;

        -- Platform model: platform owes the merchant goods minus commission.
        IF v_merchant_model IS DISTINCT FROM 'direct' THEN
          INSERT INTO public.merchant_ledger
            (merchant_id, order_id, entry_type, amount, currency, description)
          VALUES
            (o.merchant_id, p_order_id, 'credit',
             v_gross - v_commission, v_currency,
             'Order goods ' || v_gross::text || ' less ' || v_rate::text || '% platform commission')
          ON CONFLICT (order_id, entry_type)
            WHERE order_id IS NOT NULL AND entry_type = 'credit'
            DO NOTHING;
        END IF;

        -- 395: netted platform subsidy ledger. The gift reduces the
        -- driver's goods remittance (recorded net above); this row is the
        -- accounting trail of who the platform still owes: the driver when
        -- the gift ate into his fare (driver_payable) and, in the direct
        -- model, the merchant who must receive full goods
        -- (merchant_payable). Inserted exactly once per order, in the same
        -- transaction as the obligation; admin reads it via service_role.
        IF v_credit > 0
           AND NOT EXISTS (SELECT 1 FROM public.platform_subsidies ps
                            WHERE ps.order_id = p_order_id
                              AND ps.kind = 'delay_apology_credit') THEN
          INSERT INTO public.platform_subsidies
            (order_id, kind, amount, settlement_model, reimburses,
             remittance_reduction, driver_payable, merchant_payable, status)
          VALUES
            (p_order_id, 'delay_apology_credit', v_credit,
             CASE WHEN v_merchant_model = 'direct' THEN 'direct' ELSE 'platform' END,
             'driver',
             LEAST(v_credit, v_goods_pre),
             GREATEST(v_credit - v_goods_pre, 0),
             CASE WHEN v_merchant_model = 'direct'
                  THEN LEAST(v_credit, v_goods_pre) ELSE 0 END,
             'netted');
          PERFORM public.write_audit('PLATFORM_SUBSIDY_NETTED', 'orders', p_order_id::text,
            jsonb_build_object('amount', v_credit,
              'remittance_reduction', LEAST(v_credit, v_goods_pre),
              'driver_payable', GREATEST(v_credit - v_goods_pre, 0),
              'settlement_model', CASE WHEN v_merchant_model = 'direct' THEN 'direct' ELSE 'platform' END));
        END IF;

      END IF;

        -- 395: non-cash credited orders carry no remittance, so the gift
        -- costs the platform nothing extra here (it already holds the
        -- money); record the subsidy for complete accounting only.
        IF NOT v_is_cash AND v_credit > 0
           AND NOT EXISTS (SELECT 1 FROM public.platform_subsidies ps
                            WHERE ps.order_id = p_order_id
                              AND ps.kind = 'delay_apology_credit') THEN
          INSERT INTO public.platform_subsidies
            (order_id, kind, amount, settlement_model, reimburses,
             remittance_reduction, driver_payable, merchant_payable, status)
          VALUES
            (p_order_id, 'delay_apology_credit', v_credit,
             CASE WHEN v_merchant_model = 'direct' THEN 'direct' ELSE 'platform' END,
             'driver', 0, 0, 0, 'netted_noncash');
          PERFORM public.write_audit('PLATFORM_SUBSIDY_NETTED', 'orders', p_order_id::text,
            jsonb_build_object('amount', v_credit, 'status', 'netted_noncash'));
        END IF;
    END IF;
  END IF;

  -- Driver-side commission on cash orders is debt until remitted.
  IF v_is_cash AND v_driver_commission > 0 THEN
    SELECT settlement_remittance_due_hours INTO v_due_hours
      FROM public._settlement_settings();
    INSERT INTO public.driver_obligations
      (driver_id, ride_id, order_id, merchant_id, kind, amount, currency,
       owed_to, due_at)
    VALUES
      (o.driver_id, NULL, p_order_id, o.merchant_id, 'commission',
       v_driver_commission, v_currency, 'platform',
       now() + make_interval(hours => COALESCE(v_due_hours, 24)))
    ON CONFLICT (order_id, kind) WHERE ride_id IS NULL AND order_id IS NOT NULL DO NOTHING;
  END IF;
END;
$function$;

CREATE OR REPLACE FUNCTION public._record_delivery_earnings(p_ride_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  r public.rides%ROWTYPE;
  v_order public.orders%ROWTYPE;
  v_driver_uid uuid;
  v_merchant_uid uuid;
  v_merchant_type text;
  v_merchant_model text;
  v_rate numeric;
  v_gross numeric;
  v_commission numeric;
  v_driver_commission numeric;
  v_currency text;
  v_due_hours integer;
  v_goods numeric;
  v_goods_pre numeric;
  v_credit numeric := 0;
  v_is_cash boolean;
BEGIN
  SELECT * INTO r FROM public.rides WHERE id = p_ride_id;
  IF NOT FOUND OR r.driver_id IS NULL THEN
    RETURN;
  END IF;
  -- 533: direct-transfer orders: no driver credit, no platform commission on the fare.
  IF r.order_id IS NOT NULL AND public._is_direct_order(r.order_id) THEN
    RETURN;
  END IF;
  -- Idempotent: one earning/commission pair per ride.
  IF EXISTS (SELECT 1 FROM public.driver_earnings WHERE ride_id = p_ride_id) THEN
    RETURN;
  END IF;

  -- Idempotent across paths: when the order-scoped accrual (172 trigger on
  -- orders.status -> delivered) already ran for the linked order, skip.
  -- complete_delivery updates orders.status BEFORE calling this function,
  -- so without this check both paths accrue (regression found in E2E).
  IF r.order_id IS NOT NULL
     AND EXISTS (SELECT 1 FROM public.driver_earnings WHERE order_id = r.order_id) THEN
    RETURN;
  END IF;

  SELECT user_id INTO v_driver_uid FROM public.drivers WHERE id = r.driver_id;
  v_currency := COALESCE(NULLIF(r.currency, ''), 'EGP');
  v_is_cash := lower(COALESCE(r.payment_method, '')) = 'cash';

  -- Driver: earns the delivery fare minus the driver-rate commission.
  v_gross := COALESCE(r.fare, 0);
  v_rate := COALESCE(public.get_commission_rate('driver', NULL, v_driver_uid), 0);
  v_commission := public.calculate_commission(v_gross, v_rate);
  -- 188: driver-delay waiver - the platform takes NO commission from the
  -- replacement driver on an order that was redispatched for a delay.
  if r.order_id is not null and exists (
    select 1 from public.driver_delay_events de where de.order_id = r.order_id
  ) then
    v_commission := 0;
  end if;
  v_driver_commission := v_commission;

  INSERT INTO public.driver_earnings (driver_id, ride_id, type, amount, currency, description)
  VALUES (r.driver_id, p_ride_id, 'trip', v_gross - v_commission, v_currency,
          'Delivery fare ' || v_gross::text || ' less ' || v_rate::text || '% platform commission');

  INSERT INTO public.platform_commissions
    (member_id, reference_type, reference_id, gross_amount, commission_rate,
     commission_amount, net_amount, currency, status)
  VALUES (v_driver_uid, 'ride', p_ride_id, v_gross, v_rate, v_commission,
          v_gross - v_commission, v_currency, 'computed')
  ON CONFLICT (reference_type, reference_id) DO NOTHING;

  -- Merchant: commission on the goods subtotal for merchant orders.
  IF r.order_id IS NOT NULL THEN
    SELECT * INTO v_order FROM public.orders WHERE id = r.order_id;
    IF FOUND AND v_order.merchant_id IS NOT NULL THEN
        -- 395: platform gift credit consumed at checkout (0 for most orders).
        v_credit := COALESCE(v_order.platform_credit_applied, 0);
      SELECT owner_user_id, type, settlement_model
        INTO v_merchant_uid, v_merchant_type, v_merchant_model
        FROM public.merchants WHERE id = v_order.merchant_id;
      IF v_merchant_uid IS NOT NULL THEN
        v_gross := COALESCE(v_order.subtotal, 0);
        v_rate := COALESCE(public.get_commission_rate('merchant', v_merchant_type, v_merchant_uid), 0);
        v_commission := public.calculate_commission(v_gross, v_rate);
        INSERT INTO public.platform_commissions
          (member_id, reference_type, reference_id, gross_amount, commission_rate,
           commission_amount, net_amount, currency, status)
        VALUES (v_merchant_uid, 'order', v_order.id, v_gross, v_rate, v_commission,
                v_gross - v_commission, v_currency, 'computed')
        ON CONFLICT (reference_type, reference_id) DO NOTHING;

        IF v_is_cash THEN
          SELECT settlement_remittance_due_hours INTO v_due_hours
            FROM public._settlement_settings();
          v_due_hours := COALESCE(v_due_hours, 24);

          -- Goods money: order value minus the delivery fee (driver keeps the
          -- fare side). Owed to the platform (model A) or the merchant (B).
          -- 395 (owner decision 2026-11-23): the gift is netted INTO
          -- the remittance at settlement time. The driver owes
          -- pre-credit goods minus the gift (never below zero), so
          -- the escalation, overdue and dispatch cash-ceiling checks
          -- all read the net amount straight from the obligation.
          -- The platform_subsidies row records the split: remittance
          -- reduction, a payable to the driver when the gift eats
          -- into his fare, and (direct model) a payable to the
          -- merchant, who must still receive full goods.
          v_goods_pre := GREATEST(
            COALESCE(v_order.total_amount, 0) + COALESCE(v_order.platform_credit_applied, 0)
            - COALESCE(v_order.delivery_fee, 0), 0);
          v_goods := GREATEST(v_goods_pre - v_credit, 0);
          IF v_goods > 0 THEN
            INSERT INTO public.driver_obligations
              (driver_id, ride_id, order_id, merchant_id, kind, amount, currency,
               owed_to, due_at)
            VALUES
              (r.driver_id, p_ride_id, v_order.id, v_order.merchant_id, 'goods',
               v_goods, v_currency,
               CASE WHEN v_merchant_model = 'direct' THEN 'merchant' ELSE 'platform' END,
               now() + make_interval(hours => v_due_hours))
            ON CONFLICT (ride_id, kind) WHERE ride_id IS NOT NULL DO NOTHING;

            INSERT INTO public.notifications
              (user_id, title, body, type, data, send_push)
            SELECT v_driver_uid,
                   'تسوية كاش مستحقة',
                   CASE WHEN v_credit > 0 THEN
                       'التوريد ' || v_goods::text || ' ' || v_currency ||
                         ' مستحق خلال ' || v_due_hours::text || ' ساعة. المنصة بتغطي ' ||
                         trim(to_char(v_credit, 'FM999990.##')) ||
                         ' من قيمة البضاعة (هدية العميل مننا).'
                   ELSE
                       'قبضت ' || v_goods::text || ' ' || v_currency ||
                         ' من الطلب. التوريد مستحق خلال ' || v_due_hours::text || ' ساعة.'
                   END,
                   'settlement',
                   jsonb_build_object('ride_id', p_ride_id, 'amount', v_goods),
                   true
            WHERE NOT EXISTS (
              SELECT 1 FROM public.notifications n
               WHERE n.user_id = v_driver_uid AND n.type = 'settlement'
                 AND (n.data->>'ride_id' = p_ride_id::text
                      OR n.data->>'order_id' = v_order.id::text)
            );
          ELSIF v_credit > 0 THEN
            -- The gift covered every pound of goods: no remittance is due.
            INSERT INTO public.notifications
              (user_id, title, body, type, data, send_push)
            SELECT v_driver_uid,
                   'مفيش توريد على الطلب ده',
                   'المنصة بتغطي ' || trim(to_char(v_credit, 'FM999990.##')) || ' ' || v_currency ||
                     ' (هدية العميل مننا). مفيش توريد بضاعة مستحق عليك للطلب ده.',
                   'settlement',
                   jsonb_build_object('order_id', v_order.id, 'amount', 0),
                   true
            WHERE NOT EXISTS (
              SELECT 1 FROM public.notifications n
               WHERE n.user_id = v_driver_uid AND n.type = 'settlement'
                 AND (n.data->>'ride_id' = p_ride_id::text OR n.data->>'order_id' = v_order.id::text)
            );
          END IF;

          -- Model A: platform owes the merchant goods minus its commission.
          IF v_merchant_model IS DISTINCT FROM 'direct' THEN
            INSERT INTO public.merchant_ledger
              (merchant_id, order_id, entry_type, amount, currency, description)
            VALUES
              (v_order.merchant_id, v_order.id, 'credit',
               v_gross - v_commission, v_currency,
               'Order goods ' || v_gross::text || ' less ' || v_rate::text || '% platform commission')
            ON CONFLICT (order_id, entry_type)
              WHERE order_id IS NOT NULL AND entry_type = 'credit'
              DO NOTHING;
          END IF;

          -- 395: netted platform subsidy ledger. The gift reduces the
          -- driver's goods remittance (recorded net above); this row is the
          -- accounting trail of who the platform still owes: the driver when
          -- the gift ate into his fare (driver_payable) and, in the direct
          -- model, the merchant who must receive full goods
          -- (merchant_payable). Inserted exactly once per order, in the same
          -- transaction as the obligation; admin reads it via service_role.
          IF v_credit > 0
             AND NOT EXISTS (SELECT 1 FROM public.platform_subsidies ps
                              WHERE ps.order_id = v_order.id
                                AND ps.kind = 'delay_apology_credit') THEN
            INSERT INTO public.platform_subsidies
              (order_id, kind, amount, settlement_model, reimburses,
               remittance_reduction, driver_payable, merchant_payable, status)
            VALUES
              (v_order.id, 'delay_apology_credit', v_credit,
               CASE WHEN v_merchant_model = 'direct' THEN 'direct' ELSE 'platform' END,
               'driver',
               LEAST(v_credit, v_goods_pre),
               GREATEST(v_credit - v_goods_pre, 0),
               CASE WHEN v_merchant_model = 'direct'
                    THEN LEAST(v_credit, v_goods_pre) ELSE 0 END,
               'netted');
            PERFORM public.write_audit('PLATFORM_SUBSIDY_NETTED', 'orders', v_order.id::text,
              jsonb_build_object('amount', v_credit,
                'remittance_reduction', LEAST(v_credit, v_goods_pre),
                'driver_payable', GREATEST(v_credit - v_goods_pre, 0),
                'settlement_model', CASE WHEN v_merchant_model = 'direct' THEN 'direct' ELSE 'platform' END));
          END IF;

        END IF;

          -- 395: non-cash credited orders carry no remittance, so the gift
          -- costs the platform nothing extra here (it already holds the
          -- money); record the subsidy for complete accounting only.
          IF NOT v_is_cash AND v_credit > 0
             AND NOT EXISTS (SELECT 1 FROM public.platform_subsidies ps
                              WHERE ps.order_id = v_order.id
                                AND ps.kind = 'delay_apology_credit') THEN
            INSERT INTO public.platform_subsidies
              (order_id, kind, amount, settlement_model, reimburses,
               remittance_reduction, driver_payable, merchant_payable, status)
            VALUES
              (v_order.id, 'delay_apology_credit', v_credit,
               CASE WHEN v_merchant_model = 'direct' THEN 'direct' ELSE 'platform' END,
               'driver', 0, 0, 0, 'netted_noncash');
            PERFORM public.write_audit('PLATFORM_SUBSIDY_NETTED', 'orders', v_order.id::text,
              jsonb_build_object('amount', v_credit, 'status', 'netted_noncash'));
          END IF;
      END IF;
    END IF;
  END IF;

  -- Cash rides of any kind: the platform's driver-side commission is debt
  -- until remitted (pure cash rides have no goods obligation).
  IF v_is_cash AND v_driver_commission > 0 THEN
    SELECT settlement_remittance_due_hours INTO v_due_hours
      FROM public._settlement_settings();
    INSERT INTO public.driver_obligations
      (driver_id, ride_id, order_id, merchant_id, kind, amount, currency,
       owed_to, due_at)
    VALUES
      (r.driver_id, p_ride_id, r.order_id, r.merchant_id, 'commission',
       v_driver_commission, v_currency, 'platform',
       now() + make_interval(hours => COALESCE(v_due_hours, 24)))
    ON CONFLICT (ride_id, kind) WHERE ride_id IS NOT NULL DO NOTHING;
  END IF;
END;
$function$;

CREATE OR REPLACE FUNCTION public.complete_delivery(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$

DECLARE
  v_uid     uuid := auth.uid();
  v_order   orders%ROWTYPE;
  v_is_driver boolean;
  v_driver_uid uuid;
  v_rate      numeric;
  v_commission numeric;
  v_net       numeric;
BEGIN
  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF v_order.id IS NULL OR v_order.driver_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'NOT_ASSIGNED');
  END IF;
  IF v_order.status = 'delivered' THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'ALREADY_DONE');
  END IF;
  IF public._is_direct_order(p_order_id) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'DIRECT_ORDER');
  END IF;

  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'UNAUTHENTICATED');
  END IF;

  v_is_driver := EXISTS (
    SELECT 1 FROM public.drivers d
     WHERE d.user_id = v_uid AND d.id = v_order.driver_id
  );

  IF NOT v_is_driver AND NOT public._is_owner_uid(v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'FORBIDDEN');
  END IF;

  IF EXISTS(SELECT 1 FROM public.rides WHERE order_id=p_order_id) THEN
    RETURN jsonb_build_object('ok',false,'reason','USE_ASSIGNED_DELIVERY_FLOW');
  END IF;

  -- Retired surface: the old split below credits the driver with the goods
  -- money and records nothing for the merchant. Only the owner may still run
  -- it, pending removal once no-ride assignments are gone.
  IF NOT public._is_owner_uid(v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'LEGACY_RETIRED');
  END IF;

  -- Canonical identity mapping: driver_earnings.driver_id -> drivers.id;
  -- platform_commissions.member_id -> users.id (drivers.user_id).
  SELECT user_id INTO v_driver_uid
    FROM public.drivers WHERE id = v_order.driver_id;

  SELECT COALESCE(public.get_commission_rate('driver'::text, NULL::text, v_driver_uid), 0)
    INTO v_rate;
  v_rate := COALESCE(v_rate, 0);
  v_commission := (COALESCE(v_order.total_amount, 0) * v_rate / 100.0);
  v_net := COALESCE(v_order.total_amount, 0) - v_commission;

  INSERT INTO public.driver_earnings (driver_id, ride_id, type, amount, currency, description)
  VALUES (v_order.driver_id, NULL, 'trip', v_net, 'EGP', 'Order ' || p_order_id::text || ' delivery earning');

  INSERT INTO public.platform_commissions (member_id, reference_type, reference_id, gross_amount, commission_rate, commission_amount, net_amount, currency, status)
  VALUES (v_driver_uid, 'order', p_order_id, v_order.total_amount, v_rate, v_commission, v_net, 'EGP', 'computed');

  UPDATE public.orders SET status = 'delivered', dispatch_status = 'ACCEPTED'
    WHERE id = p_order_id;

  PERFORM public.log_admin_action('DELIVERY_COMPLETE', 'order', p_order_id::text,
    NULL, jsonb_build_object('commission', v_commission, 'rate', v_rate), NULL, 'GLOBAL');
  RETURN jsonb_build_object('ok', true, 'commission', v_commission, 'rate', v_rate);
END;
$function$;
