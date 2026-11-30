-- Synthetic fixture suite; all data rolls back.
BEGIN;
SELECT plan(1);
SELECT lives_ok($test$
DO $fixture$
DECLARE
 c uuid:=gen_random_uuid(); du uuid:=gen_random_uuid(); ow uuid:=gen_random_uuid();
 dr uuid:=gen_random_uuid(); r uuid:=gen_random_uuid(); r2 uuid:=gen_random_uuid();
 v jsonb; n integer; i integer;
BEGIN
 INSERT INTO auth.users(id,email) SELECT z,z::text||'@example.invalid' FROM unnest(ARRAY[c,du,ow]) z;
 INSERT INTO public.users(id,email,full_name,role) SELECT z,z::text||'@example.invalid','Hardening fixture','customer' FROM unnest(ARRAY[c,du,ow]) z ON CONFLICT(id) DO NOTHING;
 UPDATE public.users SET role='owner' WHERE id=ow;
 INSERT INTO public.drivers(id,user_id,full_name,is_active,is_verified,verification_status)
 VALUES(dr,du,'Proof driver',true,true,'verified');
 INSERT INTO public.rides(id,rider_id,driver_id,service_type,ride_type,status,payment_status,payment_method,fare,pickup_latitude,pickup_longitude,dropoff_latitude,dropoff_longitude,delivery_proof_url)
 VALUES(r,c,dr,'courier','motorcycle','inTrip','pending','cash',30,0,0,0.001,0.001,NULL),
 (r2,c,dr,'courier','motorcycle','completed','pending','cash',30,0,0,0.001,0.001,'legacy/path.jpg');
 -- 1 evidence guard: a client cannot change an existing proof url, even without photo_no_code.
 PERFORM set_config('request.jwt.claim.sub',du::text,true);PERFORM set_config('role','authenticated',true);
 BEGIN UPDATE public.rides SET delivery_proof_url='other/path.jpg' WHERE id=r2;
   GET DIAGNOSTICS n=ROW_COUNT; IF n<>0 THEN RAISE EXCEPTION 'client replaced evidence';END IF;
 EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT IN('recorded delivery evidence is immutable') AND SQLERRM<>'client replaced evidence' THEN RAISE;ELSIF SQLERRM='client replaced evidence' THEN RAISE;END IF;END;
 PERFORM set_config('role','none',true);
 IF (SELECT delivery_proof_url FROM public.rides WHERE id=r2) IS DISTINCT FROM 'legacy/path.jpg' THEN RAISE EXCEPTION 'evidence changed';END IF;
 -- 3 upload count: five uploads allowed, sixth denied.
 PERFORM set_config('request.jwt.claim.sub',du::text,true);PERFORM set_config('role','authenticated',true);
 FOR i IN 1..5 LOOP
   INSERT INTO storage.objects(bucket_id,name,owner) VALUES('delivery-proofs',r::text||'/'||du::text||'/f'||i||'.jpg',du);
 END LOOP;
 BEGIN INSERT INTO storage.objects(bucket_id,name,owner) VALUES('delivery-proofs',r::text||'/'||du::text||'/f6.jpg',du);
   RAISE EXCEPTION 'sixth upload allowed';
 EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 PERFORM set_config('role','none',true);
 -- 4 audit reads: owner read is logged; clients cannot read or write the log.
 PERFORM set_config('request.jwt.claim.sub',ow::text,true);PERFORM set_config('role','authenticated',true);
 v:=public.admin_get_delivery_proof(r);
 IF v->>'ride_id' IS DISTINCT FROM r::text THEN RAISE EXCEPTION 'owner read';END IF;
 BEGIN PERFORM 1 FROM public.delivery_proof_access_log;RAISE EXCEPTION 'client reads log';
 EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 BEGIN INSERT INTO public.delivery_proof_access_log(ride_id,actor_id) VALUES(r,ow);RAISE EXCEPTION 'client writes log';
 EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 PERFORM set_config('role','none',true);
 IF (SELECT count(*) FROM public.delivery_proof_access_log WHERE ride_id=r AND actor_id=ow)<>1 THEN RAISE EXCEPTION 'read not logged';END IF;
 -- A denied read is not logged.
 PERFORM set_config('request.jwt.claim.sub',c::text,true);PERFORM set_config('role','authenticated',true);
 BEGIN PERFORM public.admin_get_delivery_proof(r);RAISE EXCEPTION 'customer admin read';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 PERFORM set_config('role','none',true);
 IF (SELECT count(*) FROM public.delivery_proof_access_log WHERE actor_id=c)<>0 THEN RAISE EXCEPTION 'denied read logged';END IF;
 -- anon cannot call the new count helper.
 PERFORM set_config('request.jwt.claim.sub','',true);PERFORM set_config('role','anon',true);
 BEGIN PERFORM public._delivery_proof_upload_count_ok(r::text||'/'||du::text||'/x.jpg');RAISE EXCEPTION 'anon helper';
 EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 PERFORM set_config('role','none',true);
END $fixture$;
$test$, 'proof hardening: evidence guard, upload cap, audited reads');
SELECT * FROM finish();
ROLLBACK;
