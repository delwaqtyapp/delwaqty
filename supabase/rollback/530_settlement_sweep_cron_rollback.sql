DO $cron$
BEGIN
  PERFORM cron.unschedule(jobid) FROM cron.job WHERE jobname = 'settlement-escalation-sweep';
END;
$cron$;
