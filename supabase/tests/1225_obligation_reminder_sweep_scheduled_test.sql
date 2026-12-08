-- Run after 1225. Two halves, and the second is the one that matters: the job is registered and
-- active on the right schedule calling the right function, and the ladder actually tells a captain
-- once - not twice - for each rung.
--
-- The refusal is what the assertions are for. A registration that exists but is inactive, a
-- schedule that drifted, a command that calls something else, a sweep that fires twice and
-- duplicates a notification, or a sweep that fires nothing at all: each one raises here instead of
-- passing quietly, which is the whole point of a rung with a timer in front of it.
BEGIN;
DO $$
DECLARE
  u  uuid := gen_random_uuid();
  dr uuid := gen_random_uuid();
  v_soon    uuid := gen_random_uuid();
  v_overdue uuid := gen_random_uuid();
  v_n int;
  v_sched text;
  v_cmd text;
  v_active boolean;
BEGIN
  -- 1. The registration.
  SELECT count(*) INTO v_n FROM cron.job WHERE jobname = 'obligation-reminder-sweep';
  IF v_n <> 1 THEN
    RAISE EXCEPTION 'expected exactly one obligation-reminder-sweep job, found %', v_n;
  END IF;
  SELECT "schedule", command, active INTO v_sched, v_cmd, v_active
    FROM cron.job WHERE jobname = 'obligation-reminder-sweep';
  IF v_sched <> '*/15 * * * *' THEN
    RAISE EXCEPTION 'obligation-reminder-sweep runs on %, expected */15 * * * *', v_sched;
  END IF;
  IF v_cmd NOT LIKE '%public._obligation_reminder_sweep%' THEN
    RAISE EXCEPTION 'obligation-reminder-sweep calls %, which is not public._obligation_reminder_sweep', v_cmd;
  END IF;
  IF NOT v_active THEN
    RAISE EXCEPTION 'obligation-reminder-sweep is registered but inactive, so the ladder still never fires';
  END IF;
  IF (SELECT count(*) FROM cron.job WHERE command ILIKE '%_obligation_reminder_sweep%') <> 1 THEN
    RAISE EXCEPTION 'more than one job calls _obligation_reminder_sweep, so a captain could be told twice';
  END IF;
  IF has_function_privilege('authenticated', 'public._obligation_reminder_sweep()', 'EXECUTE')
     OR has_function_privilege('anon', 'public._obligation_reminder_sweep()', 'EXECUTE') THEN
    RAISE EXCEPTION '_obligation_reminder_sweep is executable by a client';
  END IF;

  -- 2. The ladder, on a captain with one obligation due in three hours and one already overdue.
  INSERT INTO auth.users(id, email) VALUES (u, u::text || '@example.invalid');
  INSERT INTO public.users(id, email, role, full_name, phone)
    VALUES (u, u::text || '@example.invalid', 'customer', 'Reminder Fixture', '+201000999211')
    ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.drivers(id, user_id, full_name, status, is_verified, is_active,
                             accepts_deliveries, service_types, max_delivery_distance_km, max_weight_kg)
    VALUES (dr, u, 'Reminder Driver', 'approved', true, true, true,
            ARRAY['parcel']::text[], 15, 20);
  INSERT INTO public.driver_obligations(id, driver_id, order_id, merchant_id, kind, amount, owed_to, due_at)
    VALUES (v_soon,    dr, NULL, NULL, 'goods', 120, 'platform', now() + interval '3 hours'),
           (v_overdue, dr, NULL, NULL, 'goods', 240, 'platform', now() - interval '1 hour');

  v_n := public._obligation_reminder_sweep();
  IF v_n <> 2 THEN
    RAISE EXCEPTION 'the first sweep told % obligations, expected 2 (one due soon, one overdue)', v_n;
  END IF;
  IF (SELECT count(*) FROM public.notifications WHERE user_id = u AND type = 'settlement') <> 2 THEN
    RAISE EXCEPTION 'expected two settlement notifications for the captain, found %',
      (SELECT count(*) FROM public.notifications WHERE user_id = u AND type = 'settlement');
  END IF;
  IF (SELECT count(*) FROM public.notifications
       WHERE user_id = u AND type = 'settlement' AND priority = 'high') <> 1 THEN
    RAISE EXCEPTION 'the overdue reminder did not carry high priority';
  END IF;
  IF (SELECT reminded_due_soon_at FROM public.driver_obligations WHERE id = v_soon) IS NULL THEN
    RAISE EXCEPTION 'the due-soon rung did not stamp reminded_due_soon_at, so it fires on every tick';
  END IF;
  IF (SELECT reminded_overdue_at FROM public.driver_obligations WHERE id = v_overdue) IS NULL THEN
    RAISE EXCEPTION 'the overdue rung did not stamp reminded_overdue_at, so it fires on every tick';
  END IF;

  -- 3. Idempotence: the next tick must tell nobody again.
  v_n := public._obligation_reminder_sweep();
  IF v_n <> 0 THEN
    RAISE EXCEPTION 'the second sweep told % obligations again, expected 0', v_n;
  END IF;
  IF (SELECT count(*) FROM public.notifications WHERE user_id = u AND type = 'settlement') <> 2 THEN
    RAISE EXCEPTION 'the second sweep duplicated a reminder';
  END IF;
END $$;
ROLLBACK;
