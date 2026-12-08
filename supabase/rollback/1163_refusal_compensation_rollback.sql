-- 1163 rollback: the refusal pays a wallet compensation again, and the fee is a
-- debt again.
--
-- It refuses to run while any waiver has been spent. A spent waiver is the record
-- that a captain was not charged his commission; dropping the tables would leave
-- no trace that the charge was ever forgiven, and the next settlement would invent
-- it. Unwind the data deliberately first if that is really the intent.
DO $g$
BEGIN
  IF to_regclass('public.refusal_waiver_uses') IS NOT NULL
     AND EXISTS (SELECT 1 FROM public.refusal_waiver_uses) THEN
    RAISE EXCEPTION '1163 rollback refused: a waiver has been spent; those rows are the only record that a captain was not charged';
  END IF;
  IF to_regclass('public.refusal_fee_asks') IS NOT NULL
     AND EXISTS (SELECT 1 FROM public.refusal_fee_asks WHERE collected_at IS NOT NULL) THEN
    RAISE EXCEPTION '1163 rollback refused: a courtesy ask was recorded as collected';
  END IF;
END
$g$;

DROP TRIGGER IF EXISTS trg_orders_refuse_while_indebted ON public.orders;

-- 1159's capture body, verbatim.
CREATE OR REPLACE FUNCTION public._capture_customer_refusal_debt()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_fee numeric;
  v_reason text;
  v_debt uuid;
  v_balance numeric;
  v_owner uuid;
  v_reason_ar text;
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
  -- Only a door refusal recorded through the incident flow counts. A customer's
  -- own cancellation sets the same cancelled_by and owes nothing.
  SELECT i.refusal_reason_code INTO v_reason
    FROM public.delivery_incidents i
   WHERE i.order_id = NEW.id AND i.kind = 'customer_refused'
   ORDER BY i.created_at
   LIMIT 1;
  IF v_reason IS NULL THEN
    -- No incident, or an incident with no reason. Either way the customer's
    -- word stands and nothing is owed.
    RETURN NULL;
  END IF;

  v_fee := greatest(coalesce(NEW.delivery_fee, 0), 0);

  IF v_reason IN ('short', 'wrong', 'damaged') THEN
    -- The merchant's fault: the customer owes nothing (his refund included the
    -- fee) and the merchant bears the wasted trip, as a named charge on the
    -- wallet ledger he already has. 533's _mwallet_post is the only writer of
    -- that balance, and (order_id, kind) makes this once per order.
    IF NEW.merchant_id IS NOT NULL AND v_fee > 0 THEN
      v_balance := public._mwallet_post(
        NEW.merchant_id, 'refusal_delivery_fee', -v_fee, NEW.id,
        'delivery fee for a refused delivery (' || v_reason || ')', NULL);
      IF v_balance IS NOT NULL THEN
        v_reason_ar := CASE v_reason WHEN 'short' THEN 'ناقص'
                                     WHEN 'wrong' THEN 'غلط'
                                     ELSE 'تالف' END;
        SELECT m.owner_user_id INTO v_owner
          FROM public.merchants m WHERE m.id = NEW.merchant_id;
        IF v_owner IS NOT NULL THEN
          -- Named, with the order, the reason and the amount: never a dip he has
          -- to guess at, and it says where the appeal lives.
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
    END IF;
    RETURN NULL;
  END IF;

  IF v_reason <> 'not_wanted' THEN
    RETURN NULL;
  END IF;
  -- When the order was paid, 849 keeps the fee and refunds the goods only: the
  -- fee was collected, so there is nothing owed. A debt exists only where
  -- nobody paid the fee at all.
  IF NEW.payment_status IN ('paid', 'refunded') THEN
    RETURN NULL;
  END IF;
  IF v_fee <= 0 THEN
    RETURN NULL;
  END IF;
  -- The customer may have paid the shop directly, in a transfer the shop
  -- CONFIRMED. Then the fee was collected and a debt would charge him twice for
  -- one delivery. 'paid_marked' is only the customer saying he paid: if the shop
  -- never confirms, the deadline sweep marks it disputed and this trigger never
  -- runs again, so skipping on the claim would let a customer refuse goods unpaid
  -- and order again. An unconfirmed claim therefore does not skip; the debt is
  -- created, and _void_debt_on_direct_confirm voids it if the shop confirms later.
  IF EXISTS (SELECT 1 FROM public.order_direct_payments d
              WHERE d.order_id = NEW.id
                AND d.state = 'confirmed') THEN
    RETURN NULL;
  END IF;

  INSERT INTO public.customer_delivery_debts (user_id, order_id, amount)
  VALUES (NEW.user_id, NEW.id, v_fee)
  ON CONFLICT (order_id) DO NOTHING
  RETURNING id INTO v_debt;

  IF v_debt IS NOT NULL THEN
    -- The sentence the customer reads at the moment it applies. No score, no
    -- warning ladder: he owes the fee, and here is what it stops.
    INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
    VALUES (NEW.user_id,
            'رسوم توصيل مستحقة',
            format('الطلب رقم %s اترفض استلامه، ورسوم التوصيل %s جنيه لسه متدفعتش. المبلغ ده بقى مستحق عليك، ولحد ما يتسدد أو حد من الدعم يشيله مش هتقدر تعمل طلب جديد.',
                   left(NEW.id::text, 8), v_fee),
            'account',
            jsonb_build_object('event', 'delivery_debt_created',
                               'order_id', NEW.id, 'debt_id', v_debt, 'amount', v_fee),
            true);
  END IF;
  RETURN NULL;
END;
$function$;

-- 749's commission charge, verbatim.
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
    PERFORM public._dwallet_post(p_driver, 'commission', -v_dc, p_order, 'remittance QR scan', NULL);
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


-- 1159's order block comes back with the debt.
CREATE TRIGGER trg_orders_refuse_while_indebted
  BEFORE INSERT ON public.orders
  FOR EACH ROW EXECUTE FUNCTION public._orders_refuse_while_indebted();

-- the earnings writer goes back to its pre-1163 body (595): the waiver is no
-- longer spent here, and nothing may reference the tables below once they go.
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

DROP TABLE IF EXISTS public.refusal_waiver_uses;
DROP TABLE IF EXISTS public.refusal_waivers;
DROP TABLE IF EXISTS public.refusal_fee_asks;
