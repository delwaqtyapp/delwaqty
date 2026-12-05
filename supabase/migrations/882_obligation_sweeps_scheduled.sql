-- 882: put the obligation sweeps on a timer, behind a switch that ships OFF.
--
-- 879 moved the reminder ladder out of get_my_obligations() into _obligation_reminder_sweep().
-- 530 deliberately left _settlement_escalation_sweep() unscheduled, because that half suspends
-- captains. Neither has ever run in production: the only caller of the escalation sweep was
-- get_my_obligations(), and the app has no call site for that RPC. So no captain has ever
-- received any of these messages, and the Arabic a captain would get has never been in a real
-- inbox. That is why this migration arms both sweeps but does not switch them on.
--
-- Switch: platform_settings.feature_flags->>'settlement_sweeps_enabled'. Anything other than
-- 'true', '1' or 'on' - including a missing key or a typo - leaves the sweeps off. 442's
-- guard_platform_settings_owner_fields already refuses a feature_flags change from any identity
-- that is not the platform owner, so only the owner can turn this on.
-- The Cairo hour is tunable with 'settlement_sweeps_cairo_hour' (0-23, default 9); an
-- out-of-range value falls back to 9.
--
-- Timing. pg_cron evaluates schedules in the database timezone (UTC), and Egypt switches between
-- UTC+2 and UTC+3. A daily UTC entry would drift by an hour twice a year, so the cron entry fires
-- hourly at :05 and the gate function does work only during the Cairo hour named above. One run
-- per Cairo day, at a fixed local hour, in both halves of the year.
--
-- What runs when the switch is on, in order:
--   1. _obligation_reminder_sweep(): the 4-hours-before and the overdue reminder, one notice per
--      rung per obligation (879).
--   2. _settlement_escalation_sweep(): an ops complaint per overdue platform-owed obligation, the
--      cash warning, suspension of a captain whose open platform debt passes
--      settlement_suspension_amount, the expiry re-check with reactivation, and
--      _direct_payment_sweep().
-- The cash warning and the direct-payment sweep already run every 10 minutes from 530's
-- direct-and-warning-sweep job, so the daily run repeats them. Both are idempotent and the repeat
-- is harmless. The escalation sweep is called as it stands rather than split, so there stays one
-- implementation of the suspension path.
--
-- Rollback: supabase/rollback/882_obligation_sweeps_scheduled_rollback.sql unschedules the job and
-- drops the gate function.

CREATE OR REPLACE FUNCTION public._obligation_sweeps_daily()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_flags jsonb;
  v_switch text;
  v_hour integer;
  v_cairo integer;
BEGIN
  SELECT COALESCE(feature_flags, '{}'::jsonb) INTO v_flags
    FROM public.platform_settings WHERE id = 'default';
  IF v_flags IS NULL THEN
    RETURN 0;
  END IF;

  v_switch := lower(COALESCE(v_flags->>'settlement_sweeps_enabled', ''));
  IF v_switch NOT IN ('true', '1', 'on') THEN
    RETURN 0;
  END IF;

  v_hour := COALESCE((v_flags->>'settlement_sweeps_cairo_hour')::integer, 9);
  IF v_hour < 0 OR v_hour > 23 THEN
    v_hour := 9;
  END IF;
  v_cairo := extract(hour FROM (now() AT TIME ZONE 'Africa/Cairo'))::integer;
  IF v_cairo <> v_hour THEN
    RETURN 0;
  END IF;

  RETURN public._obligation_reminder_sweep() + public._settlement_escalation_sweep();
END;
$function$;

REVOKE ALL ON FUNCTION public._obligation_sweeps_daily() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._obligation_sweeps_daily() TO postgres, service_role;

DO $cron$
BEGIN
  PERFORM cron.unschedule(jobid) FROM cron.job WHERE jobname = 'settlement-obligation-sweeps';
  PERFORM cron.schedule('settlement-obligation-sweeps', '5 * * * *',
                        $cmd$SELECT public._obligation_sweeps_daily()$cmd$);
END;
$cron$;
