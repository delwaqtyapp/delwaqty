-- 530: run the direct-payment and early-warning sweeps on a timer. Needs 529.
-- Only the parts that do not suspend anyone: direct payment reconcile, overdue fee dues notice,
-- confirmation-timeout dispute (all in _direct_payment_sweep) and the SPEC-17 cash warning
-- (_cash_warning_sweep). Complaints, automatic suspension and reactivation stay in
-- _settlement_escalation_sweep on its existing on-demand path and are NOT scheduled here.
CREATE OR REPLACE FUNCTION public._direct_and_warning_sweep()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  RETURN public._direct_payment_sweep() + public._cash_warning_sweep();
END;
$function$;
REVOKE ALL ON FUNCTION public._direct_and_warning_sweep() FROM PUBLIC, anon, authenticated;

DO $cron$
BEGIN
  PERFORM cron.unschedule(jobid) FROM cron.job WHERE jobname = 'direct-and-warning-sweep';
  PERFORM cron.schedule('direct-and-warning-sweep', '*/10 * * * *', $cmd$SELECT public._direct_and_warning_sweep()$cmd$);
END;
$cron$;
