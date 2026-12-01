-- Synthetic fixture suite; all data rolls back.
BEGIN;
SELECT plan(1);
SELECT lives_ok($test$
DO $fixture$
DECLARE
 c uuid:=gen_random_uuid(); a uuid:=gen_random_uuid(); k uuid; k2 uuid;
 n int;
BEGIN
 INSERT INTO auth.users(id,email) SELECT z,z::text||'@example.invalid' FROM unnest(ARRAY[c,a]) z;
 INSERT INTO public.users(id,email,full_name,role) VALUES
  (c,c::text||'@example.invalid','Fixture User','customer'),
  (a,a::text||'@example.invalid','Fixture Owner','owner') ON CONFLICT(id) DO NOTHING;
 -- the auth.users insert already created both profiles as customers (signup trigger), so
 -- ON CONFLICT DO NOTHING above left the owner as a customer: make the role real.
 UPDATE public.users SET role='owner' WHERE id=a;
 INSERT INTO public.complaints(complainant_id, complaint_type, subject, description)
  VALUES (c,'driver','fixture one','x') RETURNING id INTO k;
 INSERT INTO public.complaints(complainant_id, complaint_type, subject, description)
  VALUES (c,'driver','fixture two','x') RETURNING id INTO k2;
 UPDATE public.complaints SET status='investigating' WHERE id=k;
 SELECT count(*) INTO n FROM public.notifications WHERE data->>'entity_type'='complaint' AND data->>'entity_id'=k::text;
 IF n < 1 THEN RAISE EXCEPTION 'fixture produced no notification for complaint (%).', n; END IF;
 -- owner deletes as authenticated: notifications for that complaint go, the other complaint's stay.
 PERFORM set_config('request.jwt.claim.sub', a::text, true); PERFORM set_config('role','authenticated',true);
 DELETE FROM public.complaints WHERE id=k;
 EXECUTE 'reset role';
 IF EXISTS (SELECT 1 FROM public.complaints WHERE id=k) THEN RAISE EXCEPTION 'owner delete did not delete'; END IF;
 IF EXISTS (SELECT 1 FROM public.notifications WHERE data->>'entity_id'=k::text) THEN
   RAISE EXCEPTION 'notifications of deleted complaint remain';
 END IF;
 IF NOT EXISTS (SELECT 1 FROM public.complaints WHERE id=k2) THEN RAISE EXCEPTION 'other complaint lost'; END IF;
 -- a customer cannot delete a complaint (no policy).
 PERFORM set_config('request.jwt.claim.sub', c::text, true); PERFORM set_config('role','authenticated',true);
 DELETE FROM public.complaints WHERE id=k2;
 EXECUTE 'reset role';
 IF NOT EXISTS (SELECT 1 FROM public.complaints WHERE id=k2) THEN RAISE EXCEPTION 'customer deleted a complaint'; END IF;
 -- the trigger function is not callable by clients.
 IF has_function_privilege('authenticated','public.complaints_delete_notifications()','EXECUTE') THEN
   RAISE EXCEPTION 'trigger function executable by authenticated';
 END IF;
END
$fixture$;
$test$);
SELECT * FROM finish();
ROLLBACK;
