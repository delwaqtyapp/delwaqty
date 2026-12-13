-- Rollback-only synthetic accounts and metadata. No real files or money.
-- Covers 790: ID gate, background check as a record not a gate, duplicate
-- guard (new duplicates refused, legacy ones listed), grace and suspension.
BEGIN;

-- storage.objects has an FK to storage.buckets and the pgTAP database starts with
-- no buckets: the real project creates them outside the migration chain. Seed the
-- two this file uses, in the rolled-back transaction (same pattern as 474/478/611).
INSERT INTO storage.buckets(id,name) VALUES
 ('driver-documents','driver-documents'),('identity-documents','identity-documents')
 ON CONFLICT DO NOTHING;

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
 -- 1317: the blocks below that judge a captain on two documents are about the
 -- switch being OFF, so the switch is set here rather than assumed. A case that
 -- rides on the default is a snapshot of a default, not a test of a rule; the
 -- blocks that need it ON set it ON in their own fixtures and set it back.
 PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.set_require_captain_vehicle_documents(false);
 ASSERT a->>'ok'='true','switch set OFF explicitly for the two-document scenarios: '||a::text;
 PERFORM set_config('role','none',true);
 ASSERT NOT public._captain_vehicle_documents_required(),'switch reads OFF';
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

 -- 1. licence + registration alone no longer approve, and no longer make the
 -- captain ready to submit: 1317 makes the national ID a precondition of
 -- submission, so readiness answers false for a captain without one.
 PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.review_driver_application(d,true,NULL);
 ASSERT a->>'reason'='IDENTITY_DOCUMENT_MISSING','approval without ID document: '||a::text;
 PERFORM set_config('role','none',true);
 -- 1317: the wrapper is owner-only after this migration. 790:504-505 revoked it
 -- from PUBLIC and anon and then granted EXECUTE to authenticated, and its body
 -- carries no admin gate, so any logged-in account could ask whether any
 -- captain's paperwork is complete. The revoke is the fix; the test reads the
 -- wrapper as the owner rather than the grant being kept to suit the test.
 ASSERT NOT public.driver_approval_documents_ready(d),'approval docs not ready without ID';
 ASSERT NOT public.driver_application_documents_ready(d),'licences alone no longer make the captain ready to submit';

 -- 2. ID document present, number not recorded
 p:='driver_identity/'||d::text||'/a.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',p);
 INSERT INTO public.driver_documents(driver_id,doc_type,file_url,status) VALUES(d,'identity',p,'pending');
 -- The other direction of the same boundary: readiness is reachable, not only
 -- refusable. Without this the file would pass even if onboarding could never
 -- complete at all.
 ASSERT public.driver_application_documents_ready(d),'onboarding is ready once the ID is on file';
 PERFORM set_config('role','authenticated',true);
 a:=public.review_driver_application(d,true,NULL);
 ASSERT a->>'reason'='IDENTITY_NOT_REVIEWED','approval with an unreviewed ID is refused before the number: '||a::text;
 -- The number gate still runs after the review gate: a legacy verified ID row
 -- whose driver carries no number is refused for the number. Set it as the
 -- owner: driver_documents has a SELECT policy and no UPDATE policy, so the same
 -- statement as the admin role would change nothing and silently leave it pending.
 PERFORM set_config('role','none',true);
 UPDATE public.driver_documents SET status='verified' WHERE driver_id=d AND doc_type='identity';
 ASSERT (SELECT status='verified' FROM public.driver_documents WHERE driver_id=d AND doc_type='identity'),'the legacy ID row is verified for the probe';
 PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.review_driver_application(d,true,NULL);
 ASSERT a->>'reason'='NATIONAL_ID_NUMBER_REQUIRED','approval without ID number: '||a::text;
 PERFORM set_config('role','none',true);
 UPDATE public.driver_documents SET status='pending' WHERE driver_id=d AND doc_type='identity';
 PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
 PERFORM set_config('role','authenticated',true);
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
 -- admin_set_driver_document_expiry is created by 791, which is not part of
 -- this branch's migration chain: assert the expiry step where the function
 -- exists, and say so in the log where it does not. If 791 is applied and the
 -- function misbehaves, the ASSERT below still fails.
 IF to_regprocedure('public.admin_set_driver_document_expiry(uuid,text,date)') IS NOT NULL THEN
  EXECUTE format('SELECT public.admin_set_driver_document_expiry(%L,%L,current_date+365)',d,'driving_license') INTO a;
  ASSERT a->>'success'='true','licence expiry';
  EXECUTE format('SELECT public.admin_set_driver_document_expiry(%L,%L,current_date+365)',d,'vehicle_registration') INTO a;
  ASSERT a->>'success'='true','registration expiry';
 ELSE
  RAISE NOTICE '791 not applied: licence and registration expiry not exercised for %', d;
 END IF;
 a:=public.review_driver_application(d,true,NULL);
 ASSERT a->>'success'='true','approved with background check not_started: '||a::text;
 ASSERT a->>'background_check_status'='not_started','approval reports background check state';
 a:=public.admin_record_driver_background_check(d,'passed','checked by admin, clean');
 ASSERT a->>'success'='true','background check recorded';
 PERFORM set_config('role','none',true);
 ASSERT (SELECT background_check_status='passed' FROM public.drivers WHERE id=d),'decision status on the driver row';
 ASSERT (SELECT decided_by=admin_uid AND note IS NOT NULL AND decided_at IS NOT NULL FROM public.driver_background_checks_790 WHERE driver_id=d),'decision stored with date, who, note';
 PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
 PERFORM set_config('role','authenticated',true);
 ASSERT (public.admin_driver_application_view(d)->'background_check'->>'note')='checked by admin, clean','the view still returns the note under the same key';
 ASSERT (public.admin_driver_application_view(d)->'background_check'->>'decided_by')=admin_uid::text,'the view still returns decided_by under the same key';
 PERFORM set_config('role','none',true);
 -- 4b. the review note is not a column of the client-readable driver row, so no
 -- row-level read path can carry it (own profile, ride party, or admin).
 ASSERT NOT EXISTS(SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='drivers'
   AND column_name IN ('background_check_note','background_check_decided_at','background_check_decided_by')),'no review note columns on public.drivers';
 ASSERT NOT EXISTS(SELECT 1 FROM public.drivers x WHERE id=d AND row_to_json(x)::text LIKE '%background_check_note%'),'the captain row carries no note field';

 -- 5. the captain cannot write the decision or grace fields
 PERFORM set_config('request.jwt.claim.sub',u::text,true);
 PERFORM set_config('role','authenticated',true);
 BEGIN PERFORM 1 FROM public.driver_background_checks_790 WHERE driver_id=d; RAISE EXCEPTION 'note read allowed';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
          WHEN raise_exception THEN IF SQLERRM='note read allowed' THEN RAISE; END IF; END;
 BEGIN UPDATE public.drivers SET identity_grace_until=now()+interval '999 days' WHERE id=d; RAISE EXCEPTION 'grace write allowed';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
          WHEN raise_exception THEN IF SQLERRM='grace write allowed' THEN RAISE; END IF; END;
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
 ASSERT (SELECT rereview_required_at IS NOT NULL FROM public.drivers WHERE id=d),'same-key licence resubmission flags re-review';
 ASSERT public._driver_doc_object_locked_790('driver-documents',
   (SELECT file_url FROM public.driver_documents WHERE driver_id=d AND doc_type='driving_license')),
   'the approved key stays locked while the resubmission is pending';
 UPDATE public.drivers SET rereview_required_at=NULL,rereview_reason=NULL WHERE id=d;
 UPDATE public.driver_documents SET status='verified' WHERE driver_id=d AND doc_type='driving_license';
 UPDATE public.driver_documents SET file_url=file_url||'.again' WHERE driver_id=d AND doc_type='driving_license';
 ASSERT (SELECT rereview_required_at IS NOT NULL FROM public.drivers WHERE id=d),'verified document swap flags re-review';
 UPDATE public.drivers SET rereview_required_at=NULL,rereview_reason=NULL WHERE id=d;
 UPDATE public.vehicles SET plate_number='NEW999' WHERE driver_id=d AND is_active;
 ASSERT (SELECT rereview_reason LIKE 'vehicle plate%' FROM public.drivers WHERE id=d),'plate change flags re-review';
 PERFORM set_config('request.jwt.claim.sub',u::text,true);
 PERFORM set_config('role','authenticated',true);
 BEGIN UPDATE public.drivers SET rereview_required_at=NULL WHERE id=d; RAISE EXCEPTION 'captain cleared flag';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
          WHEN raise_exception THEN IF SQLERRM='captain cleared flag' THEN RAISE; END IF; END;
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
-- 10. CodeRabbit round: bypasses closed. Own fixtures.
DO $$
DECLARE
 ux uuid:=gen_random_uuid(); uy uuid:=gen_random_uuid(); admin_uid uuid:=gen_random_uuid();
 x uuid; y uuid; a jsonb; p text; pid text; rc int; wr_path text; v_state text;
BEGIN
 INSERT INTO auth.users(id,email) VALUES(ux,ux::text||'@example.invalid'),(uy,uy::text||'@example.invalid'),(admin_uid,admin_uid::text||'@example.invalid');
 INSERT INTO public.users(id,email,role,role_key) VALUES
  (ux,ux::text||'@example.invalid','delivery',NULL),(uy,uy::text||'@example.invalid','delivery',NULL),
  (admin_uid,admin_uid::text||'@example.invalid','owner','owner')
  ON CONFLICT(id) DO UPDATE SET role=excluded.role,role_key=excluded.role_key;
 UPDATE public.users SET user_type='delivery',verification_status='pending',account_status='active',status='active' WHERE id IN (ux,uy);
 PERFORM set_config('request.jwt.claim.sub',ux::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.driver_complete_registration('Captain X','01077770001','motorcycle','TX1',NULL);
 PERFORM set_config('role','none',true);
 x:=(a->>'driver_id')::uuid;
 PERFORM set_config('request.jwt.claim.sub',uy::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.driver_complete_registration('Captain Y','01077770002','motorcycle','TY1',NULL);
 PERFORM set_config('role','none',true);
 y:=(a->>'driver_id')::uuid;
 -- X: licence, registration, identity, approved
 p:='driver_licenses/'||x::text||'/a.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',p);
 INSERT INTO public.driver_documents(driver_id,doc_type,file_url,status) VALUES(x,'driving_license',p,'pending');
 p:='driver_vehicles/'||x::text||'/a.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',p);
 INSERT INTO public.driver_documents(driver_id,doc_type,file_url,status) VALUES(x,'vehicle_registration',p,'pending');
 pid:='driver_identity/'||x::text||'/a.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',pid);
 INSERT INTO public.driver_documents(driver_id,doc_type,file_url,status) VALUES(x,'identity',pid,'pending');
 PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.admin_review_driver_identity(x,true,'29001012345601',NULL);
 ASSERT a->>'success'='true','10: X identity approved: '||a::text;
  IF to_regprocedure('public.admin_set_driver_document_expiry(uuid,text,date)') IS NOT NULL THEN
   EXECUTE format('SELECT public.admin_set_driver_document_expiry(%L,%L,current_date+365)',x,'driving_license') INTO a;
   EXECUTE format('SELECT public.admin_set_driver_document_expiry(%L,%L,current_date+365)',x,'vehicle_registration') INTO a;
  END IF;
 a:=public.review_driver_application(x,true,NULL);
 ASSERT a->>'success'='true','10: X approved: '||a::text;
 PERFORM set_config('role','none',true);
 UPDATE public.drivers SET accepts_deliveries=true WHERE id=x;
 ASSERT (SELECT count(*) FROM public.driver_documents WHERE driver_id=x AND status='verified' AND doc_type IN ('driving_license','vehicle_registration','identity'))=3,'10: approval leaves three verified documents';
 -- 10a. a captain cannot store another captain's phone by a direct UPDATE
 PERFORM set_config('request.jwt.claim.sub',uy::text,true);
 PERFORM set_config('role','authenticated',true);
 BEGIN UPDATE public.drivers SET phone='0107 777 0001' WHERE id=y; RAISE EXCEPTION 'duplicate phone stored';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 PERFORM set_config('role','none',true);
 -- 10g. the bytes of an approved document cannot change under the same key
 INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents','driver_identity/'||x::text||'/unreviewed.jpg');
 PERFORM set_config('request.jwt.claim.sub',ux::text,true);
 PERFORM set_config('role','authenticated',true);
 UPDATE storage.objects SET metadata='{"x":1}'::jsonb WHERE bucket_id='driver-documents' AND name='driver_identity/'||x::text||'/unreviewed.jpg';
 GET DIAGNOSTICS rc = ROW_COUNT;
 ASSERT rc=1,'10g control: an unreviewed object can still be replaced';
 UPDATE storage.objects SET metadata='{"x":1}'::jsonb WHERE bucket_id='driver-documents' AND name=pid;
 GET DIAGNOSTICS rc = ROW_COUNT;
 ASSERT rc=0,'10g: approved ID object cannot be overwritten';
 -- The storage schema refuses every direct DELETE from SQL ("use the Storage
 -- API") with a platform trigger, and this session does not own storage.objects,
 -- so the trigger cannot be turned off here. It also answers before any row is
 -- scanned, which means 790's restrictive DELETE policy is never consulted: the
 -- trigger is what protects the object and the policy's delete arm is dead. The
 -- policy stays - defence in depth costs nothing - but nothing below credits it
 -- with the protection any more.
 --
 -- What is proven here now, and not what used to be: the captain's delete is
 -- refused by the trigger and the object survives it. The row count the policy
 -- would have returned is gone from this test on purpose. The SQLSTATE is pinned
 -- to 42501, which is the code the storage protection trigger raises with (read
 -- off a real run, not assumed), so a delete that quietly succeeded - or failed
 -- for an unrelated reason - fails this test instead of passing it. The object
 -- surviving is the assertion that carries the proof; the code only says which
 -- layer answered.
 PERFORM set_config('request.jwt.claim.sub',ux::text,true);
 PERFORM set_config('role','authenticated',true);
 v_state:=NULL;
 BEGIN
  DELETE FROM storage.objects WHERE bucket_id='driver-documents' AND name=pid;
 EXCEPTION WHEN OTHERS THEN
  GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE;
 END;
 PERFORM set_config('role','none',true);
 ASSERT v_state='42501','10g: the delete must be refused by the storage trigger (42501), got '||coalesce(v_state,'no error');
 ASSERT (SELECT count(*) FROM storage.objects WHERE bucket_id='driver-documents' AND name=pid)=1,'10g: the approved ID object is still there';
 ASSERT public._driver_doc_object_locked_790('driver-documents',pid),'10g: 790 still marks the approved object locked';
 ASSERT NOT public._driver_doc_object_locked_790('driver-documents','driver_identity/'||x::text||'/unreviewed.jpg'),'10g control: an unreviewed object is not locked';
 PERFORM set_config('role','none',true);
 -- 10b/10f. suspended captain cannot switch offers on through the capabilities RPC; approval restores them
 UPDATE public.drivers SET identity_suspension_offers_on=accepts_deliveries, identity_suspended_at=now(), accepts_deliveries=false WHERE id=x;
 PERFORM set_config('request.jwt.claim.sub',ux::text,true);
 PERFORM set_config('role','authenticated',true);
 BEGIN
  a:=public.update_driver_capabilities(x,ARRAY['food'],true,15,20);
  RAISE EXCEPTION 'suspended captain switched offers on';
 EXCEPTION WHEN raise_exception THEN
  IF SQLERRM='suspended captain switched offers on' THEN RAISE; END IF;
  ASSERT SQLERRM='IDENTITY_DOCUMENT_REQUIRED','10b: the suspension guard is what refused it: '||SQLERRM;
 END;
 ASSERT (SELECT NOT accepts_deliveries AND identity_suspended_at IS NOT NULL FROM public.drivers WHERE id=x),'10b: offers still off before approval';
 PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
 a:=public.review_driver_application(x,true,NULL);
 ASSERT a->>'success'='true','10f: re-approval: '||a::text;
 PERFORM set_config('role','none',true);
 ASSERT (SELECT identity_suspended_at IS NULL AND accepts_deliveries FROM public.drivers WHERE id=x),'10f: approval of a suspended captain restores offers';
 -- 10c. re-submitting the same ID path withdraws verification, and a later new path cannot undo that
 PERFORM set_config('request.jwt.claim.sub',ux::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.upsert_driver_document(x,'identity',pid,'a.jpg',1,NULL);
 PERFORM set_config('role','none',true);
 ASSERT (SELECT NOT is_verified FROM public.drivers WHERE id=x),'10c: same-path resubmission withdraws verification';
 -- 10d/10e. a rejected work-request ID stays rejected; a replacement lands in driver-documents
 wr_path:=uy::text||'/id-card-10.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('identity-documents',wr_path);
 INSERT INTO public.work_requests(user_id,account_type,service,display_name,id_card_path,status)
  VALUES(uy,'driver','Delivery','Captain Y',wr_path,'pending');
 PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.admin_review_driver_identity(y,false,NULL,'photo unreadable');
 ASSERT a->>'success'='true','10d: rejected: '||a::text;
 PERFORM set_config('role','none',true);
 ASSERT NOT public._driver_identity_on_file(y),'10d: rejected work-request photo is not on file';
 ASSERT NOT public._driver_adopt_work_request_id(y),'10d: rejected photo is not adopted again';
 p:='driver_identity/'||y::text||'/new.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',p);
 PERFORM set_config('request.jwt.claim.sub',uy::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.upsert_driver_document(y,'identity',p,'new.jpg',1,NULL);
 PERFORM set_config('role','none',true);
 ASSERT EXISTS(SELECT 1 FROM public.driver_documents WHERE driver_id=y AND doc_type='identity' AND storage_bucket='driver-documents' AND file_url=p AND status='pending'),'10e: replacement row points at driver-documents';
 ASSERT public._driver_identity_on_file(y),'10e: replacement counts as the ID on file';
END $$;

-- 11. approving needs the right to open the documents: DRIVER_APPROVE without DRIVER_VERIFY is refused.
DO $$
DECLARE
 uz uuid:=gen_random_uuid(); ua uuid:=gen_random_uuid(); uo uuid:=gen_random_uuid(); reg uuid:=gen_random_uuid();
 z uuid; a jsonb; p text;
BEGIN
 INSERT INTO auth.users(id,email) VALUES(uz,uz::text||'@example.invalid'),(ua,ua::text||'@example.invalid'),(uo,uo::text||'@example.invalid');
 INSERT INTO public.users(id,email,role,role_key) VALUES
  (uz,uz::text||'@example.invalid','delivery',NULL),(ua,ua::text||'@example.invalid','admin',NULL),(uo,uo::text||'@example.invalid','owner','owner')
  ON CONFLICT(id) DO UPDATE SET role=excluded.role,role_key=excluded.role_key;
 UPDATE public.users SET user_type='delivery',verification_status='pending',account_status='active',status='active' WHERE id=uz;
 UPDATE public.users SET user_type='admin',verification_status='approved',account_status='active',status='active' WHERE id=ua;
 -- The subquery is repeated here rather than factored into a helper on purpose: a shared
 -- helper would have to live in a migration, and a fixture-only function in the schema is
 -- worse than one line repeated.
 INSERT INTO public.regions(id,code,type,name_ar,name_en,parent_region_id) VALUES(reg,'ZZ790R','city','790R','zz790R',
   (SELECT id FROM public.regions WHERE parent_region_id IS NULL)); -- 1007: hangs under the single platform root
 INSERT INTO public.admin_management(admin_id,supervisor_id,is_active) VALUES(ua,uo,true);
 INSERT INTO public.admin_region_assignments(admin_id,region_id,scope) VALUES(ua,reg,'self');
 INSERT INTO public.user_region_preferences(user_id,region_id,source) VALUES(uz,reg,'manual');
 INSERT INTO public.admin_permission_grants(admin_id,permission,granted_by) VALUES(ua,'DRIVER_APPROVE',uo);
 PERFORM set_config('request.jwt.claim.sub',uz::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.driver_complete_registration('Captain Z','01077770003','motorcycle','TZ1',NULL);
 PERFORM set_config('role','none',true);
 z:=(a->>'driver_id')::uuid;
 p:='driver_licenses/'||z::text||'/a.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',p);
 INSERT INTO public.driver_documents(driver_id,doc_type,file_url,status) VALUES(z,'driving_license',p,'pending');
 p:='driver_vehicles/'||z::text||'/a.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',p);
 INSERT INTO public.driver_documents(driver_id,doc_type,file_url,status) VALUES(z,'vehicle_registration',p,'pending');
 p:='driver_identity/'||z::text||'/a.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',p);
 INSERT INTO public.driver_documents(driver_id,doc_type,file_url,status) VALUES(z,'identity',p,'pending');
 -- the owner prepares everything an approval needs
 PERFORM set_config('request.jwt.claim.sub',uo::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.admin_review_driver_identity(z,true,'29001012345602',NULL);
 ASSERT a->>'success'='true','11: owner approves the ID: '||a::text;
  IF to_regprocedure('public.admin_set_driver_document_expiry(uuid,text,date)') IS NOT NULL THEN
   EXECUTE format('SELECT public.admin_set_driver_document_expiry(%L,%L,current_date+365)',z,'driving_license') INTO a;
   EXECUTE format('SELECT public.admin_set_driver_document_expiry(%L,%L,current_date+365)',z,'vehicle_registration') INTO a;
  END IF;
 PERFORM set_config('role','none',true);
 -- DRIVER_APPROVE alone: refused everywhere the documents are involved
 PERFORM set_config('request.jwt.claim.sub',ua::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.review_driver_application(z,true,NULL);
 ASSERT a->>'success'='false' AND a->>'reason'='FORBIDDEN','11: approve without DRIVER_VERIFY is refused: '||a::text;
 a:=public.admin_review_driver_identity(z,true,'29001012345602',NULL);
 ASSERT a->>'reason'='FORBIDDEN','11: ID review without DRIVER_VERIFY is refused: '||a::text;
 a:=public.admin_record_driver_background_check(z,'passed','checked');
 ASSERT a->>'reason'='FORBIDDEN','11: background check without DRIVER_VERIFY is refused: '||a::text;
 -- 11b. nor can he write the new control fields straight on the row
 BEGIN UPDATE public.drivers SET identity_suspended_at=now() WHERE id=z; RAISE EXCEPTION 'row suspend allowed';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
          WHEN raise_exception THEN IF SQLERRM='row suspend allowed' THEN RAISE; END IF; END;
 BEGIN UPDATE public.drivers SET rereview_reason='cleared by hand' WHERE id=z; RAISE EXCEPTION 'row rereview write allowed';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
          WHEN raise_exception THEN IF SQLERRM='row rereview write allowed' THEN RAISE; END IF; END;
 BEGIN PERFORM 1 FROM public.driver_background_checks_790 WHERE driver_id=z; RAISE EXCEPTION 'review note readable by a regional admin';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
          WHEN raise_exception THEN IF SQLERRM='review note readable by a regional admin' THEN RAISE; END IF; END;
 PERFORM set_config('role','none',true);
 ASSERT (SELECT identity_suspended_at IS NULL AND rereview_reason IS NULL FROM public.drivers WHERE id=z),'11b: nothing written on the row';
 ASSERT (SELECT NOT is_verified FROM public.drivers WHERE id=z),'11: still not verified after the refusals';
 -- positive control: the same admin, same region, once DRIVER_VERIFY is granted
 INSERT INTO public.admin_permission_grants(admin_id,permission,granted_by) VALUES(ua,'DRIVER_VERIFY',uo);
 PERFORM set_config('request.jwt.claim.sub',ua::text,true);
 PERFORM set_config('role','authenticated',true);
 -- positive control for 11b: with DRIVER_VERIFY in scope the same direct write is allowed
 UPDATE public.drivers SET rereview_reason='scope ok' WHERE id=z;
 ASSERT (SELECT rereview_reason='scope ok' FROM public.drivers WHERE id=z),'11b: DRIVER_VERIFY in scope may write the row field';
 UPDATE public.drivers SET rereview_reason=NULL WHERE id=z;
 a:=public.review_driver_application(z,true,NULL);
 ASSERT a->>'success'='true','11: approve works once DRIVER_VERIFY is granted: '||a::text;
 PERFORM set_config('role','none',true);
 ASSERT (SELECT is_verified FROM public.drivers WHERE id=z),'11: verified after the granted approval';
END $$;

-- 12. the rule follows the switch. G holds the two vehicle documents and no ID: he
--     fails the one-document rule with the switch OFF and the three-document rule
--     with it ON, so the old line here - a captain verified under the two-document
--     gate is not treated as passing the three-document rule - held only while the
--     switch was ON, and it is the assertion that went red on a head where the
--     switch is OFF. H holds nothing, and is refused for all three only while ON.
DO $$
DECLARE
 ug uuid:=gen_random_uuid(); uh uuid:=gen_random_uuid(); uo uuid:=gen_random_uuid();
 g uuid; h uuid; a jsonb; v jsonb; p text;
BEGIN
 INSERT INTO auth.users(id,email) VALUES(ug,ug::text||'@example.invalid'),(uh,uh::text||'@example.invalid'),(uo,uo::text||'@example.invalid');
 INSERT INTO public.users(id,email,role,role_key) VALUES
  (ug,ug::text||'@example.invalid','delivery',NULL),(uh,uh::text||'@example.invalid','delivery',NULL),(uo,uo::text||'@example.invalid','owner','owner')
  ON CONFLICT(id) DO UPDATE SET role=excluded.role,role_key=excluded.role_key;
 UPDATE public.users SET user_type='delivery',verification_status='pending',account_status='active',status='active' WHERE id IN (ug,uh);
 PERFORM set_config('request.jwt.claim.sub',ug::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.driver_complete_registration('Captain G','01077770004','motorcycle','TG1',NULL);
 PERFORM set_config('role','none',true);
 g:=(a->>'driver_id')::uuid;
 PERFORM set_config('request.jwt.claim.sub',uh::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.driver_complete_registration('Captain H','01077770005','motorcycle','TH1',NULL);
 PERFORM set_config('role','none',true);
 h:=(a->>'driver_id')::uuid;
 p:='driver_licenses/'||g::text||'/a.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',p);
 INSERT INTO public.driver_documents(driver_id,doc_type,file_url,status) VALUES(g,'driving_license',p,'verified');
 p:='driver_vehicles/'||g::text||'/a.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',p);
 INSERT INTO public.driver_documents(driver_id,doc_type,file_url,status) VALUES(g,'vehicle_registration',p,'verified');
 -- verified before the ID rule existed: G has licence and registration, H has nothing
 UPDATE public.drivers SET is_verified=true,verification_status='verified' WHERE id IN (g,h);
 ASSERT NOT public.driver_application_documents_ready(g),'12: G does not pass the onboarding gate without an ID';
 ASSERT NOT public.driver_approval_documents_ready(g),'12: G does not pass the approval gate';
 ASSERT public.driver_missing_documents_790(g)=ARRAY['identity'],'12: G lacks only the ID';
 -- The switch decides whether the licences are required at all, so both of its
 -- states are pinned here, on the one captain they disagree about: H holds
 -- nothing, and the answer differs between them.
 PERFORM set_config('request.jwt.claim.sub',uo::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.set_require_captain_vehicle_documents(true);
 ASSERT a->>'ok'='true','12: owner flips the vehicle-document switch ON: '||a::text;
 PERFORM set_config('role','none',true);
 ASSERT public._captain_vehicle_documents_required(),'12: switch reads ON';
 ASSERT public.driver_missing_documents_790(h)=ARRAY['driving_license','identity','vehicle_registration'],'12: H lacks all three while the switch is ON';
 ASSERT NOT public.driver_application_documents_ready(h),'12: H does not pass the onboarding gate while the switch is ON';
 PERFORM set_config('request.jwt.claim.sub',uo::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.set_require_captain_vehicle_documents(false);
 ASSERT a->>'ok'='true','12: owner flips the vehicle-document switch back OFF: '||a::text;
 PERFORM set_config('role','none',true);
 ASSERT NOT public._captain_vehicle_documents_required(),'12: switch reads OFF again';
 ASSERT public.driver_missing_documents_790(h)=ARRAY['identity'],'12: H lacks only the ID while the switch is OFF';
 PERFORM set_config('request.jwt.claim.sub',uo::text,true);
 PERFORM set_config('role','authenticated',true);
 v:=public.admin_driver_application_view(g);
 ASSERT v->'missing_documents'='["identity"]'::jsonb,'12: application view lists the missing document: '||(v->'missing_documents')::text;
 -- 12b. The same captain, re-approved after 1317: he was approved under the old
 -- rule, holding a licence and a registration and no national ID. The
 -- re-approval is refused with the code that names what is missing rather than
 -- the generic document one, the admin's own view carries the same answer, and
 -- the refused attempt leaves him verified - it changes nothing about a captain
 -- who is already working except that this admin cannot re-approve him until
 -- the ID is on file.
 a:=public.review_driver_application(g,true,NULL);
 ASSERT a->>'reason'='IDENTITY_DOCUMENT_MISSING','12b: re-approval of a captain approved without an ID is refused, naming the identity: '||a::text;
 v:=public.admin_driver_application_view(g);
 ASSERT v->'missing_documents'='["identity"]'::jsonb,'12b: the view still names the missing document after the refusal: '||(v->'missing_documents')::text;
 ASSERT (v->>'ready_to_approve')::boolean IS FALSE,'12b: the admin view does not offer approval';
 PERFORM set_config('role','none',true);
 ASSERT (SELECT is_verified FROM public.drivers WHERE id=g),'12b: a refused re-approval leaves a working captain verified';
 PERFORM set_config('request.jwt.claim.sub',uo::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.admin_driver_document_gaps_790();
 ASSERT a->>'success'='true','12: gaps report runs';
 ASSERT (a->'drivers') @> jsonb_build_array(jsonb_build_object('driver_id',g,'missing',jsonb_build_array('identity'))),'12: report lists G with the ID missing';
 ASSERT (a->'drivers') @> jsonb_build_array(jsonb_build_object('driver_id',h)),'12: report lists H';
 PERFORM set_config('role','none',true);
 -- G uploads the ID: he leaves the report
 p:='driver_identity/'||g::text||'/a.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',p);
 INSERT INTO public.driver_documents(driver_id,doc_type,file_url,status) VALUES(g,'identity',p,'pending');
 ASSERT public.driver_approval_documents_ready(g) AND cardinality(public.driver_missing_documents_790(g))=0,'12: G complete once the ID is on file';
 PERFORM set_config('request.jwt.claim.sub',uo::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.admin_driver_document_gaps_790();
 ASSERT NOT ((a->'drivers') @> jsonb_build_array(jsonb_build_object('driver_id',g))),'12: G no longer in the report';
 PERFORM set_config('role','none',true);
END $$;

-- 13. grace and notice cover all three documents; offers return only when none is missing
DO $$
DECLARE
 um uuid:=gen_random_uuid(); uo uuid:=gen_random_uuid(); un uuid:=gen_random_uuid();
 m uuid; k uuid; a jsonb; p text; n int; b text;
BEGIN
 INSERT INTO auth.users(id,email) VALUES(um,um::text||'@example.invalid'),(uo,uo::text||'@example.invalid');
 INSERT INTO public.users(id,email,role,role_key) VALUES
  (um,um::text||'@example.invalid','delivery',NULL),(uo,uo::text||'@example.invalid','owner','owner')
  ON CONFLICT(id) DO UPDATE SET role=excluded.role,role_key=excluded.role_key;
 UPDATE public.users SET user_type='delivery',verification_status='pending',account_status='active',status='active' WHERE id=um;
 -- 1317: this block tests the three-document rule - grace, the notice and offers -
 -- so it runs with the vehicle-document switch ON, set here and set back at the
 -- end of the block. The OFF answer for the same captain is pinned below it.
 PERFORM set_config('request.jwt.claim.sub',uo::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.set_require_captain_vehicle_documents(true);
 ASSERT a->>'ok'='true','13: owner flips the vehicle-document switch ON: '||a::text;
 PERFORM set_config('role','none',true);
 ASSERT public._captain_vehicle_documents_required(),'13: switch reads ON';
 PERFORM set_config('request.jwt.claim.sub',um::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.driver_complete_registration('Captain M','01077770006','motorcycle','TM1',NULL);
 PERFORM set_config('role','none',true);
 m:=(a->>'driver_id')::uuid;
 -- verified before the rules, with no document at all
 UPDATE public.drivers SET is_verified=true,verification_status='verified',accepts_deliveries=true,identity_grace_until=now()-interval '1 day' WHERE id=m;
 n:=public.enforce_driver_identity_grace();
 ASSERT n>=1,'13: enforcement ran';
 ASSERT (SELECT identity_suspended_at IS NOT NULL AND NOT accepts_deliveries AND is_verified FROM public.drivers WHERE id=m),'13: suspended from offers, still verified';
 SELECT body INTO b FROM public.notifications WHERE idempotency_key='driver_identity_suspended_790:'||m;
 ASSERT b LIKE '%رخصة القيادة%' AND b LIKE '%رخصة المركبة%' AND b LIKE '%صورة البطاقة الشخصية%','13: the notice names all three missing documents: '||coalesce(b,'null');
 -- uploads only the ID, the owner approves it: still missing licence and registration, so offers stay off
 p:='driver_identity/'||m::text||'/a.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',p);
 INSERT INTO public.driver_documents(driver_id,doc_type,file_url,status) VALUES(m,'identity',p,'pending');
 PERFORM set_config('request.jwt.claim.sub',uo::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.admin_review_driver_identity(m,true,'29001012345603',NULL);
 ASSERT a->>'success'='true','13: ID approved: '||a::text;
 PERFORM set_config('role','none',true);
 ASSERT public.driver_missing_documents_790(m)=ARRAY['driving_license','vehicle_registration'],'13: licence and registration still missing';
 ASSERT (SELECT identity_suspended_at IS NOT NULL AND NOT accepts_deliveries FROM public.drivers WHERE id=m),'13: ID alone does not restore offers';
 -- uploads the rest, the owner approves again: offers return
 p:='driver_licenses/'||m::text||'/a.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',p);
 INSERT INTO public.driver_documents(driver_id,doc_type,file_url,status) VALUES(m,'driving_license',p,'pending');
 p:='driver_vehicles/'||m::text||'/a.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',p);
 INSERT INTO public.driver_documents(driver_id,doc_type,file_url,status) VALUES(m,'vehicle_registration',p,'pending');
 PERFORM set_config('request.jwt.claim.sub',uo::text,true);
 PERFORM set_config('role','authenticated',true);
 -- 1317: an uploaded licence whose expiry no admin has confirmed is not on file,
 -- so the dates are confirmed here exactly as they are in a real review. Without
 -- this the captain is still missing both and the offers never come back.
 IF to_regprocedure('public.admin_set_driver_document_expiry(uuid,text,date)') IS NOT NULL THEN
  EXECUTE format('SELECT public.admin_set_driver_document_expiry(%L,%L,current_date+365)',m,'driving_license') INTO a;
  EXECUTE format('SELECT public.admin_set_driver_document_expiry(%L,%L,current_date+365)',m,'vehicle_registration') INTO a;
 END IF;
 a:=public.admin_review_driver_identity(m,true,'29001012345603',NULL);
 ASSERT a->>'success'='true','13: ID approved again: '||a::text;
 PERFORM set_config('role','none',true);
 ASSERT (SELECT identity_suspended_at IS NULL AND accepts_deliveries AND identity_grace_until IS NULL FROM public.drivers WHERE id=m),'13: nothing missing, offers restored';

 -- 13b. The other state of the same rule, on a captain holding nothing: with the
 -- switch OFF only the ID is required, so only the ID is missing, and the notice
 -- names that one document and neither licence. This is the case the file was
 -- missing: the same function, the same notice, the opposite answer.
 PERFORM set_config('request.jwt.claim.sub',uo::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.set_require_captain_vehicle_documents(false);
 ASSERT a->>'ok'='true','13b: owner flips the vehicle-document switch back OFF: '||a::text;
 PERFORM set_config('role','none',true);
 ASSERT NOT public._captain_vehicle_documents_required(),'13b: switch reads OFF again';
 INSERT INTO auth.users(id,email) VALUES(un,un::text||'@example.invalid');
 INSERT INTO public.users(id,email,role,role_key) VALUES
  (un,un::text||'@example.invalid','delivery',NULL)
  ON CONFLICT(id) DO UPDATE SET role=excluded.role,role_key=excluded.role_key;
 UPDATE public.users SET user_type='delivery',verification_status='pending',account_status='active',status='active' WHERE id=un;
 PERFORM set_config('request.jwt.claim.sub',un::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.driver_complete_registration('Captain K','01077770007','motorcycle','TK1',NULL);
 PERFORM set_config('role','none',true);
 k:=(a->>'driver_id')::uuid;
 IF k IS NULL THEN RAISE EXCEPTION 'registration K failed: %',a; END IF;
 UPDATE public.drivers SET is_verified=true,verification_status='verified',accepts_deliveries=true,identity_grace_until=now()-interval '1 day' WHERE id=k;
 PERFORM public.enforce_driver_identity_grace();
 ASSERT public.driver_missing_documents_790(k)=ARRAY['identity'],'13b: only the ID is missing while the switch is OFF';
 ASSERT (SELECT identity_suspended_at IS NOT NULL AND NOT accepts_deliveries FROM public.drivers WHERE id=k),'13b: no ID is still a suspension with the switch OFF';
 SELECT body INTO b FROM public.notifications WHERE idempotency_key='driver_identity_suspended_790:'||k;
 ASSERT b LIKE '%صورة البطاقة الشخصية%' AND b NOT LIKE '%رخصة القيادة%' AND b NOT LIKE '%رخصة المركبة%','13b: the notice names the ID and neither licence while the switch is OFF: '||coalesce(b,'null');
END $$;

-- 14. a captain who had offers off before the grace deadline stays off after approval,
--     and the application view does not hand a regional reviewer an out-of-scope driver id.
DO $$
DECLARE
 un uuid:=gen_random_uuid(); ux uuid:=gen_random_uuid(); ua uuid:=gen_random_uuid(); uo uuid:=gen_random_uuid(); reg uuid:=gen_random_uuid();
 n uuid; x uuid; a jsonb; v jsonb; p text;
BEGIN
 INSERT INTO auth.users(id,email) VALUES
  (un,un::text||'@example.invalid'),(ux,ux::text||'@example.invalid'),
  (ua,ua::text||'@example.invalid'),(uo,uo::text||'@example.invalid');
 INSERT INTO public.users(id,email,role,role_key) VALUES
  (un,un::text||'@example.invalid','delivery',NULL),(ux,ux::text||'@example.invalid','delivery',NULL),
  (ua,ua::text||'@example.invalid','admin',NULL),(uo,uo::text||'@example.invalid','owner','owner')
  ON CONFLICT(id) DO UPDATE SET role=excluded.role,role_key=excluded.role_key;
 UPDATE public.users SET user_type='delivery',verification_status='pending',account_status='active',status='active' WHERE id IN (un,ux);
 UPDATE public.users SET user_type='admin',verification_status='approved',account_status='active',status='active' WHERE id=ua;
 INSERT INTO public.regions(id,code,type,name_ar,name_en,parent_region_id) VALUES(reg,'ZZ790S','city','790S','zz790S',
   (SELECT id FROM public.regions WHERE parent_region_id IS NULL)); -- 1007: hangs under the single platform root
 INSERT INTO public.admin_management(admin_id,supervisor_id,is_active) VALUES(ua,uo,true);
 INSERT INTO public.admin_region_assignments(admin_id,region_id,scope) VALUES(ua,reg,'self');
 INSERT INTO public.admin_permission_grants(admin_id,permission,granted_by) VALUES(ua,'DRIVER_VERIFY',uo);
 PERFORM set_config('request.jwt.claim.sub',un::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.driver_complete_registration('Captain N','01077770008','motorcycle','TN2',NULL);
 PERFORM set_config('role','none',true);
 n:=(a->>'driver_id')::uuid;
 PERFORM set_config('request.jwt.claim.sub',ux::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.driver_complete_registration('Captain X2','01077770009','motorcycle','TX2',NULL);
 PERFORM set_config('role','none',true);
 x:=(a->>'driver_id')::uuid;
 -- N is in the admin's region; X is not, and shares N's phone (a legacy duplicate, made with the guard off)
 INSERT INTO public.user_region_preferences(user_id,region_id,source) VALUES(un,reg,'manual');
 ALTER TABLE public.drivers DISABLE TRIGGER drivers_duplicate_guard_790;
 UPDATE public.drivers SET phone='01077770008' WHERE id=x;
 ALTER TABLE public.drivers ENABLE TRIGGER drivers_duplicate_guard_790;
 -- 1317: this block tests a captain suspended for a missing licence, which is
 -- the three-document rule, so the switch is set ON here and set back at the end.
 PERFORM set_config('request.jwt.claim.sub',uo::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.set_require_captain_vehicle_documents(true);
 ASSERT a->>'ok'='true','14: owner flips the vehicle-document switch ON: '||a::text;
 PERFORM set_config('role','none',true);
 ASSERT public._captain_vehicle_documents_required(),'14: switch reads ON';
 -- N: ID and registration on file, licence missing, offers off by his own choice
 p:='driver_identity/'||n::text||'/a.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',p);
 INSERT INTO public.driver_documents(driver_id,doc_type,file_url,status) VALUES(n,'identity',p,'verified');
 p:='driver_vehicles/'||n::text||'/a.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',p);
 INSERT INTO public.driver_documents(driver_id,doc_type,file_url,status) VALUES(n,'vehicle_registration',p,'verified');
 UPDATE public.drivers SET is_verified=true,verification_status='verified',accepts_deliveries=false,identity_grace_until=now()-interval '1 day' WHERE id=n;
 -- 1317: the registration he holds needs a confirmed date, or it counts as missing
 -- alongside the licence and the block would be testing two gaps instead of one.
 IF to_regprocedure('public.admin_set_driver_document_expiry(uuid,text,date)') IS NOT NULL THEN
  EXECUTE format('SELECT public.admin_set_driver_document_expiry(%L,%L,current_date+365)',n,'vehicle_registration') INTO a;
 END IF;
 PERFORM public.enforce_driver_identity_grace();
 ASSERT (SELECT identity_suspended_at IS NOT NULL AND NOT accepts_deliveries AND identity_suspension_offers_on IS FALSE FROM public.drivers WHERE id=n),'14: the job records that his offers were already off';
 p:='driver_licenses/'||n::text||'/a.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',p);
 INSERT INTO public.driver_documents(driver_id,doc_type,file_url,status) VALUES(n,'driving_license',p,'pending');
 PERFORM set_config('request.jwt.claim.sub',uo::text,true);
 PERFORM set_config('role','authenticated',true);
 -- 1317: the uploaded licence counts only with a confirmed date; without one the
 -- suspension would correctly stay and this block would be asserting the wrong
 -- thing.
 IF to_regprocedure('public.admin_set_driver_document_expiry(uuid,text,date)') IS NOT NULL THEN
  EXECUTE format('SELECT public.admin_set_driver_document_expiry(%L,%L,current_date+365)',n,'driving_license') INTO a;
 END IF;
 a:=public.admin_review_driver_identity(n,true,'29001012345605',NULL);
 ASSERT a->>'success'='true','14: N ID approved: '||a::text;
 PERFORM set_config('role','none',true);
 ASSERT (SELECT identity_suspended_at IS NULL AND identity_suspension_offers_on IS NULL AND NOT accepts_deliveries FROM public.drivers WHERE id=n),'14: approval does not switch his own off back on';
 -- the regional admin sees that a duplicate exists and how many, not who
 PERFORM set_config('request.jwt.claim.sub',ua::text,true);
 PERFORM set_config('role','authenticated',true);
 v:=public.admin_driver_application_view(n);
 ASSERT v->>'success'='true','14: regional admin opens N: '||v::text;
 ASSERT (v->'duplicates'->'phone')='[]'::jsonb,'14: out-of-scope duplicate id is not disclosed: '||(v->'duplicates')::text;
 ASSERT (v->'duplicates'->>'phone_count')='1','14: the duplicate is still reported as a count: '||(v->'duplicates')::text;
 PERFORM set_config('request.jwt.claim.sub',uo::text,true);
 v:=public.admin_driver_application_view(n);
 ASSERT (v->'duplicates'->'phone') @> jsonb_build_array(to_jsonb(x::text)),'14: the owner sees the duplicate id: '||(v->'duplicates')::text;
 PERFORM set_config('role','none',true);
 -- The switch goes back where it was found, in this block's own fixture, so the
 -- next block cannot inherit an ON state and fail for a reason nobody wrote.
 PERFORM set_config('request.jwt.claim.sub',uo::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.set_require_captain_vehicle_documents(false);
 ASSERT a->>'ok'='true','14: owner flips the vehicle-document switch back OFF: '||a::text;
 PERFORM set_config('role','none',true);
 ASSERT NOT public._captain_vehicle_documents_required(),'14: switch reads OFF again';
END $$;

-- 15. CodeRabbit round 3: a reviewed identity is required, a rejection outlives the row,
--     an expired row never blocks adoption or gets verified, offers respect capabilities and
--     the captain's own choice, and the reviewer can open exactly the photo he decides on.
DO $$
DECLARE
 up uuid:=gen_random_uuid(); uq uuid:=gen_random_uuid(); ur uuid:=gen_random_uuid();
 uo uuid:=gen_random_uuid(); ua uuid:=gen_random_uuid(); reg uuid:=gen_random_uuid();
 p uuid; q uuid; r uuid; a jsonb; v jsonb; rc int; pl text; pv text; pid text; wrp text; newp text; rp text;
BEGIN
 INSERT INTO auth.users(id,email) VALUES
  (up,up::text||'@example.invalid'),(uq,uq::text||'@example.invalid'),(ur,ur::text||'@example.invalid'),
  (uo,uo::text||'@example.invalid'),(ua,ua::text||'@example.invalid');
 INSERT INTO public.users(id,email,role,role_key) VALUES
  (up,up::text||'@example.invalid','delivery',NULL),(uq,uq::text||'@example.invalid','delivery',NULL),
  (ur,ur::text||'@example.invalid','delivery',NULL),(ua,ua::text||'@example.invalid','admin',NULL),
  (uo,uo::text||'@example.invalid','owner','owner')
  ON CONFLICT(id) DO UPDATE SET role=excluded.role,role_key=excluded.role_key;
 UPDATE public.users SET user_type='delivery',verification_status='pending',account_status='active',status='active' WHERE id IN (up,uq,ur);
 UPDATE public.users SET user_type='admin',verification_status='approved',account_status='active',status='active' WHERE id=ua;
 INSERT INTO public.regions(id,code,type,name_ar,name_en,parent_region_id) VALUES(reg,'ZZ790T','city','790T','zz790T',
   (SELECT id FROM public.regions WHERE parent_region_id IS NULL)); -- 1007: hangs under the single platform root
 INSERT INTO public.admin_management(admin_id,supervisor_id,is_active) VALUES(ua,uo,true);
 INSERT INTO public.admin_region_assignments(admin_id,region_id,scope) VALUES(ua,reg,'self');
 INSERT INTO public.admin_permission_grants(admin_id,permission,granted_by) VALUES(ua,'DRIVER_VERIFY',uo);
 INSERT INTO public.user_region_preferences(user_id,region_id,source) VALUES(up,reg,'manual');
 -- 1317: this block asserts nothing about the vehicle documents, so it pins the
 -- switch OFF in its own fixture rather than inheriting whatever the block before
 -- it left behind.
 PERFORM set_config('request.jwt.claim.sub',uo::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.set_require_captain_vehicle_documents(false);
 ASSERT a->>'ok'='true','15: owner sets the vehicle-document switch OFF for this block: '||a::text;
 PERFORM set_config('role','none',true);
 ASSERT NOT public._captain_vehicle_documents_required(),'15: switch reads OFF';
 -- P: a normal captain whose ID is uploaded but not yet reviewed
 PERFORM set_config('request.jwt.claim.sub',up::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.driver_complete_registration('Captain P','01077770010','motorcycle','TP1',NULL);
 PERFORM set_config('role','none',true);
 p:=(a->>'driver_id')::uuid;
 pl:='driver_licenses/'||p::text||'/a.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',pl);
 INSERT INTO public.driver_documents(driver_id,doc_type,file_url,status) VALUES(p,'driving_license',pl,'verified');
 pv:='driver_vehicles/'||p::text||'/a.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',pv);
 INSERT INTO public.driver_documents(driver_id,doc_type,file_url,status) VALUES(p,'vehicle_registration',pv,'verified');
 pid:='driver_identity/'||p::text||'/a.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',pid);
 INSERT INTO public.driver_documents(driver_id,doc_type,file_url,status) VALUES(p,'identity',pid,'pending');
 UPDATE public.drivers SET national_id_number='29001012345606' WHERE id=p;
 -- 15a. a pending upload is not an approved identity
 PERFORM set_config('request.jwt.claim.sub',uo::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.review_driver_application(p,true,NULL);
 ASSERT a->>'reason'='IDENTITY_NOT_REVIEWED','15a: approval of an unreviewed ID is refused: '||a::text;
 a:=public.admin_review_driver_identity(p,true,'29001012345606',NULL);
 ASSERT a->>'success'='true','15a: owner reviews the ID: '||a::text;
 -- 791 requires a confirmed licence and registration expiry before approval.
 -- This branch does not carry 791, so date the rows through 791's own admin
 -- RPC only where it exists. With 791 applied the approval below is refused
 -- without this (EXPIRY_REQUIRED), and with it the assertion still proves
 -- what it always meant: approval after the ID review succeeds.
 IF to_regprocedure('public.admin_set_driver_document_expiry(uuid,text,date)') IS NOT NULL THEN
  PERFORM public.admin_set_driver_document_expiry(p,'driving_license',current_date+365);
  PERFORM public.admin_set_driver_document_expiry(p,'vehicle_registration',current_date+365);
 END IF;
 a:=public.review_driver_application(p,true,NULL);
 ASSERT a->>'success'='true','15a: approval after the review: '||a::text;
 PERFORM set_config('role','none',true);
 -- 15b. the reviewer opens exactly the photo he decides on, and nothing else
 PERFORM set_config('request.jwt.claim.sub',ua::text,true);
 ASSERT public._driver_id_photo_review_790(pid),'15b: a scoped DRIVER_VERIFY admin opens the ID photo';
 PERFORM set_config('request.jwt.claim.sub',up::text,true);
 ASSERT NOT public._driver_id_photo_review_790(pid),'15b: the captain himself is not the reviewer';
 ASSERT NOT public._driver_id_photo_review_790(up::text||'/someone-else.jpg'),'15b: an unreferenced file in the bucket is not opened';
 -- 15c. the captain cannot write the saved pre-suspension value
 PERFORM set_config('role','authenticated',true);
 BEGIN UPDATE public.drivers SET identity_suspension_offers_on=true WHERE id=p; RAISE EXCEPTION 'marker write allowed';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
          WHEN raise_exception THEN IF SQLERRM='marker write allowed' THEN RAISE; END IF; END;
 PERFORM set_config('role','none',true);
 -- 15d. a same-key licence resubmission flags re-review and keeps the approved object locked
 UPDATE public.drivers SET rereview_required_at=NULL,rereview_reason=NULL WHERE id=p;
 UPDATE public.driver_documents SET status='pending' WHERE driver_id=p AND doc_type='driving_license';
 ASSERT (SELECT rereview_required_at IS NOT NULL FROM public.drivers WHERE id=p),'15d: same-key resubmission flags re-review';
 PERFORM set_config('request.jwt.claim.sub',up::text,true);
 PERFORM set_config('role','authenticated',true);
 UPDATE storage.objects SET metadata='{"x":1}'::jsonb WHERE bucket_id='driver-documents' AND name=pl;
 GET DIAGNOSTICS rc = ROW_COUNT;
 ASSERT rc=0,'15d: the approved licence object stays locked while the row is pending';
 PERFORM set_config('role','none',true);
 UPDATE public.driver_documents SET status='verified' WHERE driver_id=p AND doc_type='driving_license';
 -- 15e. suspension ends even when the captain has no service types; offers stay off
 UPDATE public.drivers SET identity_suspension_offers_on=true, identity_suspended_at=now(),
   accepts_deliveries=false, service_types=ARRAY[]::text[] WHERE id=p;
 PERFORM set_config('request.jwt.claim.sub',uo::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.admin_review_driver_identity(p,true,'29001012345606',NULL);
 ASSERT a->>'success'='true','15e: approval with empty capabilities succeeds: '||a::text;
 PERFORM set_config('role','none',true);
 ASSERT (SELECT identity_suspended_at IS NULL AND NOT accepts_deliveries FROM public.drivers WHERE id=p),'15e: suspension cleared, offers left off';
 UPDATE public.drivers SET service_types=ARRAY['food']::text[] WHERE id=p;
 -- 15f. the captain's own opt-out during a suspension is his latest choice
 UPDATE public.drivers SET identity_suspension_offers_on=true, identity_suspended_at=now(), accepts_deliveries=false WHERE id=p;
 PERFORM set_config('request.jwt.claim.sub',up::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.update_driver_capabilities(p,ARRAY['food'],false,15,20);
 ASSERT a->>'success'='true','15f: captain sets his own capabilities while suspended: '||a::text;
 PERFORM set_config('role','none',true);
 ASSERT (SELECT identity_suspension_offers_on IS FALSE FROM public.drivers WHERE id=p),'15f: his own off clears the saved value';
 PERFORM set_config('request.jwt.claim.sub',uo::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.admin_review_driver_identity(p,true,'29001012345606',NULL);
 ASSERT a->>'success'='true','15f: approval after his own opt-out: '||a::text;
 PERFORM set_config('role','none',true);
 ASSERT (SELECT identity_suspended_at IS NULL AND NOT accepts_deliveries FROM public.drivers WHERE id=p),'15f: approval does not switch his offers on';
 -- 15g. an expired pending row neither blocks adoption nor gets verified
 PERFORM set_config('request.jwt.claim.sub',uq::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.driver_complete_registration('Captain Q','01077770011','motorcycle','TQ1',NULL);
 PERFORM set_config('role','none',true);
 q:=(a->>'driver_id')::uuid;
 pid:='driver_identity/'||q::text||'/old.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',pid);
 INSERT INTO public.driver_documents(driver_id,doc_type,file_url,status,expires_at) VALUES(q,'identity',pid,'pending',current_date-1);
 wrp:=uq::text||'/id-card-15.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('identity-documents',wrp);
 INSERT INTO public.work_requests(user_id,account_type,service,display_name,id_card_path,status)
  VALUES(uq,'driver','Delivery','Captain Q',wrp,'pending');
 ASSERT public._driver_identity_on_file(q),'15g: the work-request photo counts as on file';
 ASSERT public._driver_adopt_work_request_id(q),'15g: an expired row does not block adoption';
 PERFORM set_config('request.jwt.claim.sub',uo::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.admin_review_driver_identity(q,true,'29001012345607',NULL);
 ASSERT a->>'success'='true','15g: owner reviews the adopted photo: '||a::text;
 PERFORM set_config('role','none',true);
 ASSERT EXISTS(SELECT 1 FROM public.driver_documents WHERE driver_id=q AND doc_type='identity' AND storage_bucket='identity-documents' AND file_url=wrp AND status='verified'),'15g: the adopted photo is the verified one';
 ASSERT NOT EXISTS(SELECT 1 FROM public.driver_documents WHERE driver_id=q AND doc_type='identity' AND file_url=pid AND status='verified'),'15g: the expired row is never verified';
 -- 15h. a rejected photo stays rejected after the row is replaced
 PERFORM set_config('request.jwt.claim.sub',ur::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.driver_complete_registration('Captain R','01077770012','motorcycle','TR1',NULL);
 PERFORM set_config('role','none',true);
 r:=(a->>'driver_id')::uuid;
 wrp:=ur::text||'/id-card-15.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('identity-documents',wrp);
 INSERT INTO public.work_requests(user_id,account_type,service,display_name,id_card_path,status)
  VALUES(ur,'driver','Delivery','Captain R',wrp,'pending');
 PERFORM set_config('request.jwt.claim.sub',uo::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.admin_review_driver_identity(r,false,NULL,'photo unreadable');
 ASSERT a->>'success'='true','15h: owner rejects the work-request photo: '||a::text;
 PERFORM set_config('role','none',true);
 ASSERT public._driver_wr_id_rejected_790(r,wrp),'15h: the rejection is recorded against the photo';
 newp:='driver_identity/'||r::text||'/new.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',newp);
 PERFORM set_config('request.jwt.claim.sub',ur::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.upsert_driver_document(r,'identity',newp,'new.jpg',1,NULL);
 PERFORM set_config('role','none',true);
 -- The replacement is recorded and then its file is not there: the row is
 -- pointed at a path nothing was ever uploaded to. That is the state this used
 -- to reach by deleting the object, and building it needs no privilege and
 -- deletes nothing.
 UPDATE public.driver_documents SET file_url='driver_identity/'||r::text||'/never-uploaded.jpg'
  WHERE driver_id=r AND doc_type='identity' AND file_url=newp;
 ASSERT public._driver_wr_id_rejected_790(r,wrp),'15h: the rejection survives the replacement';
 ASSERT NOT public._driver_identity_on_file(r),'15h: the rejected photo cannot come back through the fallback';
 -- 15j. a rejected driver-documents reference cannot come back at the same key
 rp:='driver_identity/'||r::text||'/rej.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',rp);
 INSERT INTO public.driver_documents(driver_id,doc_type,file_url,status) VALUES(r,'identity',rp,'pending');
 PERFORM set_config('request.jwt.claim.sub',uo::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.admin_review_driver_identity(r,false,NULL,'photo unreadable');
 ASSERT a->>'success'='true','15j: owner rejects the uploaded photo: '||a::text;
 PERFORM set_config('role','none',true);
 -- The same key gets a fresh upload: the row is already there, so this is an
 -- UPDATE of it rather than a delete and re-insert (nothing needs deleting).
 UPDATE storage.objects SET metadata=coalesce(metadata,'{}'::jsonb)||'{"reuploaded":true}'::jsonb
  WHERE bucket_id='driver-documents' AND name=rp;
 PERFORM set_config('request.jwt.claim.sub',ur::text,true);
 PERFORM set_config('role','authenticated',true);
 BEGIN
  a:=public.upsert_driver_document(r,'identity',rp,'again.jpg',1,NULL);
  RAISE EXCEPTION 'rejected reference reused: %',a;
 EXCEPTION WHEN check_violation THEN NULL; END;
 PERFORM set_config('role','none',true);
 ASSERT (SELECT status='rejected' FROM public.driver_documents WHERE driver_id=r AND doc_type='identity' AND file_url=rp),'15j: the rejected reference is still rejected';
 ASSERT NOT public._driver_identity_on_file(r),'15j: grace still counts the ID as missing';
 -- 15i. the view never shows a photo reference that does not exist.
 -- The dangling reference was built in 15h, by never uploading rather than by
 -- deleting, so nothing here removes a file.
 PERFORM set_config('request.jwt.claim.sub',uo::text,true);
 PERFORM set_config('role','authenticated',true);
 v:=public.admin_driver_application_view(r);
 ASSERT (v->'identity'->>'photo') IS NULL,'15i: no photo reference for a missing file: '||(v->'identity')::text;
 PERFORM set_config('role','none',true);
END $$;

SELECT '790 assertions passed; fixtures rolled back' AS result;

ROLLBACK;
