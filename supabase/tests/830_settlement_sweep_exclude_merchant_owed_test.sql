-- 830: a merchant-owed cash obligation never warns, complains about, suspends, or keeps suspended
-- the captain who owes the platform nothing. One scenario, four phases, because it is one bug:
-- if it passes for the suspension and not for the warning, the predicate is in the wrong place.
-- Run after 830. Fixtures rolled back.
BEGIN;

DO $$
DECLARE
  du uuid := gen_random_uuid(); dr uuid := gen_random_uuid();
  mo uuid := gen_random_uuid(); m1 uuid := gen_random_uuid();
  ob uuid; n integer; v_susp timestamptz; v_status text;
BEGIN
  -- own settings, whatever the database already holds (rolled back with the rest)
  UPDATE public.platform_settings
     SET settlement_suspension_amount = 1500,
         settlement_suspension_days = 5,
         settlement_escalation_hours = 24,
         settlement_driver_cash_ceiling = 1000,
         settlement_warn_percent = 80;

  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[du,mo]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    VALUES (du, du::text||'@example.invalid', 'driver', 'Merchant Owed Driver', '+2010004'||lpad((random()*99999)::int::text,5,'0')),
           (mo, mo::text||'@example.invalid', 'merchant', 'Merchant Owed Owner', '+2010004'||lpad((random()*99999)::int::text,5,'0'))
    ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open,latitude,longitude)
    VALUES (m1, mo, 'Merchant Owed Fixture', 15, 20, 'active', true,30.0444,31.2357);
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES (dr, du, 'Merchant Owed Driver', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20);

  -- PHASE A: 900 EGP owed to the MERCHANT, 25 hours overdue. That is above the 800 warn level
  -- and under the 1000 ceiling, so an unfiltered sweep would warn; and past 24h, so it would
  -- also complain against the captain.
  INSERT INTO public.driver_obligations(driver_id, merchant_id, kind, amount, currency, owed_to, status, due_at)
    VALUES (dr, m1, 'goods', 900, 'EGP', 'merchant', 'open', now() - interval '25 hours')
    RETURNING id INTO ob;

  PERFORM public._settlement_escalation_sweep();

  SELECT count(*) INTO n FROM public.notifications WHERE user_id = du AND type = 'settlement_warn';
  IF n <> 0 THEN RAISE EXCEPTION 'A: merchant-owed cash warned the captain (% notices)', n; END IF;
  SELECT count(*) INTO n FROM public.complaints
   WHERE respondent_id = du AND category IN ('settlement_overdue','settlement_suspension_review');
  IF n <> 0 THEN RAISE EXCEPTION 'A: merchant-owed cash raised a complaint against the captain (%)', n; END IF;
  IF (SELECT escalated_at FROM public.driver_obligations WHERE id = ob) IS NOT NULL THEN
    RAISE EXCEPTION 'A: merchant-owed obligation was escalated against the captain';
  END IF;
  SELECT settlement_suspended_until INTO v_susp FROM public.drivers WHERE id = dr;
  IF v_susp IS NOT NULL THEN RAISE EXCEPTION 'A: merchant-owed cash suspended the captain until %', v_susp; END IF;

  -- PHASE B: push the merchant-owed total to 2100, over the 1500 suspension line.
  INSERT INTO public.driver_obligations(driver_id, merchant_id, kind, amount, currency, owed_to, status, due_at)
    VALUES (dr, m1, 'goods', 1200, 'EGP', 'merchant', 'open', now() - interval '25 hours');

  PERFORM public._settlement_escalation_sweep();

  SELECT settlement_suspended_until INTO v_susp FROM public.drivers WHERE id = dr;
  IF v_susp IS NOT NULL THEN RAISE EXCEPTION 'B: merchant-owed total over the line suspended the captain until %', v_susp; END IF;
  SELECT account_status INTO v_status FROM public.users WHERE id = du;
  IF v_status = 'suspended' THEN RAISE EXCEPTION 'B: merchant-owed total over the line suspended the account'; END IF;
  SELECT count(*) INTO n FROM public.complaints
   WHERE respondent_id = du AND category = 'settlement_suspension_review';
  IF n <> 0 THEN RAISE EXCEPTION 'B: suspension review opened against the captain'; END IF;

  -- PHASE C: the control. 900 EGP owed to the PLATFORM, 25 hours overdue: the sweep must still
  -- warn and complain, so the predicate filters merchant debt only, not the captain's own.
  INSERT INTO public.driver_obligations(driver_id, kind, amount, currency, owed_to, status, due_at)
    VALUES (dr, 'commission', 900, 'EGP', 'platform', 'open', now() - interval '25 hours');

  PERFORM public._settlement_escalation_sweep();

  SELECT count(*) INTO n FROM public.notifications WHERE user_id = du AND type = 'settlement_warn';
  IF n = 0 THEN RAISE EXCEPTION 'C: platform debt no longer warns - the predicate muted the captain''s own debt'; END IF;
  SELECT count(*) INTO n FROM public.complaints WHERE respondent_id = du AND category = 'settlement_overdue';
  IF n = 0 THEN RAISE EXCEPTION 'C: platform debt no longer raises the 24h complaint'; END IF;
  SELECT settlement_suspended_until INTO v_susp FROM public.drivers WHERE id = dr;
  IF v_susp IS NOT NULL THEN RAISE EXCEPTION 'C: 900 of platform debt suspended the captain'; END IF;

  -- PHASE D: 1900 owed to the platform. Suspension must still fire.
  INSERT INTO public.driver_obligations(driver_id, kind, amount, currency, owed_to, status, due_at)
    VALUES (dr, 'commission', 1000, 'EGP', 'platform', 'open', now() - interval '25 hours');

  PERFORM public._settlement_escalation_sweep();

  SELECT settlement_suspended_until INTO v_susp FROM public.drivers WHERE id = dr;
  IF v_susp IS NULL THEN RAISE EXCEPTION 'D: 1900 of platform debt did not suspend the captain'; END IF;

  RAISE NOTICE '830 ok: merchant silence warns, complains, suspends and keeps-suspended nothing; platform debt still does all of it';
END $$;

ROLLBACK;
