-- Rollback for 882: unschedule the job and drop the gate. The switch key is left in
-- platform_settings.feature_flags; nothing reads it once the function is gone, and a re-apply
-- finds it exactly as the owner left it.
--
-- public._settlement_expiry_recheck() is deliberately left in place: 882's _settlement_escalation_sweep
-- calls it in place of the inline step it had in 830, and it does exactly what that step did. Dropping
-- it here would leave the escalation sweep calling a missing function. With the gate gone nothing
-- schedules it, so the database behaves as it did before 882: the escalation sweep runs only on its
-- on-demand path, and the 10-minute direct-and-warning-sweep is untouched.
DO $cron$
BEGIN
  PERFORM cron.unschedule(jobid) FROM cron.job WHERE jobname = 'settlement-obligation-sweeps';
END;
$cron$;
DROP FUNCTION IF EXISTS public._obligation_sweeps_daily();
