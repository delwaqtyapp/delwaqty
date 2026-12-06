-- 882: the obligation sweeps are on the timer, reminders run every hour the job fires, the
-- escalation half runs once per Cairo day, and recovery from an expired suspension is not gated at
-- all. A second run in the same hour writes nothing new. Rolls everything back.
BEGIN;
DO $$
DECLARE
  ucap uuid:=gen_random_uuid(); ubroke uuid:=gen_random_uuid();
  urecov uuid:=gen_random_uuid(); usanctioned uuid:=gen_random_uuid();
  uover uuid:=gen_random_uuid(); uwarn uuid:=gen_random_uuid();
  ulive uuid:=gen_random_uuid(); uiso uuid:=gen_random_uuid(); urem uuid:=gen_random_uuid();
  umix uuid:=gen_random_uuid(); upure uuid:=gen_random_uuid();
  dcap uuid; dbroke uuid; drecov uuid; dsanctioned uuid; dover uuid; dwarn uuid;
  dlive uuid; diso uuid; drem uuid; dmix uuid; dpure uuid; r_live uuid; o_rem uuid;
  o_soon uuid; o_late uuid; o_big uuid;
  n int; n_before int; cnt int; jobs int; sched text; cmd text; body text; r record;
  cairo_hour int; other_hour int; blocked boolean; flagval text; v_amt numeric;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (ucap,ucap::text||'@example.invalid'),(ubroke,ubroke::text||'@example.invalid'),
    (urecov,urecov::text||'@example.invalid'),(usanctioned,usanctioned::text||'@example.invalid'),
    (uwarn,uwarn::text||'@example.invalid');
  INSERT INTO auth.users(id,email) VALUES
    (ulive,ulive::text||'@example.invalid'),(uiso,uiso::text||'@example.invalid'),
    (urem,urem::text||'@example.invalid');
  INSERT INTO public.users(id,email,role,role_key) VALUES
    (ucap,ucap::text||'@example.invalid','delivery',NULL),
    (ubroke,ubroke::text||'@example.invalid','delivery',NULL),
    (urecov,urecov::text||'@example.invalid','delivery',NULL),
    (usanctioned,usanctioned::text||'@example.invalid','delivery',NULL),
    (uover,uover::text||'@example.invalid','delivery',NULL),
    (uwarn,uwarn::text||'@example.invalid','delivery',NULL)
    ON CONFLICT(id) DO UPDATE SET role=excluded.role,role_key=excluded.role_key;
  INSERT INTO public.users(id,email,role,role_key) VALUES
    (ulive,ulive::text||'@example.invalid','delivery',NULL),
    (uiso,uiso::text||'@example.invalid','delivery',NULL),
    (urem,urem::text||'@example.invalid','delivery',NULL)
    ON CONFLICT(id) DO UPDATE SET role=excluded.role,role_key=excluded.role_key;
  INSERT INTO public.drivers(user_id,full_name) VALUES (ucap,'Cap 882') RETURNING id INTO dcap;
  INSERT INTO public.drivers(user_id,full_name) VALUES (ubroke,'Broke 882') RETURNING id INTO dbroke;
  INSERT INTO public.drivers(user_id,full_name) VALUES (urecov,'Recovered 882') RETURNING id INTO drecov;
  INSERT INTO public.drivers(user_id,full_name) VALUES (usanctioned,'Sanctioned 882') RETURNING id INTO dsanctioned;
  INSERT INTO public.drivers(user_id,full_name) VALUES (uover,'Over 882') RETURNING id INTO dover;
  INSERT INTO public.drivers(user_id,full_name) VALUES (uwarn,'Warned 882') RETURNING id INTO dwarn;
  INSERT INTO public.drivers(user_id,full_name) VALUES (ulive,'Live 882') RETURNING id INTO dlive;
  INSERT INTO public.drivers(user_id,full_name) VALUES (uiso,'Iso 882') RETURNING id INTO diso;
  INSERT INTO public.drivers(user_id,full_name) VALUES (urem,'Rem 882') RETURNING id INTO drem;
  -- due in 3 hours: the due-soon rung
  INSERT INTO public.driver_obligations(driver_id,kind,amount,owed_to,status,due_at)
   VALUES (dcap,'goods',120,'merchant','open',now()+interval '3 hours') RETURNING id INTO o_soon;
  -- 48 hours overdue, small: the overdue rung plus the ops complaint
  INSERT INTO public.driver_obligations(driver_id,kind,amount,owed_to,status,due_at)
   VALUES (dcap,'commission',90,'platform','open',now()-interval '48 hours') RETURNING id INTO o_late;
  -- 48 hours overdue, past any suspension amount: the suspension path
  INSERT INTO public.driver_obligations(driver_id,kind,amount,owed_to,status,due_at)
   VALUES (dbroke,'commission',999999999,'platform','open',now()-interval '48 hours') RETURNING id INTO o_big;

  -- captain E: hold expired, debt still past the threshold -> the renewal arm
  INSERT INTO public.driver_obligations(driver_id,kind,amount,owed_to,status,due_at)
   VALUES (dover,'commission',999999999,'platform','open',now()-interval '48 hours');
  UPDATE public.drivers SET settlement_suspended_until = now()-interval '1 day' WHERE id=dover;
  UPDATE public.users SET account_status='suspended' WHERE id=uover;

  INSERT INTO public.platform_settings(id) VALUES ('default') ON CONFLICT (id) DO NOTHING;

  -- The threshold and the duration are pinned, not inherited. A fixture that reads whatever the
  -- instance happens to have configured passes on one database and fails on the next, and a test that
  -- passes because someone once set 1500 is not testing the sweep. Every number below is chosen
  -- against these two.
  UPDATE public.platform_settings
     SET settlement_suspension_amount = 1500,
         settlement_suspension_days   = 7
   WHERE id = 'default';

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

  -- 3b. renewal is punishment, so the switch gates it (review finding 4): an expired hold whose debt
  --     is still over the threshold is NOT extended while the switch is off, and nobody is told.
  SELECT count(*) INTO n FROM public.drivers WHERE id=dover AND settlement_suspended_until > now();
  ASSERT n=0, '882: the switch was off and an expired hold past the threshold was renewed';
  SELECT count(*) INTO n FROM public.notifications WHERE user_id=uover AND type='settlement_suspension';
  ASSERT n=0, '882: the switch was off and a renewal notice was sent';
  SELECT count(*) INTO n FROM public.complaints
   WHERE respondent_id=uover AND category='settlement_suspension_review';
  ASSERT n=0, '882: the switch was off and a suspension review was filed';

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

  -- 4b. an indefinite warning plus an expired settlement hold ends at restricted, not suspended:
  --     the expiry recomputes the status through the same function the Ops path uses instead of
  --     deciding it here, and the notice matches the status the member actually ends up with.
  --     Indefinite on purpose: end_date NULL, which the recompute counts as active.
  INSERT INTO public.sanctions(target_user_id,target_role,sanction_type,reason,issued_by,is_active,action_status,end_date)
   VALUES (uwarn,'delivery','warning','882 test indefinite',ucap,true,'active',NULL);
  UPDATE public.users SET account_status='suspended' WHERE id=uwarn;
  UPDATE public.drivers SET settlement_suspended_until = now()-interval '1 day' WHERE id=dwarn;
  cnt := public._obligation_sweeps_daily();
  SELECT count(*) INTO n FROM public.drivers WHERE id=dwarn AND settlement_suspended_until IS NULL;
  ASSERT n=1, '882: the expired settlement hold on a warned captain was left standing';
  SELECT count(*) INTO n FROM public.users WHERE id=uwarn AND account_status='restricted';
  ASSERT n=1, '882: an indefinite warning plus an expired hold must end restricted, the member is '||
    COALESCE((SELECT account_status FROM public.users WHERE id=uwarn),'<missing>');
  SELECT count(*) INTO n FROM public.notifications
   WHERE user_id=uwarn AND type='settlement_reactivation';
  ASSERT n=0, '882: a member who ends restricted was told he had been restored, '||n||' notice(s)';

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

  -- 5b. switch on: the expired hold past the threshold IS renewed, with the notice and the review
  --     that a first suspension gets (review findings 1 and 2), and a second fire does not renew again.
  SELECT count(*) INTO n FROM public.drivers WHERE id=dover AND settlement_suspended_until > now();
  ASSERT n=1, '882: the switch is on and the expired hold past the threshold was not renewed';
  SELECT count(*) INTO n FROM public.notifications WHERE user_id=uover AND type='settlement_suspension';
  ASSERT n=1, '882: a renewal must send exactly one suspension notice, got '||n;
  SELECT count(*) INTO n FROM public.complaints
   WHERE respondent_id=uover AND category='settlement_suspension_review';
  ASSERT n=1, '882: a renewal must file exactly one ops review, got '||n;
  PERFORM public._obligation_sweeps_daily();
  SELECT count(*) INTO n FROM public.notifications WHERE user_id=uover AND type='settlement_suspension';
  ASSERT n=1, '882: a second hourly fire renewed again, '||n||' notice(s)';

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
  -- No assertion on the return count here: during Cairo hour 9 the malformed-hour calls above fall
  -- back to 9 and do the escalation work first, so this call legitimately returns 0. The state
  -- assertions below are what say the escalation ran.
  cnt := public._obligation_sweeps_daily();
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

  -- 7b. a captain holding a live ride is not suspended mid-delivery. 614 blocks arrive, start and
  --     complete for a suspended account and redispatch only re-offers rides that are still
  --     searching, so suspending here would strand the ride with the food already picked up. The
  --     suspension is deferred to the first fire after the ride closes, not forgiven.
  INSERT INTO public.driver_obligations(driver_id,kind,amount,owed_to,status,due_at)
   VALUES (dlive,'commission',999999999,'platform','open',now()-interval '48 hours');
  INSERT INTO public.rides(driver_id,status,pickup_latitude,pickup_longitude,dropoff_latitude,dropoff_longitude)
   VALUES (dlive,'inTrip',30.0,31.2,30.1,31.3) RETURNING id INTO r_live;
  -- He has to be online and available for the offline assertion below to mean anything: a captain
  -- who was never online is already 'offline' by column default, so leaving him that way would make
  -- the assertion pass whatever the suspension does.
  UPDATE public.drivers SET status='online', is_online=true WHERE id=dlive;
  cnt := public._obligation_sweeps_daily();
  SELECT count(*) INTO n FROM public.drivers WHERE id=dlive AND settlement_suspended_until IS NOT NULL;
  ASSERT n=0, '882: a captain holding a live ride was suspended mid-delivery';
  SELECT count(*) INTO n FROM public.users WHERE id=ulive AND account_status='active';
  ASSERT n=1, '882: the account of a captain holding a live ride was suspended';
  SELECT count(*) INTO n FROM public.notifications WHERE user_id=ulive AND type='settlement_suspension';
  ASSERT n=0, '882: a captain holding a live ride was told he was suspended, '||n||' notice(s)';
  -- the ride closes: the next fire suspends him, so deferring is not a way out
  UPDATE public.rides SET status='completed' WHERE id=r_live;
  cnt := public._obligation_sweeps_daily();
  SELECT count(*) INTO n FROM public.drivers WHERE id=dlive AND settlement_suspended_until > now();
  ASSERT n=1, '882: the suspension was never applied after the ride closed';
  SELECT count(*) INTO n FROM public.users WHERE id=ulive AND account_status='suspended';
  ASSERT n=1, '882: the account was not suspended after the ride closed';
  -- And he is taken off the dispatch pool, not just flagged in this column. accept_ride_request
  -- reads drv.status, not is_online, so a suspension that leaves status='online' leaves him
  -- assignable.
  SELECT count(*) INTO n FROM public.drivers WHERE id=dlive AND status='offline';
  ASSERT n=1, '882: the suspended captain is still status=''online'' and can be given a new ride';
  SELECT count(*) INTO n FROM public.drivers WHERE id=dlive AND is_online=false;
  ASSERT n=1, '882: the suspended captain is still flagged online';

  -- 7c. the table enforces the rule the threshold relies on. The sweeps count EGP only, so a
  --     writer that passes another currency must fail at the insert instead of quietly taking a
  --     captain out of the suspension path. The constraint must be there, validated on a table with
  --     no foreign-currency rows, and it must refuse both an insert and an update into another
  --     currency.
  SELECT count(*) INTO n FROM pg_constraint
   WHERE conrelid='public.driver_obligations'::regclass
     AND conname='driver_obligations_currency_egp' AND contype='c';
  ASSERT n=1, '882: driver_obligations has no currency CHECK, so the EGP-only rule is a convention';
  SELECT count(*) INTO n FROM pg_constraint
   WHERE conrelid='public.driver_obligations'::regclass
     AND conname='driver_obligations_currency_egp' AND convalidated;
  ASSERT n=1, '882: the currency CHECK is NOT VALID on a table with no foreign-currency rows';
  blocked:=false;
  BEGIN
    INSERT INTO public.driver_obligations(driver_id,kind,amount,currency,owed_to,status,due_at)
     VALUES (dcap,'commission',10,'SAR','platform','open',now()+interval '1 day');
  EXCEPTION WHEN check_violation THEN blocked:=true;
  END;
  ASSERT blocked, '882: a SAR obligation was accepted, so the threshold rule is only a convention';
  blocked:=false;
  BEGIN
    UPDATE public.driver_obligations SET currency='AED' WHERE id=o_late;
  EXCEPTION WHEN check_violation THEN blocked:=true;
  END;
  ASSERT blocked, '882: an existing obligation was moved to AED, so the threshold rule is only a convention';

  -- 7c-2. the counting rule still matters, because a row written before the constraint existed can
  --       still be there. The constraint is dropped inside this transaction to place such a row and
  --       this whole block rolls back, so nothing outlives it.
  ALTER TABLE public.driver_obligations DROP CONSTRAINT driver_obligations_currency_egp;

  -- 7c-3. the threshold is an EGP figure, so the sum that meets it counts EGP only.
  --     The two amounts are derived from the threshold the function actually reads, not written in,
  --     so this stays a test of the currency rule if the owner moves the threshold: 0.6 of it in
  --     EGP plus 0.6 of it in SAR adds up to 1.2 thresholds if you ignore the currency, which is
  --     over the line, while in EGP he owes 0.6 of it, which is not. The control captain owes 1.2
  --     thresholds in EGP and must still be suspended, so a pass here proves the rung still fires
  --     rather than that it went quiet. Both are overdue 48 hours, so nothing but the currency
  --     separates them.
  SELECT COALESCE(s.settlement_suspension_amount, 1500) INTO v_amt FROM public._settlement_settings() s;
  INSERT INTO auth.users(id,email) VALUES
    (umix,umix::text||'@example.invalid'),(upure,upure::text||'@example.invalid');
  -- ON CONFLICT because the real schema's auth trigger already creates the public.users row when the
  -- auth.users row goes in; without it this insert dies on users_email_key, which is exactly what the
  -- first CI run of this test did. The local stub has no such trigger, so this line is the difference
  -- between a fixture that runs on a real database and one that only runs on mine.
  INSERT INTO public.users(id,email,role,role_key) VALUES
    (umix,umix::text||'@example.invalid','delivery',NULL),
    (upure,upure::text||'@example.invalid','delivery',NULL)
    ON CONFLICT(id) DO UPDATE SET role=excluded.role,role_key=excluded.role_key;
  INSERT INTO public.drivers(user_id,full_name) VALUES (umix,'Mixed 882') RETURNING id INTO dmix;
  INSERT INTO public.drivers(user_id,full_name) VALUES (upure,'Pure 882') RETURNING id INTO dpure;
  INSERT INTO public.driver_obligations(driver_id,kind,amount,currency,owed_to,status,due_at) VALUES
    (dmix,'commission',round(v_amt*0.6,2),'EGP','platform','open',now()-interval '48 hours'),
    (dmix,'commission',round(v_amt*0.6,2),'SAR','platform','open',now()-interval '48 hours'),
    (dpure,'commission',round(v_amt*1.2,2),'EGP','platform','open',now()-interval '48 hours');
  cnt := public._obligation_sweeps_daily();
  SELECT count(*) INTO n FROM public.drivers WHERE id=dmix AND settlement_suspended_until IS NOT NULL;
  ASSERT n=0, '882: a captain owing 0.6 thresholds in EGP and 0.6 in SAR was suspended - the sum added the two currencies';
  SELECT count(*) INTO n FROM public.notifications WHERE user_id=umix AND type='settlement_suspension';
  ASSERT n=0, '882: a captain under the threshold in EGP was told he was suspended, '||n||' notice(s)';
  SELECT count(*) INTO n FROM public.drivers WHERE id=dpure AND settlement_suspended_until > now();
  ASSERT n=1, '882: a captain owing 1.2 thresholds in EGP was not suspended, so the mixed-currency case proves nothing';
  SELECT count(*) INTO n FROM public.drivers WHERE id=dpure AND status='offline';
  ASSERT n=1, '882: the suspended captain is still status=''online''';

  -- 7d. a failure downstream of a recovery cannot take the recovery back. The reminder sweep is
  --     made to fail on one captain's obligation; the recovery in the same fire must still commit,
  --     and the run must return instead of raising.
  INSERT INTO public.driver_obligations(driver_id,kind,amount,owed_to,status,due_at)
   VALUES (drem,'commission',10,'platform','open',now()+interval '2 hours') RETURNING id INTO o_rem;
  UPDATE public.users SET account_status='suspended' WHERE id=uiso;
  UPDATE public.drivers SET settlement_suspended_until = now()-interval '1 day' WHERE id=diso;
  CREATE OR REPLACE FUNCTION public._test_boom_882() RETURNS trigger LANGUAGE plpgsql AS $b$
  BEGIN
    IF OLD.id = TG_ARGV[0]::uuid THEN
      RAISE EXCEPTION '882 test: forced failure in the reminder sweep';
    END IF;
    RETURN NEW;
  END $b$;
  EXECUTE format('CREATE TRIGGER test_boom_882 BEFORE UPDATE ON public.driver_obligations FOR EACH ROW EXECUTE FUNCTION public._test_boom_882(%L)', o_rem::text);
  BEGIN
    cnt := public._obligation_sweeps_daily();
  EXCEPTION WHEN others THEN
    RAISE EXCEPTION '882: a failing downstream sweep took the whole run down: %', SQLERRM;
  END;
  SELECT count(*) INTO n FROM public.drivers WHERE id=diso AND settlement_suspended_until IS NULL;
  ASSERT n=1, '882: a failing reminder rolled back a recovery that had already succeeded';
  SELECT count(*) INTO n FROM public.users WHERE id=uiso AND account_status='active';
  ASSERT n=1, '882: the recovered captain was left suspended because a later call failed';
  SELECT count(*) INTO n FROM public.notifications WHERE user_id=uiso AND type='settlement_reactivation';
  ASSERT n=1, '882: the recovered captain was not told, '||n||' notice(s)';
  SELECT count(*) INTO n FROM public.driver_obligations WHERE id=o_rem AND reminded_due_soon_at IS NOT NULL;
  ASSERT n=0, '882: the forced failure did not stop the reminder, so this test proves nothing';
  DROP TRIGGER test_boom_882 ON public.driver_obligations;
  DROP FUNCTION public._test_boom_882();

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

  -- 10. the re-check recomputes the status and writes the notice before it clears the marker.
  --     Asserted on the source order, not on a failure: any raise inside the function aborts the
  --     whole transaction, so only per-block isolation (893) could expose the ordering at runtime.
  SELECT pg_get_functiondef('public._settlement_expiry_recheck(boolean)'::regprocedure) INTO body;
  ASSERT strpos(body,'_enforce_member_status') > 0,
    '882: the expiry re-check decides the account status itself instead of recomputing it';
  ASSERT strpos(body,'settlement_reactivation') > 0,
    '882: the reactivation notice is gone from the expiry re-check';
  ASSERT strpos(body,'settlement_reactivation') < strpos(body,'settlement_suspended_until = NULL'),
    '882: the expiry re-check clears the marker before it writes the notice';

  -- 11. whoever owns a timer-called function can execute everything that path reaches, and the check
  --     can go red. One role owns every function in this fixture, so has_function_privilege would be
  --     trivially true and prove nothing. The case that matters is a tree applied by a role that did
  --     not create the older functions: then the sweeps are owned by that role, _enforce_member_status
  --     and the three other older callees belong to somebody else, and the timer dies at 03:00 with
  --     permission denied - a runtime failure nothing goes red for. So a second role is created, this
  --     migration's own functions move to it, PUBLIC EXECUTE is revoked to match the real schema, and
  --     both outcomes are shown: the grant function refuses loudly while an older callee is out of
  --     reach, and passes once it can grant.
  BEGIN
    CREATE ROLE r882_owner NOLOGIN;
  EXCEPTION WHEN duplicate_object THEN NULL;
  END;
  -- The gate and the escalation sweep get different owners. With one owner, "the escalation owner can
  -- execute the gate's functions" is a sentence about a role executing its own function, and it stays
  -- green if the grant the gate actually needs is missing.
  BEGIN
    CREATE ROLE r882_gate NOLOGIN;
  EXCEPTION WHEN duplicate_object THEN NULL;
  END;
  -- What the ownership move needs, set up and checked rather than assumed. CI runs these files as
  -- postgres, which is not a superuser: it can create the role, but it cannot hand a function to a
  -- role it is not a member of, and the new owner needs CREATE and USAGE on the schema. A refusal
  -- says so instead of leaving a green that proved nothing - which is how this failed the first time
  -- it ran in CI.
  FOR r IN SELECT unnest(ARRAY['r882_owner','r882_gate']) AS role LOOP
    BEGIN
      EXECUTE format('GRANT %I TO %I', r.role, current_user);
    EXCEPTION WHEN OTHERS THEN
      RAISE EXCEPTION '882: cannot make % a member of %, so the second-owner check cannot be set up: %', current_user, r.role, SQLERRM;
    END;
    BEGIN
      EXECUTE format('GRANT CREATE, USAGE ON SCHEMA public TO %I', r.role);
    EXCEPTION WHEN OTHERS THEN
      RAISE EXCEPTION '882: cannot give % CREATE/USAGE on schema public: %', r.role, SQLERRM;
    END;
    ASSERT has_schema_privilege(r.role,'public','CREATE')
       AND has_schema_privilege(r.role,'public','USAGE'),
      '882: '||r.role||' has no CREATE/USAGE on schema public, so ALTER FUNCTION ... OWNER TO it would fail';
  END LOOP;

  -- Revoked while this role still owns them, because after the move it cannot: the real schema
  -- revokes PUBLIC EXECUTE on every one of these (baseline 23707, 23788, 24935, 24967 and the 8xx
  -- grant migrations) and the stub does not, so this is what makes the check run the same in both.
  FOR r IN
    WITH RECURSIVE reach(oid) AS (
      SELECT p.oid FROM pg_proc p
       WHERE p.oid IN ('public._obligation_sweeps_daily()'::regprocedure,
                       'public._settlement_escalation_sweep()'::regprocedure)
      UNION
      SELECT q.oid FROM reach r2
        JOIN pg_proc p2 ON p2.oid = r2.oid
        JOIN pg_proc q ON q.pronamespace = 'public'::regnamespace AND q.prokind = 'f'
                      AND pg_get_functiondef(p2.oid) ~ ('public\.' || q.proname || '\(')
    )
    SELECT q.oid AS fn FROM reach JOIN pg_proc q ON q.oid = reach.oid
  LOOP
    EXECUTE format('REVOKE EXECUTE ON FUNCTION %s FROM PUBLIC', r.fn::regprocedure);
  END LOOP;

  -- This migration's own functions move to the second owner; the older callees stay with the role
  -- that created them, which is the split that breaks the timer.
  FOR r IN
    SELECT p.oid AS fn,
           CASE WHEN p.oid = 'public._obligation_sweeps_daily()'::regprocedure
                THEN 'r882_gate' ELSE 'r882_owner' END AS newowner
      FROM pg_proc p
     WHERE p.oid IN ('public._obligation_sweeps_daily()'::regprocedure,
                     'public._settlement_escalation_sweep()'::regprocedure,
                     'public._settlement_expiry_recheck(boolean)'::regprocedure,
                     'public._settlement_suspend_captain(uuid,uuid,numeric,text,numeric,integer)'::regprocedure,
                     'public._obligation_reminder_sweep()'::regprocedure,
                     'public._settlement_grant_timer_callers()'::regprocedure)
  LOOP
    EXECUTE format('ALTER FUNCTION %s OWNER TO %I', r.fn::regprocedure, r.newowner);
  END LOOP;

  -- as a member of the second owner, which owns the timer functions and the grant function
  EXECUTE 'SET LOCAL ROLE r882_owner';
  ASSERT NOT has_function_privilege('r882_owner','public._enforce_member_status(uuid)','EXECUTE'),
    '882: the second owner could already execute an older callee, so this check cannot fail and proves nothing';
  ASSERT NOT has_function_privilege('r882_gate','public._settlement_escalation_sweep()','EXECUTE'),
    '882: the gate owner could already execute the escalation sweep, so the grant the gate needs cannot go missing here';

  -- The grant function cannot grant on a function it does not own, and the older callees are exactly
  -- that. It must not go quiet about it: the timer would fail at 03:00. It names the function and
  -- stops the migration instead.
  DECLARE
    blocked boolean := false;
    msg text;
    missing text;
    one text;
  BEGIN
    BEGIN
      PERFORM public._settlement_grant_timer_callers();
    EXCEPTION WHEN OTHERS THEN
      msg := SQLERRM;
      blocked := position('cannot execute' in msg) > 0 AND position('882:' in msg) > 0;
    END;
    ASSERT blocked,
      '882: the grant function passed while the timer owner could not execute an older callee - it would fail at runtime instead: '||coalesce(msg,'(no error raised)');
    ASSERT msg ~ '_fmt_money|_enforce_member_status|_settlement_settings|_cash_warning_sweep|_direct_payment_sweep',
      '882: the grant function stopped but did not name the callee it could not reach: '||coalesce(msg,'(none)');

    -- The route the message names: whoever owns the older functions grants them. Only the ones it
    -- named, the way a person reading the error would - granting the whole reached set here would
    -- hide a callee the grant function's walk never found, which is the bug this test is for.
    missing := split_part(split_part(msg, 'cannot execute ', 2), ', and this migration', 1);
    EXECUTE 'RESET ROLE';
    FOR one IN SELECT unnest(string_to_array(missing, ' | ')) LOOP
      EXECUTE format('GRANT EXECUTE ON FUNCTION public.%s TO r882_owner', one);
      EXECUTE format('GRANT EXECUTE ON FUNCTION public.%s TO r882_gate', one);
    END LOOP;
    EXECUTE 'SET LOCAL ROLE r882_owner';
    PERFORM public._settlement_grant_timer_callers();
  END;

  ASSERT has_function_privilege('r882_gate','public._settlement_escalation_sweep()','EXECUTE'),
    '882: the gate owner still cannot execute the escalation sweep after the grant';

  -- Every owner against every function its own scheduled function reaches. The list comes from the
  -- bodies rather than from here: a written list is how _enforce_member_status and _settlement_settings
  -- stayed ungranted - the test named the four callees somebody remembered, and the timer would have
  -- died on the first one it touched. Deleting any grant this migration makes turns this red.
  FOR r IN
    WITH RECURSIVE reach(oid, owner) AS (
      SELECT p.oid, pg_get_userbyid(p.proowner) FROM pg_proc p
       WHERE p.oid IN ('public._obligation_sweeps_daily()'::regprocedure,
                       'public._settlement_escalation_sweep()'::regprocedure)
      UNION
      SELECT q.oid, r2.owner FROM reach r2
        JOIN pg_proc p2 ON p2.oid = r2.oid
        JOIN pg_proc q ON q.pronamespace = 'public'::regnamespace AND q.prokind = 'f'
                      AND pg_get_functiondef(p2.oid) ~ ('public\.' || q.proname || '\(')
    )
    SELECT reach.owner AS o, q.proname AS fnname, q.oid AS fn
      FROM reach JOIN pg_proc q ON q.oid = reach.oid
  LOOP
    ASSERT has_function_privilege(r.o, r.fn, 'EXECUTE'),
      '882: '||r.o||' owns a timer-called function but cannot execute '||r.fnname;
  END LOOP;
  EXECUTE 'RESET ROLE';

  RAISE NOTICE '882 obligation sweeps scheduled: all assertions passed';
END $$;
ROLLBACK;
