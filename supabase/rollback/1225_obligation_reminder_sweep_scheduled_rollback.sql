-- Rollback for 1225: remove the obligation-reminder-sweep job.
--
-- What it undoes, and only that: the registration. The function 879 installs is left alone, because
-- 879 owns it and removing it is 879's rollback, not this one.
--
-- It counts before it removes and counts again afterwards, so a rollback that removed nothing and
-- one that removed the wrong number of rows both refuse instead of reporting success. A missing job
-- is not a failure: a database where 1225 never ran has nothing to undo, and saying so is the
-- truthful outcome.
--
-- cron.job_run_details keeps the run history of the removed jobid; pg_cron does not delete those
-- rows with the job, and this rollback does not either.
--
-- No top-level BEGIN/COMMIT: the runner wraps the batch.

DO $revert$
DECLARE
  v_cnt int;
BEGIN
  SELECT count(*) INTO v_cnt FROM cron.job WHERE jobname = 'obligation-reminder-sweep';
  IF v_cnt = 0 THEN
    RAISE NOTICE '1225 rollback: no obligation-reminder-sweep job to remove';
    RETURN;
  END IF;
  IF v_cnt > 1 THEN
    RAISE EXCEPTION '1225 rollback: cron.job carries % rows named obligation-reminder-sweep, expected at most one. Nothing removed.', v_cnt;
  END IF;

  PERFORM cron.unschedule(jobid) FROM cron.job WHERE jobname = 'obligation-reminder-sweep';

  SELECT count(*) INTO v_cnt FROM cron.job WHERE jobname = 'obligation-reminder-sweep';
  IF v_cnt <> 0 THEN
    RAISE EXCEPTION '1225 rollback: obligation-reminder-sweep is still registered after unschedule';
  END IF;

  RAISE NOTICE '1225 rollback: obligation-reminder-sweep removed';
END
$revert$;
