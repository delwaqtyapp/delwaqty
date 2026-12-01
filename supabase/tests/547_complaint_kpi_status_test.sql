-- Synthetic fixture suite; all data rolls back.
BEGIN;
SELECT plan(1);
SELECT lives_ok($test$
DO $fixture$
DECLARE
 c uuid:=gen_random_uuid(); a uuid:=gen_random_uuid();
 b0 int; b1 int; b2 int;
BEGIN
 INSERT INTO auth.users(id,email) SELECT z,z::text||'@example.invalid' FROM unnest(ARRAY[c,a]) z;
 INSERT INTO public.users(id,email,full_name,role) VALUES
  (c,c::text||'@example.invalid','Fixture User','customer'),
  (a,a::text||'@example.invalid','Fixture Owner','owner') ON CONFLICT(id) DO NOTHING;
 UPDATE public.users SET role='owner' WHERE id=a;
 PERFORM set_config('request.jwt.claim.sub', a::text, true); PERFORM set_config('role','authenticated',true);
 b0 := (public.platform_kpi_summary()->>'open_complaints')::int;
 EXECUTE 'reset role';
 INSERT INTO public.complaints(complainant_id, complaint_type, subject, description, status)
  VALUES (c,'driver','fixture rejected','x','rejected');
 PERFORM set_config('request.jwt.claim.sub', a::text, true); PERFORM set_config('role','authenticated',true);
 b1 := (public.platform_kpi_summary()->>'open_complaints')::int;
 EXECUTE 'reset role';
 IF b1 <> b0 THEN RAISE EXCEPTION 'rejected complaint counted as open (% -> %)', b0, b1; END IF;
 INSERT INTO public.complaints(complainant_id, complaint_type, subject, description, status)
  VALUES (c,'driver','fixture pending','x','pending');
 PERFORM set_config('request.jwt.claim.sub', a::text, true); PERFORM set_config('role','authenticated',true);
 b2 := (public.platform_kpi_summary()->>'open_complaints')::int;
 EXECUTE 'reset role';
 IF b2 <> b1 + 1 THEN RAISE EXCEPTION 'pending complaint not counted (% -> %)', b1, b2; END IF;
 -- retired statuses are refused.
 BEGIN
  INSERT INTO public.complaints(complainant_id, complaint_type, subject, description, status)
   VALUES (c,'driver','fixture open','x','open');
  RAISE EXCEPTION 'retired status open accepted';
 EXCEPTION WHEN check_violation THEN NULL; END;
 BEGIN
  INSERT INTO public.complaints(complainant_id, complaint_type, subject, description, status)
   VALUES (c,'driver','fixture dismissed','x','dismissed');
  RAISE EXCEPTION 'retired status dismissed accepted';
 EXCEPTION WHEN check_violation THEN NULL; END;
END
$fixture$;
$test$);
SELECT * FROM finish();
ROLLBACK;
