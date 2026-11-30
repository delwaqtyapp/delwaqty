DO $cron$
BEGIN
  PERFORM cron.unschedule(jobid) FROM cron.job WHERE jobname = 'direct-and-warning-sweep';
END;
$cron$;
DROP FUNCTION IF EXISTS public._direct_and_warning_sweep();
