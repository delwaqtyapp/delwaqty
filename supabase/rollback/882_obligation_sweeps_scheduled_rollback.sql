-- Rollback for 882: unschedule the job and drop the gate. The switch key is left in
-- platform_settings.feature_flags; nothing reads it once the function is gone, and a re-apply
-- finds it exactly as the owner left it.
DO $cron$
BEGIN
  PERFORM cron.unschedule(jobid) FROM cron.job WHERE jobname = 'settlement-obligation-sweeps';
END;
$cron$;
DROP FUNCTION IF EXISTS public._obligation_sweeps_daily();
