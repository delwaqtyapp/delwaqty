-- 1225: the captain obligation reminder ladder gets its timer.
--
-- THE DEFECT. 879_driver_obligations_code_hidden.sql:75 defines
-- public._obligation_reminder_sweep(), the ladder that warns a captain four hours before a cash
-- obligation falls due and again once it is overdue, and inserts the notifications. Nothing in the
-- tree calls it and nothing schedules it: the only caller is its own test, at
-- supabase/tests/879_driver_obligations_code_hidden_test.sql:112,116,119. The captain is never
-- warned that his window is closing and never told that it has passed. The money is not lost -
-- the accept gate parks the assignment and he can remit and then accept the batch he still holds -
-- but nothing tells him to, so the only recovery is a person noticing. A rung nothing calls is a
-- rung that never fires, which is the sentence 1174's own comment uses about the rung it scheduled.
--
-- WHAT THIS FILE IS. One job registration, every 15 minutes, and nothing else. The function is not
-- touched: 879 installs it SECURITY DEFINER with a pinned search_path and grants it to postgres and
-- service_role only, which is what a pg_cron job runs as.
--
-- NO cron.unschedule BEFORE THE SCHEDULE, deliberately. cron.schedule(jobname, ...) replaces an
-- existing job in place and keeps its jobid; unschedule-then-schedule deletes the row and inserts a
-- new jobid, and cron.job_run_details has no foreign key to cron.job, so the earlier run rows stop
-- joining to anything. That is an active-looking job with an empty history that never runs, which
-- is the shape tool/check_cron_reschedule.py was written from and the reason 1174 registers its job
-- the same way. On a fresh database the name does not exist and there is nothing to remove; on a
-- re-apply the existing row is updated, which is what an idempotent registration means.
--
-- NO EXCEPTION HANDLER AROUND IT, also deliberately. 749 wraps its registration in a handler that
-- turns a missing pg_cron into a NOTICE, and the cost of that shape is a migration that reports
-- success on a database where nothing was scheduled. 000_baseline.sql:26 creates the extension
-- (CREATE EXTENSION IF NOT EXISTS pg_cron WITH SCHEMA pg_catalog), so any database built from this
-- tree has it; if one does not, this file must fail and say so rather than leave the ladder dark.
--
-- WHY 15 MINUTES. The earliest rung opens a four-hour window and the other fires on a deadline
-- that has already passed, so the useful resolution is "soon after the threshold, once". Fifteen
-- minutes bounds the delay at a quarter of an hour for four runs an hour of one indexed scan over
-- open obligations; five minutes would triple the runs for a warning that arrives no sooner in any
-- way a captain would notice. The sweep is idempotent by construction: each rung stamps
-- reminded_due_soon_at or reminded_overdue_at and never selects a row that already carries one, so
-- a repeated or missed tick costs a scan, not a duplicate notification.
--
-- THE SWEEP IS ALSO FIXED HERE, because a matching-head review of this file found it could remind a
-- captain about an obligation that had already been paid. The 879 body selects an open obligation,
-- inserts the notification from that snapshot, then stamps reminded_due_soon_at by id - no lock between
-- them, so a settlement committing in the middle produces a high-priority reminder for money that is no
-- longer owed. The replacement below locks each row before writing its reminder (FOR UPDATE OF o SKIP
-- LOCKED, so a concurrent run skips rather than blocks) and rechecks status at the stamp, counting only
-- rows it actually stamped. The body is replaced WHOLE rather than line-patched, guarded on counts of
-- three anchors 879's body carries - 879 defines this function once, plainly, with no EXECUTE replace().
--
-- WHAT THIS FILE DOES NOT DO. The merchant side of the same finding - a merchant is never told that
-- a captain is holding an unaccepted assignment - has no rung to schedule: no function in the tree
-- computes it, so there is nothing here to call. Scheduling a function that does not exist would be
-- the same defect with a timer in front of it.
--
-- Rollback: rollback/1225_obligation_reminder_sweep_scheduled_rollback.sql.

DO $sweep$
DECLARE
  v_def text;
  v_a int;
  v_b int;
  v_c int;
BEGIN
  SELECT pg_get_functiondef(p.oid) INTO v_def
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = '_obligation_reminder_sweep';
  IF v_def IS NULL THEN
    RAISE EXCEPTION '1225: public._obligation_reminder_sweep() does not exist; nothing to fix';
  END IF;

  IF position('FOR UPDATE OF o SKIP LOCKED' IN v_def) > 0 THEN
    RAISE NOTICE '1225: _obligation_reminder_sweep() already locks the row it reminds about, skipped';
  ELSE
    v_a := (length(v_def) - length(replace(v_def, 'o.reminded_due_soon_at IS NULL', ''))) / length('o.reminded_due_soon_at IS NULL');
    v_b := (length(v_def) - length(replace(v_def, 'o.reminded_overdue_at IS NULL', ''))) / length('o.reminded_overdue_at IS NULL');
    v_c := (length(v_def) - length(replace(v_def, 'v_count := v_count + 1;', ''))) / length('v_count := v_count + 1;');
    IF v_a <> 1 OR v_b <> 1 OR v_c <> 2 THEN
      RAISE EXCEPTION '1225: the live _obligation_reminder_sweep() is neither 879''s body nor this file''s, so it is not overwritten. Anchors: due-soon=% (want 1), overdue=% (want 1), counter=% (want 2)', v_a, v_b, v_c;
    END IF;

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
  FOR ob IN
    SELECT o.*, d.user_id AS driver_uid
      FROM public.driver_obligations o
      JOIN public.drivers d ON d.id = o.driver_id
     WHERE o.status = 'open'
       AND o.due_at - interval '4 hours' < now() AND o.reminded_due_soon_at IS NULL
       AND o.due_at > now() AND d.user_id IS NOT NULL
     FOR UPDATE OF o SKIP LOCKED
  LOOP
    INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
    VALUES (ob.driver_uid, 'تذكير بتسوية كاش',
            'فاضل أقل من ٤ ساعات على استحقاق توريد ' || ob.amount::text || ' ' || ob.currency || '.',
            'settlement', jsonb_build_object('obligation_id', ob.id), true);
    UPDATE public.driver_obligations SET reminded_due_soon_at = now()
     WHERE id = ob.id AND status = 'open' AND reminded_due_soon_at IS NULL;
    IF FOUND THEN
      v_count := v_count + 1;
    END IF;
  END LOOP;

  FOR ob IN
    SELECT o.*, d.user_id AS driver_uid
      FROM public.driver_obligations o
      JOIN public.drivers d ON d.id = o.driver_id
     WHERE o.status = 'open'
       AND o.due_at < now() AND o.reminded_overdue_at IS NULL AND d.user_id IS NOT NULL
     FOR UPDATE OF o SKIP LOCKED
  LOOP
    INSERT INTO public.notifications (user_id, title, body, type, data, send_push, priority)
    VALUES (ob.driver_uid, 'مديونية متأخرة',
            'عدّى ميعاد توريد ' || ob.amount::text || ' ' || ob.currency ||
              '. سددها عشان تفضل قادر تاخد طلبات كاش.',
            'settlement', jsonb_build_object('obligation_id', ob.id), true, 'high');
    UPDATE public.driver_obligations SET reminded_overdue_at = now()
     WHERE id = ob.id AND status = 'open' AND reminded_overdue_at IS NULL;
    IF FOUND THEN
      v_count := v_count + 1;
    END IF;
  END LOOP;
  RETURN v_count;
END;
$function$
$body$;

    SELECT pg_get_functiondef(p.oid) INTO v_def
      FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public' AND p.proname = '_obligation_reminder_sweep';
    IF position('FOR UPDATE OF o SKIP LOCKED' IN v_def) = 0 THEN
      RAISE EXCEPTION '1225: the sweep still does not lock after the replacement';
    END IF;
    RAISE NOTICE '1225: the sweep now locks each obligation before writing its reminder and rechecks status at the stamp';
  END IF;
END
$sweep$;

DO $cron$
DECLARE
  v_cnt int;
  v_sched text;
  v_cmd text;
BEGIN
  PERFORM cron.schedule('obligation-reminder-sweep', '*/15 * * * *',
                        $cmd$SELECT public._obligation_reminder_sweep()$cmd$);

  SELECT count(*) INTO v_cnt FROM cron.job WHERE jobname = 'obligation-reminder-sweep';
  IF v_cnt <> 1 THEN
    RAISE EXCEPTION '1225: cron.job carries % rows named obligation-reminder-sweep after registration, expected exactly one', v_cnt;
  END IF;

  SELECT "schedule", command INTO v_sched, v_cmd
    FROM cron.job WHERE jobname = 'obligation-reminder-sweep';
  IF v_sched <> '*/15 * * * *' THEN
    RAISE EXCEPTION '1225: obligation-reminder-sweep registered with schedule %, expected */15 * * * *', v_sched;
  END IF;
  IF v_cmd NOT LIKE '%public._obligation_reminder_sweep%' THEN
    RAISE EXCEPTION '1225: obligation-reminder-sweep registered with command %, which does not call public._obligation_reminder_sweep', v_cmd;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'obligation-reminder-sweep' AND active) THEN
    RAISE EXCEPTION '1225: obligation-reminder-sweep is registered but not active, so the ladder still never fires';
  END IF;

  RAISE NOTICE '1225: obligation-reminder-sweep scheduled every 15 minutes calling public._obligation_reminder_sweep()';
END
$cron$;
