-- 882: put the obligation sweeps on a timer, behind a switch that ships OFF.
--
-- 879 moved the reminder ladder out of get_my_obligations() into _obligation_reminder_sweep().
-- 530 deliberately left _settlement_escalation_sweep() unscheduled, because that half suspends
-- captains. Neither has ever run in production: the only caller of the escalation sweep was
-- get_my_obligations(), and the app has no call site for that RPC. No captain has ever received any
-- of these messages, and the Arabic a captain would get has never been in a real inbox. That is why
-- this migration arms the sweeps but does not switch them on.
--
-- Switch: platform_settings.feature_flags->>'settlement_sweeps_enabled'. Anything other than
-- 'true', '1' or 'on' - a missing key, a typo, false - leaves the sweeps off. 442's
-- guard_platform_settings_owner_fields already refuses a feature_flags change from any identity
-- that is not the platform owner, so only the owner can turn this on.
--
-- What runs on the timer, in this order:
--   1. _settlement_expiry_recheck(false): NOT gated. The account status it leaves behind is
--      recomputed by _enforce_member_status(), the same function the Ops recompute path calls,
--      rather than decided inside the re-check: an indefinite warning plus an expired settlement
--      hold must end at restricted, and the notice is only written when the member ends active. A captain whose suspension has expired and who
--      is clear of debt gets his account back whether or not the switch is on. Review finding 3: a
--      switch that stops recovery as well as punishment is a switch nobody dares flip, and this one
--      takes accounts away.
--   1b. _settlement_expiry_recheck(true): gated, right after the switch is read. This is the other
--      half of the same function: a captain whose hold has expired and who STILL owes more than the
--      threshold gets a new window. That is punishment, so the switch has to stop it, and it goes
--      through _settlement_suspend_captain() exactly like the escalation sweep's suspension, which
--      means he gets the same notice and the same ops review. A switch that stopped the notice
--      while the hold kept extending would be the worst of both.
--   2. _obligation_reminder_sweep(): every hour the job fires, when the switch is on. Review
--      finding 2: the due-soon rung selects obligations inside their last four hours, so a daily
--      run would miss most of them; an hourly run always falls inside that window. An obligation
--      created less than an hour before it is due can still slip past the due-soon rung; the
--      overdue rung catches it once it is late.
--   3. _settlement_escalation_sweep(): once per Cairo day, in the hour named below. This is the
--      half that files ops complaints, warns, suspends and re-checks expiries.
--
-- Timing. pg_cron evaluates schedules in the database timezone (UTC), and Egypt moves between
-- UTC+2 and UTC+3. A daily UTC entry would drift by an hour twice a year, so the cron entry fires
-- hourly at :05 and the gate does the escalation work only during the Cairo hour in the flag
-- (settlement_sweeps_cairo_hour, default 9). Review finding 1: the hour is parsed defensively - the
-- flag is text, so a non-numeric or out-of-range value falls back to 9 instead of failing the cast
-- and taking the whole run down.
--
-- The cash warning and the direct-payment sweep inside the escalation sweep already run every 10
-- minutes from 530's direct-and-warning-sweep job, so the daily run repeats them; both are
-- idempotent. The escalation sweep is called as it stands rather than split, so there stays one
-- implementation of the suspension path.

-- One implementation of "suspend this captain for settlement": set the window, take the account,
-- tell him, and file the ops review. Both callers use it - the escalation sweep's suspension step
-- and the gated renewal of an expired hold - so a renewal cannot be quieter than a first suspension.
CREATE OR REPLACE FUNCTION public._settlement_suspend_captain(
  p_driver_id uuid, p_uid uuid, p_outstanding numeric, p_currency text,
  p_amount numeric, p_days integer)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_count integer := 0;
  v_locked uuid;
BEGIN
  -- The driver row is locked BEFORE the ride check, and that order is the whole point. accept_ride_request()
  -- takes the same row FOR UPDATE before it assigns anything, so the two serialise: if an acceptance is
  -- in flight, this waits for it and then sees the ride and defers; if this holds the lock first, the
  -- acceptance waits, and when it re-reads the row after the wait it finds the account offline. Checking
  -- before taking the lock would leave a window where a ride is assigned between the check and the
  -- suspension, which is the stranded-delivery bug again.
  SELECT d.id INTO v_locked FROM public.drivers d WHERE d.id = p_driver_id FOR UPDATE;
  IF v_locked IS NULL THEN
    RETURN 0;
  END IF;

  -- A captain holding a live ride is not suspended mid-delivery. 614's _driver_operational()
  -- blocks arrive, start and complete for a suspended account, and redispatch only re-offers rides
  -- that are still searching, so suspending here would strand the ride with the food already in the
  -- bag: nobody can finish it and nothing reassigns it. The suspension is deferred to the first fire
  -- after the ride closes; the hold is not created and the debt is not forgiven. 'matched' counts:
  -- the captain is assigned but has not arrived, and redispatch will not take it back.
  IF EXISTS (SELECT 1 FROM public.rides r
              WHERE r.driver_id = p_driver_id
                AND r.status IN ('matched','arrived','inTrip')) THEN
    RETURN 0;
  END IF;

  -- status goes to 'offline' as well as is_online: they are separate columns, and only status is what
  -- accept_ride_request() reads (drv.status IS DISTINCT FROM 'online' -> driver_ineligible). Leaving
  -- status alone let a suspended captain accept a new ride and then be unable to complete it, which is
  -- the same stranded delivery one step earlier. The status trigger syncs is_online from it.
  UPDATE public.drivers
     SET settlement_suspended_until = now() + make_interval(days => p_days),
         status = 'offline',
         is_online = false
   WHERE id = p_driver_id;
  UPDATE public.users
     SET account_status = 'suspended'
   WHERE id = p_uid
     AND account_status = 'active';

  INSERT INTO public.notifications (user_id, title, body, type, data, priority)
  VALUES (
    p_uid,
    'إيقاف مؤقت لمدة ' || p_days || ' أيام',
    'تم إيقاف حسابك ' || p_days || ' أيام لأن المديونية غير الموردة تجاوزت ' ||
      p_amount::text || ' جنيه. الإجمالي القائم: ' ||
      COALESCE(p_outstanding, 0)::text || ' جنيه. قم بالتوريد لاستعادة حسابك.',
    'settlement_suspension',
    jsonb_build_object('driver_id', p_driver_id,
                       'outstanding', p_outstanding,
                       'suspended_days', p_days),
    'high');
  v_count := v_count + 1;

  -- Ops audit trail (kept from previous behavior)
  IF NOT EXISTS (
    SELECT 1 FROM public.complaints c
     WHERE c.respondent_id = p_uid
       AND c.category = 'settlement_suspension_review'
       AND c.status IN ('pending','investigating','escalated','open')
  ) THEN
    INSERT INTO public.complaints
      (complainant_id, respondent_id, reporter_id, complaint_type, category,
       subject, description, status, priority)
    VALUES
      (p_uid, p_uid, p_uid,
       'driver', 'settlement_suspension_review',
       'إيقاف كابتن لتجاوز حد التسوية',
       'تم إيقاف الكابتن ' || p_days || ' أيام: مديونية غير موردة ' ||
         COALESCE(p_outstanding, 0)::text || ' جنيه (الحد: ' || p_amount::text || ').',
       'pending', 'urgent');
    v_count := v_count + 1;
  END IF;

  RETURN v_count;
END;
$function$;

REVOKE ALL ON FUNCTION public._settlement_suspend_captain(uuid, uuid, numeric, text, numeric, integer)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._settlement_suspend_captain(uuid, uuid, numeric, text, numeric, integer)
  TO postgres, service_role;

CREATE OR REPLACE FUNCTION public._settlement_expiry_recheck(p_renew boolean DEFAULT true)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_cfg public.platform_settings;
  v_driver RECORD;
  v_amount numeric;
  v_days integer;
  v_count integer := 0;
  v_prior text;
  v_status text;
BEGIN
  SELECT * INTO v_cfg FROM public._settlement_settings();
  v_amount := COALESCE(v_cfg.settlement_suspension_amount, 1500);
  v_days := COALESCE(v_cfg.settlement_suspension_days, 5);

  FOR v_driver IN
    SELECT d.id AS driver_id, d.user_id AS driver_uid, d.settlement_suspended_until,
           -- The threshold is an EGP figure and there is no FX source here, so the decision counts
           -- EGP obligations only. Summing across currencies made 500 EGP and 500 SAR read as 1000,
           -- which is a plausible wrong number rather than an error: a captain owing 500 EGP was
           -- renewed as if he owed 1000. Obligations in another currency still exist and still show
           -- in his messages; they do not move an EGP threshold until there is a rate to move it by.
           COALESCE((SELECT sum(o.amount) FROM public.driver_obligations o
                      WHERE o.driver_id = d.id AND o.status IN ('open','disputed')
                        AND o.owed_to = 'platform'
                        AND COALESCE(o.currency, 'EGP') = 'EGP'), 0) AS outstanding,
           'EGP'::text AS currency
      FROM public.drivers d
     WHERE d.settlement_suspended_until IS NOT NULL
       AND d.settlement_suspended_until <= now()
     ORDER BY d.id
  LOOP
    IF v_driver.outstanding > v_amount THEN
      -- Still over the threshold. Extending the window is punishment, so it only happens when the
      -- caller is allowed to punish; the ungated call passes false and leaves the hold as it is.
      IF p_renew THEN
        v_count := v_count + public._settlement_suspend_captain(
          v_driver.driver_id, v_driver.driver_uid, v_driver.outstanding,
          v_driver.currency, v_amount, v_days);
      END IF;
    ELSE
      -- The status is recomputed by the same function the Ops recompute path uses, not decided
      -- here. Two paths writing one state and only one of them reconciling is how an indefinite
      -- warning plus an expired settlement hold left a member suspended where they belong
      -- restricted: this branch used to clear the marker and then leave account_status alone
      -- whenever any active sanction existed, so 'restricted' was never reached.
      SELECT u.account_status INTO v_prior
        FROM public.users u WHERE u.id = v_driver.driver_uid;
      PERFORM public._enforce_member_status(v_driver.driver_uid);
      SELECT u.account_status INTO v_status
        FROM public.users u WHERE u.id = v_driver.driver_uid;

      -- The notice is built from the status the member actually ends up with, and it is only sent
      -- when that status is active. It says he can take orders again; a member who ends restricted
      -- cannot, so telling him he was restored would be a lie the sweep wrote itself.
      IF v_prior = 'suspended' AND v_status = 'active' THEN
        INSERT INTO public.notifications (user_id, title, body, type, data, priority)
        VALUES (
          v_driver.driver_uid,
          'تمت استعادة حسابك',
          'انتهت فترة الإيقاف ومديونيتك الحالية ' || v_driver.outstanding::text ||
            ' جنيه ضمن الحد المسموح. يمكنك استقبال الطلبات من جديد.',
          'settlement_reactivation',
          jsonb_build_object('driver_id', v_driver.driver_id,
                             'outstanding', v_driver.outstanding,
                             'account_status', v_status),
          'high');
        v_count := v_count + 1;
      END IF;

      -- The marker is cleared last, after the notice has been written. Clearing first and notifying
      -- second leaves nothing to retry from if the write fails.
      UPDATE public.drivers SET settlement_suspended_until = NULL WHERE id = v_driver.driver_id;
    END IF;
  END LOOP;

  RETURN v_count;
END;
$function$;

REVOKE ALL ON FUNCTION public._settlement_expiry_recheck(boolean) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._settlement_expiry_recheck(boolean) TO postgres, service_role;

CREATE OR REPLACE FUNCTION public._settlement_escalation_sweep()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_cfg public.platform_settings;
  ob RECORD;
  v_count integer := 0;
  v_driver RECORD;
  v_amount numeric;
  v_days integer;
BEGIN
  PERFORM set_config('app.escalation_rpc', 'true', true);
  SELECT * INTO v_cfg FROM public._settlement_settings();
  v_amount := COALESCE(v_cfg.settlement_suspension_amount, 1500);
  v_days := COALESCE(v_cfg.settlement_suspension_days, 5);

  -- 1) Overdue individual obligations -> ops complaint (unchanged behavior)
  FOR ob IN
    SELECT o.*, d.user_id AS driver_uid
      FROM public.driver_obligations o
      JOIN public.drivers d ON d.id = o.driver_id
     WHERE o.status = 'open'
       AND o.owed_to = 'platform'
       AND o.escalated_at IS NULL
       AND o.due_at + make_interval(hours => COALESCE(v_cfg.settlement_escalation_hours, 24)) < now()
  LOOP
    INSERT INTO public.complaints
      (order_id, ride_id, complainant_id, respondent_id, reporter_id,
       complaint_type, category, subject, description, status, priority)
    VALUES
      (ob.order_id, ob.ride_id, ob.driver_uid, ob.driver_uid, ob.driver_uid,
       'driver', 'settlement_overdue',
       'مديونية كاش متأخرة',
       'الكابتن متأخر عن توريد ' || ob.amount::text || ' ' || ob.currency ||
         ' (نوع: ' || ob.kind || '، مستحق لـ ' || ob.owed_to || ') منذ ' ||
         ob.due_at::date::text || '.',
       'pending', 'high');
    UPDATE public.driver_obligations SET escalated_at = now() WHERE id = ob.id;
    v_count := v_count + 1;
  END LOOP;

  -- 1b) Early cash warning (SPEC-17) lives in _cash_warning_sweep() so it can also run alone.
  v_count := v_count + public._cash_warning_sweep();

  -- 2) Outstanding > suspension amount -> auto-suspend 5 days. EGP only, for the reason spelled out
  --    in _settlement_expiry_recheck(): an EGP threshold compared against a cross-currency sum is a
  --    wrong number that looks right. Ordered by driver id so two sweeps that ever overlap take the
  --    driver row locks in the same order and cannot deadlock.
  FOR v_driver IN
    SELECT o.driver_id, d.user_id AS driver_uid,
           sum(o.amount) FILTER (WHERE o.status IN ('open','disputed')) AS outstanding,
           'EGP'::text AS currency
      FROM public.driver_obligations o
      JOIN public.drivers d ON d.id = o.driver_id
     WHERE o.status IN ('open','disputed')
       AND o.owed_to = 'platform'
       AND COALESCE(o.currency, 'EGP') = 'EGP'
     GROUP BY o.driver_id, d.user_id
    HAVING sum(o.amount) FILTER (WHERE o.status IN ('open','disputed')) > v_amount
     ORDER BY o.driver_id
  LOOP
    -- Skip if already suspended for settlement and still within the window
    IF EXISTS (
      SELECT 1 FROM public.drivers d
      WHERE d.id = v_driver.driver_id
        AND d.settlement_suspended_until IS NOT NULL
        AND d.settlement_suspended_until > now()
    ) THEN
      CONTINUE;
    END IF;

    v_count := v_count + public._settlement_suspend_captain(
      v_driver.driver_id, v_driver.driver_uid, v_driver.outstanding,
      v_driver.currency, v_amount, v_days);
  END LOOP;

  -- 3) Expiry re-check and reactivation live in _settlement_expiry_recheck(), so the recovery
  --    path stays available even when the 882 switch is off (882 review finding 3). This call
  --    allows renewal: the escalation sweep only runs behind the switch.
  v_count := v_count + public._settlement_expiry_recheck(true);

  -- 4) Direct payments: a customer-marked transfer the merchant has not answered inside the
  --    window becomes a dispute for the owner (owner decision 2026-11-30).
  v_count := v_count + public._direct_payment_sweep();

  RETURN v_count;
END;
$function$
;

CREATE OR REPLACE FUNCTION public._obligation_sweeps_daily()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_flags jsonb;
  v_switch text;
  v_hour_text text;
  v_hour integer;
  v_cairo integer;
  v_count integer := 0;
BEGIN
  -- Recovery first, and never gated: an expired suspension comes off whether the switch is on or
  -- off. Turning the punishment off must not leave anyone stuck in it. Renewal is NOT allowed here.
  v_count := public._settlement_expiry_recheck(false);

  SELECT COALESCE(feature_flags, '{}'::jsonb) INTO v_flags
    FROM public.platform_settings WHERE id = 'default';
  IF v_flags IS NULL THEN
    RETURN v_count;
  END IF;

  v_switch := lower(COALESCE(v_flags->>'settlement_sweeps_enabled', ''));
  IF v_switch NOT IN ('true', '1', 'on') THEN
    RETURN v_count;
  END IF;

  -- Punishment is gated, including the renewal of a hold that has already expired: a captain whose
  -- debt is still over the threshold gets a new window here, with the notice and the ops review.
  -- Every gated call sits in its own exception block, which plpgsql makes an implicit savepoint:
  -- a failure in any of them undoes that block only, so nothing downstream of a successful recovery
  -- can take the recovery back. Each failure is logged as a WARNING (the job log carries it) and the
  -- next hourly fire retries it. A durable record and a surface a person sees are 893's job.
  BEGIN
    v_count := v_count + public._settlement_expiry_recheck(true);
  EXCEPTION WHEN OTHERS THEN
    RAISE WARNING '882: the gated renewal failed and was skipped this fire: %', SQLERRM;
  END;

  -- Reminders: every hour the job fires. The due-soon rung lives inside a four hour window.
  BEGIN
    v_count := v_count + public._obligation_reminder_sweep();
  EXCEPTION WHEN OTHERS THEN
    RAISE WARNING '882: the reminder sweep failed and was skipped this fire: %', SQLERRM;
  END;

  -- Escalation: once per Cairo day, in the hour the flag names. A non-numeric or out-of-range value
  -- reads as 9 rather than failing the cast.
  v_hour_text := COALESCE(v_flags->>'settlement_sweeps_cairo_hour', '');
  v_hour := CASE WHEN v_hour_text ~ '^[0-9]{1,2}$' THEN v_hour_text::integer ELSE 9 END;
  IF v_hour < 0 OR v_hour > 23 THEN
    v_hour := 9;
  END IF;
  v_cairo := extract(hour FROM (now() AT TIME ZONE 'Africa/Cairo'))::integer;
  IF v_cairo = v_hour THEN
    BEGIN
      v_count := v_count + public._settlement_escalation_sweep();
    EXCEPTION WHEN OTHERS THEN
      RAISE WARNING '882: the escalation sweep failed and was skipped this fire: %', SQLERRM;
    END;
  END IF;

  RETURN v_count;
END;
$function$;

REVOKE ALL ON FUNCTION public._obligation_sweeps_daily() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._obligation_sweeps_daily() TO postgres, service_role;

-- Every function the timer calls runs as its own owner (they are SECURITY DEFINER), so each
-- caller's owner needs EXECUTE on each callee. CREATE OR REPLACE keeps the owner a function already
-- had, which is whoever applied the migration that created it, and 830, 879 and 882 need not have
-- been applied by the same role. The grants are therefore made to the owners of the two callers
-- rather than to a role assumed from the applying identity, and the escalation sweep's call to the
-- suspension helper is covered too: it was not, and a sweep whose owner lacked EXECUTE would have
-- errored every hour while its owner-visible work silently did not happen.
CREATE OR REPLACE FUNCTION public._settlement_grant_timer_callers()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_owner text;
  v_callee regprocedure;
  v_count integer := 0;
  v_missing text[];
BEGIN
  -- One owner at a time, and only the tree that owner's own scheduled function reaches. The gate and
  -- the escalation sweep need not share an owner, and an owner is not required to execute a function
  -- its own timer never calls.
  FOR v_owner IN
    SELECT DISTINCT pg_get_userbyid(proowner)
      FROM pg_proc
     WHERE oid IN ('public._obligation_sweeps_daily()'::regprocedure,
                   'public._settlement_escalation_sweep()'::regprocedure)
  LOOP
    v_missing := '{}';
    -- Everything that function reaches, found by walking the bodies instead of by memory. A written
    -- list is how _enforce_member_status, _settlement_settings and the money formatter stayed
    -- ungranted: the sweep owner runs each one, and a role that is neither postgres nor service_role
    -- would die on the first it touched - at 03:00, with nothing going red. The walk finds the next
    -- callee without anyone remembering it.
    FOR v_callee IN
      WITH RECURSIVE reach(oid) AS (
        SELECT p.oid FROM pg_proc p
         WHERE p.oid IN ('public._obligation_sweeps_daily()'::regprocedure,
                         'public._settlement_escalation_sweep()'::regprocedure)
           AND pg_get_userbyid(p.proowner) = v_owner
        UNION
        SELECT q.oid FROM reach r2
          JOIN pg_proc p2 ON p2.oid = r2.oid
          JOIN pg_proc q ON q.pronamespace = 'public'::regnamespace AND q.prokind = 'f'
                        AND pg_get_functiondef(p2.oid) ~ ('public\.' || q.proname || '\(')
      )
      SELECT q.oid::regprocedure FROM reach JOIN pg_proc q ON q.oid = reach.oid
    LOOP
      BEGIN
        EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO %I', v_callee, v_owner);
      EXCEPTION WHEN insufficient_privilege THEN
        -- Not this migration's to grant: it belongs to an older one, applied - possibly - by another
        -- role. The sweep owner still has to execute it, so either it already can, or this migration
        -- stops here, at deploy time, naming the function and the role. A timer that dies at 03:00
        -- with permission denied is worse than a deploy that refuses.
        IF NOT has_function_privilege(v_owner, v_callee, 'EXECUTE') THEN
          v_missing := v_missing || v_callee::text;
        END IF;
      END;
    END LOOP;
    IF cardinality(v_missing) > 0 THEN
      RAISE EXCEPTION '882: % owns a timer-called function but cannot execute %, and this migration does not own it to grant it. Apply the tree as the role that owns both, or grant it by hand.', v_owner, array_to_string(v_missing, ' | ');
    END IF;
    v_count := v_count + 1;
  END LOOP;
  RETURN v_count;
END;
$function$;

REVOKE ALL ON FUNCTION public._settlement_grant_timer_callers() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._settlement_grant_timer_callers() TO postgres, service_role;

-- Called here, and callable again after an owner change. It is a function rather than a DO block so
-- the test can move the functions to a second owner, show the check red, call this, and show it
-- green: a check that cannot go red is not a check. The test calls this same function, so deleting
-- one of the four grants above turns the test red.
DO $g$
BEGIN
  PERFORM public._settlement_grant_timer_callers();
END;
$g$;

-- The EGP-only threshold is a rule of this schema, so the table enforces it instead of every future
-- writer being expected to remember it. Both the renewal and the escalation count EGP obligations
-- only, because there is no FX source here; without this constraint, the day someone adds a writer
-- that passes 'SAR' the debt silently stops counting toward the threshold and a captain stops being
-- suspended - a behaviour change with no error anywhere. With it, that writer fails at the insert.
--
-- NOT VALID first, then validated. A plain ADD CONSTRAINT would abort this migration on a tree that
-- still holds a legacy non-EGP row, and the right answer to legacy data is to surface it, not to
-- block the deploy or relabel a debt silently (606 relabelled two label-only tables; a debt is not a
-- label). So the constraint is added, which binds every new insert and update immediately, and then
-- validated if the table is already clean. If it is not clean, this says so with the count and the
-- currencies it found, leaves the constraint binding new writes, and the legacy rows are an owner
-- decision.
-- The ADD and the VALIDATE run in one transaction, so the validate scan happens under the lock the
-- ADD took. On a large table that is a short block on writes; if the owner would rather not take it,
-- the constraint can stay NOT VALID and be validated later by hand.
DO $cur$
DECLARE
  v_bad integer;
  v_kinds text;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.driver_obligations'::regclass
                    AND conname = 'driver_obligations_currency_egp') THEN
    ALTER TABLE public.driver_obligations
      ADD CONSTRAINT driver_obligations_currency_egp CHECK (currency = 'EGP') NOT VALID;
  END IF;

  SELECT count(*), string_agg(DISTINCT currency, ', ' ORDER BY currency)
    INTO v_bad, v_kinds
    FROM public.driver_obligations WHERE currency IS DISTINCT FROM 'EGP';

  IF v_bad = 0 THEN
    ALTER TABLE public.driver_obligations VALIDATE CONSTRAINT driver_obligations_currency_egp;
  ELSE
    RAISE WARNING '882: % driver_obligation row(s) carry a currency other than EGP (%); the constraint binds new writes and is left NOT VALID - those rows are an owner decision',
      v_bad, v_kinds;
  END IF;
END;
$cur$;

DO $cron$
BEGIN
  PERFORM cron.unschedule(jobid) FROM cron.job WHERE jobname = 'settlement-obligation-sweeps';
  PERFORM cron.schedule('settlement-obligation-sweeps', '5 * * * *',
                        $cmd$SELECT public._obligation_sweeps_daily()$cmd$);
END;
$cron$;
