-- Synthetic fixture suite; all data rolls back.
BEGIN;
SELECT plan(1);
SELECT lives_ok($test$
DO $fixture$
DECLARE
 c uuid:=gen_random_uuid(); du uuid:=gen_random_uuid(); ow uuid:=gen_random_uuid();
 dr uuid:=gen_random_uuid(); r uuid:=gen_random_uuid(); r2 uuid:=gen_random_uuid(); r3 uuid:=gen_random_uuid();
 v jsonb; n integer; i integer; p3 text;
BEGIN
 INSERT INTO auth.users(id,email) SELECT z,z::text||'@example.invalid' FROM unnest(ARRAY[c,du,ow]) z;
 INSERT INTO public.users(id,email,full_name,role) SELECT z,z::text||'@example.invalid','Hardening fixture','customer' FROM unnest(ARRAY[c,du,ow]) z ON CONFLICT(id) DO NOTHING;
 UPDATE public.users SET role='owner' WHERE id=ow;
 INSERT INTO public.drivers(id,user_id,full_name,is_active,is_verified,verification_status)
 VALUES(dr,du,'Proof driver',true,true,'verified');
 INSERT INTO public.rides(id,rider_id,driver_id,service_type,ride_type,status,payment_status,payment_method,fare,pickup_latitude,pickup_longitude,dropoff_latitude,dropoff_longitude,delivery_proof_url)
 VALUES(r,c,dr,'courier','motorcycle','inTrip','pending','cash',30,0,0,0.001,0.001,NULL),
 (r2,c,dr,'courier','motorcycle','completed','pending','cash',30,0,0,0.001,0.001,'legacy/path.jpg'),
 (r3,c,dr,'courier','motorcycle','inTrip','pending','cash',30,0,0,0.001,0.001,NULL);
 -- 1 evidence guard, as the owner (passes the rides UPDATE policy, so the trigger really runs).
 PERFORM set_config('request.jwt.claim.sub',ow::text,true);PERFORM set_config('role','authenticated',true);
 BEGIN UPDATE public.rides SET delivery_proof_url='other/path.jpg' WHERE id=r2;RAISE EXCEPTION 'replaced evidence';
 EXCEPTION WHEN OTHERS THEN IF SQLERRM<>'recorded delivery evidence is immutable' THEN RAISE;END IF;END;
 BEGIN UPDATE public.rides SET delivery_proof_url=NULL WHERE id=r2;RAISE EXCEPTION 'cleared evidence';
 EXCEPTION WHEN OTHERS THEN IF SQLERRM<>'recorded delivery evidence is immutable' THEN RAISE;END IF;END;
 BEGIN UPDATE public.rides SET delivery_proof_url='first/path.jpg' WHERE id=r;RAISE EXCEPTION 'set evidence from null';
 EXCEPTION WHEN OTHERS THEN IF SQLERRM<>'recorded delivery evidence is immutable' THEN RAISE;END IF;END;
 -- INSERT branch is defence in depth: 430 revoked client INSERT on rides, so permission denied is expected.
 BEGIN INSERT INTO public.rides(id,rider_id,service_type,ride_type,status,payment_status,payment_method,fare,pickup_latitude,pickup_longitude,dropoff_latitude,dropoff_longitude,delivery_proof_url)
   VALUES(gen_random_uuid(),c,'courier','motorcycle','requested','pending','cash',30,0,0,0.001,0.001,'ins/path.jpg');RAISE EXCEPTION 'insert with evidence';
 EXCEPTION WHEN OTHERS THEN IF SQLERRM<>'recorded delivery evidence is immutable' AND SQLERRM NOT LIKE 'new row violates%' AND SQLERRM NOT LIKE 'permission denied%' THEN RAISE;END IF;END;
 PERFORM set_config('role','none',true);
 IF (SELECT delivery_proof_url FROM public.rides WHERE id=r2) IS DISTINCT FROM 'legacy/path.jpg' THEN RAISE EXCEPTION 'evidence changed';END IF;
 IF (SELECT delivery_proof_url FROM public.rides WHERE id=r) IS NOT NULL THEN RAISE EXCEPTION 'evidence set';END IF;
 -- Control: the server path (definer) can still set the url.
 p3:=r3::text||'/'||du::text||'/ctl.jpg';
 PERFORM set_config('request.jwt.claim.sub',du::text,true);PERFORM set_config('role','authenticated',true);
 INSERT INTO storage.objects(bucket_id,name,owner) VALUES('delivery-proofs',p3,du);
 v:=public.complete_delivery_no_code(r3,dr,p3,'Customer absent');
 IF v->>'success' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'server path blocked: %',v;END IF;
 PERFORM set_config('role','none',true);
 IF (SELECT delivery_proof_url FROM public.rides WHERE id=r3) IS DISTINCT FROM p3 THEN RAISE EXCEPTION 'server path did not set url';END IF;
 -- 3 upload cap (soft cap): five uploads allowed, a sixth denied, also by uppercase path.
 PERFORM set_config('request.jwt.claim.sub',du::text,true);PERFORM set_config('role','authenticated',true);
 FOR i IN 1..5 LOOP
   INSERT INTO storage.objects(bucket_id,name,owner) VALUES('delivery-proofs',r::text||'/'||du::text||'/f'||i||'.jpg',du);
 END LOOP;
 BEGIN INSERT INTO storage.objects(bucket_id,name,owner) VALUES('delivery-proofs',r::text||'/'||du::text||'/f6.jpg',du);
   RAISE EXCEPTION 'sixth upload allowed';
 EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 BEGIN INSERT INTO storage.objects(bucket_id,name,owner) VALUES('delivery-proofs',upper(r::text)||'/'||upper(du::text)||'/f7.jpg',du);
   RAISE EXCEPTION 'uppercase upload allowed';
 EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 -- Count helper is no oracle for another folder.
 IF public._delivery_proof_upload_count_ok(r::text||'/'||c::text||'/x.jpg') IS NOT FALSE THEN RAISE EXCEPTION 'count oracle';END IF;
 PERFORM set_config('role','none',true);
 -- 4 audit reads: owner read is logged; clients cannot read or write the log; the log is append-only.
 PERFORM set_config('request.jwt.claim.sub',ow::text,true);PERFORM set_config('role','authenticated',true);
 v:=public.admin_get_delivery_proof(r);
 IF v->>'ride_id' IS DISTINCT FROM r::text THEN RAISE EXCEPTION 'owner read';END IF;
 SELECT count(*) INTO n FROM public.owner_list_delivery_proof_access(r,10);
 IF n<>1 THEN RAISE EXCEPTION 'owner list';END IF;
 BEGIN PERFORM 1 FROM public.delivery_proof_access_log;RAISE EXCEPTION 'client reads log';
 EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 BEGIN INSERT INTO public.delivery_proof_access_log(ride_id,actor_id) VALUES(r,ow);RAISE EXCEPTION 'client writes log';
 EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 PERFORM set_config('role','none',true);
 IF (SELECT count(*) FROM public.delivery_proof_access_log WHERE ride_id=r AND actor_id=ow)<>1 THEN RAISE EXCEPTION 'read not logged';END IF;
 BEGIN UPDATE public.delivery_proof_access_log SET actor_id=c;RAISE EXCEPTION 'log updatable';
 EXCEPTION WHEN OTHERS THEN IF SQLERRM<>'delivery proof access log is append-only' THEN RAISE;END IF;END;
 BEGIN DELETE FROM public.delivery_proof_access_log;RAISE EXCEPTION 'log deletable';
 EXCEPTION WHEN OTHERS THEN IF SQLERRM<>'delivery proof access log is append-only' THEN RAISE;END IF;END;
 BEGIN TRUNCATE public.delivery_proof_access_log;RAISE EXCEPTION 'log truncatable';
 EXCEPTION WHEN OTHERS THEN IF SQLERRM<>'delivery proof access log is append-only' THEN RAISE;END IF;END;
 -- A non-owner cannot list the log; a denied read is not logged.
 PERFORM set_config('request.jwt.claim.sub',c::text,true);PERFORM set_config('role','authenticated',true);
 BEGIN PERFORM public.admin_get_delivery_proof(r);RAISE EXCEPTION 'customer admin read';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 BEGIN PERFORM public.owner_list_delivery_proof_access(NULL,10);RAISE EXCEPTION 'customer list';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 PERFORM set_config('role','none',true);
 IF (SELECT count(*) FROM public.delivery_proof_access_log WHERE actor_id=c)<>0 THEN RAISE EXCEPTION 'denied read logged';END IF;
 -- anon cannot call the new helpers.
 PERFORM set_config('request.jwt.claim.sub','',true);PERFORM set_config('role','anon',true);
 BEGIN PERFORM public._delivery_proof_upload_count_ok(r::text||'/'||du::text||'/x.jpg');RAISE EXCEPTION 'anon helper';
 EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 BEGIN PERFORM public.owner_list_delivery_proof_access(NULL,10);RAISE EXCEPTION 'anon list';
 EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 PERFORM set_config('role','none',true);
END $fixture$;
$test$, 'proof hardening: evidence guard, soft upload cap, audited append-only reads');
SELECT * FROM finish();
ROLLBACK;
