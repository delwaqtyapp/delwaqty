-- Synthetic fixture suite; all data rolls back.
BEGIN;
SELECT plan(1);
SELECT lives_ok($test$
DO $fixture$
DECLARE
 c uuid:=gen_random_uuid(); p uuid:=gen_random_uuid(); a uuid:=gen_random_uuid();
 b0 int; b1 int; b2 int;
BEGIN
 INSERT INTO auth.users(id,email) SELECT z,z::text||'@example.invalid' FROM unnest(ARRAY[c,p,a]) z;
 INSERT INTO public.users(id,email,full_name,role) VALUES
  (c,c::text||'@example.invalid','Fixture Customer','customer'),
  (p,p::text||'@example.invalid','Fixture Provider','provider'),
  (a,a::text||'@example.invalid','Fixture Owner','owner') ON CONFLICT(id) DO NOTHING;
 UPDATE public.users SET role='owner' WHERE id=a;
 PERFORM set_config('request.jwt.claim.sub', a::text, true); PERFORM set_config('role','authenticated',true);
 b0 := (public.platform_kpi_summary()->>'pending_verification')::int;
 EXECUTE 'reset role';
 -- a pending customer is not a verification request the page can list.
 UPDATE public.users SET verification_status='pending', user_type='customer' WHERE id=c;
 PERFORM set_config('request.jwt.claim.sub', a::text, true); PERFORM set_config('role','authenticated',true);
 b1 := (public.platform_kpi_summary()->>'pending_verification')::int;
 EXECUTE 'reset role';
 IF b1 <> b0 THEN RAISE EXCEPTION 'pending customer counted (% -> %)', b0, b1; END IF;
 -- a pending provider is.
 UPDATE public.users SET verification_status='pending', user_type='provider' WHERE id=p;
 PERFORM set_config('request.jwt.claim.sub', a::text, true); PERFORM set_config('role','authenticated',true);
 b2 := (public.platform_kpi_summary()->>'pending_verification')::int;
 EXECUTE 'reset role';
 IF b2 <> b1 + 1 THEN RAISE EXCEPTION 'pending provider not counted (% -> %)', b1, b2; END IF;
 -- the alerts function pins pg_temp last.
 IF NOT EXISTS (SELECT 1 FROM pg_proc WHERE proname='platform_operational_alerts' AND pronamespace='public'::regnamespace
                AND proconfig::text LIKE '%public, pg_temp%') THEN
  RAISE EXCEPTION 'platform_operational_alerts search_path not public, pg_temp';
 END IF;
END
$fixture$;
$test$);
SELECT * FROM finish();
ROLLBACK;
