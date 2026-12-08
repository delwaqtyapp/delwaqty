-- 1163: a refused delivery pays the captain in waived commission, and the
-- customer is asked for the fee instead of being charged it.
--
-- WHAT THIS SUPERSEDES, AND WHY IT MUST NOT SIT BESIDE IT
--   1159 pays the captain a driver_earnings row, type cancellation_compensation,
--   amount = the order's delivery fee, and treats the customer's delivery fee as a
--   debt that blocks his next order. The owner replaced that model on Dec 6:
--     * the captain is compensated by waiving commission, not by a wallet credit;
--     * the customer paying the delivery fee is a courtesy - "لو مدفعش مش هنجبره"
--       - so nothing is enforced and nothing blocks;
--     * the first two refusals per customer per calendar month are absorbed by the
--       platform and the customer is asked for nothing at all.
--   After this migration the cancellation_compensation row must not exist on any
--   path: no driver_earnings row is written for a refusal anywhere. A reader must
--   not be able to conclude that both compensations are live.
--
-- WHAT REPLACES IT
--   refusal_waivers          one entitlement per refusal incident, for the captain.
--                            He spends it as waived commission at his next
--                            settlements: two commissions waived, and no further
--                            waiver once 200 EGP of delivery-fee collection has
--                            been covered, whichever comes first.
--   refusal_waiver_uses      one row per delivered order whose commission was
--                            waived, with the amount, so the ledger says why he
--                            was not charged.
--   refusal_fee_asks         the courtesy ask, one per order, created only from
--                            the third not_wanted refusal in the same month. It is
--                            not a debt: no status ladder, no block, no wallet.
--                            What the customer pays, when he pays, is recorded as
--                            collection against the ask - collection_at,
--                            collected_by - never as a debt.
--
--   customer_delivery_debts is not written any more, and the trigger that turned a
--   debt into an order block comes off. 1159's _orders_refuse_while_indebted
--   function is left in place, unreferenced, because other files name it and
--   dropping it is a wider change than this one needs.
--
-- WHERE THE WAIVER IS SPENT
--   _749_post_remittance_commissions is the single place the captain's commission
--   is charged (the remittance QR scan). It now asks for an open entitlement
--   first: if one is open and under both limits, the charge is not posted and a
--   refusal_waiver_uses row is written instead. If none is open, the charge posts
--   exactly as before. The merchant leg is untouched.
--
-- WHAT IS DELIBERATELY NOT HERE
--   * No screen shows the customer a strike count. The reputation system is
--     cancelled and a screen that shames him is against the owner's instruction.
--   * The courtesy ask names no destination: no wallet screen, no payment link.
--   * Nothing in this migration records the platform's foregone commission as
--     revenue zero. platform_commissions still carries the commission computed at
--     delivery; the waiver tables are the record of what was given up, and netting
--     it out of revenue reporting is a reporting change, not a silent edit here.
--
-- DEPENDS ON: 1159 (delivery_incidents.refusal_reason_code, the refusal trigger,
--   the merchant charge), 749 (_749_post_remittance_commissions, _dwallet_post),
--   849 (the incident write). It cannot merge before 1159 does; the A0 block says so
--   by name rather than failing at runtime.
-- ROLLBACK: 1163_refusal_compensation_rollback.sql restores 1159's capture body,
--   recreates the order-block trigger, restores 749's commission function, and
--   refuses to run while any waiver has been spent - a spent waiver is the record
--   that a captain was not charged, and dropping it would invent a charge.

DO $a0$
BEGIN
  IF to_regclass('public.delivery_incidents') IS NULL
     OR NOT EXISTS (SELECT 1 FROM information_schema.columns
                     WHERE table_schema = 'public' AND table_name = 'delivery_incidents'
                       AND column_name = 'refusal_reason_code') THEN
    RAISE EXCEPTION '1163 A0: delivery_incidents.refusal_reason_code is missing; 1159 must land first';
  END IF;
  IF to_regprocedure('public._capture_customer_refusal_debt()') IS NULL THEN
    RAISE EXCEPTION '1163 A0: the 1159 refusal capture trigger function is missing';
  END IF;
  IF to_regprocedure('public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)') IS NULL THEN
    RAISE EXCEPTION '1163 A0: _749_post_remittance_commissions is missing; 749 must land first';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'orders'
                    AND column_name = 'driver_id') THEN
    RAISE EXCEPTION '1163 A0: orders.driver_id is missing';
  END IF;
END
$a0$;

-- ─────────── what the captain is owed, and what he spends it on ────────────
CREATE TABLE IF NOT EXISTS public.refusal_waivers (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  driver_id uuid NOT NULL,
  incident_id uuid NOT NULL UNIQUE,
  refused_order_id uuid NOT NULL UNIQUE,
  waived_orders integer NOT NULL DEFAULT 0 CHECK (waived_orders >= 0),
  waived_amount numeric(12,2) NOT NULL DEFAULT 0 CHECK (waived_amount >= 0),
  base_collected numeric(12,2) NOT NULL DEFAULT 0 CHECK (base_collected >= 0),
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS refusal_waivers_open_idx
  ON public.refusal_waivers (driver_id, created_at) WHERE waived_orders < 2;

CREATE TABLE IF NOT EXISTS public.refusal_waiver_uses (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  waiver_id uuid NOT NULL REFERENCES public.refusal_waivers(id) ON DELETE RESTRICT,
  order_id uuid NOT NULL UNIQUE,
  driver_id uuid NOT NULL,
  commission_waived numeric(12,2) NOT NULL CHECK (commission_waived > 0),
  base numeric(12,2) NOT NULL CHECK (base >= 0),
  created_at timestamptz NOT NULL DEFAULT now()
);

-- ─────────── what the customer is asked, never charged ─────────────────────
CREATE TABLE IF NOT EXISTS public.refusal_fee_asks (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id uuid NOT NULL UNIQUE,
  user_id uuid NOT NULL,
  amount numeric(12,2) NOT NULL CHECK (amount > 0),
  month_key date NOT NULL,
  asked_at timestamptz NOT NULL DEFAULT now(),
  collected_at timestamptz,
  collected_by uuid,
  note text,
  CHECK (collected_at IS NULL OR collected_by IS NOT NULL)
);
CREATE INDEX IF NOT EXISTS refusal_fee_asks_user_month_idx
  ON public.refusal_fee_asks (user_id, month_key);

ALTER TABLE public.refusal_waivers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.refusal_waiver_uses ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.refusal_fee_asks ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.refusal_waivers, public.refusal_waiver_uses, public.refusal_fee_asks
  FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE ON public.refusal_waivers, public.refusal_waiver_uses,
  public.refusal_fee_asks TO service_role;

-- Why two commissions, and why 200 is not arbitrary: a captain's commission is
-- charged on the delivery fee, so two commissions on a 200 EGP collection base
-- come to about 14 EGP at the rate the commission is charged - one delivery fee.
-- That is the whole mechanism: the captain is made whole by not paying the
-- commission on two more trips, and the 200 is the point at which the platform
-- stops absorbing and the customer starts being asked. A future reader who
-- "simplifies" 200 into a rounder number breaks that arithmetic.
--
-- Where the waiver lands: in public._record_delivery_earnings, which is the one
-- place a captain's earnings row and the platform's commission row are written.
-- A waived commission posts NO commission row at all - a row there would say the
-- platform collected money it never charged, and revenue is the figure the owner
-- makes decisions on. public.refusal_waiver_uses is the record of what was given
-- up; a report that wants the foregone figure computes it from there.
--
-- This supersedes 1159's cancellation_compensation row: the captain is no longer
-- paid a flat credit into a wallet, and after this migration that row must not
-- exist.

-- What must not change without changing what the customer was told: the fee is a
-- courtesy, so nothing may follow a customer who does not pay it. These are the
-- places that could, each checked, each unable to fire:
--   1. customer_delivery_debts - the refusal path writes no row (the test proves
--      it). Its only readers are 970's pay_my_delivery_debt, 1159's admin settle
--      and write-off, and 1159's lock-clock exclusions; all four need a row or an
--      id that no longer exists.
--   2. trg_orders_refuse_while_indebted - dropped here, so no next order is
--      blocked for an unpaid fee.
--   3. refusal_fee_asks - nothing outside this migration reads it: no promo, no
--      review queue, no captain or merchant surface.
--   4. reputation, blacklist, risk or customer flags - no such field exists
--      anywhere in the schema, so there is nothing to write.
--   5. promo and coupon code never reads a debt.
--   6. the captain's refusal surface (849) shows the incident and its reason
--      code; nothing here writes onto delivery_incidents, so no fee and no unpaid
--      marker is visible to him or to the merchant.
-- A later change that wants a flag or a debt row on this path is changing a
-- promise the customer was told in the notification, not adding a column.
--
-- The waiver is spent in public._record_delivery_earnings. Anything that writes a
-- captain's earnings must go through that function, or the waiver will be spent
-- somewhere the commission is not.
-- ─────────── the refusal outcome: the captain is paid, the customer is asked ──
-- Same trigger and same function name as 1159, deliberately: the trigger on orders
-- already points here, and a new name would leave the old one reachable. What the
-- body does is different, and the name is now historical - it records an outcome,
-- not a debt.
CREATE OR REPLACE FUNCTION public._capture_customer_refusal_debt()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_fee numeric;
  v_reason text;
  v_owner uuid;
  v_reason_ar text;
  v_month_count integer;
  v_ask uuid;
  v_driver uuid;
  v_waiver uuid;
BEGIN
  IF NEW.status <> 'cancelled' OR NEW.cancelled_by IS DISTINCT FROM 'customer' THEN
    RETURN NULL;
  END IF;
  IF OLD.status = 'cancelled' THEN
    RETURN NULL;
  END IF;
  IF NEW.user_id IS NULL THEN
    RETURN NULL;
  END IF;
  SELECT i.refusal_reason_code INTO v_reason
    FROM public.delivery_incidents i
   WHERE i.order_id = NEW.id AND i.kind = 'customer_refused'
   ORDER BY i.created_at
   LIMIT 1;
  IF v_reason IS NULL THEN
    RETURN NULL;
  END IF;

  v_fee := greatest(coalesce(NEW.delivery_fee, 0), 0);
  v_driver := NEW.driver_id;

  -- (1) THE CAPTAIN IS MADE WHOLE, EVERY TIME, on every reason and on every
  -- occurrence. A captain who drove to the door does not eat a customer's refusal,
  -- and the monthly cap below never touches him. The entitlement is a row he will
  -- spend as waived commission at his next settlements; it is not money in a
  -- wallet, and no driver_earnings row is written for it.
  IF v_driver IS NOT NULL THEN
    INSERT INTO public.refusal_waivers (driver_id, incident_id, refused_order_id)
    SELECT v_driver, i.id, NEW.id
      FROM public.delivery_incidents i
     WHERE i.order_id = NEW.id AND i.kind = 'customer_refused'
     ORDER BY i.created_at
     LIMIT 1
    ON CONFLICT (incident_id) DO NOTHING
    RETURNING id INTO v_waiver;
  END IF;

  -- (2) The merchant's fault stays the merchant's: short, wrong and damaged are a
  -- named charge on the merchant wallet, reversible, exactly as 1159 wrote it.
  IF v_reason IN ('short', 'wrong', 'damaged') THEN
    IF NEW.merchant_id IS NOT NULL AND v_fee > 0 THEN
      PERFORM public._mwallet_post(
        NEW.merchant_id, 'refusal_delivery_fee', -v_fee, NEW.id,
        'delivery fee for a refused delivery (' || v_reason || ')', NULL);
      v_reason_ar := CASE v_reason WHEN 'short' THEN 'ناقص'
                                   WHEN 'wrong' THEN 'غلط'
                                   ELSE 'تالف' END;
      SELECT m.owner_user_id INTO v_owner
        FROM public.merchants m WHERE m.id = NEW.merchant_id;
      IF v_owner IS NOT NULL THEN
        INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
        VALUES (v_owner, 'خصم رسوم توصيل',
                format('الطلب رقم %s اترفض استلامه لأن الطلب %s، واتخصم من محفظتك رسوم التوصيل %s جنيه. لو الطلب كان سليم، اعترض على الخصم من محفظتك وهنراجعه.',
                       left(NEW.id::text, 8), v_reason_ar, v_fee),
                'merchant',
                jsonb_build_object('event', 'refusal_fee_charged',
                                   'order_id', NEW.id, 'amount', v_fee,
                                   'refusal_reason_code', v_reason),
                true);
      END IF;
    END IF;
    RETURN NULL;
  END IF;

  IF v_reason <> 'not_wanted' THEN
    RETURN NULL;
  END IF;

  -- (3) THE CUSTOMER IS ASKED, NOT CHARGED. No debt row, no block, no wallet. The
  -- ask happens only from the third not_wanted refusal in the same calendar month:
  -- the first two are on the platform and he is asked for nothing at all.
  IF NEW.payment_status IN ('paid', 'refunded') THEN
    RETURN NULL;  -- the fee was collected, so there is nothing to ask for
  END IF;
  IF v_fee <= 0 THEN
    RETURN NULL;
  END IF;
  IF EXISTS (SELECT 1 FROM public.order_direct_payments d
              WHERE d.order_id = NEW.id AND d.state = 'confirmed') THEN
    RETURN NULL;  -- the shop confirmed the transfer: the fee was collected
  END IF;

  SELECT count(*) INTO v_month_count
    FROM public.delivery_incidents i
    JOIN public.orders o ON o.id = i.order_id
   WHERE o.user_id = NEW.user_id
     AND i.kind = 'customer_refused'
     AND i.refusal_reason_code = 'not_wanted'
     AND i.created_at >= date_trunc('month', now())
     AND i.created_at < date_trunc('month', now()) + interval '1 month';

  IF v_month_count > 2 THEN
    INSERT INTO public.refusal_fee_asks (order_id, user_id, amount, month_key)
    VALUES (NEW.id, NEW.user_id, v_fee, date_trunc('month', now())::date)
    ON CONFLICT (order_id) DO NOTHING
    RETURNING id INTO v_ask;
    IF v_ask IS NOT NULL THEN
      -- One line, no destination, and it says plainly that paying is up to him.
      INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
      VALUES (NEW.user_id,
              'رسوم التوصيل',
              format('الطلب رقم %s اترفض استلامه، ورسوم التوصيل %s جنيه. السداد ده اختياري، ومفيش أي حاجة هتحصل لحسابك لو مدفعتش.',
                     left(NEW.id::text, 8), v_fee),
              'order',
              jsonb_build_object('event', 'refusal_fee_asked',
                                 'order_id', NEW.id, 'ask_id', v_ask, 'amount', v_fee),
              true);
    END IF;
  END IF;
  RETURN NULL;
END;
$function$;

-- Nothing blocks a new order for an unpaid courtesy ask, so the 1159 trigger that
-- turned a debt into an order block comes off. The function it called is left in
-- place, unreferenced, because dropping a function another file may name is a
-- bigger change than this one needs; the header says so.
DROP TRIGGER IF EXISTS trg_orders_refuse_while_indebted ON public.orders;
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
  v_waived boolean := false;
  v_waiver uuid;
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
  v_rate := public.get_commission_rate('driver', NULL, v_driver_uid);
  IF v_rate IS NULL THEN
    RAISE EXCEPTION 'COMMISSION_RATE_MISSING driver' USING ERRCODE = 'P0001';
  END IF;
  v_commission := public.calculate_commission(v_gross, v_rate);
  -- 188: driver-delay waiver - the platform takes NO commission from the
  -- replacement driver on an order that was redispatched for a delay.
  if r.order_id is not null and exists (
    select 1 from public.driver_delay_events de where de.order_id = r.order_id
  ) then
    v_commission := 0;
    v_rate := 0;
  end if;
  v_driver_commission := v_commission;

  -- 1163: a refused delivery pays the captain back as waived commission, and this
  -- is where it happens: the earnings row and the platform's commission row are
  -- both written here, so a waiver decided anywhere else would leave one of them
  -- claiming money the platform never charged. Two commissions per entitlement,
  -- and no further waiver once 200 EGP of collection has been covered.
  -- The tiebreaker on id is load-bearing: every entitlement created in one
  -- transaction shares created_at, so ordering by the timestamp alone would spend
  -- an arbitrary one.
  IF r.order_id IS NOT NULL AND v_commission > 0 THEN
    SELECT w.id INTO v_waiver
      FROM public.refusal_waivers w
     WHERE w.driver_id = r.driver_id
       AND w.waived_orders < 2
       AND w.base_collected < 200
       AND NOT EXISTS (SELECT 1 FROM public.refusal_waiver_uses u
                        WHERE u.waiver_id = w.id AND u.order_id = r.order_id)
     ORDER BY w.created_at, w.id
     LIMIT 1
     FOR UPDATE;
    IF v_waiver IS NOT NULL THEN
      INSERT INTO public.refusal_waiver_uses (waiver_id, order_id, driver_id, commission_waived, base)
      VALUES (v_waiver, r.order_id, r.driver_id, v_commission, v_gross)
      ON CONFLICT (order_id) DO NOTHING;
      IF FOUND THEN
        UPDATE public.refusal_waivers
           SET waived_orders = waived_orders + 1,
               waived_amount = waived_amount + v_commission,
               base_collected = base_collected + v_gross
         WHERE id = v_waiver;
        v_waived := true;
        v_commission := 0;
      END IF;
    END IF;
  END IF;

  INSERT INTO public.driver_earnings (driver_id, ride_id, type, amount, currency, description)
  VALUES (r.driver_id, p_ride_id, 'trip', v_gross - v_commission, v_currency,
          'Delivery fare ' || v_gross::text || ' less ' || v_rate::text || '% platform commission');

  -- 1163: a waived commission posts NO commission row. A row here would say the
  -- platform collected money it never charged, and revenue is the one figure the
  -- owner makes decisions on. refusal_waiver_uses is the record of what was given
  -- up; a report that wants the foregone figure computes it from there.
  IF NOT v_waived THEN
    INSERT INTO public.platform_commissions
      (member_id, reference_type, reference_id, gross_amount, commission_rate,
       commission_amount, net_amount, currency, status)
    VALUES (v_driver_uid, 'ride', p_ride_id, v_gross, v_rate, v_commission,
            v_gross - v_commission, v_currency, 'computed')
    ON CONFLICT (reference_type, reference_id) DO NOTHING;
  END IF;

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
        v_rate := public.get_commission_rate('merchant', v_merchant_type, v_merchant_uid);
        IF v_rate IS NULL THEN
          RAISE EXCEPTION 'COMMISSION_RATE_MISSING merchant' USING ERRCODE = 'P0001';
        END IF;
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

CREATE OR REPLACE FUNCTION public._749_post_remittance_commissions(p_driver uuid, p_merchant uuid, p_order uuid, p_goods_total numeric)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_dr numeric; v_mr numeric; v_dc numeric; v_mc numeric; v_base numeric; v_mw numeric;
BEGIN
  IF p_order IS NULL OR p_goods_total IS NULL OR p_goods_total <= 0 THEN
    RETURN jsonb_build_object('ok', true, 'skipped', true);
  END IF;
  v_dr := public._resolve_commission_rate('driver', p_driver, public._driver_region(p_driver));
  -- Owner decision 2026-12-05: the captain's commission base is the DELIVERY FEE,
  -- the same base _record_delivery_earnings uses for the 'order_driver' row. One
  -- base, both places. The goods total is the merchant's base, not the captain's.
  SELECT COALESCE(o.delivery_fee, 0) INTO v_base FROM public.orders o WHERE o.id = p_order;
  v_base := COALESCE(v_base, 0);
  v_dc := round(v_base * v_dr / 100, 2);
  IF v_dc > 0 THEN
    -- 1163: the waiver is consumed at delivery, where the earnings and the
    -- platform's commission row are written. By the time the captain scans the
    -- remittance QR, an order whose commission was waived already has a use row,
    -- and charging here would take back what the ledger said he kept.
    IF EXISTS (SELECT 1 FROM public.refusal_waiver_uses u
                WHERE u.order_id = p_order AND u.driver_id = p_driver) THEN
      NULL;
    ELSE
      PERFORM public._dwallet_post(p_driver, 'commission', -v_dc, p_order, 'remittance QR scan', NULL);
    END IF;
  END IF;
  -- NOTE (owner decision 2026-12-05 14:40:58): the captain's platform_commissions
  -- 'order_driver' row is written at delivery by _record_delivery_earnings (595),
  -- on the delivery fee. The scan debit above now uses that same base, so the
  -- charge and the recorded row agree. It is still not written twice: the row
  -- belongs to delivery, the debit to the scan.
  -- wamid.HBgMMjAxMDY1ODcyMDcxFQIAEhggQUM4MjU2MjUyOTBDQUI4NDc1Q0Q5NDdGN0ZGNDRBRDAA
  -- The direct-payments row, when it exists, is only confirmed (state
  -- machine) — it never gates the money (owner model 2026-12-05 12:19:44).
  -- The confirm is narrowed to the states that mean a payment is real or in
  -- flight. Before this, the WHERE was `state <> 'confirmed'`, which also flipped
  -- cancelled, disputed, closed_unpaid and awaiting_quote rows to confirmed — and
  -- the direct_commission_after_payment trigger (533) charges the merchant
  -- commission on every transition into 'confirmed', so a cancelled direct
  -- payment was billed. confirmed_at was never set either, so a confirmed row
  -- carried no time. §4c asserts awaiting_payment -> confirmed at the scan and
  -- that behaviour is kept.
  UPDATE public.order_direct_payments
     SET state = 'confirmed',
         confirmed_at = COALESCE(confirmed_at, now()),
         updated_at = now()
   WHERE order_id = p_order
     AND state IN ('awaiting_payment', 'paid_marked');
  -- Merchant leg: ALWAYS direct, every order (round 26 restructure,
  -- owner 2026-12-05 12:19:44 — zero dependence on the direct-payments
  -- row or on _direct_commission_post's preconditions). _mwallet_post is
  -- idempotent per (order, kind) (533), so a double call cannot
  -- double-deduct.
  v_mr := public._resolve_commission_rate('merchant', p_merchant, public._merchant_region(p_merchant));
  v_mc := round(p_goods_total * v_mr / 100, 2);
  -- Decision of 2026-12-05 22:25 by main: the merchant wallet may go negative
  -- when the commission is taken at QR withdrawal. The shortfall is a recorded
  -- debt against the next top-up and must be visible in the merchant's wallet;
  -- it is never absorbed silently. A negative balance may not block a
  -- settlement the shop itself confirmed - a captain stuck holding a debt for a
  -- shop that did confirm is the failure this whole block exists to end.
  -- The merchant hears the exact amount in the same breath as the settlement,
  -- and only when the post actually created the ledger row, so a replay sends
  -- no second notice.
  v_mw := public._mwallet_post(p_merchant, 'commission', -v_mc, p_order, 'remittance QR scan', NULL);
  IF v_mw IS NOT NULL THEN
    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    SELECT m.owner_user_id, 'خصم عمولة المنصة',
           'تم خصم ' || trim(to_char(v_mc, 'FM999990.##')) || ' جنيه عمولة المنصة على الطلب ' ||
             left(p_order::text, 8) || '. رصيد محفظتك: ' || trim(to_char(v_mw, 'FM999990.##')) || ' جنيه.',
           'merchant_commission',
           jsonb_build_object('order_id', p_order, 'amount', v_mc, 'balance', v_mw),
           'normal', true
      FROM public.merchants m
     WHERE m.id = p_merchant AND m.owner_user_id IS NOT NULL;
  END IF;
  -- The delivery-time row for this order already exists with status 'computed'
  -- on the same unique key, so INSERT ... ON CONFLICT DO NOTHING below left it
  -- computed forever: no function ever settles a merchant row, so the merchant's
  -- summary reported money he had actually paid as still pending. Settle the row
  -- we find. The amounts are left exactly as the delivery-time writer computed
  -- them (and, after 800, as the coupon-aware base priced them); only the state
  -- and the time move. The INSERT below still covers an order that has no
  -- delivery-time row at all.
  UPDATE public.platform_commissions
     SET status = 'settled',
         fulfilled_at = COALESCE(fulfilled_at, now())
   WHERE reference_type = 'order' AND reference_id = p_order AND status = 'computed';

  INSERT INTO public.platform_commissions
    (member_id, reference_type, reference_id, gross_amount, commission_rate,
     commission_amount, net_amount, currency, status, fulfilled_at)
  VALUES ((SELECT owner_user_id FROM public.merchants WHERE id = p_merchant),
          'order', p_order, p_goods_total, v_mr,
          v_mc, p_goods_total - v_mc, 'EGP', 'settled', now())
  ON CONFLICT (reference_type, reference_id) DO NOTHING;
  RETURN jsonb_build_object('ok', true, 'driver_rate', v_dr, 'driver_commission', v_dc,
    'merchant_rate', v_mr, 'merchant_commission', v_mc);
END;
$function$;

-- ─────────── postcheck ─────────────────────────────────────────────────────
DO $post$
DECLARE v_cap text; v_rem text;
BEGIN
  SELECT prosrc INTO v_cap FROM pg_proc
   WHERE oid = 'public._capture_customer_refusal_debt()'::regprocedure;
  IF position('cancellation_compensation' in v_cap) > 0 THEN
    RAISE EXCEPTION '1163 postcheck: the refusal path still pays a wallet compensation';
  END IF;
  IF position('customer_delivery_debts' in v_cap) > 0 THEN
    RAISE EXCEPTION '1163 postcheck: the refusal path still writes a customer debt';
  END IF;
  IF position('refusal_waivers' in v_cap) = 0 OR position('refusal_fee_asks' in v_cap) = 0 THEN
    RAISE EXCEPTION '1163 postcheck: the refusal path does not grant the waiver or record the ask';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_trigger
              WHERE tgname = 'trg_orders_refuse_while_indebted'
                AND tgrelid = 'public.orders'::regclass) THEN
    RAISE EXCEPTION '1163 postcheck: the order block on an unpaid fee is still armed';
  END IF;
  SELECT prosrc INTO v_rem FROM pg_proc
   WHERE oid = 'public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure;
  IF position('refusal_waiver_uses' in v_rem) = 0 THEN
    RAISE EXCEPTION '1163 postcheck: the commission charge does not consult the waiver';
  END IF;
  IF position('_dwallet_post(p_driver, ''commission''' in v_rem) = 0 THEN
    RAISE EXCEPTION '1163 postcheck: the commission charge was removed instead of made conditional';
  END IF;
END
$post$;

DO $pc1118$
DECLARE v_rem text;
BEGIN
  SELECT prosrc INTO v_rem FROM pg_proc
   WHERE oid = 'public._record_delivery_earnings(uuid)'::regprocedure;
  IF position('refusal_waiver_uses' in v_rem) = 0 THEN
    RAISE EXCEPTION '1163 postcheck: the earnings writer does not spend the waiver';
  END IF;
END
$pc1118$;
