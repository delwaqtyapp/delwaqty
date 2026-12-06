-- 883: every money message names the obligation's own currency, prints amounts one way, and reads
-- in the words the owner set. Rolls everything back.
BEGIN;
DO $$
DECLARE
  ucap uuid:=gen_random_uuid(); ubig uuid:=gen_random_uuid(); ucash uuid:=gen_random_uuid();
  ureact uuid:=gen_random_uuid(); uown uuid:=gen_random_uuid();
  dcap uuid; dbig uuid; dcash uuid; dreact uuid;
  o1 uuid; o2 uuid; o3 uuid; o4 uuid;
  v_ceiling numeric; v_amount numeric; v_days integer; v_debt numeric; v_warn_pct numeric;
  v_due text; v_body text; n integer; bad integer; r record;
BEGIN
  -- 882's currency CHECK makes a non-EGP obligation impossible in a new row. These fixtures need one:
  -- they exist to prove that a message renders each obligation in its own currency. So the constraint
  -- is dropped inside this transaction, which rolls back with everything else, and the rows placed
  -- here are the ones the messages still have to render if they exist.
  ALTER TABLE public.driver_obligations DROP CONSTRAINT IF EXISTS driver_obligations_currency_egp;
  INSERT INTO auth.users(id,email) VALUES
    (ucap,ucap::text||'@example.invalid'),(ubig,ubig::text||'@example.invalid'),
    (ucash,ucash::text||'@example.invalid'),(ureact,ureact::text||'@example.invalid'),
    (uown,uown::text||'@example.invalid');
  INSERT INTO public.users(id,email,full_name,role,role_key) VALUES
    (ucap,ucap::text||'@example.invalid','Cap 883','delivery',NULL),
    (ubig,ubig::text||'@example.invalid','Big 883','delivery',NULL),
    (ucash,ucash::text||'@example.invalid','Cash 883','delivery',NULL),
    (ureact,ureact::text||'@example.invalid','React 883','delivery',NULL),
    (uown,uown::text||'@example.invalid','Owner 883','owner',NULL)
    ON CONFLICT(id) DO UPDATE SET role=excluded.role, role_key=excluded.role_key, full_name=excluded.full_name;
  INSERT INTO public.drivers(user_id,full_name) VALUES (ucap,'Cap 883') RETURNING id INTO dcap;
  INSERT INTO public.drivers(user_id,full_name) VALUES (ubig,'Big 883') RETURNING id INTO dbig;
  INSERT INTO public.drivers(user_id,full_name) VALUES (ucash,'Cash 883') RETURNING id INTO dcash;
  INSERT INTO public.drivers(user_id,full_name) VALUES (ureact,'React 883') RETURNING id INTO dreact;

  -- captain A: two obligations in SAR, one due soon, one 48h overdue for the platform
  INSERT INTO public.driver_obligations(driver_id,kind,amount,currency,owed_to,status,due_at)
   VALUES (dcap,'goods',120,'SAR','merchant','open',now()+interval '3 hours') RETURNING id INTO o1;
  INSERT INTO public.driver_obligations(driver_id,kind,amount,currency,owed_to,status,due_at)
   VALUES (dcap,'commission',90,'SAR','platform','open',now()-interval '48 hours') RETURNING id INTO o2;
  -- captain B: past any suspension amount. One obligation in AED and one in EGP, both overdue: the
  -- AED one is what the reminders and the ops complaint render, and the EGP one is what actually
  -- meets the threshold, because the threshold is an EGP figure and the sweep counts EGP only. A
  -- captain whose only debt is in another currency is not suspended, and the notice he gets when he
  -- is suspended is therefore in EGP.
  INSERT INTO public.driver_obligations(driver_id,kind,amount,currency,owed_to,status,due_at)
   VALUES (dbig,'reversal',999999999,'AED','platform','open',now()-interval '48 hours') RETURNING id INTO o3;
  INSERT INTO public.driver_obligations(driver_id,kind,amount,currency,owed_to,status,due_at)
   VALUES (dbig,'commission',999999999,'EGP','platform','open',now()-interval '48 hours');
  -- captain C: near the cash ceiling, in EGP, not due yet so no reminder rung fires for it
  SELECT COALESCE(max(settlement_driver_cash_ceiling),1000), COALESCE(max(settlement_suspension_amount),1500),
         COALESCE(max(settlement_suspension_days),5), COALESCE(max(settlement_warn_percent),80)
    INTO v_ceiling, v_amount, v_days, v_warn_pct
    FROM public._settlement_settings();
  -- Just past the warn line, whatever the owner has set it to, and never past the ceiling: the sweep
  -- warns only between the two. Written this way because a fixture that hardcodes the current
  -- percentage passes forever - move the threshold and it silently stops testing the warn line while
  -- still going green.
  v_debt := LEAST(round(v_ceiling * (v_warn_pct + 1) / 100, 2), v_ceiling);
  INSERT INTO public.driver_obligations(driver_id,kind,amount,currency,owed_to,status,due_at)
   VALUES (dcash,'goods',v_debt,'EGP','platform','open',now()+interval '30 days') RETURNING id INTO o4;
  -- captain D: suspension expired with nothing owed -> the reactivation rung. The account is
  -- suspended, as it would be after the suspension rung ran; 882 only restores a suspended account.
  UPDATE public.users SET account_status = 'suspended' WHERE id = ureact;
  UPDATE public.drivers SET settlement_suspended_until = now() - interval '1 hour' WHERE id = dreact;

  -- the two sweeps
  PERFORM public._obligation_reminder_sweep();
  PERFORM public._settlement_escalation_sweep();

  -- 0. the helpers
  ASSERT public._fmt_amount(120)='120.00', '883: _fmt_amount(120) is '||public._fmt_amount(120);
  ASSERT public._fmt_amount(1234567.5)='1234567.50', '883: _fmt_amount(1234567.5) is '||public._fmt_amount(1234567.5);
  ASSERT public._fmt_amount(0)='0.00', '883: _fmt_amount(0) is '||public._fmt_amount(0);
  ASSERT public._currency_ar(NULL)='جنيه', '883: a NULL currency must read as جنيه';
  ASSERT public._currency_ar('')='جنيه', '883: a blank currency must read as جنيه';
  ASSERT public._currency_ar('sar')='ريال', '883: lower-case sar must read as ريال';
  ASSERT public._currency_ar('KWD')='KWD', '883: an unmapped code must print as its code';
  ASSERT public._fmt_money(90,'SAR')='90.00 ريال', '883: _fmt_money(90,SAR) is '||public._fmt_money(90,'SAR');
  ASSERT public._label_ar('commission')='عمولة' AND public._label_ar('platform')='المنصة'
     AND public._label_ar('goods')='بضاعة' AND public._label_ar('reversal')='استرداد'
     AND public._label_ar('merchant')='التاجر',
     '883: the enum labels are not the Arabic words';
  ASSERT public._label_ar('something_else')='something_else', '883: an unknown label must pass through';
  ASSERT public._obligation_reason_ar('commission','platform')='عمولة مستحقة للمنصة',
    '883: reason(commission,platform) is '||public._obligation_reason_ar('commission','platform');
  ASSERT public._obligation_reason_ar('goods','merchant')='بضاعة مستحقة للتاجر',
    '883: reason(goods,merchant) is '||public._obligation_reason_ar('goods','merchant');
  ASSERT public._obligation_reason_ar('reversal','platform')='استرداد مستحق للمنصة',
    '883: reason(reversal,platform) is '||public._obligation_reason_ar('reversal','platform');

  -- 1. reminder rungs
  SELECT body INTO v_body FROM public.notifications WHERE user_id=ucap AND title='تذكير بتسوية كاش';
  ASSERT v_body='فاضل أقل من ٤ ساعات على توريد 120.00 ريال.',
    '883: the due-soon reminder reads: '||COALESCE(v_body,'<none>');
  SELECT body INTO v_body FROM public.notifications WHERE user_id=ucap AND title='مديونية متأخرة';
  ASSERT v_body='عدّى ميعاد توريد 90.00 ريال. ورّدها عشان تفضل تقدر تاخد طلبات كاش.',
    '883: the overdue reminder reads: '||COALESCE(v_body,'<none>');

  -- 2. the overdue ops complaint: Arabic reason, dd/mm/yyyy, the obligation's currency
  SELECT to_char(due_at AT TIME ZONE 'Africa/Cairo','DD/MM/YYYY') INTO v_due
    FROM public.driver_obligations WHERE id=o2;
  SELECT description INTO v_body FROM public.complaints
   WHERE respondent_id=ucap AND category='settlement_overdue';
  ASSERT v_body='الكابتن متأخر في توريد 90.00 ريال (عمولة مستحقة للمنصة) من '||v_due||'.',
    '883: the overdue complaint reads: '||COALESCE(v_body,'<none>');

  -- 3. the suspension notice: what happened, the two numbers, what clears it
  SELECT body INTO v_body FROM public.notifications WHERE user_id=ubig AND type='settlement_suspension';
  ASSERT v_body='تم إيقاف حسابك '||v_days||' أيام. عليك 999999999.00 جنيه كاش لسه ما ورّدتهاش، والحد المسموح '||
                public._fmt_money(v_amount,'EGP')||'. ورّد المبلغ عشان حسابك يرجع يشتغل.',
    '883: the suspension notice reads: '||COALESCE(v_body,'<none>');

  -- 3b. the other currency is still rendered as its own currency, in the rungs that carry a single
  --     obligation: his AED reversal keeps its درهم in the reminder and in the ops complaint.
  SELECT count(*) INTO n FROM public.notifications
   WHERE user_id=ubig AND title='مديونية متأخرة' AND body='عدّى ميعاد توريد 999999999.00 درهم. ورّدها عشان تفضل تقدر تاخد طلبات كاش.';
  ASSERT n=1, '883: the AED overdue reminder is missing or misrendered, '||n||' match(es)';
  SELECT count(*) INTO n FROM public.complaints
   WHERE respondent_id=ubig AND category='settlement_overdue' AND description LIKE '%999999999.00 درهم%';
  ASSERT n=1, '883: the AED ops complaint is missing or misrendered, '||n||' match(es)';

  -- 4. the suspension review complaint an admin reads
  SELECT description INTO v_body FROM public.complaints
   WHERE respondent_id=ubig AND category='settlement_suspension_review';
  ASSERT v_body='تم إيقاف الكابتن '||v_days||' أيام: كاش غير مورّد 999999999.00 جنيه (الحد '||
                public._fmt_money(v_amount,'EGP')||').',
    '883: the suspension review reads: '||COALESCE(v_body,'<none>');

  -- 5. reactivation with nothing owed
  SELECT body INTO v_body FROM public.notifications WHERE user_id=ureact AND type='settlement_reactivation';
  ASSERT v_body='انتهت فترة الإيقاف، ومديونتك دلوقتي 0.00 جنيه ودي ضمن الحد المسموح. تقدر تستقبل طلبات من جديد.',
    '883: the reactivation notice reads: '||COALESCE(v_body,'<none>');

  -- 6. the cash warning and the owner copy
  SELECT body INTO v_body FROM public.notifications WHERE user_id=ucash AND type='settlement_warn';
  ASSERT v_body='مديونتك دلوقتي '||public._fmt_money(v_debt,'EGP')||' من حد '||
                public._fmt_money(v_ceiling,'EGP')||'. ورّد الكاش قبل ما توصل للحد عشان تفضل تستقبل طلبات.',
    '883: the cash warning reads: '||COALESCE(v_body,'<none>');
  -- The owner copy is selected for Captain C, not for whichever qualifying captain came first: the
  -- sweep writes one for every captain over the band, and a second one in the fixture would decide
  -- this assertion.
  SELECT body INTO v_body FROM public.notifications
   WHERE user_id=uown AND type='settlement_warn_admin' AND data->>'driver_id' = dcash::text;
  ASSERT v_body='Cash: '||public._fmt_money(v_debt,'EGP')||' من '||public._fmt_money(v_ceiling,'EGP')||'.',
    '883: the owner cash warning reads: '||COALESCE(v_body,'<none>');

  -- 7. no message carries a raw enum, a single-decimal amount or a format artifact
  SELECT count(*) INTO bad FROM public.notifications
   WHERE user_id IN (ucap,ubig,ucash,ureact,uown)
     AND (body LIKE '%platform%' OR body LIKE '%merchant%' OR body LIKE '%goods%'
          OR body LIKE '%commission%' OR body LIKE '%reversal%' OR body LIKE '%##%'
          OR body LIKE '%::%' OR body ~ '\.\d( |$)');
  ASSERT bad=0, '883: '||bad||' message(s) still carry a raw enum or a format artifact';
  SELECT count(*) INTO bad FROM public.complaints
   WHERE respondent_id IN (ucap,ubig)
     AND (description LIKE '%platform%' OR description LIKE '%merchant%' OR description LIKE '%goods%'
          OR description LIKE '%commission%' OR description LIKE '%reversal%'
          OR description LIKE '%##%' OR description LIKE '%::%' OR description ~ '\.\d( |$)');
  ASSERT bad=0, '883: '||bad||' complaint(s) still carry a raw enum or a format artifact';

  -- 8. the formatter cannot render a wrong-looking number. The mask used to hold nine integer
  --    digits, so 1e9 and up came out as '#########.##': not a failure, a wrong amount that looks
  --    like an amount, which is worse. driver_obligations.amount is an unconstrained numeric and
  --    these are sums, so passing 1e9 is reachable. The mask now holds 30 integer digits; the
  --    assertions below are the boundary it has to survive, and the message assertions above are
  --    the eight formats it feeds.
  ASSERT public._fmt_money(0,'EGP')='0.00 جنيه', '883: zero renders as '||public._fmt_money(0,'EGP');
  ASSERT public._fmt_money(0.5,'EGP')='0.50 جنيه', '883: a half pound renders as '||public._fmt_money(0.5,'EGP');
  ASSERT public._fmt_money(120,'EGP')='120.00 جنيه', '883: 120 renders as '||public._fmt_money(120,'EGP');
  -- no thousands separator on purpose: the owner's wording has none, so 12000 is '12000.00'.
  ASSERT public._fmt_money(12000,'EGP')='12000.00 جنيه', '883: 12000 renders as '||public._fmt_money(12000,'EGP');
  ASSERT public._fmt_money(999999999.99,'EGP')='999999999.99 جنيه', '883: 1e9-1 renders as '||public._fmt_money(999999999.99,'EGP');
  ASSERT public._fmt_money(12345678901.5,'EGP')='12345678901.50 جنيه', '883: past 1e10 renders as '||public._fmt_money(12345678901.5,'EGP');
  ASSERT public._fmt_money(1000000000000000::numeric,'EGP')='1000000000000000.00 جنيه', '883: 1e15 renders as '||public._fmt_money(1000000000000000::numeric,'EGP');
  ASSERT public._fmt_money(1000000000000000000::numeric,'EGP')='1000000000000000000.00 جنيه', '883: 1e18 renders as '||public._fmt_money(1000000000000000000::numeric,'EGP');
  ASSERT position('#' in public._fmt_money(1000000000000000000::numeric,'EGP'))=0,
    '883: the formatter overflowed its mask at 1e18';
  -- and the same number through a whole message, not just the formatter
  PERFORM public._settlement_suspend_captain(dbig, ubig, 12345678901.5, 'AED', v_amount, 3);
  SELECT count(*) INTO n FROM public.notifications
   WHERE user_id=ubig AND type='settlement_suspension'
     AND body LIKE '%12345678901.50 درهم%';
  ASSERT n=1, '883: a large amount did not reach a whole message intact, '||n||' notice(s) carry it';
  SELECT count(*) INTO bad FROM public.notifications
   WHERE user_id=ubig AND type='settlement_suspension' AND position('#' in body)>0;
  ASSERT bad=0, '883: '||bad||' whole message(s) overflowed their mask';

  -- 9. whoever owns a timer-called function can execute everything that path reaches, and the check
  --     can go red. One role owns every function in this fixture, so has_function_privilege would be
  --     trivially true and prove nothing. The case that matters is a tree applied by a role that did
  --     not create the older functions: then the sweeps are owned by that role, _enforce_member_status
  --     and the three other older callees belong to somebody else, and the timer dies at 03:00 with
  --     permission denied - a runtime failure nothing goes red for. So a second role is created, this
  --     migration's own functions move to it, PUBLIC EXECUTE is revoked to match the real schema, and
  --     both outcomes are shown: the grant function refuses loudly while an older callee is out of
  --     reach, and passes once it can grant.
  BEGIN
    CREATE ROLE r883_owner NOLOGIN;
  EXCEPTION WHEN duplicate_object THEN NULL;
  END;
  -- What the ownership move needs, set up and checked rather than assumed. CI runs these files as
  -- postgres, which is not a superuser: it can create the role, but it cannot hand a function to a
  -- role it is not a member of, and the new owner needs CREATE and USAGE on the schema. A refusal
  -- says so instead of leaving a green that proved nothing - which is how this failed the first time
  -- it ran in CI.
  BEGIN
    EXECUTE format('GRANT %I TO %I', 'r883_owner', current_user);
  EXCEPTION WHEN OTHERS THEN
    RAISE EXCEPTION '883: cannot make % a member of r883_owner, so the second-owner check cannot be set up: %', current_user, SQLERRM;
  END;
  BEGIN
    EXECUTE 'GRANT CREATE, USAGE ON SCHEMA public TO r883_owner';
  EXCEPTION WHEN OTHERS THEN
    RAISE EXCEPTION '883: cannot give r883_owner CREATE/USAGE on schema public: %', SQLERRM;
  END;
  ASSERT has_schema_privilege('r883_owner','public','CREATE')
     AND has_schema_privilege('r883_owner','public','USAGE'),
    '883: r883_owner has no CREATE/USAGE on schema public, so ALTER FUNCTION ... OWNER TO it would fail';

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
    SELECT p.oid AS fn FROM pg_proc p
     WHERE p.oid IN ('public._obligation_sweeps_daily()'::regprocedure,
                     'public._settlement_escalation_sweep()'::regprocedure,
                     'public._settlement_expiry_recheck(boolean)'::regprocedure,
                     'public._settlement_suspend_captain(uuid,uuid,numeric,text,numeric,integer)'::regprocedure,
                     'public._obligation_reminder_sweep()'::regprocedure,
                     'public._settlement_grant_timer_callers()'::regprocedure)
  LOOP
    EXECUTE format('ALTER FUNCTION %s OWNER TO r883_owner', r.fn::regprocedure);
  END LOOP;

  -- as a member of the second owner, which owns the timer functions and the grant function
  EXECUTE 'SET LOCAL ROLE r883_owner';
  ASSERT NOT has_function_privilege('r883_owner','public._enforce_member_status(uuid)','EXECUTE'),
    '883: the second owner could already execute an older callee, so this check cannot fail and proves nothing';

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
      blocked := position('owns a timer-called function but cannot execute' in msg) > 0;
    END;
    ASSERT blocked,
      '883: the grant function passed while the timer owner could not execute an older callee - it would fail at runtime instead: '||coalesce(msg,'(no error raised)');
    ASSERT msg ~ '_fmt_money|_enforce_member_status|_settlement_settings|_cash_warning_sweep|_direct_payment_sweep',
      '883: the grant function stopped but did not name the callee it could not reach: '||coalesce(msg,'(none)');

    -- The route the message names: whoever owns the older functions grants them. Only the ones it
    -- named, the way a person reading the error would - granting the whole reached set here would
    -- hide a callee the grant function's walk never found, which is the bug this test is for.
    missing := split_part(split_part(msg, 'cannot execute ', 2), ', and this migration', 1);
    EXECUTE 'RESET ROLE';
    FOR one IN SELECT unnest(string_to_array(missing, ' | ')) LOOP
      EXECUTE format('GRANT EXECUTE ON FUNCTION public.%s TO r883_owner', one);
    END LOOP;
    EXECUTE 'SET LOCAL ROLE r883_owner';
    PERFORM public._settlement_grant_timer_callers();
  END;

  -- Every owner of a timer-called function against every function that path reaches. The list comes
  -- from the bodies rather than from here: a written list is how _enforce_member_status and
  -- _settlement_settings stayed ungranted - the test named the four callees somebody remembered, and
  -- the timer would have died on the first one it touched. Deleting any grant this migration makes
  -- turns this red.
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
    ),
    owners AS (
      SELECT DISTINCT pg_get_userbyid(p.proowner) AS o FROM pg_proc p
       WHERE p.oid IN ('public._obligation_sweeps_daily()'::regprocedure,
                       'public._settlement_escalation_sweep()'::regprocedure)
    )
    SELECT owners.o AS o, q.proname AS fnname, q.oid AS fn
      FROM owners, reach, pg_proc q
     WHERE q.oid = reach.oid
  LOOP
    ASSERT has_function_privilege(r.o, r.fn, 'EXECUTE'),
      '883: '||r.o||' owns a timer-called function but cannot execute '||r.fnname;
  END LOOP;
  EXECUTE 'RESET ROLE';

  RAISE NOTICE '883 message text: all assertions passed';
END $$;
ROLLBACK;