-- Rollback-only synthetic accounts and metadata. Covers 791.
BEGIN;
-- storage.objects has an FK to storage.buckets and the pgTAP database starts with
-- no buckets: the real project creates them outside the migration chain.
INSERT INTO storage.buckets(id,name) VALUES
 ('driver-documents','driver-documents'),('identity-documents','identity-documents')
 ON CONFLICT DO NOTHING;
DO $$
DECLARE
 u uuid:=gen_random_uuid(); u2 uuid:=gen_random_uuid(); u3 uuid:=gen_random_uuid(); admin_uid uuid:=gen_random_uuid();
 d uuid; d2 uuid; d3 uuid; a jsonb; p text; v jsonb; n int;
BEGIN
 INSERT INTO auth.users(id,email) VALUES(u,u::text||'@example.invalid'),(u2,u2::text||'@example.invalid'),(u3,u3::text||'@example.invalid'),(admin_uid,admin_uid::text||'@example.invalid');
 INSERT INTO public.users(id,email,role,role_key) VALUES
  (u,u::text||'@example.invalid','delivery',NULL),(u2,u2::text||'@example.invalid','delivery',NULL),
  (u3,u3::text||'@example.invalid','delivery',NULL),
  (admin_uid,admin_uid::text||'@example.invalid','owner','owner')
  ON CONFLICT(id) DO UPDATE SET role=excluded.role,role_key=excluded.role_key;
 UPDATE public.users SET user_type='delivery',verification_status='pending',account_status='active',status='active' WHERE id IN (u,u2,u3);
 PERFORM set_config('request.jwt.claim.sub',u::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.driver_complete_registration('Captain A','01011112222','motorcycle','ab-123',NULL);
 PERFORM set_config('role','none',true);
 d:=(a->>'driver_id')::uuid;
 p:='driver_licenses/'||d::text||'/a.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',p);
 p:='driver_vehicles/'||d::text||'/a.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',p);
 p:='driver_identity/'||d::text||'/a.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',p);
 -- 1. a captain-typed expiry is ignored
 PERFORM set_config('request.jwt.claim.sub',u::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.upsert_driver_document(d,'driving_license','driver_licenses/'||d::text||'/a.jpg','a.jpg',1,current_date+9999);
 ASSERT a->>'success'='true','licence uploaded';
 a:=public.upsert_driver_document(d,'vehicle_registration','driver_vehicles/'||d::text||'/a.jpg','a.jpg',1,current_date+9999);
 a:=public.upsert_driver_document(d,'identity','driver_identity/'||d::text||'/a.jpg','a.jpg',1,NULL);
 PERFORM set_config('role','none',true);
 ASSERT (SELECT expires_at IS NULL FROM public.driver_documents WHERE driver_id=d AND doc_type='driving_license'),'typed expiry ignored';
 -- 2. approval with the switch OFF needs no admin-confirmed expiry (1317):
 -- the EXPIRY_REQUIRED check is closed while OFF, so a captain whose licence
 -- has no confirmed expiry is approved. The 791 rule still holds when the
 -- switch is ON; section 2b below proves it with a second captain, so this
 -- file pins the rule in both states instead of deleting the assertion.
 PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.admin_review_driver_identity(d,true,'29001011234500',NULL);
 ASSERT a->>'success'='true','identity ok: '||a::text;
 PERFORM set_config('role','none',true);
 ASSERT NOT public._captain_vehicle_documents_required(),'2: switch reads OFF';
 PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.review_driver_application(d,true,NULL);
 ASSERT a->>'success'='true','2: approved without expiry while OFF: '||a::text;
 PERFORM set_config('role','none',true);
 UPDATE public.drivers SET accepts_deliveries=true WHERE id=d;
 -- 2b. the same approval needs admin-confirmed expiry while the switch is ON:
 -- a fresh captain, the same rows, the switch flipped on. This is the 791
 -- rule, and it still holds when the switch is ON.
 PERFORM set_config('request.jwt.claim.sub',u3::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.driver_complete_registration('Captain C','01022223333','motorcycle','CD-456',NULL);
 PERFORM set_config('role','none',true);
 d3:=(a->>'driver_id')::uuid;
 IF d3 IS NULL THEN RAISE EXCEPTION 'registration 3 failed: %',a; END IF;
 p:='driver_licenses/'||d3::text||'/c.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',p);
 p:='driver_vehicles/'||d3::text||'/c.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',p);
 p:='driver_identity/'||d3::text||'/c.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',p);
 PERFORM set_config('request.jwt.claim.sub',u3::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.upsert_driver_document(d3,'driving_license','driver_licenses/'||d3::text||'/c.jpg','c.jpg',1,current_date+9999);
 ASSERT a->>'success'='true','2b: licence uploaded';
 a:=public.upsert_driver_document(d3,'vehicle_registration','driver_vehicles/'||d3::text||'/c.jpg','c.jpg',1,current_date+9999);
 a:=public.upsert_driver_document(d3,'identity','driver_identity/'||d3::text||'/c.jpg','c.jpg',1,NULL);
 PERFORM set_config('role','none',true);
 ASSERT (SELECT expires_at IS NULL FROM public.driver_documents WHERE driver_id=d3 AND doc_type='driving_license'),'2b: typed expiry ignored';
 PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.admin_review_driver_identity(d3,true,'29001011234501',NULL);
 ASSERT a->>'success'='true','2b: identity ok: '||a::text;
 a:=public.set_require_captain_vehicle_documents(true);
 ASSERT a->>'ok'='true','2b: owner flips switch ON: '||a::text;
 PERFORM set_config('role','none',true);
 ASSERT public._captain_vehicle_documents_required(),'2b: switch reads ON';
 PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.review_driver_application(d3,true,NULL);
 ASSERT a->>'reason'='EXPIRY_REQUIRED','2b: approval needs expiry while ON: '||a::text;
 a:=public.admin_set_driver_document_expiry(d3,'driving_license',current_date+30);
 a:=public.admin_set_driver_document_expiry(d3,'vehicle_registration',current_date+30);
 a:=public.admin_set_driver_document_expiry(d3,'passport',current_date+30);
 ASSERT a->>'reason'='INVALID_INPUT','2b: bad doc type refused';
 a:=public.review_driver_application(d3,true,NULL);
 ASSERT a->>'success'='true','2b: approved while ON: '||a::text;
 PERFORM set_config('role','none',true);
 UPDATE public.drivers SET accepts_deliveries=true WHERE id=d3;
 PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.set_require_captain_vehicle_documents(false);
 ASSERT a->>'ok'='true','2b: owner flips switch OFF: '||a::text;
 PERFORM set_config('role','none',true);
 ASSERT NOT public._captain_vehicle_documents_required(),'2b: switch reads OFF again';
 -- 3. registration cannot rewrite an approved captain
 PERFORM set_config('request.jwt.claim.sub',u::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.driver_complete_registration('Renamed','01099998888','car','ZZ-999',NULL);
 PERFORM set_config('role','none',true);
 ASSERT (a->>'locked')::boolean,'registration locked after approval';
 ASSERT (SELECT phone='01011112222' AND vehicle_plate='ab-123' AND full_name='Captain A' FROM public.drivers WHERE id=d),'profile untouched';
 ASSERT (SELECT plate_number='ab-123' FROM public.vehicles WHERE driver_id=d AND is_active),'plate untouched';
 -- 4. expiry flag, then hold after 14 days, release on admin confirmation
 -- The licence is an optional document type, so the sweep only flags it while
 -- the switch is ON (1317: the sweep reads the switch). Pin the switch ON for
 -- this section, and restore OFF at its end.
 PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.set_require_captain_vehicle_documents(true);
 ASSERT a->>'ok'='true','4: owner flips switch ON: '||a::text;
 PERFORM set_config('role','none',true);
 ASSERT public._captain_vehicle_documents_required(),'4: switch reads ON';
 UPDATE public.driver_documents SET expires_at=current_date-1 WHERE driver_id=d AND doc_type='driving_license';
 n:=public.enforce_driver_holds_791();
 ASSERT (SELECT doc_expiry_flagged_at IS NOT NULL AND offers_hold_at IS NULL AND accepts_deliveries FROM public.drivers WHERE id=d),'flagged, no hold yet';
 UPDATE public.drivers SET doc_expiry_flagged_at=now()-interval '15 days' WHERE id=d;
 n:=public.enforce_driver_holds_791();
 ASSERT (SELECT offers_hold_reason='document_expiry' AND NOT accepts_deliveries AND is_verified FROM public.drivers WHERE id=d),'held after grace, still verified';
 PERFORM set_config('request.jwt.claim.sub',u::text,true);
 PERFORM set_config('role','authenticated',true);
 BEGIN UPDATE public.drivers SET accepts_deliveries=true WHERE id=d; RAISE EXCEPTION 'captain lifted hold';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM='captain lifted hold' THEN RAISE; END IF; END;
 BEGIN UPDATE public.drivers SET offers_hold_at=NULL WHERE id=d; RAISE EXCEPTION 'captain cleared hold';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM='captain cleared hold' THEN RAISE; END IF; END;
 PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
 a:=public.admin_set_driver_document_expiry(d,'driving_license',current_date+365);
 PERFORM set_config('role','none',true);
 ASSERT (SELECT offers_hold_at IS NULL AND accepts_deliveries AND doc_expiry_flagged_at IS NULL FROM public.drivers WHERE id=d),'released on new expiry';
 PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.set_require_captain_vehicle_documents(false);
 ASSERT a->>'ok'='true','4: owner flips switch OFF: '||a::text;
 PERFORM set_config('role','none',true);
 ASSERT NOT public._captain_vehicle_documents_required(),'4: switch reads OFF again';
 -- 5. phone hold and release
 ALTER TABLE public.drivers DISABLE TRIGGER drivers_duplicate_guard_790;
 UPDATE public.drivers SET phone=NULL WHERE id=d;
 ALTER TABLE public.drivers ENABLE TRIGGER drivers_duplicate_guard_790;
 n:=public.enforce_driver_holds_791();
 ASSERT (SELECT offers_hold_reason='phone' AND NOT accepts_deliveries AND is_active FROM public.drivers WHERE id=d),'phone hold, not deactivated';
 ASSERT (SELECT count(*) FROM public.notifications WHERE idempotency_key='driver_phone_hold_791:'||d)=1,'one prompt';
 PERFORM set_config('request.jwt.claim.sub',u::text,true);
 PERFORM set_config('role','authenticated',true);
 UPDATE public.drivers SET phone='01033334444' WHERE id=d;
 PERFORM set_config('role','none',true);
 ASSERT (SELECT offers_hold_at IS NULL AND accepts_deliveries FROM public.drivers WHERE id=d),'phone released the hold';
 -- 5b. 790 ID swap and 791 hold cannot fight: swap, re-approve, offers return
 UPDATE public.driver_documents SET status='verified' WHERE driver_id=d AND doc_type='identity';
 p:='driver_identity/'||d::text||'/swap1.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',p);
 UPDATE public.driver_documents SET file_url=p WHERE driver_id=d AND doc_type='identity';
 ASSERT (SELECT NOT is_verified AND accepts_deliveries AND offers_hold_at IS NULL FROM public.drivers WHERE id=d),'ID swap: unverified, offers flag untouched, no hold';
 PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.admin_review_driver_identity(d,true,'29001011234500',NULL);
 ASSERT a->>'success'='true','swap: identity re-approved: '||a::text;
 a:=public.review_driver_application(d,true,NULL);
 ASSERT a->>'success'='true','swap: re-approved: '||a::text;
 PERFORM set_config('role','none',true);
 ASSERT (SELECT is_verified AND accepts_deliveries AND offers_hold_at IS NULL AND identity_suspended_at IS NULL AND rereview_required_at IS NULL FROM public.drivers WHERE id=d),'swap then re-approve: eligible for offers again';
 -- same, with a phone hold open at the same time
 ALTER TABLE public.drivers DISABLE TRIGGER drivers_duplicate_guard_790;
 UPDATE public.drivers SET phone=NULL WHERE id=d;
 ALTER TABLE public.drivers ENABLE TRIGGER drivers_duplicate_guard_790;
 n:=public.enforce_driver_holds_791();
 ASSERT (SELECT offers_hold_reason='phone' FROM public.drivers WHERE id=d),'hold taken';
 p:='driver_identity/'||d::text||'/swap2.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',p);
 UPDATE public.driver_documents SET status='verified' WHERE driver_id=d AND doc_type='identity';
 UPDATE public.driver_documents SET file_url=p WHERE driver_id=d AND doc_type='identity';
 ASSERT (SELECT NOT is_verified AND offers_hold_at IS NOT NULL FROM public.drivers WHERE id=d),'swap while held: unverified and still held';
 PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.admin_review_driver_identity(d,true,'29001011234500',NULL);
 a:=public.review_driver_application(d,true,NULL);
 ASSERT a->>'reason'='PHONE_REQUIRED','re-approval waits for the phone: '||a::text;
 PERFORM set_config('role','none',true);
 UPDATE public.drivers SET phone='01033335555' WHERE id=d;
 ASSERT (SELECT offers_hold_at IS NULL AND accepts_deliveries AND NOT is_verified FROM public.drivers WHERE id=d),'phone clears the hold, still unverified';
 PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.review_driver_application(d,true,NULL);
 ASSERT a->>'success'='true','re-approved after phone: '||a::text;
 PERFORM set_config('role','none',true);
 ASSERT (SELECT is_verified AND accepts_deliveries AND offers_hold_at IS NULL AND identity_suspended_at IS NULL FROM public.drivers WHERE id=d),'both paths cleared: offers return';
 -- 5c. the captain's own latest choice wins: he turns offers off during a hold, release keeps them off
 UPDATE public.drivers SET accepts_deliveries=true WHERE id=d;
 ALTER TABLE public.drivers DISABLE TRIGGER drivers_duplicate_guard_790;
 UPDATE public.drivers SET phone=NULL WHERE id=d;
 ALTER TABLE public.drivers ENABLE TRIGGER drivers_duplicate_guard_790;
 n:=public.enforce_driver_holds_791();
 ASSERT (SELECT offers_hold_reason='phone' AND offers_hold_prev_accepts AND NOT accepts_deliveries FROM public.drivers WHERE id=d),'5c: hold taken, pre-hold value true';
 PERFORM set_config('request.jwt.claim.sub',(SELECT user_id FROM public.drivers WHERE id=d)::text,true);
 PERFORM set_config('role','authenticated',true);
 UPDATE public.drivers SET accepts_deliveries=false WHERE id=d;
 BEGIN UPDATE public.drivers SET accepts_deliveries=true WHERE id=d; RAISE EXCEPTION 'captain turned offers on during hold';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM='captain turned offers on during hold' THEN RAISE; END IF; END;
 PERFORM set_config('role','none',true);
 ASSERT (SELECT offers_hold_prev_accepts IS FALSE FROM public.drivers WHERE id=d),'5c: his toggle during the hold is remembered';
 UPDATE public.drivers SET phone='01044446666' WHERE id=d;
 ASSERT (SELECT offers_hold_at IS NULL AND NOT accepts_deliveries AND is_verified FROM public.drivers WHERE id=d),'5c: hold released, offers stay off because he turned them off';
 -- and without a toggle the pre-hold value still comes back
 UPDATE public.drivers SET accepts_deliveries=true WHERE id=d;
 ALTER TABLE public.drivers DISABLE TRIGGER drivers_duplicate_guard_790;
 UPDATE public.drivers SET phone=NULL WHERE id=d;
 ALTER TABLE public.drivers ENABLE TRIGGER drivers_duplicate_guard_790;
 n:=public.enforce_driver_holds_791();
 UPDATE public.drivers SET phone='01044447777' WHERE id=d;
 ASSERT (SELECT offers_hold_at IS NULL AND accepts_deliveries FROM public.drivers WHERE id=d),'5c: no toggle, pre-hold value restored';
 -- 6. shared plates are flagged, never blocked
 PERFORM set_config('request.jwt.claim.sub',u2::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.driver_complete_registration('Captain B','01055556666','motorcycle','AB 123',NULL);
 PERFORM set_config('role','none',true);
 d2:=(a->>'driver_id')::uuid;
 ASSERT d2 IS NOT NULL,'shared plate not blocked';
 PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
 PERFORM set_config('role','authenticated',true);
 v:=public.admin_driver_application_view(d2);
 ASSERT jsonb_array_length(v->'plate_shared_with')=1,'view flags the shared plate';
 v:=public.admin_shared_plates_report();
 ASSERT jsonb_array_length(v->'groups')>=1,'report lists it';
 PERFORM set_config('role','none',true);
END $$;
SELECT '791 assertions passed; fixtures rolled back' AS result;
ROLLBACK;
