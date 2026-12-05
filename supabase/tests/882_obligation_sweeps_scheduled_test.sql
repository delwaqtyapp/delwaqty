-- 882: the obligation sweeps are on the timer, reminders run every hour the job fires, the
-- escalation half runs once per Cairo day, and recovery from an expired suspension is not gated at
-- all. A second run in the same hour writes nothing new. Rolls everything back.
BEGIN;
DO $$
DECLARE
  ucap uuid:=gen_random_uuid(); ubroke uuid:=gen_random_uuid();
  urecov uuid:=gen_random_uuid(); usanctioned uuid:=gen_random_uuid();
  dcap uuid; dbroke uuid; drecov uuid; dsanctioned uuid;
  o_soon uuid; o_late uuid; o_big uuid;
  n int; n_before int; cnt int; jobs int; sched text; cmd text;
  cairo_hour int; other_hour int; blocked boolean; flagval text;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (ucap,ucap::text||'@example.invalid'),(ubroke,ubroke::text||'@example.invalid'),
    (urecov,urecov::text||'@example.invalid'),(usanctioned,usanctioned::text||'@example.invalid');
  INSERT INTO public.users(id,email,role,role_key) VALUES
    (ucap,ucap::text||'@example.invalid','delivery',NULL),
    (ubroke,ubroke::text||'@example.invalid','delivery',NULL),
    (urecov,urecov::text||'@example.invalid','delivery',NULL),
    (usanctioned,usanctioned::text||'@example.invalid','delivery',NULL)
    ON CONFLICT(id) DO UPDATE SET role=excluded.role,role_key=excluded.role_key;
  INSERT INTO public.drivers(user_id,full_name) VALUES (ucap,'Cap 882') RETURNING id INTO dcap;
  INSERT INTO public.drivers(user_id,full_name) VALUES (ubroke,'Broke 882') RETURNING id INTO dbroke;
  INSERT INTO public.drivers(user_id,full_name) VALUES (urecov,'Recovered 882') RETURNING id INTO drecov;
  INSERT INTO public.drivers(user_id,full_name) VALUES (usanctioned,'Sanctioned 882') RETURNING id INTO dsanctioned;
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

  -- 3. recovery is not gated (review finding 3): a captain whose suspension has expired comes back
  --    with the switch OFF, and hears about it exactly once.
  UPDATE public.users SET account_status='suspended' WHERE id=urecov;
  UPDATE public.drivers SET settlement_suspended_until = now()-interval '1 day' WHERE id=drecov;
  cnt := public._obligation_sweeps_daily();
  ASSERT cnt=1, '882: with the switch off, the expiry re-check should recover one captain, returned '||cnt;
  SELECT count(*) INTO n FROM public.drivers WHERE id=drecov AND settlement_suspended_until IS NULL;
  ASSERT n=1, '882: the expired suspension was left standing with the switch off';
  SELECT count(*) INTO n FROM public.users WHERE id=urecov AND account_status='active';
  ASSERT n=1, '882: the recovered captain''s account was not set back to active';
  SELECT count(*) INTO n FROM public.notifications WHERE user_id=urecov AND type='settlement_reactivation';
  ASSERT n=1, '882: the recovered captain must be told once, got '||n||' notice(s)';
  -- nothing else moved while the switch was off
  SELECT count(*) INTO n FROM public.driver_obligations
   WHERE id IN (o_soon,o_late,o_big) AND (reminded_due_soon_at IS NOT NULL OR escalated_at IS NOT NULL);
  ASSERT n=0, '882: recovery ran but the gated sweeps stamped '||n||' obligation(s) with the switch off';
  -- a second run finds nothing left to recover
  cnt := public._obligation_sweeps_daily();
  ASSERT cnt=0, '882: a second run recovered again, returned '||cnt;

  -- 4. an active sanction outranks the settlement hold (review finding 4): the hold is cleared, the
  --    account stays suspended, and nobody is told he is back.
  UPDATE public.users SET account_status='suspended' WHERE id=usanctioned;
  UPDATE public.drivers SET settlement_suspended_until = now()-interval '1 day' WHERE id=dsanctioned;
  INSERT INTO public.sanctions(target_user_id,target_role,sanction_type,reason,issued_by,is_active,action_status)
   VALUES (usanctioned,'delivery','suspension','882 test',ucap,true,'active');
  cnt := public._obligation_sweeps_daily();
  SELECT count(*) INTO n FROM public.drivers WHERE id=dsanctioned AND settlement_suspended_until IS NULL;
  ASSERT n=1, '882: the expired settlement hold was left standing';
  SELECT count(*) INTO n FROM public.users WHERE id=usanctioned AND account_status='suspended';
  ASSERT n=1, '882: the settlement sweep lifted an account an active sanction still holds';
  SELECT count(*) INTO n FROM public.notifications
   WHERE user_id=usanctioned AND type='settlement_reactivation';
  ASSERT n=0, '882: an account that is still suspended was told it had been restored, '||n||' reactivation notice(s)';
  -- Scoped to the reactivation type on purpose: the real schema writes other notices for a member
  -- that this fixture does not, so counting every notice for the user fails on a notice that has
  -- nothing to do with the settlement path. The types actually present are logged so a failure here
  -- says which one it was.
  RAISE NOTICE '882 diag: notices for the sanctioned captain: %',
    COALESCE((SELECT string_agg(type||'/'||COALESCE(title,''), ', ') FROM public.notifications
               WHERE user_id=usanctioned), 'none');

  -- 5. switch on, outside the Cairo hour: the reminders still run, the escalation does not
  cairo_hour := extract(hour FROM (now() AT TIME ZONE 'Africa/Cairo'))::int;
  other_hour := (cairo_hour + 1) % 24;
  UPDATE public.platform_settings
     SET feature_flags = COALESCE(feature_flags,'{}'::jsonb)
       || jsonb_build_object('settlement_sweeps_enabled', true, 'settlement_sweeps_cairo_hour', other_hour)
   WHERE id='default';
  SELECT count(*) INTO n_before FROM public.notifications WHERE user_id IN (ucap,ubroke);
  cnt := public._obligation_sweeps_daily();
  ASSERT cnt>0, '882: the switch is on but the hourly run did nothing';
  SELECT count(*) INTO n FROM public.notifications WHERE user_id=ucap AND type='settlement';
  ASSERT n=2, '882: the captain must get the due-soon and the overdue reminder, got '||n;
  SELECT count(*) INTO n FROM public.notifications WHERE user_id=ubroke AND type='settlement';
  ASSERT n=1, '882: the second captain must get his overdue reminder, got '||n;
  SELECT count(*) INTO n FROM public.driver_obligations WHERE id=o_late AND escalated_at IS NOT NULL;
  ASSERT n=0, '882: the escalation sweep ran outside its Cairo hour';
  SELECT count(*) INTO n FROM public.drivers WHERE id=dbroke AND settlement_suspended_until IS NOT NULL;
  ASSERT n=0, '882: a captain was suspended outside the escalation hour';

  -- 6. a bad hour flag does not take the run down (review finding 1)
  UPDATE public.platform_settings
     SET feature_flags = jsonb_set(COALESCE(feature_flags,'{}'::jsonb),
                                   '{settlement_sweeps_cairo_hour}', to_jsonb('nine'::text))
   WHERE id='default';
  BEGIN
    cnt := public._obligation_sweeps_daily();
  EXCEPTION WHEN others THEN
    RAISE EXCEPTION '882: a non-numeric Cairo hour flag took the whole run down: %', SQLERRM;
  END;
  IF cairo_hour <> 9 THEN
    SELECT count(*) INTO n FROM public.driver_obligations WHERE id=o_late AND escalated_at IS NOT NULL;
    ASSERT n=0, '882: a non-numeric hour flag ran the escalation sweep (it must read as 9)';
  END IF;
  UPDATE public.platform_settings
     SET feature_flags = jsonb_set(COALESCE(feature_flags,'{}'::jsonb),
                                   '{settlement_sweeps_cairo_hour}', to_jsonb('99'::text))
   WHERE id='default';
  BEGIN
    cnt := public._obligation_sweeps_daily();
  EXCEPTION WHEN others THEN
    RAISE EXCEPTION '882: an out-of-range Cairo hour flag took the whole run down: %', SQLERRM;
  END;
  IF cairo_hour <> 9 THEN
    SELECT count(*) INTO n FROM public.driver_obligations WHERE id=o_late AND escalated_at IS NOT NULL;
    ASSERT n=0, '882: an out-of-range hour flag ran the escalation sweep (it must read as 9)';
  END IF;

  -- 7. switch on, right Cairo hour: the escalation half runs, and a second call in the same hour
  --    writes nothing new
  UPDATE public.platform_settings
     SET feature_flags = jsonb_set(COALESCE(feature_flags,'{}'::jsonb),
                                   '{settlement_sweeps_cairo_hour}', to_jsonb(cairo_hour))
   WHERE id='default';
  SELECT count(*) INTO n_before FROM public.notifications WHERE user_id IN (ucap,ubroke);
  cnt := public._obligation_sweeps_daily();
  ASSERT cnt>0, '882: the gate ran in its hour and did nothing';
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

  -- 8. only the owner can flip the switch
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

  -- 9. neither a captain nor anon can run the gate or the recovery re-check
  PERFORM set_config('request.jwt.claim.sub',ucap::text,true);
  PERFORM set_config('role','authenticated',true);
  blocked:=false;
  BEGIN PERFORM public._obligation_sweeps_daily();
  EXCEPTION WHEN insufficient_privilege THEN blocked:=true; END;
  ASSERT blocked, '882: a captain ran the sweep gate';
  blocked:=false;
  BEGIN PERFORM public._settlement_expiry_recheck();
  EXCEPTION WHEN insufficient_privilege THEN blocked:=true; END;
  ASSERT blocked, '882: a captain ran the expiry re-check';
  PERFORM set_config('role','anon',true);
  blocked:=false;
  BEGIN PERFORM public._obligation_sweeps_daily();
  EXCEPTION WHEN insufficient_privilege THEN blocked:=true; END;
  ASSERT blocked, '882: anon ran the sweep gate';
  blocked:=false;
  BEGIN PERFORM public._settlement_expiry_recheck();
  EXCEPTION WHEN insufficient_privilege THEN blocked:=true; END;
  ASSERT blocked, '882: anon ran the expiry re-check';
  PERFORM set_config('role','none',true);

  RAISE NOTICE '882 obligation sweeps scheduled: all assertions passed';
END $$;
ROLLBACK;
