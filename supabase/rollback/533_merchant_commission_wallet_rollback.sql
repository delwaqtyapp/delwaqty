-- Rollback for 533. Keeps the new tables and rows (money history stays). Restores the pre-533 functions and the 529 dues triggers.
DROP TRIGGER IF EXISTS direct_commission_after_delivered ON public.orders;
DROP TRIGGER IF EXISTS direct_commission_after_payment ON public.order_direct_payments;
DROP TRIGGER IF EXISTS aa_wallet_lock_orders ON public.orders;
DROP TRIGGER IF EXISTS zz_wallet_lock_merchants ON public.merchants;
DROP TRIGGER IF EXISTS zz_wallet_lock_products ON public.products;
DROP TRIGGER IF EXISTS zz_wallet_lock_catalog_categories ON public.catalog_categories;
DROP TRIGGER IF EXISTS zz_wallet_lock_pay_methods ON public.merchant_payment_methods;
DROP TRIGGER IF EXISTS zz_wallet_lock_pay_settings ON public.merchant_payment_settings;
-- 529 dues functions and triggers
CREATE OR REPLACE FUNCTION public._direct_dues_ensure(p_order_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  o public.orders%ROWTYPE;
  v_due timestamptz := ((date_trunc('month', now() AT TIME ZONE 'Africa/Cairo') + interval '1 month') AT TIME ZONE 'Africa/Cairo');
BEGIN
  -- Serialize with delivery and with the owner/merchant confirmation: both paths take the orders row
  -- lock before reading the other side, so a delivery and a confirm that commit together cannot each
  -- miss the other and leave no due.
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR o.status <> 'delivered' OR o.driver_id IS NULL OR COALESCE(o.delivery_fee, 0) <= 0 THEN
    RETURN;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.order_direct_payments WHERE order_id = p_order_id AND state = 'confirmed') THEN
    RETURN;
  END IF;
  INSERT INTO public.merchant_fee_dues (order_id, merchant_id, driver_id, amount, due_at)
  VALUES (p_order_id, o.merchant_id, o.driver_id, o.delivery_fee, v_due)
  ON CONFLICT (order_id) DO NOTHING;
END;
$function$;
REVOKE ALL ON FUNCTION public._direct_dues_ensure(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._trg_direct_dues_order()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  PERFORM public._direct_dues_ensure(NEW.id);
  RETURN NEW;
END;
$function$;
CREATE OR REPLACE FUNCTION public._trg_direct_dues_payment()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  PERFORM public._direct_dues_ensure(NEW.order_id);
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._trg_direct_dues_order() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._trg_direct_dues_payment() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS direct_dues_after_delivered ON public.orders;
CREATE TRIGGER direct_dues_after_delivered AFTER UPDATE OF status ON public.orders
  FOR EACH ROW WHEN (NEW.status = 'delivered' AND OLD.status IS DISTINCT FROM 'delivered')
  EXECUTE FUNCTION public._trg_direct_dues_order();
DROP TRIGGER IF EXISTS direct_dues_after_confirmed ON public.order_direct_payments;
CREATE TRIGGER direct_dues_after_confirmed AFTER UPDATE OF state ON public.order_direct_payments
  FOR EACH ROW WHEN (NEW.state = 'confirmed' AND OLD.state IS DISTINCT FROM 'confirmed')
  EXECUTE FUNCTION public._trg_direct_dues_payment();

CREATE OR REPLACE FUNCTION public.merchant_mark_fee_due_paid(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  x public.merchant_fee_dues%ROWTYPE;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT * INTO x FROM public.merchant_fee_dues WHERE order_id = p_order_id FOR UPDATE;
  IF NOT FOUND OR NOT EXISTS (SELECT 1 FROM public.merchants m WHERE m.id = x.merchant_id AND m.owner_user_id = v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF x.status = 'merchant_marked_paid' THEN RETURN jsonb_build_object('ok', true, 'status', x.status, 'already', true); END IF;
  IF x.status <> 'open' THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  UPDATE public.merchant_fee_dues SET status = 'merchant_marked_paid', merchant_marked_at = now(), updated_at = now()
   WHERE order_id = p_order_id;
  PERFORM public._direct_log(p_order_id, x.merchant_id, 'due_marked_paid', jsonb_build_object('amount', x.amount));
  RETURN jsonb_build_object('ok', true, 'status', 'merchant_marked_paid');
END;
$function$;

CREATE OR REPLACE FUNCTION public.owner_resolve_fee_due(p_order_id uuid, p_outcome text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  x public.merchant_fee_dues%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF p_outcome IS NULL OR p_outcome NOT IN ('settled', 'waived') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_OUTCOME');
  END IF;
  SELECT * INTO x FROM public.merchant_fee_dues WHERE order_id = p_order_id FOR UPDATE;
  IF NOT FOUND OR x.status NOT IN ('open', 'merchant_marked_paid', 'disputed') THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  UPDATE public.merchant_fee_dues
     SET status = p_outcome, settled_at = CASE WHEN p_outcome = 'settled' THEN now() ELSE settled_at END, updated_at = now()
   WHERE order_id = p_order_id;
  PERFORM public._direct_log(p_order_id, x.merchant_id, 'due_owner_resolved', jsonb_build_object('outcome', p_outcome));
  RETURN jsonb_build_object('ok', true, 'status', p_outcome);
END;
$function$;

-- Read-only statements. Amounts and statuses only: no payee, no customer data.
CREATE OR REPLACE FUNCTION public.merchant_list_fee_dues(p_merchant_id uuid DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_m uuid; v_code text;
BEGIN
  SELECT m_id, m_code INTO v_m, v_code FROM public._direct_resolve_merchant(p_merchant_id);
  IF v_m IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', v_code); END IF;
  RETURN jsonb_build_object('ok', true, 'dues', COALESCE((SELECT jsonb_agg(jsonb_build_object(
    'order_ref', left(order_id::text, 8), 'order_id', order_id, 'amount', amount, 'currency', currency,
    'status', status, 'due_at', due_at) ORDER BY created_at DESC)
    FROM (SELECT * FROM public.merchant_fee_dues WHERE merchant_id = v_m ORDER BY created_at DESC LIMIT 200) t), '[]'::jsonb));
END;
$function$;

-- #774: owner_resolve_direct_dispute (528) now takes the orders row lock before the direct row, the
REVOKE ALL ON FUNCTION public.merchant_mark_fee_due_paid(uuid), public.owner_resolve_fee_due(uuid, text), public.merchant_list_fee_dues(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_mark_fee_due_paid(uuid), public.owner_resolve_fee_due(uuid, text), public.merchant_list_fee_dues(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public._direct_dues_ensure(uuid), public._trg_direct_dues_order(), public._trg_direct_dues_payment() FROM PUBLIC, anon, authenticated;
-- restore _direct_payment_sweep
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
  -- Reconcile: a delivered order whose transfer is confirmed always has its due.
  FOR r IN
    SELECT p.order_id FROM public.order_direct_payments p JOIN public.orders o ON o.id = p.order_id
     WHERE p.state = 'confirmed' AND o.status = 'delivered'
       AND NOT EXISTS (SELECT 1 FROM public.merchant_fee_dues x WHERE x.order_id = p.order_id)
  LOOP
    PERFORM public._direct_dues_ensure(r.order_id);
  END LOOP;
  -- Overdue dues (end of the month): tell the owner once.
  FOR r IN
    SELECT order_id, merchant_id FROM public.merchant_fee_dues
     WHERE status IN ('open', 'merchant_marked_paid', 'disputed') AND due_at < now() AND overdue_notified_at IS NULL FOR UPDATE SKIP LOCKED
  LOOP
    UPDATE public.merchant_fee_dues SET overdue_notified_at = now(), updated_at = now() WHERE order_id = r.order_id;
    INSERT INTO public.direct_payment_events (order_id, merchant_id, actor, action, meta)
    VALUES (r.order_id, r.merchant_id, NULL, 'due_overdue', '{}'::jsonb);
    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    SELECT u.id, 'مستحقات توصيل متأخرة من تاجر',
           'مستحقات الطلب ' || left(r.order_id::text, 8) || ' عدّى ميعاد التسوية الشهرية.',
           'fee_due_overdue', jsonb_build_object('order_id', r.order_id), 'normal', true
      FROM public.users u WHERE u.role = 'owner';
  END LOOP;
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
-- restore _direct_and_warning_sweep
CREATE OR REPLACE FUNCTION public._direct_and_warning_sweep()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  RETURN public._direct_payment_sweep() + public._cash_warning_sweep();
END;
$function$;
-- restore merchant_accepting_orders
CREATE OR REPLACE FUNCTION public.merchant_accepting_orders(p_merchant_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT COALESCE((SELECT m.status = 'active' AND m.is_open IS TRUE
                          AND (m.busy_until IS NULL OR m.busy_until <= now())
                     FROM public.merchants m WHERE m.id = p_merchant_id), false);
$function$;
-- restore _record_order_settlement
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
-- restore _record_delivery_earnings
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
-- restore complete_delivery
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
-- drop 533 functions
DROP FUNCTION IF EXISTS public._trg_direct_commission_order();
DROP FUNCTION IF EXISTS public._trg_direct_commission_payment();
DROP FUNCTION IF EXISTS public._trg_wallet_lock_orders();
DROP FUNCTION IF EXISTS public._trg_wallet_lock_merchant_write();
DROP FUNCTION IF EXISTS public._wallet_notify_sweep();
DROP FUNCTION IF EXISTS public._direct_commission_post(uuid);
DROP FUNCTION IF EXISTS public._direct_commission_reverse(uuid, text, uuid);
DROP FUNCTION IF EXISTS public._merchant_lock_state(uuid);
DROP FUNCTION IF EXISTS public._mwallet_limits(uuid);
DROP FUNCTION IF EXISTS public._mwallet_post(uuid, text, numeric, uuid, text, uuid);
DROP FUNCTION IF EXISTS public._is_direct_order(uuid);
DROP FUNCTION IF EXISTS public.merchant_wallet_status(uuid);
DROP FUNCTION IF EXISTS public.merchant_request_commission_topup(numeric, text, text, uuid);
DROP FUNCTION IF EXISTS public.confirm_handoff(uuid);
DROP FUNCTION IF EXISTS public.driver_file_handoff_complaint(uuid, text);
DROP FUNCTION IF EXISTS public.owner_get_wallet_settings();
DROP FUNCTION IF EXISTS public.owner_update_wallet_settings(jsonb);
DROP FUNCTION IF EXISTS public.owner_set_wallet_limits(uuid, integer, numeric);
DROP FUNCTION IF EXISTS public.owner_delete_wallet_limits(uuid);
DROP FUNCTION IF EXISTS public.admin_review_commission_topup(uuid, boolean, text);
DROP FUNCTION IF EXISTS public.owner_list_commission_topups(text, integer);
DROP FUNCTION IF EXISTS public.owner_adjust_commission_account(uuid, numeric, text);
DROP FUNCTION IF EXISTS public.owner_unlock_merchant(uuid, text);
DROP FUNCTION IF EXISTS public.owner_reverse_direct_commission(uuid, text);
DROP FUNCTION IF EXISTS public.admin_list_handoff_followups(integer);
DROP FUNCTION IF EXISTS public.owner_resolve_handoff(uuid, text);
DROP FUNCTION IF EXISTS public.owner_wallet_reconciliation();
