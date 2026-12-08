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

-- 1225 replaces 879's _obligation_reminder_sweep() body with a locking version, so undoing 1225 has to
-- put 879's body back. This restores it verbatim, and only when the locking version is what is live: on
-- a database where the sweep was never replaced this is a no-op rather than a downgrade.
DO $restore$
DECLARE
  v_def text;
BEGIN
  SELECT pg_get_functiondef(p.oid) INTO v_def
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = '_obligation_reminder_sweep';
  IF v_def IS NULL THEN
    RAISE NOTICE '1225 rollback: the sweep is absent, nothing to restore';
  ELSIF position('FOR UPDATE OF o SKIP LOCKED' IN v_def) = 0 THEN
    RAISE NOTICE '1225 rollback: the sweep is not the locking version, left alone';
  ELSE
    EXECUTE $body$
CREATE OR REPLACE FUNCTION public._obligation_reminder_sweep()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  ob RECORD;
  v_count integer := 0;
BEGIN
  -- 4h before due, once.
  FOR ob IN
    SELECT o.*, d.user_id AS driver_uid
      FROM public.driver_obligations o
      JOIN public.drivers d ON d.id = o.driver_id
     WHERE o.status = 'open'
       AND o.due_at - interval '4 hours' < now() AND o.reminded_due_soon_at IS NULL
       AND o.due_at > now() AND d.user_id IS NOT NULL
  LOOP
    INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
    VALUES (ob.driver_uid, 'تذكير بتسوية كاش',
            'فاضل أقل من ٤ ساعات على استحقاق توريد ' || ob.amount::text || ' ' || ob.currency || '.',
            'settlement', jsonb_build_object('obligation_id', ob.id), true);
    UPDATE public.driver_obligations SET reminded_due_soon_at = now() WHERE id = ob.id;
    v_count := v_count + 1;
  END LOOP;

  -- overdue, once.
  FOR ob IN
    SELECT o.*, d.user_id AS driver_uid
      FROM public.driver_obligations o
      JOIN public.drivers d ON d.id = o.driver_id
     WHERE o.status = 'open'
       AND o.due_at < now() AND o.reminded_overdue_at IS NULL AND d.user_id IS NOT NULL
  LOOP
    INSERT INTO public.notifications (user_id, title, body, type, data, send_push, priority)
    VALUES (ob.driver_uid, 'مديونية متأخرة',
            'عدّى ميعاد توريد ' || ob.amount::text || ' ' || ob.currency ||
              '. سددها عشان تفضل قادر تاخد طلبات كاش.',
            'settlement', jsonb_build_object('obligation_id', ob.id), true, 'high');
    UPDATE public.driver_obligations SET reminded_overdue_at = now() WHERE id = ob.id;
    v_count := v_count + 1;
  END LOOP;
  RETURN v_count;
END;
$function$;
$body$;
  END IF;
END
$restore$;
