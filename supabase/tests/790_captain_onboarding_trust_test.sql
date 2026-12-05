-- Rollback-only synthetic accounts and metadata. No real files or money.
-- Covers 790: ID gate, background check as a record not a gate, duplicate
-- guard (new duplicates refused, legacy ones listed), grace and suspension.
BEGIN;

DO $$
DECLARE
 u uuid:=gen_random_uuid(); u2 uuid:=gen_random_uuid(); admin_uid uuid:=gen_random_uuid();
 d uuid; d2 uuid; a jsonb; p text; v jsonb; n int;
BEGIN
 INSERT INTO auth.users(id,email) VALUES(u,u::text||'@example.invalid'),(u2,u2::text||'@example.invalid'),(admin_uid,admin_uid::text||'@example.invalid');
 INSERT INTO public.users(id,email,role,role_key) VALUES
  (u,u::text||'@example.invalid','delivery',NULL),(u2,u2::text||'@example.invalid','delivery',NULL),
  (admin_uid,admin_uid::text||'@example.invalid','owner','owner')
  ON CONFLICT(id) DO UPDATE SET role=excluded.role,role_key=excluded.role_key;
 UPDATE public.users SET user_type='delivery',verification_status='pending',account_status='active',status='active' WHERE id IN (u,u2);

 -- register captain 1 as himself
 PERFORM set_config('request.jwt.claim.sub',u::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.driver_complete_registration('Captain One','01065872071','motorcycle','ABC123',NULL);
 PERFORM set_config('role','none',true);
 d:=(a->>'driver_id')::uuid;
 IF d IS NULL THEN RAISE EXCEPTION 'registration failed: %',a; END IF;
 p:='driver_licenses/'||d::text||'/a.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',p);
 INSERT INTO public.driver_documents(driver_id,doc_type,file_url,status) VALUES(d,'driving_license',p,'pending');
 p:='driver_vehicles/'||d::text||'/a.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',p);
 INSERT INTO public.driver_documents(driver_id,doc_type,file_url,status) VALUES(d,'vehicle_registration',p,'pending');

 -- 1. licence + registration alone no longer approve
 PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.review_driver_application(d,true,NULL);
 ASSERT a->>'reason'='IDENTITY_DOCUMENT_MISSING','approval without ID document: '||a::text;
 ASSERT NOT public.driver_approval_documents_ready(d),'approval docs not ready without ID';
 PERFORM set_config('role','none',true);
 ASSERT public.driver_application_documents_ready(d),'onboarding gate unchanged';

 -- 2. ID document present, number not recorded
 p:='driver_identity/'||d::text||'/a.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',p);
 INSERT INTO public.driver_documents(driver_id,doc_type,file_url,status) VALUES(d,'identity',p,'pending');
 PERFORM set_config('role','authenticated',true);
 a:=public.review_driver_application(d,true,NULL);
 ASSERT a->>'reason'='NATIONAL_ID_NUMBER_REQUIRED','approval without ID number: '||a::text;
 a:=public.admin_review_driver_identity(d,true,'123',NULL);
 ASSERT a->>'reason'='NATIONAL_ID_NUMBER_INVALID','short number refused';
 a:=public.admin_review_driver_identity(d,false,NULL,NULL);
 ASSERT a->>'reason'='REASON_REQUIRED','rejection needs reason';

 -- 3. application view: plate and registration photo together, background check not checked
 v:=public.admin_driver_application_view(d);
 ASSERT (v->'vehicle'->>'registration_photo') IS NOT NULL,'view shows registration photo';
 ASSERT (v->'vehicle'->>'plate_registered')='ABC123','view shows plate';
 ASSERT v->'background_check'->>'label'='not_checked','not checked is explicit';
 ASSERT (v->>'ready_to_approve')::boolean IS NOT TRUE,'not ready before ID number';

 -- 4. background check is a record, not a gate
 a:=public.admin_record_driver_background_check(d,'passed',' ');
 ASSERT a->>'reason'='NOTE_REQUIRED','background note required';
 a:=public.admin_review_driver_identity(d,true,'29001011234567',NULL);
 ASSERT a->>'success'='true','identity approved: '||a::text;
 a:=public.admin_set_driver_document_expiry(d,'driving_license',current_date+365);
 ASSERT a->>'success'='true','licence expiry';
 a:=public.admin_set_driver_document_expiry(d,'vehicle_registration',current_date+365);
 ASSERT a->>'success'='true','registration expiry';
 a:=public.review_driver_application(d,true,NULL);
 ASSERT a->>'success'='true','approved with background check not_started: '||a::text;
 ASSERT a->>'background_check_status'='not_started','approval reports background check state';
 a:=public.admin_record_driver_background_check(d,'passed','checked by admin, clean');
 ASSERT a->>'success'='true','background check recorded';
 PERFORM set_config('role','none',true);
 ASSERT (SELECT background_check_status='passed' AND background_check_decided_at IS NOT NULL AND background_check_decided_by=admin_uid AND background_check_note IS NOT NULL FROM public.drivers WHERE id=d),'decision stored with date, who, note';

 -- 5. the captain cannot write the decision or grace fields
 PERFORM set_config('request.jwt.claim.sub',u::text,true);
 PERFORM set_config('role','authenticated',true);
 BEGIN UPDATE public.drivers SET background_check_note='clean' WHERE id=d; RAISE EXCEPTION 'note write allowed';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM='note write allowed' THEN RAISE; END IF; END;
 BEGIN UPDATE public.drivers SET identity_grace_until=now()+interval '999 days' WHERE id=d; RAISE EXCEPTION 'grace write allowed';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM='grace write allowed' THEN RAISE; END IF; END;
 PERFORM set_config('role','none',true);

 -- 6. duplicates: a new captain with the same phone (any format) or ID is refused
 PERFORM set_config('request.jwt.claim.sub',u2::text,true);
 PERFORM set_config('role','authenticated',true);
 BEGIN
  a:=public.driver_complete_registration('Captain Two','+20 106 587 2071','motorcycle','XYZ999',NULL);
  RAISE EXCEPTION 'duplicate phone allowed';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 PERFORM set_config('role','none',true);
 a:=NULL;
 PERFORM set_config('role','authenticated',true);
 a:=public.driver_complete_registration('Captain Two','01099999999','motorcycle','XYZ999',NULL);
 PERFORM set_config('role','none',true);
 d2:=(a->>'driver_id')::uuid;
 BEGIN UPDATE public.drivers SET phone='0020 106 587 2071' WHERE id=d2; RAISE EXCEPTION 'duplicate phone update allowed';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 BEGIN UPDATE public.drivers SET national_id_number='29001011234567' WHERE id=d2; RAISE EXCEPTION 'duplicate id allowed';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 -- review path reports a duplicate ID instead of raising
 PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
 PERFORM set_config('role','authenticated',true);
 p:=NULL;
 PERFORM set_config('role','none',true);
 p:='driver_identity/'||d2::text||'/a.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',p);
 INSERT INTO public.driver_documents(driver_id,doc_type,file_url,status) VALUES(d2,'identity',p,'pending');
 PERFORM set_config('role','authenticated',true);
 a:=public.admin_review_driver_identity(d2,true,'29001011234567',NULL);
 ASSERT a->>'reason'='DUPLICATE_NATIONAL_ID','duplicate ID reported: '||a::text;
 PERFORM set_config('role','none',true);

 -- legacy duplicate (inserted bypassing the guard) is listed, never suspended
 ALTER TABLE public.drivers DISABLE TRIGGER drivers_duplicate_guard_790;
 UPDATE public.drivers SET phone='01065872071' WHERE id=d2;
 ALTER TABLE public.drivers ENABLE TRIGGER drivers_duplicate_guard_790;
 PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
 PERFORM set_config('role','authenticated',true);
 v:=public.admin_driver_duplicates_report();
 ASSERT v->>'success'='true' AND jsonb_array_length(v->'groups')>=1,'duplicate report lists the pair';
 PERFORM set_config('role','none',true);
 ASSERT (SELECT is_active FROM public.drivers WHERE id=d2),'duplicate not auto-suspended';

 -- 7. grace: verified captain with no ID gets 30 days, then stops getting offers
 DELETE FROM public.driver_documents WHERE driver_id=d AND doc_type='identity';
 UPDATE public.drivers SET accepts_deliveries=true, identity_grace_until=now()-interval '1 day' WHERE id=d;
 n:=public.enforce_driver_identity_grace();
 ASSERT n>=1,'grace enforcement ran';
 ASSERT (SELECT identity_suspended_at IS NOT NULL AND NOT accepts_deliveries AND is_verified FROM public.drivers WHERE id=d),'suspended from offers, still verified';
 ASSERT (SELECT count(*) FROM public.notifications WHERE user_id=u AND idempotency_key='driver_identity_suspended_790:'||d)=1,'one notice';
 n:=public.enforce_driver_identity_grace();
 ASSERT (SELECT count(*) FROM public.notifications WHERE user_id=u AND idempotency_key='driver_identity_suspended_790:'||d)=1,'no repeat notice';
 PERFORM set_config('request.jwt.claim.sub',u::text,true);
 PERFORM set_config('role','authenticated',true);
 BEGIN UPDATE public.drivers SET accepts_deliveries=true WHERE id=d; RAISE EXCEPTION 'suspended captain re-enabled himself';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM='suspended captain re-enabled himself' THEN RAISE; END IF; END;
 PERFORM set_config('role','none',true);
 -- he uploads; approval restores offers
 p:='driver_identity/'||d::text||'/b.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',p);
 INSERT INTO public.driver_documents(driver_id,doc_type,file_url,status) VALUES(d,'identity',p,'pending');
 PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.admin_review_driver_identity(d,true,'29001011234567',NULL);
 ASSERT a->>'success'='true','identity re-approved';
 PERFORM set_config('role','none',true);
 ASSERT (SELECT identity_suspended_at IS NULL AND accepts_deliveries AND identity_grace_until IS NULL FROM public.drivers WHERE id=d),'offers restored on approval';
 -- 8. the ID given in a work request is reused, never asked twice; original kept
 DELETE FROM public.driver_documents WHERE driver_id=d2 AND doc_type='identity';
 ASSERT NOT public._driver_identity_on_file(d2),'no ID anywhere yet';
 p:=u2::text||'/id-card-790.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('identity-documents',p);
 INSERT INTO public.work_requests(user_id,account_type,service,display_name,id_card_path,status)
  VALUES(u2,'driver','Delivery','Captain Two',p,'pending');
 ASSERT public._driver_identity_on_file(d2),'work request ID counts as on file';
 PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
 PERFORM set_config('role','authenticated',true);
 v:=public.admin_driver_application_view(d2);
 ASSERT v->'identity'->>'photo_bucket'='identity-documents','view points at the original bucket';
 a:=public.admin_review_driver_identity(d2,true,'29001019999999',NULL);
 ASSERT a->>'success'='true','identity approved from work request ID: '||a::text;
 PERFORM set_config('role','none',true);
 ASSERT EXISTS(SELECT 1 FROM public.driver_documents WHERE driver_id=d2 AND doc_type='identity' AND storage_bucket='identity-documents' AND file_url=p AND status='verified'),'adopted by reference and verified';
 ASSERT EXISTS(SELECT 1 FROM storage.objects WHERE bucket_id='identity-documents' AND name=p),'original kept';
 -- 9. swapping a verified document or the plate flags the captain for re-review
 UPDATE public.drivers SET rereview_required_at=NULL,rereview_reason=NULL WHERE id=d;
 UPDATE public.driver_documents SET status='pending' WHERE driver_id=d AND doc_type='driving_license';
 UPDATE public.driver_documents SET file_url=file_url||'.new' WHERE driver_id=d AND doc_type='driving_license';
 ASSERT (SELECT rereview_required_at IS NULL FROM public.drivers WHERE id=d),'pending doc swap is not a flag';
 UPDATE public.driver_documents SET status='verified' WHERE driver_id=d AND doc_type='driving_license';
 UPDATE public.driver_documents SET file_url=file_url||'.again' WHERE driver_id=d AND doc_type='driving_license';
 ASSERT (SELECT rereview_required_at IS NOT NULL FROM public.drivers WHERE id=d),'verified document swap flags re-review';
 UPDATE public.drivers SET rereview_required_at=NULL,rereview_reason=NULL WHERE id=d;
 UPDATE public.vehicles SET plate_number='NEW999' WHERE driver_id=d AND is_active;
 ASSERT (SELECT rereview_reason LIKE 'vehicle plate%' FROM public.drivers WHERE id=d),'plate change flags re-review';
 PERFORM set_config('request.jwt.claim.sub',u::text,true);
 PERFORM set_config('role','authenticated',true);
 BEGIN UPDATE public.drivers SET rereview_required_at=NULL WHERE id=d; RAISE EXCEPTION 'captain cleared flag';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM='captain cleared flag' THEN RAISE; END IF; END;
 PERFORM set_config('role','none',true);
 -- 9b. replacing the verified ID file withdraws verification (dispatch stops)
 UPDATE public.drivers SET is_verified=true,verification_status='verified',rereview_required_at=NULL,rereview_reason=NULL WHERE id=d;
 UPDATE public.driver_documents SET status='verified' WHERE driver_id=d AND doc_type='identity';
 UPDATE public.driver_documents SET file_url=file_url||'.swap' WHERE driver_id=d AND doc_type='identity';
 ASSERT (SELECT NOT is_verified AND verification_status='pending' AND rereview_required_at IS NOT NULL FROM public.drivers WHERE id=d),'ID swap withdraws verification';
 UPDATE public.drivers SET is_verified=true,verification_status='verified' WHERE id=d;
 UPDATE public.driver_documents SET status='verified' WHERE driver_id=d AND doc_type='vehicle_registration';
 UPDATE public.driver_documents SET file_url=file_url||'.swap' WHERE driver_id=d AND doc_type='vehicle_registration';
 ASSERT (SELECT is_verified FROM public.drivers WHERE id=d),'registration swap stays flag-only';
 -- the swaps above changed file_url; give every current path a stored object so the readiness gate sees real files
 INSERT INTO storage.objects(bucket_id,name)
  SELECT 'driver-documents',x.file_url FROM public.driver_documents x WHERE x.driver_id=d
   AND NOT EXISTS(SELECT 1 FROM storage.objects o WHERE o.bucket_id='driver-documents' AND o.name=x.file_url);
 -- approval needs a phone
 UPDATE public.drivers SET phone=NULL WHERE id=d;
 PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.review_driver_application(d,true,NULL);
 ASSERT a->>'reason'='PHONE_REQUIRED','approval without phone: '||a::text;
 PERFORM set_config('role','none',true);
END $$;
SELECT '790 assertions passed; fixtures rolled back' AS result;

ROLLBACK;
