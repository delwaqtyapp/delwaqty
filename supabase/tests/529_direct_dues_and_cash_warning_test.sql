-- Run after 528 and 529 (and 533). Fixtures roll back. Owner dispute resolution. Sweep: a
-- paid_marked row past its deadline becomes a dispute. SPEC-17: 79% silent, 80% one notice, no
-- repeat inside 24h, reset below the level and alert again.
BEGIN;
DO $$
DECLARE
  ow uuid := gen_random_uuid(); c uuid := gen_random_uuid(); mo uuid := gen_random_uuid(); mo2 uuid := gen_random_uuid();
  du uuid := gen_random_uuid(); du2 uuid := gen_random_uuid(); dr uuid := gen_random_uuid(); dr2 uuid := gen_random_uuid();
  mer uuid := gen_random_uuid(); o1 uuid := gen_random_uuid(); o2 uuid := gen_random_uuid(); o3 uuid := gen_random_uuid();
  v jsonb; n integer;
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[ow,c,mo,mo2,du,du2]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid', 'customer', 'Fixture '||left(x::text,4), '+2010001'||lpad((row_number() over ())::text,5,'0')
    FROM unnest(ARRAY[ow,c,mo,mo2,du,du2]) x ON CONFLICT(id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = ow;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open,latitude,longitude) VALUES (mer, mo, 'Dues Fixture', 15, 20, 'active', true,30.0444,31.2357);
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES (dr, du, 'Dues Driver One', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20),
           (dr2, du2, 'Dues Driver Two', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20);
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status, payment_status, payment_method, subtotal, delivery_fee, total_amount)
    VALUES (o1, c, mer, 'Dues Fixture', dr, 'delivering', 'pending', 'instapay', 50, 20, 70),
           (o2, c, mer, 'Dues Fixture', dr, 'delivering', 'pending', 'instapay', 50, 20, 70),
           (o3, c, mer, 'Dues Fixture', dr, 'confirmed', 'pending', 'instapay', 50, 20, 70);
  INSERT INTO public.order_direct_payments(order_id, merchant_id, method_kind, payee_snapshot, state, agreed_fee, agreed_total)
    VALUES (o1, mer, 'instapay', 'fixture-payee', 'confirmed', 20, 70), (o2, mer, 'instapay', 'fixture-payee', 'awaiting_payment', 20, 70),
           (o3, mer, 'instapay', 'fixture-payee', 'paid_marked', 20, 70);

  -- 533 retired the monthly dues model; the dues assertions moved to 533_merchant_commission_wallet_test.sql.
  -- cash_warn_at is not client-writable
  PERFORM set_config('request.jwt.claim.sub', du::text, true); PERFORM set_config('role','authenticated',true);
  BEGIN
    UPDATE public.drivers SET cash_warn_at = now() WHERE id = dr;
    RAISE EXCEPTION 'client wrote cash_warn_at';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT LIKE '%managed by the settlement sweep%' THEN RAISE; END IF; END;
  PERFORM set_config('role','none',true);

  -- owner resolve still works with the orders-first lock (o3 disputed -> confirmed needs a delivered order for a due; here just the state)
  UPDATE public.order_direct_payments SET state = 'disputed' WHERE order_id = o3;
  PERFORM set_config('request.jwt.claim.sub', ow::text, true); PERFORM set_config('role','authenticated',true);
  IF NOT (public.owner_resolve_direct_dispute(o3, 'closed_unpaid')->>'ok')::boolean THEN RAISE EXCEPTION 'owner resolve after lock change'; END IF;
  PERFORM set_config('role','none',true);
  UPDATE public.order_direct_payments SET state = 'paid_marked' WHERE order_id = o3;

  -- timeout sweep: o3 is paid_marked past its deadline
  UPDATE public.order_direct_payments SET confirm_deadline = now() - interval '1 minute' WHERE order_id = o3;
  PERFORM public._settlement_escalation_sweep();
  IF (SELECT state FROM public.order_direct_payments WHERE order_id = o3) <> 'disputed' THEN RAISE EXCEPTION 'timeout not disputed'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.notifications WHERE user_id = ow AND type = 'direct_payment_dispute') THEN RAISE EXCEPTION 'owner not told'; END IF;

  -- SPEC-17 early warning (ceiling 1000, warn 80 percent). Other drivers' state is irrelevant here.
  UPDATE public.platform_settings SET settlement_driver_cash_ceiling = 1000, settlement_warn_percent = 80;
  INSERT INTO public.driver_obligations(driver_id, order_id, merchant_id, kind, amount, owed_to, due_at)
    VALUES (dr2, NULL, mer, 'goods', 790, 'platform', now() + interval '10 hours');
  PERFORM public._settlement_escalation_sweep();
  SELECT count(*) INTO n FROM public.notifications WHERE user_id = du2 AND type = 'settlement_warn';
  IF n <> 0 THEN RAISE EXCEPTION 'warned at 79 percent'; END IF;
  UPDATE public.driver_obligations SET amount = 800 WHERE driver_id = dr2;
  PERFORM public._settlement_escalation_sweep();
  SELECT count(*) INTO n FROM public.notifications WHERE user_id = du2 AND type = 'settlement_warn';
  IF n <> 1 THEN RAISE EXCEPTION 'expected one warning at 80 percent, got %', n; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.notifications WHERE user_id = ow AND type = 'settlement_warn_admin') THEN RAISE EXCEPTION 'owner not warned'; END IF;
  PERFORM public._settlement_escalation_sweep();
  SELECT count(*) INTO n FROM public.notifications WHERE user_id = du2 AND type = 'settlement_warn';
  IF n <> 1 THEN RAISE EXCEPTION 'repeated inside 24h'; END IF;
  -- atomic claim: a stale snapshot (flag already set inside 24h) sends nothing, and the flag is only moved once
  UPDATE public.drivers SET cash_warn_at = now() - interval '1 hour' WHERE id = dr2;
  PERFORM public._settlement_escalation_sweep();
  SELECT count(*) INTO n FROM public.notifications WHERE user_id = du2 AND type = 'settlement_warn';
  IF n <> 1 THEN RAISE EXCEPTION 'warned again with a fresh claim'; END IF;
  UPDATE public.drivers SET cash_warn_at = now() - interval '25 hours' WHERE id = dr2;
  PERFORM public._settlement_escalation_sweep();
  SELECT count(*) INTO n FROM public.notifications WHERE user_id = du2 AND type = 'settlement_warn';
  IF n <> 2 THEN RAISE EXCEPTION 'stale flag should re-warn once, got %', n; END IF;
  PERFORM public._settlement_escalation_sweep();
  SELECT count(*) INTO n FROM public.notifications WHERE user_id = du2 AND type = 'settlement_warn';
  IF n <> 2 THEN RAISE EXCEPTION 'second sweep re-warned'; END IF;
  UPDATE public.driver_obligations SET amount = 100 WHERE driver_id = dr2;
  PERFORM public._settlement_escalation_sweep();
  IF (SELECT cash_warn_at FROM public.drivers WHERE id = dr2) IS NOT NULL THEN RAISE EXCEPTION 'flag not reset'; END IF;
  UPDATE public.driver_obligations SET amount = 900 WHERE driver_id = dr2;
  PERFORM public._settlement_escalation_sweep();
  SELECT count(*) INTO n FROM public.notifications WHERE user_id = du2 AND type = 'settlement_warn';
  IF n <> 3 THEN RAISE EXCEPTION 'no re-alert after reset, got %', n; END IF;
END $$;
ROLLBACK;
