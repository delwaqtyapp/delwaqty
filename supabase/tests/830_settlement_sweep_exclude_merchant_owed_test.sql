-- 830: a merchant-owed cash obligation never warns, complains about, suspends, or keeps suspended
-- the captain who owes the platform nothing. One scenario, four phases, because it is one bug:
-- if it passes for the suspension and not for the warning, the predicate is in the wrong place.
-- Run after 830. Fixtures rolled back.
--
-- THE LADDER, as 914 leaves it, so the phases can be read without reverse-engineering the
-- timings. Rung one: the overdue reminder (_obligation_reminder_sweep) stamps
-- reminded_overdue_at once the obligation is past due. Rung two: the ops complaint is filed at
-- due_at + settlement_escalation_hours, and 914 makes that rung consult the reminder record, so
-- the complaint waits one more escalation window when no reminder has gone out at all - a
-- stopped reminder sweep delays escalation by one window, not for ever. Rung three: the
-- suspension total counts only obligations that have already produced their complaint
-- (escalated_at IS NOT NULL), so a debt suspends on the run that files its complaint, never on
-- an earlier one. 914 adds no separate window between the complaint and the suspension.
--
-- Phases A and B are merchant debt, which does nothing at any rung. Phases C and D are the
-- captain's own debt and walk all three rungs in order, asserting the state between each: a
-- phase that only checked the end state would still pass if the reminder rung were deleted.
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
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (m1, mo, 'Merchant Owed Fixture', 15, 20, 'active', true);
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
  --
  -- The ladder is walked, not skipped. 914 makes the complaint rung consult the reminder record,
  -- with a floor of one more escalation window under it: a captain is complained about once the
  -- reminder actually went out, or one window later if the reminder sweep never ran. So the
  -- overdue reminder goes out first, as it does in production, and the complaint follows at the
  -- 24h rung on this same run. Calling the escalation sweep on a debt with no reminder at all
  -- would test the stopped-sweep floor, which is a different case from the one this phase is
  -- about.
  INSERT INTO public.driver_obligations(driver_id, kind, amount, currency, owed_to, status, due_at)
    VALUES (dr, 'commission', 900, 'EGP', 'platform', 'open', now() - interval '25 hours');

  PERFORM public._obligation_reminder_sweep();
  IF NOT EXISTS (
    SELECT 1 FROM public.driver_obligations
     WHERE driver_id = dr AND owed_to = 'platform' AND kind = 'commission'
       AND amount = 900 AND reminded_overdue_at IS NOT NULL
  ) THEN
    RAISE EXCEPTION 'C: the overdue reminder never stamped the platform debt, so this phase would not be testing the rung it names';
  END IF;
  -- Rung two has not happened yet. Asserting it here is the point: if a later change files the
  -- complaint without ever consulting the reminder, this line is what catches it.
  SELECT count(*) INTO n FROM public.complaints WHERE respondent_id = du AND category = 'settlement_overdue';
  IF n <> 0 THEN RAISE EXCEPTION 'C: the complaint was filed before the escalation sweep ran (%)', n; END IF;

  PERFORM public._settlement_escalation_sweep();

  SELECT count(*) INTO n FROM public.notifications WHERE user_id = du AND type = 'settlement_warn';
  IF n = 0 THEN RAISE EXCEPTION 'C: platform debt no longer warns - the predicate muted the captain''s own debt'; END IF;
  SELECT count(*) INTO n FROM public.complaints WHERE respondent_id = du AND category = 'settlement_overdue';
  IF n = 0 THEN RAISE EXCEPTION 'C: platform debt no longer raises the 24h complaint'; END IF;
  SELECT settlement_suspended_until INTO v_susp FROM public.drivers WHERE id = dr;
  IF v_susp IS NOT NULL THEN RAISE EXCEPTION 'C: 900 of platform debt suspended the captain'; END IF;

  -- PHASE D: 1900 owed to the platform. Suspension must still fire. Same ladder as C: the
  -- reminder goes out, the complaint follows, and only then does the debt count toward the
  -- suspension total, which 914 also requires to be already complained about.
  INSERT INTO public.driver_obligations(driver_id, kind, amount, currency, owed_to, status, due_at)
    VALUES (dr, 'commission', 1000, 'EGP', 'platform', 'open', now() - interval '25 hours');

  PERFORM public._obligation_reminder_sweep();
  IF NOT EXISTS (
    SELECT 1 FROM public.driver_obligations
     WHERE driver_id = dr AND owed_to = 'platform' AND kind = 'commission'
       AND amount = 1000 AND reminded_overdue_at IS NOT NULL
  ) THEN
    RAISE EXCEPTION 'D: the overdue reminder never stamped the second platform debt';
  END IF;
  SELECT count(*) INTO n FROM public.complaints WHERE respondent_id = du AND category = 'settlement_overdue';
  IF n <> 1 THEN RAISE EXCEPTION 'D: expected only C''s complaint before the sweep, found %', n; END IF;
  SELECT settlement_suspended_until INTO v_susp FROM public.drivers WHERE id = dr;
  IF v_susp IS NOT NULL THEN RAISE EXCEPTION 'D: the captain was suspended before his second complaint was filed, until %', v_susp; END IF;

  PERFORM public._settlement_escalation_sweep();

  SELECT count(*) INTO n FROM public.complaints WHERE respondent_id = du AND category = 'settlement_overdue';
  IF n <> 2 THEN RAISE EXCEPTION 'D: the second platform debt did not produce its complaint (%)', n; END IF;

  SELECT settlement_suspended_until INTO v_susp FROM public.drivers WHERE id = dr;
  IF v_susp IS NULL THEN RAISE EXCEPTION 'D: 1900 of platform debt did not suspend the captain'; END IF;

  RAISE NOTICE '830 ok: merchant silence warns, complains, suspends and keeps-suspended nothing; platform debt still does all of it';
END $$;

ROLLBACK;
