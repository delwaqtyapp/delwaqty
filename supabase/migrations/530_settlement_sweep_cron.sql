-- 530: run the settlement escalation sweep on a schedule. Needs 529.
-- Until now the sweep only ran when something else called it, so the direct payment timeout
-- dispute, the overdue fee due notice and the early cash warning could wait indefinitely.
-- One job, every 10 minutes, calls the existing function; nothing else changes.
DO $cron$
BEGIN
  PERFORM cron.unschedule(jobid) FROM cron.job WHERE jobname = 'settlement-escalation-sweep';
  PERFORM cron.schedule('settlement-escalation-sweep', '*/10 * * * *', $cmd$SELECT public._settlement_escalation_sweep()$cmd$);
END;
$cron$;
