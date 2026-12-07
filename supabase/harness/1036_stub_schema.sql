-- 1036 harness stub schema: the tables and stubs the settle's bodies touch, so the harness can
-- run on a throwaway database without the full chain (the chain needs postgis and supabase-only
-- schemas). The bodies under test are never re-typed: the harness extracts them from the tree
-- (1024's file for the control, 1036's file for the fix) and installs them here.
--
-- The table definitions for orders, refund_requests, merchant_insurance_accounts and
-- merchant_insurance_ledger are the tree's own DDL, copied from 000_baseline.sql, 457 and 749.
-- The functions at the end are STUBS, and this is the complete list: auth.uid(),
-- _is_country_admin_uid, has_permission, _749_order_merchant_region, _insurance_enabled,
-- _749_clean_text, has_financial_permission, write_audit, _platform_credit_restore, _ensure_wallet.
-- Everything the harness measures - the debit, the ledger row, the row count, the balance - is the
-- real body's own arithmetic.
SET client_min_messages=warning;

DO $$ BEGIN CREATE TYPE delivery_status AS ENUM ('pending','picked_up','delivered','failed'); EXCEPTION WHEN duplicate_object THEN NULL; END $$;

CREATE SCHEMA IF NOT EXISTS auth;

CREATE OR REPLACE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$
  SELECT nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;

CREATE TABLE public.users (id uuid NOT NULL, email text NOT NULL, full_name text, phone text, avatar_url text, language text DEFAULT 'en'::text NOT NULL, is_onboarded boolean DEFAULT false NOT NULL, role text DEFAULT 'customer'::text NOT NULL, created_at timestamp with time zone DEFAULT now(), updated_at timestamp with time zone DEFAULT now(), user_type text DEFAULT 'customer'::text NOT NULL, verification_status text DEFAULT 'approved'::text NOT NULL, id_card_url text, profile_photo_url text, is_biometric_enabled boolean DEFAULT false NOT NULL, username text, trade_license_url text, driving_license_url text, date_of_birth date, account_status text DEFAULT 'active'::text NOT NULL, anonymized_at timestamp with time zone, rejection_reason text, rejection_reason_at timestamp with time zone, role_key text, status text DEFAULT 'active'::text NOT NULL, chat_calls_enabled boolean DEFAULT true NOT NULL, active_provider_category text, region_id uuid, refusal_count integer DEFAULT 0 NOT NULL);

CREATE TABLE public.merchants (id uuid DEFAULT gen_random_uuid() NOT NULL, owner_user_id uuid, name text NOT NULL, email text, type text DEFAULT 'food'::text NOT NULL, status text DEFAULT 'pending'::text NOT NULL, description text, logo_url text, cover_url text, phone text, address text, latitude numeric(10,8), longitude numeric(11,8), rating numeric(3,2) DEFAULT 0, total_reviews integer DEFAULT 0, total_orders integer DEFAULT 0, delivery_fee numeric(10,2) DEFAULT 0, min_order numeric(10,2) DEFAULT 0, delivery_time_min integer DEFAULT 30, is_featured boolean DEFAULT false, created_at timestamp with time zone DEFAULT now(), updated_at timestamp with time zone DEFAULT now(), is_open boolean DEFAULT true NOT NULL, settlement_model text DEFAULT 'platform'::text NOT NULL);

CREATE TABLE public.orders (id uuid DEFAULT gen_random_uuid() NOT NULL, user_id uuid, merchant_id uuid, driver_id uuid, status text DEFAULT 'pending'::text NOT NULL, payment_status text DEFAULT 'pending'::text NOT NULL, payment_method text DEFAULT 'cash'::text NOT NULL, subtotal numeric(10,2) NOT NULL, delivery_fee numeric(10,2) DEFAULT 0, discount numeric(10,2) DEFAULT 0, tax numeric(10,2) DEFAULT 0, total_amount numeric(10,2) NOT NULL, coupon_id uuid, delivery_address text, delivery_latitude numeric(10,8), delivery_longitude numeric(11,8), cancelled_reason text, notes text, created_at timestamp with time zone DEFAULT now(), updated_at timestamp with time zone DEFAULT now(), payment_id character varying(255), transaction_id character varying(255), dispatch_status text DEFAULT 'PENDING_DISPATCH'::text, idempotency_key text, merchant_name text, items jsonb, payment_provider text, payment_provider_order_id text, payment_provider_transaction_id text, confirmed_at timestamp with time zone, cash_collected_at timestamp with time zone, cash_collected_by uuid, special_instructions text, cancelled_at timestamp with time zone, stock_decremented boolean DEFAULT false NOT NULL, cancelled_by text);

CREATE TABLE public.order_items (id uuid DEFAULT gen_random_uuid() NOT NULL, order_id uuid, product_id uuid, quantity integer DEFAULT 1 NOT NULL, unit_price numeric(10,2) NOT NULL, total_price numeric(10,2) NOT NULL, modifiers jsonb, created_at timestamp with time zone DEFAULT now(), product_name text, variant_name text);

CREATE TABLE public.products (id uuid DEFAULT gen_random_uuid() NOT NULL, merchant_id uuid, name text NOT NULL, name_ar text, description text, description_ar text, price numeric(10,2) NOT NULL, compare_at_price numeric(10,2), category text, image_url text, is_available boolean DEFAULT true, stock_quantity integer DEFAULT 0, sort_order integer DEFAULT 0, created_at timestamp with time zone DEFAULT now(), updated_at timestamp with time zone DEFAULT now(), is_featured boolean DEFAULT false NOT NULL, tags text[], barcode text, sku text);

CREATE TABLE public.coupons (id uuid DEFAULT gen_random_uuid() NOT NULL, code text NOT NULL, description text, discount_type text DEFAULT 'percentage'::text NOT NULL, discount_value numeric(10,2) NOT NULL, minimum_order numeric(10,2) DEFAULT 0, maximum_discount numeric(10,2), usage_limit integer, used_count integer DEFAULT 0, merchant_id uuid, is_active boolean DEFAULT true, expires_at timestamp with time zone, created_at timestamp with time zone DEFAULT now());

CREATE TABLE public.coupon_redemptions (id uuid DEFAULT gen_random_uuid() NOT NULL, coupon_id uuid NOT NULL, user_id uuid NOT NULL, order_id uuid, created_at timestamp with time zone DEFAULT now() NOT NULL);

CREATE TABLE public.wallets (id uuid DEFAULT gen_random_uuid() NOT NULL, user_id uuid, balance numeric(10,2) DEFAULT 0 NOT NULL, currency text DEFAULT 'SAR'::text NOT NULL, created_at timestamp with time zone DEFAULT now(), updated_at timestamp with time zone DEFAULT now());

CREATE TABLE public.wallet_transactions (id uuid DEFAULT gen_random_uuid() NOT NULL, wallet_id uuid, type text NOT NULL, amount numeric(10,2) NOT NULL, reference_type text, reference_id uuid, description text, balance_after numeric(10,2) NOT NULL, created_at timestamp with time zone DEFAULT now(), user_id uuid);

CREATE TABLE public.notifications (id uuid DEFAULT gen_random_uuid() NOT NULL, user_id uuid, title text NOT NULL, body text NOT NULL, type text, data jsonb, is_read boolean DEFAULT false, created_at timestamp with time zone DEFAULT now(), idempotency_key text, read_at timestamp with time zone, deep_link text, image_url text, priority text DEFAULT 'normal'::text NOT NULL, sender_id uuid, send_push boolean DEFAULT true NOT NULL, push_status text DEFAULT 'pending'::text NOT NULL, push_sent_at timestamp with time zone, push_error text, audience text DEFAULT 'all'::text NOT NULL);

CREATE TABLE public.driver_locations (driver_id uuid NOT NULL, latitude numeric(10,8) NOT NULL, longitude numeric(11,8) NOT NULL, heading numeric(6,2), speed numeric(6,2), ride_id uuid, updated_at timestamp with time zone DEFAULT now());

CREATE TABLE public.rides (id uuid DEFAULT gen_random_uuid() NOT NULL, rider_id uuid, driver_id uuid, driver_name text, driver_phone text, driver_photo text, vehicle_type text, vehicle_plate text, vehicle_color text, pickup_latitude numeric(10,8) NOT NULL, pickup_longitude numeric(11,8) NOT NULL, pickup_address text, dropoff_latitude numeric(10,8) NOT NULL, dropoff_longitude numeric(11,8) NOT NULL, dropoff_address text, ride_type text DEFAULT 'motorcycle'::text NOT NULL, status text DEFAULT 'searching'::text NOT NULL, fare numeric(10,2), distance numeric(10,4), estimated_minutes integer, driver_latitude numeric(10,8), driver_longitude numeric(11,8), rating integer, feedback text, tip numeric(10,2), is_shared_trip boolean DEFAULT false, cancellation_reason text, created_at timestamp with time zone DEFAULT now(), matched_at timestamp with time zone, arrived_at timestamp with time zone, started_at timestamp with time zone, completed_at timestamp with time zone, cancelled_at timestamp with time zone, base_fare numeric(10,2), distance_fare numeric(10,2), time_fare numeric(10,2), surge_multiplier numeric(4,2) DEFAULT 1.0, discount_amount numeric(10,2) DEFAULT 0, promo_code text, payment_method text DEFAULT 'cash'::text, payment_status text DEFAULT 'pending'::text, pickup_otp text, currency text DEFAULT 'EGP'::text, cancelled_by text, driver_rating integer, driver_feedback text, driver_heading numeric(6,2), driver_arrived_confirmed boolean DEFAULT false, reassign_count integer DEFAULT 0, service_type text DEFAULT 'courier'::text, merchant_id uuid, pickup_notes text, dropoff_notes text, delivery_proof_url text, signature_required boolean DEFAULT false, otp_required boolean DEFAULT true, scheduled_at timestamp with time zone, priority text DEFAULT 'standard'::text, items_summary text, weight_kg numeric(6,2), emergency_contact_id uuid, accepted_at timestamp with time zone, picked_up_at timestamp with time zone, delivered_at timestamp with time zone, delivery_status delivery_status, delivery_notes text, recipient_name text, recipient_phone text, cash_collected_at timestamp with time zone, cash_collected_by uuid, order_id uuid);

CREATE TABLE public.ride_requests (id uuid DEFAULT gen_random_uuid() NOT NULL, ride_id uuid NOT NULL, driver_id uuid NOT NULL, status text DEFAULT 'offered'::text NOT NULL, distance_km numeric(10,4), offered_at timestamp with time zone DEFAULT now(), responded_at timestamp with time zone, expires_at timestamp with time zone DEFAULT (now() + '00:00:20'::interval), eta_minutes integer);

CREATE TABLE public.audit_log (id uuid DEFAULT gen_random_uuid() NOT NULL, actor uuid, actor_role text, scope text, action text NOT NULL, resource text, resource_id text, before jsonb, after jsonb, reason text, created_at timestamp with time zone DEFAULT now() NOT NULL);

ALTER TABLE public.users ADD PRIMARY KEY (id);

ALTER TABLE public.merchants ADD PRIMARY KEY (id);

ALTER TABLE public.orders ADD PRIMARY KEY (id);

ALTER TABLE public.wallets ADD PRIMARY KEY (id);

ALTER TABLE public.wallet_transactions ADD PRIMARY KEY (id);

ALTER TABLE public.notifications ADD PRIMARY KEY (id);

ALTER TABLE public.products ADD PRIMARY KEY (id);

CREATE TABLE IF NOT EXISTS public.refund_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id uuid NOT NULL REFERENCES public.orders(id) ON DELETE RESTRICT,
  user_id uuid NOT NULL,
  amount numeric(12,2) NOT NULL CHECK (amount > 0),
  reason_code text NOT NULL CHECK (reason_code IN
    ('missing_item','wrong_item','quality','late','damaged','other')),
  details text CHECK (details IS NULL OR char_length(details) <= 500),
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','approved','rejected')),
  approved_amount numeric(12,2) CHECK (approved_amount IS NULL OR approved_amount > 0),
  review_note text CHECK (review_note IS NULL OR char_length(review_note) <= 500),
  reviewed_by uuid,
  reviewed_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.merchant_insurance_accounts (
  merchant_id uuid PRIMARY KEY,
  balance numeric(12,2) NOT NULL DEFAULT 0 CHECK (balance >= 0),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.merchant_insurance_ledger (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  merchant_id uuid NOT NULL,
  kind text NOT NULL CHECK (kind IN ('topup','withdraw','refund_payout','adjust')),
  order_id uuid,
  amount numeric(12,2) NOT NULL CHECK (amount <> 0),
  balance_after numeric(12,2) NOT NULL,
  reason text,
  actor_id uuid,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE UNIQUE INDEX IF NOT EXISTS merchant_insurance_ledger_order_kind_uidx
  ON public.merchant_insurance_ledger (order_id, kind) WHERE order_id IS NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS wallet_transactions_credit_ref_uniq
  ON public.wallet_transactions (wallet_id, type, reference_type, reference_id) WHERE reference_id IS NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS refund_requests_one_live_per_order
  ON public.refund_requests (order_id) WHERE status IN ('pending','approved');

CREATE OR REPLACE FUNCTION public._minsurance_append_only()
 RETURNS trigger LANGUAGE plpgsql SET search_path TO 'public','pg_temp'
AS $function$
BEGIN
  RAISE EXCEPTION 'merchant insurance history is append-only';
END;
$function$;

DROP TRIGGER IF EXISTS mil_append_only ON public.merchant_insurance_ledger;
CREATE TRIGGER mil_append_only BEFORE UPDATE OR DELETE ON public.merchant_insurance_ledger
  FOR EACH ROW EXECUTE FUNCTION public._minsurance_append_only();


CREATE OR REPLACE FUNCTION public._is_country_admin_uid(p uuid) RETURNS boolean LANGUAGE sql IMMUTABLE AS $$ SELECT true $$;
CREATE OR REPLACE FUNCTION public.has_permission(p text, r uuid) RETURNS boolean LANGUAGE sql IMMUTABLE AS $$ SELECT true $$;
CREATE OR REPLACE FUNCTION public._749_order_merchant_region(p uuid) RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT '00000000-0000-0000-0000-0000000000aa'::uuid $$;
CREATE OR REPLACE FUNCTION public._insurance_enabled() RETURNS boolean LANGUAGE sql IMMUTABLE AS $$ SELECT true $$;
CREATE OR REPLACE FUNCTION public._749_clean_text(t text) RETURNS text LANGUAGE sql IMMUTABLE AS $$ SELECT btrim(coalesce(t,'')) $$;
CREATE OR REPLACE FUNCTION public.has_financial_permission(u uuid, p text) RETURNS boolean LANGUAGE sql IMMUTABLE AS $$ SELECT true $$;
CREATE OR REPLACE FUNCTION public.write_audit(a text, b text, c text, d jsonb) RETURNS void LANGUAGE plpgsql AS $$ BEGIN RETURN; END $$;
CREATE OR REPLACE FUNCTION public._platform_credit_restore(u uuid, a numeric, o uuid) RETURNS void LANGUAGE plpgsql AS $$ BEGIN RETURN; END $$;
CREATE OR REPLACE FUNCTION public._ensure_wallet(p_user uuid) RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE v uuid; BEGIN
  SELECT id INTO v FROM public.wallets WHERE user_id=p_user;
  IF v IS NULL THEN INSERT INTO public.wallets(user_id,balance,currency) VALUES (p_user,0,'EGP') RETURNING id INTO v; END IF;
  RETURN v; END $$;

CREATE OR REPLACE FUNCTION public._wallet_credit(p_user_id uuid, p_amount numeric, p_description text DEFAULT 'Credit'::text, p_reference_type text DEFAULT 'credit'::text, p_reference_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_wallet_id uuid;
  v_balance numeric;
  v_after numeric;
  v_tx_id uuid;
  v_existing_id uuid;
  v_existing_amount numeric;
begin
  PERFORM set_config('delwaqty.ledger_write', 'on', true);
  -- 601 (H4): _wallet_credit is internal-only. It runs only inside a trusted
  -- caller (cancel / refund review) that sets the
  -- delwaqty.wallet_credit_internal flag for its own transaction. A direct
  -- RPC call cannot set that flag (PostgREST runs one statement per
  -- transaction), so a future grant regression can no longer mint money.
  -- NOTE: current_user cannot be used as the gate: this function is
  -- SECURITY DEFINER, so current_user is always the function owner.
  IF current_setting('delwaqty.wallet_credit_internal', true) IS DISTINCT FROM 'on' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN_INTERNAL_ONLY');
  END IF;
  if p_user_id is null then return jsonb_build_object('ok', false, 'code', 'INVALID_USER'); end if;
  if p_amount is null or p_amount <= 0 then return jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT'); end if;
  v_wallet_id := public._ensure_wallet(p_user_id);
  select balance into v_balance from public.wallets where id = v_wallet_id for update;
  v_balance := coalesce(v_balance, 0);
  -- 601 (H4/M4): the same (wallet, reference) must never credit twice. The
  -- reference_type is part of the key: a cancel refund ('refund') and a
  -- delay apology ('delay_apology') for the same order are different money
  -- and must both be able to credit. Checked under the wallet row lock,
  -- like 558/559 do; the partial unique index below is the DB backstop.
  IF p_reference_id IS NOT NULL THEN
    SELECT id, amount INTO v_existing_id, v_existing_amount
      FROM public.wallet_transactions
     WHERE wallet_id = v_wallet_id AND type = 'credit'
       AND reference_type IS NOT DISTINCT FROM p_reference_type
       AND reference_id = p_reference_id
     LIMIT 1;
    IF v_existing_id IS NOT NULL THEN
      IF v_existing_amount IS DISTINCT FROM p_amount THEN
        RETURN jsonb_build_object('ok', false, 'code', 'IDEMPOTENCY_CONFLICT');
      END IF;
      RETURN jsonb_build_object('ok', true, 'code', 'OK', 'duplicate', true,
        'wallet_id', v_wallet_id, 'new_balance', v_balance, 'transaction_id', v_existing_id);
    END IF;
  END IF;
  v_after := v_balance + p_amount;
  update public.wallets set balance = v_after, updated_at = now() where id = v_wallet_id;
  insert into public.wallet_transactions (wallet_id, type, amount, reference_type, reference_id, description, balance_after)
  values (v_wallet_id, 'credit', p_amount, p_reference_type, p_reference_id, p_description, v_after)
  returning id into v_tx_id;
  return jsonb_build_object('ok', true, 'code', 'OK', 'wallet_id', v_wallet_id, 'new_balance', v_after, 'transaction_id', v_tx_id);
end;
$function$;

CREATE OR REPLACE FUNCTION public.request_refund(
  p_order_id uuid, p_reason_code text, p_details text DEFAULT NULL, p_amount numeric DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_order public.orders%rowtype;
  v_amount numeric;
  v_id uuid;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  IF p_reason_code IS NULL OR p_reason_code NOT IN
     ('missing_item','wrong_item','quality','late','damaged','other') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_REASON');
  END IF;
  IF p_details IS NOT NULL AND char_length(p_details) > 500 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'DETAILS_TOO_LONG');
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF v_order.id IS NULL OR v_order.user_id IS DISTINCT FROM v_uid THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF v_order.status <> 'delivered' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_DELIVERED', 'status', v_order.status);
  END IF;
  IF v_order.payment_status <> 'paid' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_REFUNDABLE', 'payment_status', v_order.payment_status);
  END IF;
  IF v_order.created_at < now() - interval '14 days' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'WINDOW_EXPIRED');
  END IF;
  IF (SELECT count(*) FROM public.refund_requests WHERE order_id = p_order_id) >= 3 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'TOO_MANY_REQUESTS');
  END IF;
  IF EXISTS (SELECT 1 FROM public.refund_requests
              WHERE order_id = p_order_id AND status IN ('pending','approved')) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_REQUESTED');
  END IF;

  v_amount := round(coalesce(p_amount, v_order.total_amount), 2);
  IF v_amount IS NULL OR v_amount <= 0 OR v_amount > v_order.total_amount THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT', 'max', v_order.total_amount);
  END IF;

  INSERT INTO public.refund_requests (order_id, user_id, amount, reason_code, details)
  VALUES (p_order_id, v_uid, v_amount, p_reason_code, nullif(btrim(p_details), ''))
  RETURNING id INTO v_id;

  PERFORM public.write_audit('REFUND_REQUESTED', 'refund_requests', v_id::text,
    jsonb_build_object('order_id', p_order_id, 'amount', v_amount, 'reason_code', p_reason_code));

  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'request_id', v_id, 'amount', v_amount);
END $$;

CREATE OR REPLACE FUNCTION public.admin_review_refund(
  p_request_id uuid, p_approve boolean, p_note text DEFAULT NULL, p_amount numeric DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_req public.refund_requests%rowtype;
  v_order public.orders%rowtype;
  v_amount numeric;
  v_credit jsonb;
BEGIN
  IF v_uid IS NULL OR NOT public.has_financial_permission(v_uid, 'review_refund') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF p_approve IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_REQUEST'); END IF;
  IF p_note IS NOT NULL AND char_length(p_note) > 500 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOTE_TOO_LONG');
  END IF;

  SELECT * INTO v_req FROM public.refund_requests WHERE id = p_request_id FOR UPDATE;
  IF v_req.id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF v_req.user_id = v_uid THEN RETURN jsonb_build_object('ok', false, 'code', 'SELF_REVIEW_NOT_ALLOWED'); END IF;
  IF v_req.status <> 'pending' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATUS', 'current_status', v_req.status);
  END IF;

  IF NOT p_approve THEN
    IF p_note IS NULL OR btrim(p_note) = '' THEN
      RETURN jsonb_build_object('ok', false, 'code', 'NOTE_REQUIRED');
    END IF;
    UPDATE public.refund_requests
       SET status = 'rejected', review_note = btrim(p_note), reviewed_by = v_uid, reviewed_at = now()
     WHERE id = p_request_id;
    PERFORM public.write_audit('REFUND_REJECTED', 'refund_requests', p_request_id::text,
      jsonb_build_object('order_id', v_req.order_id, 'note', btrim(p_note)));
    INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
    VALUES (v_req.user_id, 'تم رفض طلب الاسترداد', btrim(p_note), 'order',
            jsonb_build_object('order_id', v_req.order_id, 'refund_request_id', p_request_id, 'status', 'rejected'), true);
    RETURN jsonb_build_object('ok', true, 'code', 'OK', 'status', 'rejected');
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = v_req.order_id FOR UPDATE;
  IF v_order.id IS NULL OR v_order.payment_status <> 'paid' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_REFUNDABLE');
  END IF;
  v_amount := round(coalesce(p_amount, v_req.amount), 2);
  IF v_amount <= 0 OR v_amount > v_order.total_amount THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT', 'max', v_order.total_amount);
  END IF;

  PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);
  v_credit := public._wallet_credit(v_req.user_id, v_amount,
    'Refund for order ' || v_req.order_id::text, 'refund_request', p_request_id);
  IF coalesce((v_credit ->> 'ok')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION 'REFUND_CREDIT_FAILED: %', v_credit;
  END IF;

  UPDATE public.refund_requests
     SET status = 'approved', approved_amount = v_amount, review_note = nullif(btrim(p_note), ''),
         reviewed_by = v_uid, reviewed_at = now()
   WHERE id = p_request_id;
  IF v_amount = v_order.total_amount THEN
    UPDATE public.orders SET payment_status = 'refunded', updated_at = now() WHERE id = v_order.id;
  END IF;

  PERFORM public.write_audit('REFUND_APPROVED', 'refund_requests', p_request_id::text,
    jsonb_build_object('order_id', v_req.order_id, 'amount', v_amount, 'requested', v_req.amount));
  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (v_req.user_id, 'تم قبول طلب الاسترداد',
          'تمت إضافة ' || v_amount::text || ' ج.م إلى محفظتك.', 'order',
          jsonb_build_object('order_id', v_req.order_id, 'refund_request_id', p_request_id, 'status', 'approved'), true);
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'status', 'approved',
                            'amount', v_amount, 'new_balance', v_credit -> 'new_balance');
END $$;

CREATE OR REPLACE FUNCTION public._finalize_order_cancel(p_order_id uuid, p_actor text, p_reason text, p_restock boolean DEFAULT true, p_refund boolean DEFAULT true, p_release_coupon boolean DEFAULT true, p_ride_cancelled_by text DEFAULT 'system'::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_order public.orders%rowtype;
begin
  select * into v_order from public.orders where id = p_order_id for update;
  if not found then
    raise exception 'ORDER_NOT_FOUND';
  end if;
  if v_order.status in ('delivered','cancelled') then
    return; -- already closed: nothing to finalize
  end if;

  if p_restock and v_order.stock_decremented then
    update public.products p
       set stock_quantity = p.stock_quantity + s.qty
      from (select oi.product_id, sum(oi.quantity) as qty
              from public.order_items oi
             where oi.order_id = p_order_id
             group by oi.product_id) s
     where p.id = s.product_id
       and p.stock_quantity is not null;
  end if;

  if p_release_coupon and v_order.coupon_id is not null then
    delete from public.coupon_redemptions
     where coupon_id = v_order.coupon_id
       and user_id = v_order.user_id;
    if found then
      update public.coupons
         set used_count = greatest(used_count - 1, 0)
       where id = v_order.coupon_id;
    end if;
  end if;

  -- 395: an order cancelled or rejected before delivery returns the
  -- platform credit it consumed, so the gift survives the failed order.
  -- The terminal-state early return above plus the order row lock make
  -- this fire once; the ledger partial-unique index backstops it.
  if coalesce(v_order.platform_credit_applied, 0) > 0 then
    perform public._platform_credit_restore(
      v_order.user_id, v_order.platform_credit_applied, p_order_id);
  end if;

  if p_refund and v_order.payment_status = 'paid' then
    PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);
    perform public._wallet_credit(
      p_user_id := v_order.user_id,
      p_amount := v_order.total_amount,
      p_description := 'Refund for cancelled order ' || p_order_id::text,
      p_reference_type := 'refund',
      p_reference_id := p_order_id
    );
  end if;

  update public.orders
     set status = 'cancelled',
         cancelled_reason = p_reason,
         cancelled_by = p_actor,
         cancelled_at = now(),
         payment_status = case when p_refund and payment_status = 'paid' then 'refunded' else payment_status end,
         stock_decremented = false,
         driver_id = null,
         updated_at = now()
   where id = p_order_id;

  -- 196: release the driver and close open offers on every ride of the order.
  update public.driver_locations
     set ride_id = null
   where ride_id in (select id from public.rides where order_id = p_order_id);
  update public.ride_requests
     set status = 'expired', responded_at = now()
   where ride_id in (select id from public.rides where order_id = p_order_id)
     and status = 'offered';
  update public.ride_requests
     set status = 'cancelled', responded_at = now()
   where ride_id in (select id from public.rides where order_id = p_order_id)
     and status = 'accepted';

  update public.rides
     set status = 'cancelled',
         cancelled_at = now(),
         cancelled_by = p_ride_cancelled_by,
         cancellation_reason = p_reason
   where order_id = p_order_id
     and status not in ('completed', 'cancelled');
end;
$function$;
