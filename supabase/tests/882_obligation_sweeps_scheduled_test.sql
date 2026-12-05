-- 882: the obligation sweeps are on the timer but inert until the owner switches them on, and a
-- second run in the same hour writes nothing new. Rolls everything back.
BEGIN;
DO $$
DECLARE
  ucap uuid:=gen_random_uuid(); ubroke uuid:=gen_random_uuid();
  dcap uuid; dbroke uuid;
  o_soon uuid; o_late uuid; o_big uuid;
  n int; n_before int; cnt int; jobs int; sched text; cmd text;
  cairo_hour int; other_hour int; blocked boolean; flagval text;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (ucap,ucap::text||'@example.invalid'),(ubroke,ubroke::text||'@example.invalid');
  INSERT INTO public.users(id,email,role,role_key) VALUES
    (ucap,ucap::text||'@example.invalid','delivery',NULL),
    (ubroke,ubroke::text||'@example.invalid','delivery',NULL)
    ON CONFLICT(id) DO UPDATE SET role=excluded.role,role_key=excluded.role_key;
  INSERT INTO public.drivers(user_id,full_name) VALUES (ucap,'Cap 882') RETURNING id INTO dcap;
  INSERT INTO public.drivers(user_id,full_name) VALUES (ubroke,'Broke 882') RETURNING id INTO dbroke;
  -- due in 3 hours: the due-soon rung
  INSERT INTO public.driver_obligations(driver_id,kind,amount,owed_to,status,due_at)
   VALUES (dcap,'goods',120,'merchant','open',now()+interval '3 hours') RETURNING id INTO o_soon;
  -- 48 hours overdue, small: the overdue rung plus the ops complaint
  INSERT INTO public.driver_obligations(driver_id,kind,amount,owed_to,status,due_at)
   VALUES (dcap,'commission',90,'platform','open',now()-interval '48 hours') RETURNING id INTO o_late;
  -- 48 hours overdue, past any suspension amount: the suspension path
  INSERT INTO public.driver_obligations(driver_id,kind,amount,owed_to,status,due_at)
   VALUES (dbroke,'commission',999999999,'platform','open',now()-interval '48 hours') RETURNING id INTO o_big;

  INSERT INTO public.platform_settings(id) VALUES ('default') ON CONFLICT (id) DO NOTHING;

  -- 1. exactly one cron entry, hourly at :05, calling the gate
  SELECT count(*), min(schedule) INTO jobs, sched
    FROM cron.job WHERE jobname='settlement-obligation-sweeps';
  ASSERT jobs=1, '882: expected exactly one cron entry, found '||jobs;
  ASSERT sched='5 * * * *', '882: unexpected cron schedule '||COALESCE(sched,'<null>');
  SELECT command INTO cmd FROM cron.job WHERE jobname='settlement-obligation-sweeps';
  ASSERT cmd ILIKE '%_obligation_sweeps_daily%', '882: the cron command does not call the gate: '||COALESCE(cmd,'<null>');

  -- 2. switch absent: nothing runs
  UPDATE public.platform_settings
     SET feature_flags = COALESCE(feature_flags,'{}'::jsonb) - 'settlement_sweeps_enabled' - 'settlement_sweeps_cairo_hour'
   WHERE id='default';
  SELECT count(*) INTO n_before FROM public.notifications WHERE user_id IN (ucap,ubroke);
  cnt := public._obligation_sweeps_daily();
  ASSERT cnt=0, '882: the gate ran with the switch off and returned '||cnt;
  SELECT count(*) INTO n FROM public.notifications WHERE user_id IN (ucap,ubroke);
  ASSERT n=n_before, '882: the switch was off but '||(n-n_before)||' notification(s) were written';
  SELECT count(*) INTO n FROM public.driver_obligations
   WHERE id IN (o_soon,o_late,o_big)
     AND (reminded_due_soon_at IS NOT NULL OR reminded_overdue_at IS NOT NULL OR escalated_at IS NOT NULL);
  ASSERT n=0, '882: the switch was off but the sweeps stamped '||n||' obligation(s)';
  SELECT count(*) INTO n FROM public.drivers
   WHERE id IN (dcap,dbroke) AND settlement_suspended_until IS NOT NULL;
  ASSERT n=0, '882: the switch was off but '||n||' captain(s) were suspended';

  -- 3. switch on, wrong Cairo hour: still nothing
  cairo_hour := extract(hour FROM (now() AT TIME ZONE 'Africa/Cairo'))::int;
  other_hour := (cairo_hour + 1) % 24;
  UPDATE public.platform_settings
     SET feature_flags = COALESCE(feature_flags,'{}'::jsonb)
       || jsonb_build_object('settlement_sweeps_enabled', true, 'settlement_sweeps_cairo_hour', other_hour)
   WHERE id='default';
  cnt := public._obligation_sweeps_daily();
  ASSERT cnt=0, '882: the gate ran outside its Cairo hour and returned '||cnt;
  SELECT count(*) INTO n FROM public.notifications WHERE user_id IN (ucap,ubroke);
  ASSERT n=n_before, '882: the gate wrote '||(n-n_before)||' notification(s) outside its Cairo hour';

  -- 4. switch on, right Cairo hour: it runs, and a second call in the same hour writes nothing new
  UPDATE public.platform_settings
     SET feature_flags = jsonb_set(COALESCE(feature_flags,'{}'::jsonb),
                                   '{settlement_sweeps_cairo_hour}', to_jsonb(cairo_hour))
   WHERE id='default';
  cnt := public._obligation_sweeps_daily();
  ASSERT cnt>0, '882: the gate ran in its hour and did nothing';
  SELECT count(*) INTO n FROM public.notifications WHERE user_id=ucap AND type='settlement';
  ASSERT n=2, '882: the captain must get the due-soon and the overdue reminder, got '||n;
  SELECT count(*) INTO n FROM public.notifications WHERE user_id=ubroke AND type='settlement';
  ASSERT n=1, '882: the second captain must get his overdue reminder, got '||n;
  SELECT count(*) INTO n FROM public.driver_obligations WHERE id=o_late AND escalated_at IS NOT NULL;
  ASSERT n=1, '882: the escalation sweep did not stamp the overdue platform obligation';
  SELECT count(*) INTO n FROM public.driver_obligations WHERE id=o_soon AND escalated_at IS NOT NULL;
  ASSERT n=0, '882: the escalation sweep stamped an obligation that is not overdue';
  SELECT count(*) INTO n FROM public.drivers WHERE id=dbroke AND settlement_suspended_until > now();
  ASSERT n=1, '882: a captain past the suspension amount was not suspended';
  SELECT count(*) INTO n FROM public.users WHERE id=ubroke AND account_status='suspended';
  ASSERT n=1, '882: the suspended captain''s account was not set to suspended';
  SELECT count(*) INTO n FROM public.drivers WHERE id=dcap AND settlement_suspended_until IS NOT NULL;
  ASSERT n=0, '882: a captain under the suspension amount was suspended';

  SELECT count(*) INTO n_before FROM public.notifications WHERE user_id IN (ucap,ubroke);
  IF extract(hour FROM (now() AT TIME ZONE 'Africa/Cairo'))::int = cairo_hour THEN
    cnt := public._obligation_sweeps_daily();
    SELECT count(*) INTO n FROM public.notifications WHERE user_id IN (ucap,ubroke);
    ASSERT n=n_before, '882: a second run in the same hour wrote '||(n-n_before)||' more notification(s)';
    SELECT count(*) INTO n FROM public.complaints
     WHERE respondent_id=ubroke AND category='settlement_suspension_review';
    ASSERT n=1, '882: a second run in the same hour opened a second suspension review, count '||n;
  END IF;

  -- 5. only the owner can flip the switch
  PERFORM set_config('request.jwt.claim.sub',ucap::text,true);
  PERFORM set_config('role','authenticated',true);
  blocked:=false;
  BEGIN
    UPDATE public.platform_settings
       SET feature_flags = COALESCE(feature_flags,'{}'::jsonb) || '{"settlement_sweeps_enabled": false}'::jsonb
     WHERE id='default';
  EXCEPTION WHEN others THEN blocked:=true;
  END;
  PERFORM set_config('role','none',true);
  SELECT COALESCE(feature_flags->>'settlement_sweeps_enabled','') INTO flagval
    FROM public.platform_settings WHERE id='default';
  ASSERT blocked OR flagval='true',
    '882: a captain changed the sweep switch, it now reads '||COALESCE(flagval,'<null>');

  -- 6. neither a captain nor anon can run the gate
  PERFORM set_config('request.jwt.claim.sub',ucap::text,true);
  PERFORM set_config('role','authenticated',true);
  blocked:=false;
  BEGIN PERFORM public._obligation_sweeps_daily();
  EXCEPTION WHEN insufficient_privilege THEN blocked:=true; END;
  ASSERT blocked, '882: a captain ran the sweep gate';
  PERFORM set_config('role','anon',true);
  blocked:=false;
  BEGIN PERFORM public._obligation_sweeps_daily();
  EXCEPTION WHEN insufficient_privilege THEN blocked:=true; END;
  ASSERT blocked, '882: anon ran the sweep gate';
  PERFORM set_config('role','none',true);

  RAISE NOTICE '882 obligation sweeps scheduled: all assertions passed';
END $$;
ROLLBACK;
