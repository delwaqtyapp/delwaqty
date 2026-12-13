-- Synthetic fixture suite; all data and uploaded-object metadata roll back.
BEGIN;
SELECT plan(1);
SELECT lives_ok($test$
DO $fixture$
DECLARE
 c uuid:=gen_random_uuid(); x uuid:=gen_random_uuid(); du uuid:=gen_random_uuid();
 dx uuid:=gen_random_uuid(); ow uuid:=gen_random_uuid(); dr uuid:=gen_random_uuid();
 drx uuid:=gen_random_uuid(); r uuid:=gen_random_uuid(); r2 uuid:=gen_random_uuid();
 r3 uuid:=gen_random_uuid(); r4 uuid:=gen_random_uuid();
 a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); rg uuid:=gen_random_uuid(); rg2 uuid:=gen_random_uuid();
 p text; v jsonb; code text; n integer;
BEGIN
 INSERT INTO auth.users(id,email) SELECT z,z::text||'@example.invalid' FROM unnest(ARRAY[c,x,du,dx,ow,a,b]) z;
 INSERT INTO public.users(id,email,full_name,role) SELECT z,z::text||'@example.invalid','Proof fixture','customer' FROM unnest(ARRAY[c,x,du,dx,ow,a,b]) z ON CONFLICT(id) DO NOTHING;
 UPDATE public.users SET role='owner' WHERE id=ow;
 UPDATE public.users SET role='admin' WHERE id IN(a,b);
 INSERT INTO public.admin_management(admin_id,supervisor_id,is_active) VALUES(a,ow,true),(b,ow,true);
 -- 1007: one root region only. The two fixture regions hang under it; the test
 -- needs two distinct regions for two 'self' admins, not two roots.
-- The subquery is repeated here rather than factored into a helper on purpose: a shared
-- helper would have to live in a migration, and a fixture-only function in the schema is
-- worse than one line repeated.
 INSERT INTO public.regions(id,code,type,name_ar,name_en,parent_region_id) VALUES
  (rg,rg::text,'area','Fixture','Fixture',(SELECT id FROM public.regions WHERE parent_region_id IS NULL)),
  (rg2,rg2::text,'area','Other','Other',(SELECT id FROM public.regions WHERE parent_region_id IS NULL));
 UPDATE public.users SET region_id=rg WHERE id=c;
 UPDATE public.users SET region_id=rg2 WHERE id=du;
 INSERT INTO public.admin_region_assignments(admin_id,region_id,scope) VALUES(a,rg,'self'),(b,rg2,'self');
 INSERT INTO public.drivers(id,user_id,full_name,is_active,is_verified,verification_status)
 VALUES(dr,du,'Proof driver',true,true,'verified'),(drx,dx,'Other driver',true,true,'verified');
 INSERT INTO public.rides(id,rider_id,driver_id,service_type,ride_type,status,payment_status,payment_method,fare,pickup_latitude,pickup_longitude,dropoff_latitude,dropoff_longitude)
 VALUES(r,c,dr,'courier','motorcycle','inTrip','pending','cash',30,0,0,0.001,0.001),
 (r2,c,dr,'courier','motorcycle','inTrip','pending','cash',30,0,0,0.001,0.001);
 p:=r::text||'/'||du::text||'/fixture.jpg';
 -- No anonymous RPC or storage access.
 PERFORM set_config('request.jwt.claim.sub','',true);PERFORM set_config('role','anon',true);
 BEGIN PERFORM public.complete_delivery_no_code(r,dr,p,'Customer absent');RAISE EXCEPTION 'anon called';
 EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 PERFORM set_config('role','none',true);
 PERFORM set_config('request.jwt.claim.sub',du::text,true);PERFORM set_config('role','authenticated',true);
 IF public.complete_delivery_no_code(r,dr,p,'x')->>'reason' IS DISTINCT FROM 'REASON_REQUIRED' THEN RAISE EXCEPTION 'short reason';END IF;
 IF public.complete_delivery_no_code(r,dr,'bad/path','Customer absent')->>'reason' IS DISTINCT FROM 'PHOTO_REQUIRED' THEN RAISE EXCEPTION 'path';END IF;
 IF public.complete_delivery_no_code(r,dr,p,'Customer absent')->>'reason' IS DISTINCT FROM 'PHOTO_NOT_UPLOADED' THEN RAISE EXCEPTION 'missing object';END IF;
 INSERT INTO storage.objects(bucket_id,name,owner) VALUES('delivery-proofs',p,du);
 SELECT count(*) INTO n FROM storage.objects WHERE bucket_id='delivery-proofs' AND name=p;
 IF n<>1 THEN RAISE EXCEPTION 'uploader cannot read';END IF;
 -- Different driver cannot upload or use an existing proof.
 PERFORM set_config('request.jwt.claim.sub',dx::text,true);
 BEGIN INSERT INTO storage.objects(bucket_id,name,owner) VALUES('delivery-proofs',r::text||'/'||dx::text||'/foreign.jpg',dx);RAISE EXCEPTION 'foreign upload';
 EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 IF public.complete_delivery_no_code(r,dr,p,'Customer absent')->>'reason' IS DISTINCT FROM 'forbidden' THEN RAISE EXCEPTION 'foreign completion';END IF;
 SELECT count(*) INTO n FROM storage.objects WHERE bucket_id='delivery-proofs' AND name=p;
 IF n<>0 THEN RAISE EXCEPTION 'foreign driver reads';END IF;
 PERFORM set_config('request.jwt.claim.sub',x::text,true);
 SELECT count(*) INTO n FROM storage.objects WHERE bucket_id='delivery-proofs' AND name=p;
 IF n<>0 THEN RAISE EXCEPTION 'foreign customer reads';END IF;
 PERFORM set_config('request.jwt.claim.sub',c::text,true);
 SELECT count(*) INTO n FROM storage.objects WHERE bucket_id='delivery-proofs' AND name=p;
 IF n<>1 THEN RAISE EXCEPTION 'customer cannot read';END IF;
 BEGIN PERFORM public.admin_get_delivery_proof(r);RAISE EXCEPTION 'customer admin read';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 PERFORM set_config('request.jwt.claim.sub',du::text,true);
 BEGIN UPDATE public.rides SET proof_method='code' WHERE id=r; GET DIAGNOSTICS n=ROW_COUNT; IF n<>0 THEN RAISE EXCEPTION 'direct proof write';END IF;
 EXCEPTION WHEN OTHERS THEN IF SQLERRM='direct proof write' THEN RAISE;END IF;END;
 -- Evidence cannot be overwritten or deleted by its uploader.
 UPDATE storage.objects SET metadata='{}'::jsonb WHERE bucket_id='delivery-proofs' AND name=p;
 GET DIAGNOSTICS n=ROW_COUNT;IF n<>0 THEN RAISE EXCEPTION 'proof mutable';END IF;
 BEGIN
 DELETE FROM storage.objects WHERE bucket_id='delivery-proofs' AND name=p;
 GET DIAGNOSTICS n=ROW_COUNT;IF n<>0 THEN RAISE EXCEPTION 'proof deletable';END IF;
 EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 v:=public.complete_delivery_no_code(r,dr,p,'Customer absent');
 IF v->>'success' IS DISTINCT FROM 'true' OR v->>'flagged' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'fallback completion: %',v;END IF;
 IF public.complete_delivery_no_code(r,dr,p,'Customer absent')->>'reason' IS DISTINCT FROM 'invalid_transition' THEN RAISE EXCEPTION 'replay';END IF;
 -- 708: a cash ride settles only after the captain collects the cash, so
 -- completion alone writes no earnings; the collect tap replays it once.
 IF (SELECT count(*) FROM public.driver_earnings WHERE ride_id=r)<>0 THEN RAISE EXCEPTION '708: cash ride settled before collection';END IF;
 v:=public.confirm_cash_collection('ride',r);
 IF v->>'ok' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION '708: collect failed: %',v;END IF;
 PERFORM set_config('role','none',true);
 IF (SELECT proof_method FROM public.rides WHERE id=r) IS DISTINCT FROM 'photo_no_code' THEN RAISE EXCEPTION 'method not recorded';END IF;
 IF (SELECT count(*) FROM public.driver_earnings WHERE ride_id=r)<>1 THEN RAISE EXCEPTION 'earnings not once';END IF;
 IF (SELECT count(*) FROM public.trip_events WHERE ride_id=r AND event_type='delivered_no_code')<>1 THEN RAISE EXCEPTION 'missing flag';END IF;
 SELECT dc.code INTO code FROM public.delivery_handoff_challenges dc WHERE ride_id=r2 AND stage='dropoff';
 PERFORM set_config('request.jwt.claim.sub',du::text,true);PERFORM set_config('role','authenticated',true);
 IF public.complete_delivery(r2,dr,NULL,NULL,code)->>'success' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'code completion';END IF;
 PERFORM set_config('role','none',true);
 IF (SELECT proof_method FROM public.rides WHERE id=r2) IS DISTINCT FROM 'code' THEN RAISE EXCEPTION 'verified code not stamped';END IF;
 -- Regression: authenticated owner force-complete works with/without a verified challenge.
 INSERT INTO public.rides(id,rider_id,driver_id,service_type,ride_type,status,payment_status,payment_method,fare,pickup_latitude,pickup_longitude,dropoff_latitude,dropoff_longitude)
 VALUES(r3,c,dr,'courier','motorcycle','inTrip','pending','cash',30,0,0,0.001,0.001),
 (r4,c,dr,'courier','motorcycle','inTrip','pending','cash',30,0,0,0.001,0.001);
 UPDATE public.delivery_handoff_challenges SET verified_at=now() WHERE ride_id=r3 AND stage='dropoff';
 PERFORM set_config('request.jwt.claim.sub',ow::text,true);PERFORM set_config('role','authenticated',true);
 UPDATE public.rides SET status='completed' WHERE id IN(r3,r4);
 GET DIAGNOSTICS n=ROW_COUNT;IF n<>2 THEN RAISE EXCEPTION 'owner force-complete hidden';END IF;
 PERFORM set_config('role','none',true);
 IF (SELECT proof_method FROM public.rides WHERE id=r3) IS DISTINCT FROM 'code' THEN RAISE EXCEPTION 'verified admin complete stamp';END IF;
 IF (SELECT proof_method FROM public.rides WHERE id=r4) IS NOT NULL THEN RAISE EXCEPTION 'unverified admin complete stamp';END IF;
 PERFORM set_config('role','authenticated',true);
 v:=public.admin_get_delivery_proof(r2);
 IF v ? 'code' OR v->>'photo_path' IS NOT NULL OR v->>'code_verified_at' IS NULL THEN RAISE EXCEPTION 'admin code leak';END IF;
 v:=public.admin_get_delivery_proof(r);
 IF v->>'photo_path' IS DISTINCT FROM p OR v->>'proof_method' IS DISTINCT FROM 'photo_no_code' THEN RAISE EXCEPTION 'admin fallback read';END IF;
 SELECT count(*) INTO n FROM storage.objects WHERE bucket_id='delivery-proofs' AND name=p;
 IF n<>1 THEN RAISE EXCEPTION 'owner read';END IF;
 PERFORM set_config('request.jwt.claim.sub',a::text,true);
 v:=public.admin_get_delivery_proof(r);
 IF v->>'photo_path' IS DISTINCT FROM p THEN RAISE EXCEPTION 'regional proof read';END IF;
 PERFORM set_config('request.jwt.claim.sub',ow::text,true);
 BEGIN UPDATE public.rides SET delivery_proof_url=NULL WHERE id=r;RAISE EXCEPTION 'admin cleared evidence';
 EXCEPTION WHEN OTHERS THEN IF SQLERRM<>'recorded delivery evidence is immutable' THEN RAISE;END IF;END;
 BEGIN UPDATE public.rides SET delivery_proof_url='changed/fixture.jpg' WHERE id=r;RAISE EXCEPTION 'admin replaced evidence';
 EXCEPTION WHEN OTHERS THEN IF SQLERRM<>'recorded delivery evidence is immutable' THEN RAISE;END IF;END;
 PERFORM set_config('request.jwt.claim.sub',a::text,true);
 SELECT count(*) INTO n FROM storage.objects WHERE bucket_id='delivery-proofs' AND name=p;
 IF n<>1 THEN RAISE EXCEPTION 'regional storage read';END IF;
 PERFORM set_config('request.jwt.claim.sub',b::text,true);
 BEGIN PERFORM public.admin_get_delivery_proof(r);RAISE EXCEPTION 'foreign regional proof';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 SELECT count(*) INTO n FROM storage.objects WHERE bucket_id='delivery-proofs' AND name=p;
 IF n<>0 THEN RAISE EXCEPTION 'foreign regional storage';END IF;
 PERFORM set_config('role','none',true);
END $fixture$;
$test$, 'proof fallback authorization, lifecycle, immutable storage, code path and exactly-once earnings');
SELECT * FROM finish();
ROLLBACK;
