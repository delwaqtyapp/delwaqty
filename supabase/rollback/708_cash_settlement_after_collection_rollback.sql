-- Rollback for 708: commission and settlement go back to recording at delivery.
--
-- WARNING: after this rollback, a cash order's debt (driver_obligations,
-- platform_commissions, driver_earnings) is written again the moment the
-- order turns 'delivered' / the ride completes, before the captain has
-- collected the cash. That is exactly the V1-005 behaviour 708 fixed.
--
-- WHAT IT DOES, and why it is a full-body restore rather than the string
-- surgery this file used to carry. 708 inserted a gate into two functions and
-- added two replay triggers; the old version stripped the gate text back out
-- with replace(). That shape cannot be right here, because the body 708
-- replaced is not the body 595 wrote: 609_platform_review_residuals.sql
-- patches both functions through pg_get_functiondef, adding a v_rows
-- declaration, an ON CONFLICT clause and a race-loser early return, and 609
-- does not appear in a CREATE OR REPLACE FUNCTION grep. A rollback that
-- restored 595 verbatim would silently revert 609's race fix on both
-- functions and nothing in the file would notice.
--
-- The proof is a replay, and it is stated as one: 595's body plus 609's own
-- anchors, applied in order, reaches byte-identity with the body a database
-- built from empty through 707 has, and the hashes below are that database's.
-- That 609 is the only patcher is what the replay's result implies; it is not
-- a claim from a search. The grep that finds no CREATE OR REPLACE for either
-- function between 595 and 707 is exactly what made 609 easy to miss.
--
-- So this file carries the two full definitions as a database built from
-- empty through 707 has them, and it refuses when the installed body is
-- neither the 708 post-image nor that pre-image. Both pins are asserted: the
-- body it replaces and the body it installs. A pin on the post-image alone
-- would pass while restoring the wrong pre-image; a pin on the pre-image
-- alone would pass after a later migration had patched the function.
--
-- The hashes, measured on a database built from empty at origin/master
-- b28f2c25a through 706, and again after 708 was applied to it:
--   _record_order_settlement(uuid), pre-image   md5 300d198841a4edbf9b51c13d5dd1b9cd  sha256 aa7fa25cd9b1a320603e8f1cee9faa27bdbc7c22c24270eb50b67a1a025313b7  (12,047 chars)
--   _record_order_settlement(uuid), post-image  md5 b629a3c8e5a036f143dbeaba9b14caac  sha256 c1b6858396d8c6b9c96cfbd48e79258fbd28f3eb267ef09d560f7bfb326be0fe  (12,394 chars)
--   _record_delivery_earnings(uuid), pre-image  md5 55fa0914b332c55570db81a5caddbe70  sha256 e9ef56832500f4b51fb5bb7133bded811d1f2da4b0ec413552aa61900cd455d8  (12,812 chars)
--   _record_delivery_earnings(uuid), post-image md5 4d7acb4321db94b62094c3498d29d5d3  sha256 c44830f6212abbc9d2ed2ac22871a93930308690418684bf7c91a0ddfd799a6a  (13,679 chars)
--
-- Run as the migration owner (postgres). No top-level BEGIN/COMMIT.


DO $rollback$
DECLARE
  v_live text;
  v_n    integer;
BEGIN
  -- ---------------------------------------------------------------- order
  v_live := (SELECT prosrc FROM pg_proc
              WHERE oid = 'public._record_order_settlement(uuid)'::regprocedure);
  IF v_live IS NULL THEN
    RAISE EXCEPTION '708 rollback aborted: public._record_order_settlement(uuid) does not exist';
  END IF;
  IF md5(v_live) = '300d198841a4edbf9b51c13d5dd1b9cd' THEN
    RAISE NOTICE '708 rollback: _record_order_settlement already holds the pre-image body';
  ELSIF md5(v_live) <> 'b629a3c8e5a036f143dbeaba9b14caac' THEN
    RAISE EXCEPTION '708 rollback refused: _record_order_settlement holds neither the 708 post-image (md5 b629a3c8e5a036f143dbeaba9b14caac) nor its pre-image (md5 300d198841a4edbf9b51c13d5dd1b9cd), it holds md5 % and % chars. Nothing has been changed by this attempt.',
      md5(v_live), length(v_live);
  ELSE
    EXECUTE $def$CREATE OR REPLACE FUNCTION public._record_order_settlement(p_order_id uuid)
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
  v_rows integer;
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
  v_rate := public.get_commission_rate('driver', NULL, v_driver_uid);
  IF v_rate IS NULL THEN
    RAISE EXCEPTION 'COMMISSION_RATE_MISSING driver' USING ERRCODE = 'P0001';
  END IF;
  v_commission := public.calculate_commission(v_gross, v_rate);
  -- 188: driver-delay waiver - the platform takes NO commission from the
  -- replacement driver on an order that was redispatched for a delay.
  if p_order_id is not null and exists (
    select 1 from public.driver_delay_events de where de.order_id = p_order_id
  ) then
    v_commission := 0;
    v_rate := 0;
  end if;
  v_driver_commission := v_commission;

  INSERT INTO public.driver_earnings (driver_id, order_id, type, amount, currency, description)
  VALUES (o.driver_id, p_order_id, 'trip', v_gross - v_commission, v_currency,
          'Order delivery fee ' || v_gross::text || ' less ' || v_rate::text || '% platform commission')
  ON CONFLICT (order_id) WHERE order_id IS NOT NULL DO NOTHING;
  -- 609 (review item 4, race loser): the ON CONFLICT above makes the
  -- loser a no-op for the ledger, but without an early return it would
  -- still run the notification/subsidy/audit code below, including a
  -- settlement-notification INSERT ... WHERE NOT EXISTS with no unique
  -- constraint, i.e. a duplicate push to the driver. A loser returns.
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  IF v_rows = 0 THEN
    RETURN;
  END IF;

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
      v_rate := public.get_commission_rate('merchant', v_merchant_type, v_merchant_uid);
      IF v_rate IS NULL THEN
        RAISE EXCEPTION 'COMMISSION_RATE_MISSING merchant' USING ERRCODE = 'P0001';
      END IF;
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
$function$$def$;
  END IF;

  v_live := (SELECT prosrc FROM pg_proc
              WHERE oid = 'public._record_order_settlement(uuid)'::regprocedure);
  IF md5(v_live) <> '300d198841a4edbf9b51c13d5dd1b9cd' THEN
    RAISE EXCEPTION '708 rollback postcheck failed: _record_order_settlement is md5 % after the restore, expected 300d198841a4edbf9b51c13d5dd1b9cd',
      md5(v_live);
  END IF;
  IF position('708: cash settles only after the captain collects the cash' in v_live) > 0 THEN
    RAISE EXCEPTION '708 rollback postcheck failed: the 708 gate is still in _record_order_settlement';
  END IF;
  IF (SELECT prosecdef FROM pg_proc WHERE oid = 'public._record_order_settlement(uuid)'::regprocedure) IS NOT TRUE THEN
    RAISE EXCEPTION '708 rollback postcheck failed: _record_order_settlement is no longer SECURITY DEFINER';
  END IF;
  IF (SELECT array_to_string(proconfig, ',') FROM pg_proc
       WHERE oid = 'public._record_order_settlement(uuid)'::regprocedure) IS DISTINCT FROM 'search_path=public, pg_temp' THEN
    RAISE EXCEPTION '708 rollback postcheck failed: _record_order_settlement search_path is %, expected search_path=public, pg_temp',
      (SELECT array_to_string(proconfig, ',') FROM pg_proc
        WHERE oid = 'public._record_order_settlement(uuid)'::regprocedure);
  END IF;

  -- ------------------------------------------------------------- earnings
  v_live := (SELECT prosrc FROM pg_proc
              WHERE oid = 'public._record_delivery_earnings(uuid)'::regprocedure);
  IF v_live IS NULL THEN
    RAISE EXCEPTION '708 rollback aborted: public._record_delivery_earnings(uuid) does not exist';
  END IF;
  IF md5(v_live) = '55fa0914b332c55570db81a5caddbe70' THEN
    RAISE NOTICE '708 rollback: _record_delivery_earnings already holds the pre-image body';
  ELSIF md5(v_live) <> '4d7acb4321db94b62094c3498d29d5d3' THEN
    RAISE EXCEPTION '708 rollback refused: _record_delivery_earnings holds neither the 708 post-image (md5 4d7acb4321db94b62094c3498d29d5d3) nor its pre-image (md5 55fa0914b332c55570db81a5caddbe70), it holds md5 % and % chars. Nothing has been changed by this attempt.',
      md5(v_live), length(v_live);
  ELSE
    EXECUTE $def$CREATE OR REPLACE FUNCTION public._record_delivery_earnings(p_ride_id uuid)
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
  v_rows integer;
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
          'Delivery fare ' || v_gross::text || ' less ' || v_rate::text || '% platform commission')
  ON CONFLICT (ride_id) WHERE ride_id IS NOT NULL DO NOTHING;
  -- 609 (review item 4, race loser): the ON CONFLICT above makes the
  -- loser a no-op for the ledger, but without an early return it would
  -- still run the notification/subsidy/audit code below, including a
  -- settlement-notification INSERT ... WHERE NOT EXISTS with no unique
  -- constraint, i.e. a duplicate push to the driver. A loser returns.
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  IF v_rows = 0 THEN
    RETURN;
  END IF;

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
$function$$def$;
  END IF;

  v_live := (SELECT prosrc FROM pg_proc
              WHERE oid = 'public._record_delivery_earnings(uuid)'::regprocedure);
  IF md5(v_live) <> '55fa0914b332c55570db81a5caddbe70' THEN
    RAISE EXCEPTION '708 rollback postcheck failed: _record_delivery_earnings is md5 % after the restore, expected 55fa0914b332c55570db81a5caddbe70',
      md5(v_live);
  END IF;
  IF position('708: cash settles only after the captain collects the cash' in v_live) > 0 THEN
    RAISE EXCEPTION '708 rollback postcheck failed: the 708 gate is still in _record_delivery_earnings';
  END IF;
  IF position('708: a linked cash commerce order must also have' in v_live) > 0 THEN
    RAISE EXCEPTION '708 rollback postcheck failed: the ride linked-order guard is still in _record_delivery_earnings';
  END IF;
  IF (SELECT prosecdef FROM pg_proc WHERE oid = 'public._record_delivery_earnings(uuid)'::regprocedure) IS NOT TRUE THEN
    RAISE EXCEPTION '708 rollback postcheck failed: _record_delivery_earnings is no longer SECURITY DEFINER';
  END IF;

  -- Both bodies are the pre-image now, so the replay triggers have nothing to call.
  -- They go last on purpose: a refusal above leaves the database exactly as it found
  -- it, triggers included, which is what makes the refusal safe to run on production.
  DROP TRIGGER IF EXISTS orders_settlement_after_cash_collected ON public.orders;
  DROP FUNCTION IF EXISTS public._trg_order_settlement_cash_collected();
  DROP TRIGGER IF EXISTS rides_settlement_after_cash_collected ON public.rides;
  DROP FUNCTION IF EXISTS public._trg_ride_settlement_cash_collected();

  -- the two replay triggers are gone, and nothing else was dropped
  SELECT count(*) INTO v_n FROM pg_trigger t
    JOIN pg_class c ON c.oid = t.tgrelid
   WHERE NOT t.tgisinternal
     AND c.relname IN ('orders', 'rides')
     AND t.tgname IN ('orders_settlement_after_cash_collected', 'rides_settlement_after_cash_collected');
  IF v_n <> 0 THEN
    RAISE EXCEPTION '708 rollback postcheck failed: % replay trigger(s) still present', v_n;
  END IF;
END
$rollback$;
