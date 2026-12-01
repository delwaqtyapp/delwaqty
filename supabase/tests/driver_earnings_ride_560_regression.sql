-- Run after migration 560. Everything is rolled back.
-- driver_earnings: one row per ride; rows without a ride are unaffected.
BEGIN;

DO $$
DECLARE
  u uuid := gen_random_uuid();
  d uuid := gen_random_uuid();
  ride1 uuid := gen_random_uuid();
  ride2 uuid := gen_random_uuid();
  n int;
BEGIN
  IF to_regclass('public.driver_earnings_ride_uidx') IS NULL THEN
    RAISE EXCEPTION 'driver_earnings_ride_uidx missing';
  END IF;
  INSERT INTO auth.users(id,email) VALUES (u,u::text||'@example.invalid');
  INSERT INTO public.users(id,email,role) SELECT id,email,'driver' FROM auth.users WHERE id = u ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.drivers(id,user_id,full_name) VALUES (d,u,'560 fixture');
  -- the ride FK is not what is under test; drop it inside this transaction
  ALTER TABLE public.driver_earnings DROP CONSTRAINT driver_earnings_ride_id_fkey;

  INSERT INTO public.driver_earnings(driver_id,ride_id,type,amount) VALUES (d,ride1,'trip',10);
  BEGIN
    INSERT INTO public.driver_earnings(driver_id,ride_id,type,amount) VALUES (d,ride1,'trip',10);
    RAISE EXCEPTION 'a second earnings row for the same ride must be rejected';
  EXCEPTION WHEN unique_violation THEN NULL;
  END;
  -- another ride is fine
  INSERT INTO public.driver_earnings(driver_id,ride_id,type,amount) VALUES (d,ride2,'trip',10);
  -- rows without a ride are never constrained
  INSERT INTO public.driver_earnings(driver_id,type,amount) VALUES (d,'withdrawal',-5),(d,'withdrawal',-5);
  INSERT INTO public.driver_earnings(driver_id,ride_id,type,amount) VALUES (d,NULL,'trip',7),(d,NULL,'trip',7);
  SELECT count(*) INTO n FROM public.driver_earnings WHERE driver_id = d;
  IF n <> 6 THEN RAISE EXCEPTION 'expected 6 rows, got %', n; END IF;
END
$$;

ROLLBACK;
