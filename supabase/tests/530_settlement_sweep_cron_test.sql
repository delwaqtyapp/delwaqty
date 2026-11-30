-- Run after 529. One active job every 10 minutes calling only the non-suspending sweep; nothing
-- schedules the full escalation sweep; the wrapper is closed to clients and does not suspend.
BEGIN;
DO $$
DECLARE dr uuid := gen_random_uuid(); u uuid := gen_random_uuid();
BEGIN
  IF NOT EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'direct-and-warning-sweep' AND active
                  AND schedule = '*/10 * * * *' AND command = 'SELECT public._direct_and_warning_sweep()') THEN
    RAISE EXCEPTION 'job definition wrong';
  END IF;
  IF (SELECT count(*) FROM cron.job WHERE command ILIKE '%_settlement_escalation_sweep%') <> 0 THEN
    RAISE EXCEPTION 'full escalation sweep is scheduled';
  END IF;
  IF has_function_privilege('authenticated', 'public._direct_and_warning_sweep()', 'EXECUTE')
     OR has_function_privilege('anon', 'public._direct_and_warning_sweep()', 'EXECUTE') THEN
    RAISE EXCEPTION 'wrapper open to clients';
  END IF;
  -- the wrapper runs and does not suspend a driver far over the suspension amount
  INSERT INTO auth.users(id,email) VALUES (u, u::text||'@example.invalid');
  INSERT INTO public.users(id,email,role,full_name,phone) VALUES (u, u::text||'@example.invalid', 'customer', 'Sweep Fixture', '+201000999001') ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES (dr, u, 'Sweep Driver', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20);
  INSERT INTO public.driver_obligations(driver_id, order_id, merchant_id, kind, amount, owed_to, due_at)
    VALUES (dr, NULL, NULL, 'goods', 5000, 'platform', now() - interval '3 days');
  PERFORM public._direct_and_warning_sweep();
  IF (SELECT settlement_suspended_until FROM public.drivers WHERE id = dr) IS NOT NULL THEN RAISE EXCEPTION 'timer sweep suspended a driver'; END IF;
  IF EXISTS (SELECT 1 FROM public.complaints WHERE respondent_id = u) THEN RAISE EXCEPTION 'timer sweep opened a complaint'; END IF;
END $$;
ROLLBACK;
