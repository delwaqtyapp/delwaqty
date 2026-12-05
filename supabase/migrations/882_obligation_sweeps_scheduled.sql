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
--   1. _settlement_expiry_recheck(): NOT gated. A captain whose suspension has expired gets his
--      account back whether or not the switch is on, and whether or not the escalation sweep is
--      running. Review finding 3: a switch that stops recovery as well as punishment is a switch
--      nobody dares flip, and this one takes accounts away.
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

CREATE OR REPLACE FUNCTION public._settlement_expiry_recheck()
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
  v_restored integer;
BEGIN
  SELECT * INTO v_cfg FROM public._settlement_settings();
  v_amount := COALESCE(v_cfg.settlement_suspension_amount, 1500);
  v_days := COALESCE(v_cfg.settlement_suspension_days, 5);

  FOR v_driver IN
    SELECT d.id AS driver_id, d.user_id AS driver_uid, d.settlement_suspended_until,
           COALESCE((SELECT sum(o.amount) FROM public.driver_obligations o
                      WHERE o.driver_id = d.id AND o.status IN ('open','disputed')
                        AND o.owed_to = 'platform'), 0) AS outstanding
      FROM public.drivers d
     WHERE d.settlement_suspended_until IS NOT NULL
       AND d.settlement_suspended_until <= now()
  LOOP
    IF v_driver.outstanding > v_amount THEN
      UPDATE public.drivers
         SET settlement_suspended_until = now() + make_interval(days => v_days)
       WHERE id = v_driver.driver_id;
      v_count := v_count + 1;
    ELSE
      UPDATE public.drivers SET settlement_suspended_until = NULL WHERE id = v_driver.driver_id;
      -- Restore the account only when nothing else is holding it, and announce a restoration only
      -- when this call actually made one (882 review finding 4). An active sanction leaves the
      -- account where it is, and then nobody is told he is back.
      UPDATE public.users
         SET account_status = 'active'
       WHERE id = v_driver.driver_uid
         AND account_status = 'suspended'
         AND NOT EXISTS (
           SELECT 1 FROM public.sanctions s
            WHERE s.target_user_id = v_driver.driver_uid
              AND s.is_active);
      GET DIAGNOSTICS v_restored = ROW_COUNT;
      IF v_restored > 0 THEN
        INSERT INTO public.notifications (user_id, title, body, type, data, priority)
        VALUES (
          v_driver.driver_uid,
          'تمت استعادة حسابك',
          'انتهت فترة الإيقاف ومديونيتك الحالية ' || v_driver.outstanding::text ||
            ' جنيه ضمن الحد المسموح. يمكنك استقبال الطلبات من جديد.',
          'settlement_reactivation',
          jsonb_build_object('driver_id', v_driver.driver_id,
                             'outstanding', v_driver.outstanding),
          'high');
        v_count := v_count + 1;
      END IF;
    END IF;
  END LOOP;

  RETURN v_count;
END;
$function$;

REVOKE ALL ON FUNCTION public._settlement_expiry_recheck() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._settlement_expiry_recheck() TO postgres, service_role;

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

  -- 2) Outstanding > suspension amount -> auto-suspend 5 days
  FOR v_driver IN
    SELECT o.driver_id, d.user_id AS driver_uid,
           sum(o.amount) FILTER (WHERE o.status IN ('open','disputed')) AS outstanding
      FROM public.driver_obligations o
      JOIN public.drivers d ON d.id = o.driver_id
     WHERE o.status IN ('open','disputed')
       AND o.owed_to = 'platform'
     GROUP BY o.driver_id, d.user_id
    HAVING sum(o.amount) FILTER (WHERE o.status IN ('open','disputed')) > v_amount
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

    UPDATE public.drivers
       SET settlement_suspended_until = now() + make_interval(days => v_days),
           is_online = false
     WHERE id = v_driver.driver_id;
    UPDATE public.users
       SET account_status = 'suspended'
     WHERE id = v_driver.driver_uid
       AND account_status = 'active';

    INSERT INTO public.notifications (user_id, title, body, type, data, priority)
    VALUES (
      v_driver.driver_uid,
      'إيقاف مؤقت لمدة ' || v_days || ' أيام',
      'تم إيقاف حسابك ' || v_days || ' أيام لأن المديونية غير الموردة تجاوزت ' ||
        v_amount::text || ' جنيه. الإجمالي القائم: ' ||
        COALESCE(v_driver.outstanding,0)::text || ' جنيه. قم بالتوريد لاستعادة حسابك.',
      'settlement_suspension',
      jsonb_build_object('driver_id', v_driver.driver_id,
                         'outstanding', v_driver.outstanding,
                         'suspended_days', v_days),
      'high');
    v_count := v_count + 1;

    -- Ops audit trail (kept from previous behavior)
    IF NOT EXISTS (
      SELECT 1 FROM public.complaints c
       WHERE c.respondent_id = v_driver.driver_uid
         AND c.category = 'settlement_suspension_review'
         AND c.status IN ('pending','investigating','escalated','open')
    ) THEN
      INSERT INTO public.complaints
        (complainant_id, respondent_id, reporter_id, complaint_type, category,
         subject, description, status, priority)
      VALUES
        (v_driver.driver_uid, v_driver.driver_uid, v_driver.driver_uid,
         'driver', 'settlement_suspension_review',
         'إيقاف كابتن لتجاوز حد التسوية',
         'تم إيقاف الكابتن ' || v_days || ' أيام: مديونية غير موردة ' ||
           COALESCE(v_driver.outstanding,0)::text || ' جنيه (الحد: ' || v_amount::text || ').',
         'pending', 'urgent');
      v_count := v_count + 1;
    END IF;
  END LOOP;

  -- 3) Expiry re-check and reactivation live in _settlement_expiry_recheck(), so the recovery
  --    path stays available even when the 882 switch is off (882 review finding 3).
  v_count := v_count + public._settlement_expiry_recheck();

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
  -- off. Turning the punishment off must not leave anyone stuck in it.
  v_count := public._settlement_expiry_recheck();

  SELECT COALESCE(feature_flags, '{}'::jsonb) INTO v_flags
    FROM public.platform_settings WHERE id = 'default';
  IF v_flags IS NULL THEN
    RETURN v_count;
  END IF;

  v_switch := lower(COALESCE(v_flags->>'settlement_sweeps_enabled', ''));
  IF v_switch NOT IN ('true', '1', 'on') THEN
    RETURN v_count;
  END IF;

  -- Reminders: every hour the job fires. The due-soon rung lives inside a four hour window.
  v_count := v_count + public._obligation_reminder_sweep();

  -- Escalation: once per Cairo day, in the hour the flag names. A non-numeric or out-of-range value
  -- reads as 9 rather than failing the cast.
  v_hour_text := COALESCE(v_flags->>'settlement_sweeps_cairo_hour', '');
  v_hour := CASE WHEN v_hour_text ~ '^[0-9]{1,2}$' THEN v_hour_text::integer ELSE 9 END;
  IF v_hour < 0 OR v_hour > 23 THEN
    v_hour := 9;
  END IF;
  v_cairo := extract(hour FROM (now() AT TIME ZONE 'Africa/Cairo'))::integer;
  IF v_cairo = v_hour THEN
    v_count := v_count + public._settlement_escalation_sweep();
  END IF;

  RETURN v_count;
END;
$function$;

REVOKE ALL ON FUNCTION public._obligation_sweeps_daily() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._obligation_sweeps_daily() TO postgres, service_role;

-- _settlement_escalation_sweep() calls the re-check and runs as its own owner, so that owner needs
-- EXECUTE on it. CREATE OR REPLACE keeps the owner the function already had, which is whoever
-- applied 830, so the grant is made to that role rather than assumed.
DO $grant$
DECLARE
  v_owner text;
BEGIN
  SELECT pg_get_userbyid(proowner) INTO v_owner
    FROM pg_proc WHERE oid = 'public._settlement_escalation_sweep()'::regprocedure;
  IF v_owner IS NOT NULL THEN
    EXECUTE format('GRANT EXECUTE ON FUNCTION public._settlement_expiry_recheck() TO %I', v_owner);
  END IF;
END;
$grant$;

DO $cron$
BEGIN
  PERFORM cron.unschedule(jobid) FROM cron.job WHERE jobname = 'settlement-obligation-sweeps';
  PERFORM cron.schedule('settlement-obligation-sweeps', '5 * * * *',
                        $cmd$SELECT public._obligation_sweeps_daily()$cmd$);
END;
$cron$;
