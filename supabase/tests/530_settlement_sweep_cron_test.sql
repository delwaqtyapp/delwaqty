-- Run after 529. The job exists, is active, every 10 minutes, and calls only the sweep.
BEGIN;
DO $$
BEGIN
  IF (SELECT count(*) FROM cron.job WHERE jobname = 'settlement-escalation-sweep') <> 1 THEN RAISE EXCEPTION 'job missing or duplicated'; END IF;
  IF NOT EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'settlement-escalation-sweep' AND active
                  AND schedule = '*/10 * * * *' AND command = 'SELECT public._settlement_escalation_sweep()') THEN
    RAISE EXCEPTION 'job definition wrong';
  END IF;
END $$;
ROLLBACK;
