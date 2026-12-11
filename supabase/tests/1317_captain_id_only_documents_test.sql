-- Rollback-only synthetic accounts and metadata. No real files or money.
-- Covers 1317: an ID-only captain completes onboarding and is approvable while
-- the driver-licence switch is OFF; the same captain is refused while it is ON.
-- The switch defaults OFF, flips by owner only, and flips back.
--
-- This file is written for a database with 1317 installed. 4c occupies
-- assertions 41-46 of the 84 in this file: 41 and 42 are its precondition (the
-- two _*_1317 helpers it calls exist), 43-46 are the case itself. The
-- precondition is ASSERTed rather than skipped, so a database rolled back past
-- 1317 fails at 41 with the missing helper's name instead of reporting a green
-- suite in which 4c never ran. A run that stops at 41 costs assertions 43-46.
BEGIN;

-- storage.objects has an FK to storage.buckets and the pgTAP database starts with
-- no buckets: the real project creates them outside the migration chain. Seed the
-- two this file uses, in the rolled-back transaction (same pattern as 474/478/611).
INSERT INTO storage.buckets(id,name) VALUES
 ('driver-documents','driver-documents'),('identity-documents','identity-documents')
 ON CONFLICT DO NOTHING;

DO $$
DECLARE
 u uuid:=gen_random_uuid(); u2 uuid:=gen_random_uuid(); u3 uuid:=gen_random_uuid(); u4 uuid:=gen_random_uuid(); u5 uuid:=gen_random_uuid();
 admin_uid uuid:=gen_random_uuid();
 admin2 uuid:=gen_random_uuid();
 country_region uuid:=gen_random_uuid();
 d uuid; d2 uuid; d3 uuid; d4 uuid; d5 uuid; a jsonb; p text; v jsonb; n integer;
BEGIN
 INSERT INTO auth.users(id,email) VALUES(u,u::text||'@example.invalid'),(u2,u2::text||'@example.invalid'),(u3,u3::text||'@example.invalid'),(u4,u4::text||'@example.invalid'),(u5,u5::text||'@example.invalid'),(admin_uid,admin_uid::text||'@example.invalid'),(admin2,admin2::text||'@example.invalid');
 INSERT INTO public.users(id,email,role,role_key) VALUES
  (u,u::text||'@example.invalid','delivery',NULL),(u2,u2::text||'@example.invalid','delivery',NULL),
  (u3,u3::text||'@example.invalid','delivery',NULL),
  (u4,u4::text||'@example.invalid','delivery',NULL),
  (u5,u5::text||'@example.invalid','delivery',NULL),
  (admin_uid,admin_uid::text||'@example.invalid','owner','owner'),
  (admin2,admin2::text||'@example.invalid','admin','operations_admin')
  ON CONFLICT(id) DO UPDATE SET role=excluded.role,role_key=excluded.role_key;
 UPDATE public.users SET user_type='delivery',verification_status='pending',account_status='active',status='active' WHERE id IN (u,u2,u3,u4,u5);
 -- A non-owner admin who is a COUNTRY admin: the UPDATE policy on
 -- platform_settings is _is_country_admin_uid (367), not is_admin(), so an
 -- active admin with no region assignment matches zero rows and never
 -- reaches the guard trigger. The descendants-scope assignment on a
 -- top-level (country) region below lets the UPDATE match the row and
 -- reach the guard -- while admin2 is still not the owner, so the guard
 -- must refuse the column write.
 INSERT INTO public.admin_management(admin_id,supervisor_id,is_active) VALUES(admin2,admin_uid,true)
  ON CONFLICT(admin_id) DO UPDATE SET is_active=true;
 INSERT INTO public.regions(id, code, parent_region_id, country_code, type, name_ar, name_en)
 VALUES (country_region, 'EG-1317-' || left(country_region::text, 8), NULL, 'EG', 'country', 'مصر (اختبار 1317)', 'Egypt (1317 test)')
 ON CONFLICT DO NOTHING;
 INSERT INTO public.admin_region_assignments(admin_id, region_id, scope)
 VALUES (admin2, country_region, 'descendants')
 ON CONFLICT DO NOTHING;
 ASSERT public._is_country_admin_uid(admin2), 'admin2 is a country admin (non-owner)';
 ASSERT NOT public._is_owner_uid(admin2), 'admin2 is not the owner';

 -- NOTE on ordering: the gate assertions (sections 1-2) run BEFORE the
 -- switch-shape assertions, because the gate is what this file exists to
 -- prove. The column and the reader both exist in this tree, so nothing below
 -- is skipped: every assertion runs on every execution.

 -- Register captain 1 as himself (creates driver + vehicle).
 PERFORM set_config('request.jwt.claim.sub',u::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.driver_complete_registration('Captain ID One','01011122233','motorcycle','ID111',NULL);
 PERFORM set_config('role','none',true);
 d:=(a->>'driver_id')::uuid;
 IF d IS NULL THEN RAISE EXCEPTION 'registration failed: %',a; END IF;

 -- 1. No documents at all: onboarding refused, nothing ready, missing is identity only.
 PERFORM set_config('request.jwt.claim.sub',u::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.complete_driver_onboarding(d);
 ASSERT a->>'reason'='REQUIRED_DOCUMENTS_MISSING','onboarding without ID: '||a::text;
 PERFORM set_config('role','none',true);
 ASSERT NOT public.driver_application_documents_ready(d),'predicate false without ID';
 ASSERT NOT public.driver_approval_documents_ready(d),'approval docs not ready without ID';
 ASSERT public.driver_missing_documents_790(d)=ARRAY['identity'::text],'missing is identity only while OFF';

 -- 2. ID only: onboarding completes; after the admin reviews the ID, approval succeeds.
 p:='driver_identity/'||d::text||'/id.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',p);
 INSERT INTO public.driver_documents(driver_id,doc_type,file_url,status) VALUES(d,'identity',p,'pending');
 ASSERT public.driver_application_documents_ready(d),'predicate true with ID only while OFF';
 ASSERT public.driver_missing_documents_790(d)=ARRAY[]::text[],'nothing missing with ID only while OFF';
 PERFORM set_config('request.jwt.claim.sub',u::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.complete_driver_onboarding(d);
 ASSERT a->>'success'='true','onboarding completes with ID only while OFF: '||a::text;
 PERFORM set_config('role','none',true);
 ASSERT (SELECT onboarding_completed FROM public.drivers WHERE id=d),'onboarding_completed set';
 PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.admin_review_driver_identity(d,true,'29001011234567',NULL);
 ASSERT a->>'success'='true','identity approved: '||a::text;
 -- 1317 section 9 closes this wrapper to the client roles: read it as owner, and
 -- read the admin screen's own answer as the admin, which is the path that ships.
 PERFORM set_config('role','none',true);
 ASSERT public.driver_approval_documents_ready(d),'approval docs ready with ID only while OFF';
 PERFORM set_config('role','authenticated',true);
 v:=public.admin_driver_application_view(d);
 ASSERT (v->>'ready_to_approve')::boolean IS TRUE,'view ready_to_approve with ID only while OFF';
 a:=public.review_driver_application(d,true,NULL);
 ASSERT a->>'success'='true','approved with ID only while OFF: '||a::text;
 PERFORM set_config('role','none',true);
 ASSERT (SELECT is_verified FROM public.drivers WHERE id=d),'driver verified';

 -- The switch defaults OFF and both views expose it.
 ASSERT NOT public._captain_vehicle_documents_required(),'switch defaults OFF';
 ASSERT (SELECT require_captain_vehicle_documents FROM public.platform_public_config WHERE id='default') IS FALSE,'view reads OFF';
 ASSERT EXISTS(SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='platform_public_config' AND column_name='require_captain_vehicle_documents'),'view exposes the switch';
 ASSERT EXISTS(SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='app_public_config' AND column_name='require_captain_vehicle_documents'),'owner view exposes the switch';

 -- 3. Flip the switch ON (owner only): a second ID-only captain is refused at both gates.
 PERFORM set_config('request.jwt.claim.sub',u2::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.driver_complete_registration('Captain ID Two','01044455566','motorcycle','ID222',NULL);
 PERFORM set_config('role','none',true);
 d2:=(a->>'driver_id')::uuid;
 IF d2 IS NULL THEN RAISE EXCEPTION 'registration 2 failed: %',a; END IF;
 p:='driver_identity/'||d2::text||'/id.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',p);
 INSERT INTO public.driver_documents(driver_id,doc_type,file_url,status) VALUES(d2,'identity',p,'pending');
 PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.set_require_captain_vehicle_documents(true);
 ASSERT a->>'ok'='true','owner flips switch ON: '||a::text;
 PERFORM set_config('role','none',true);
 ASSERT public._captain_vehicle_documents_required(),'switch reads ON';
 ASSERT (SELECT require_captain_vehicle_documents FROM public.platform_public_config WHERE id='default') IS TRUE,'view reads ON';
 ASSERT NOT public.driver_application_documents_ready(d2),'predicate false with ID only while ON';
 ASSERT public.driver_missing_documents_790(d2)=ARRAY['driving_license'::text,'vehicle_registration'::text],'missing is the two licences while ON';
 ASSERT NOT public.driver_approval_documents_ready(d2),'approval docs not ready with ID only while ON';
 PERFORM set_config('request.jwt.claim.sub',u2::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.complete_driver_onboarding(d2);
 ASSERT a->>'reason'='REQUIRED_DOCUMENTS_MISSING','onboarding refused with ID only while ON: '||a::text;
 PERFORM set_config('role','none',true);
 PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.admin_review_driver_identity(d2,true,'29002021234567',NULL);
 ASSERT a->>'success'='true','identity 2 approved: '||a::text;
 a:=public.review_driver_application(d2,true,NULL);
 ASSERT a->>'reason'='REQUIRED_DOCUMENTS_MISSING','approval refused with ID only while ON: '||a::text;
 PERFORM set_config('role','none',true);

 -- 4. Add the two licences (+ admin-confirmed expiry): both gates pass while ON.
 p:='driver_licenses/'||d2::text||'/a.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',p);
 INSERT INTO public.driver_documents(driver_id,doc_type,file_url,status) VALUES(d2,'driving_license',p,'pending');
 p:='driver_vehicles/'||d2::text||'/a.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',p);
 INSERT INTO public.driver_documents(driver_id,doc_type,file_url,status) VALUES(d2,'vehicle_registration',p,'pending');
 PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.admin_set_driver_document_expiry(d2,'driving_license',current_date+365);
 ASSERT a->>'success'='true','licence expiry: '||a::text;
 a:=public.admin_set_driver_document_expiry(d2,'vehicle_registration',current_date+365);
 ASSERT a->>'success'='true','registration expiry: '||a::text;
 -- The predicate is server-side only (1314 revoked it from authenticated
 -- with no grant); read it as owner, then resume as admin.
 PERFORM set_config('role','none',true);
 ASSERT public.driver_application_documents_ready(d2),'predicate true with all three while ON';
 ASSERT public.driver_missing_documents_790(d2)=ARRAY[]::text[],'nothing missing with all three while ON';
 PERFORM set_config('role','authenticated',true);
 a:=public.review_driver_application(d2,true,NULL);
 ASSERT a->>'success'='true','approved with all three while ON: '||a::text;
 PERFORM set_config('role','none',true);
 ASSERT (SELECT is_verified FROM public.drivers WHERE id=d2),'driver 2 verified';

 -- 4b. The case that settles the presence rule, and the only assertion here that
 -- can fail while both functions are individually consistent: a captain whose
 -- licence row exists with no expiry at all. Readiness and approval are tied
 -- together, because either answer is self-consistent on its own - what must not
 -- happen is one saying yes while the other says no about the same captain,
 -- which is what this tree did before the rule existed.
 -- The switch is asserted here rather than assumed: a case that rides on the
 -- default is a snapshot of a default, not a test of a rule.
 ASSERT public._captain_vehicle_documents_required(),'4b: the switch is ON for this case, set in section 3';
 PERFORM set_config('request.jwt.claim.sub',u3::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.driver_complete_registration('Captain ID Three','01011122244','motorcycle','ID333',NULL);
 PERFORM set_config('role','none',true);
 d3:=(a->>'driver_id')::uuid;
 IF d3 IS NULL THEN RAISE EXCEPTION 'registration 3 failed: %',a; END IF;
 -- identity present and admin-confirmed
 p:='driver_identity/'||d3::text||'/id.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',p);
 INSERT INTO public.driver_documents(driver_id,doc_type,file_url,status) VALUES(d3,'identity',p,'pending');
 -- registration present with a confirmed future expiry
 p:='driver_vehicles/'||d3::text||'/a.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',p);
 INSERT INTO public.driver_documents(driver_id,doc_type,file_url,status) VALUES(d3,'vehicle_registration',p,'pending');
 PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.admin_review_driver_identity(d3,true,'29001012345999',NULL);
 ASSERT a->>'success'='true','4b: d3 identity reviewed: '||a::text;
 a:=public.admin_set_driver_document_expiry(d3,'vehicle_registration',current_date+365);
 ASSERT a->>'success'='true','4b: d3 registration expiry confirmed: '||a::text;
 -- the licence row exists and its file is in storage, and no expiry is set on it
 -- anywhere: both expiry columns stay NULL. This is the row the two rules
 -- disagreed about, and the row the file never created before.
 -- 1317: written as the owner, like every other fixture in this file.
 -- driver_documents carries RLS with a SELECT policy only, so an INSERT as
 -- authenticated is refused. The row is the fixture's write; the RPC after it is
 -- the client's.
 PERFORM set_config('role','none',true);
 p:='driver_licenses/'||d3::text||'/a.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',p);
 INSERT INTO public.driver_documents(driver_id,doc_type,file_url,status) VALUES(d3,'driving_license',p,'pending');
 ASSERT (SELECT expires_at IS NULL AND expires_confirmed_at IS NULL FROM public.driver_documents WHERE driver_id=d3 AND doc_type='driving_license'),'4b: the licence row carries no expiry, which is the point';
 PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.review_driver_application(d3,true,NULL);
 PERFORM set_config('role','none',true);
 ASSERT public.driver_approval_documents_ready(d3) = (a->>'success'='true'),
  'readiness and approval disagree about a captain whose licence has no expiry: ready='||public.driver_approval_documents_ready(d3)::text||' approval='||coalesce(a::text,'null');
 -- The captain's own path, same rule and same sentence: he uploaded the licence,
 -- so what he reads is that its date is what is missing, not the document.
 PERFORM set_config('request.jwt.claim.sub',u3::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.complete_driver_onboarding(d3);
 ASSERT a->>'reason'='EXPIRY_REQUIRED','a captain who uploaded his licence is told the date is missing, not the document: '||a::text;
 PERFORM set_config('role','none',true);

 -- 4c. The same captain with one change: his ID has passed its date. The row is
 -- uploaded and it is not on file, which is the shape the rule calls "waiting for
 -- a date" - but no admin can confirm a date on an identity (791's setter accepts
 -- only the expiry-bearing types), so that answer would leave him waiting for
 -- something nobody can do. The document is what he needs, and the notice says so
 -- without the waiting marker.
 -- 4c calls two helpers that exist only while 1317 is installed. That is this
 -- file's premise, so it is asserted here rather than skipped: a database where
 -- they are absent is not the database this file was written for, and it must
 -- fail loudly, naming them, instead of passing quietly with 4c not run.
 ASSERT to_regprocedure('public._driver_missing_docs_ar_1317(uuid,text[])') IS NOT NULL,
  '4c precondition: public._driver_missing_docs_ar_1317(uuid,text[]) does not exist. This file requires 1317 installed (supabase/migrations/1317_captain_id_only_documents.sql); on a database rolled back past 1317 every assertion below it was written for a shape that is not there';
 ASSERT to_regprocedure('public._driver_missing_awaiting_expiry_1317(uuid,text[])') IS NOT NULL,
  '4c precondition: public._driver_missing_awaiting_expiry_1317(uuid,text[]) does not exist. This file requires 1317 installed; run it against the migration chain, not against a rolled-back database';
 UPDATE public.driver_documents SET expires_at=current_date-1, expires_confirmed_at=now()
  WHERE driver_id=d3 AND doc_type='identity';
 ASSERT public.driver_missing_documents_790(d3) @> ARRAY['identity'],'4c: an expired ID is in the missing list';
 ASSERT public._driver_missing_docs_ar_1317(d3,ARRAY['identity']) NOT LIKE '%مرفوعة ومستنية%',
  '4c: an expired ID is not described as waiting for a date: '||public._driver_missing_docs_ar_1317(d3,ARRAY['identity']);
 ASSERT NOT public._driver_missing_awaiting_expiry_1317(d3,ARRAY['identity']),'4c: the identity entry is not awaiting a confirmed date';
 PERFORM set_config('request.jwt.claim.sub',u3::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.complete_driver_onboarding(d3);
 ASSERT a->>'reason'='REQUIRED_DOCUMENTS_MISSING','4c: an expired ID is a document to upload, not a date to confirm: '||a::text;
 PERFORM set_config('role','none',true);

 -- 5. Flip OFF again: the switch is a live toggle, and a non-owner cannot flip it.
 PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.set_require_captain_vehicle_documents(false);
 ASSERT a->>'ok'='true','owner flips switch OFF: '||a::text;
 PERFORM set_config('role','none',true);
 ASSERT NOT public._captain_vehicle_documents_required(),'switch reads OFF again';

 -- 5b. The direction of the rule, pinned (fix, HOLD item 1): the screen and
 -- the approval give the same answer about the same captain, in both states.
 -- This captain is the ID-only shape - identity on file and reviewed - with
 -- one row he did not have to upload: a licence whose date an admin confirmed
 -- and which has since passed. With the switch ON that row refuses him, and
 -- the screen says so too; with it OFF the row is not required, so it does
 -- not refuse him, and the screen says so too. The earlier cut refused the
 -- expired row in both states while the screen said ready with it OFF, so the
 -- screen said approve and the approval said no about the same captain; this
 -- is the case that goes red if that mismatch comes back.
 PERFORM set_config('request.jwt.claim.sub',u4::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.driver_complete_registration('Captain ID Four','01011122255','motorcycle','ID444',NULL);
 PERFORM set_config('role','none',true);
 d4:=(a->>'driver_id')::uuid;
 IF d4 IS NULL THEN RAISE EXCEPTION 'registration 4 failed: %',a; END IF;
 p:='driver_identity/'||d4::text||'/id.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',p);
 INSERT INTO public.driver_documents(driver_id,doc_type,file_url,status) VALUES(d4,'identity',p,'pending');
 PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.admin_review_driver_identity(d4,true,'29001012346004',NULL);
 ASSERT a->>'success'='true','5b: d4 identity reviewed: '||a::text;
 PERFORM set_config('role','none',true);
 p:='driver_licenses/'||d4::text||'/a.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',p);
 INSERT INTO public.driver_documents(driver_id,doc_type,file_url,status,expires_at,expires_confirmed_at,expires_confirmed_by)
  VALUES(d4,'driving_license',p,'verified',current_date-1,now(),admin_uid);
 -- A valid registration, so the expired licence is the only thing the ON
 -- refusal below can be about: without it the fixture does not isolate the
 -- licence, because the missing registration could refuse him instead.
 p:='driver_vehicles/'||d4::text||'/a.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',p);
 INSERT INTO public.driver_documents(driver_id,doc_type,file_url,status,expires_at,expires_confirmed_at,expires_confirmed_by)
  VALUES(d4,'vehicle_registration',p,'verified',current_date+30,now(),admin_uid);
 -- ON first: the expired row refuses, and the screen agrees.
 PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.set_require_captain_vehicle_documents(true);
 ASSERT a->>'ok'='true','5b: owner flips switch ON: '||a::text;
 PERFORM set_config('role','none',true);
 ASSERT public._captain_vehicle_documents_required(),'5b: the switch is ON for the refusal half';
 PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
 PERFORM set_config('role','authenticated',true);
 v:=public.admin_driver_application_view(d4);
 ASSERT (v->>'ready_to_approve')::boolean IS FALSE,'5b: view not ready with an expired licence while ON';
 a:=public.review_driver_application(d4,true,NULL);
 ASSERT a->>'reason'='EXPIRY_REQUIRED','5b: an expired licence is refused with the switch ON: '||a::text;
 -- The predicate is read as the session user, not as authenticated: 1314
 -- revoked EXECUTE on it from authenticated, so a direct call as
 -- authenticated is refused. (Same pattern as 4b.)
 PERFORM set_config('role','none',true);
 ASSERT public.driver_approval_documents_ready(d4) = (a->>'success'='true'),
  '5b: readiness and approval disagree with an expired licence while ON';
 -- Then OFF: the same row does not refuse, and the screen agrees.
 PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.set_require_captain_vehicle_documents(false);
 ASSERT a->>'ok'='true','5b: owner flips switch OFF: '||a::text;
 PERFORM set_config('role','none',true);
 ASSERT NOT public._captain_vehicle_documents_required(),'5b: the switch is OFF for the approval half';
 PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
 PERFORM set_config('role','authenticated',true);
 v:=public.admin_driver_application_view(d4);
 ASSERT (v->>'ready_to_approve')::boolean IS TRUE,'5b: view ready with an expired licence while OFF';
 a:=public.review_driver_application(d4,true,NULL);
 ASSERT a->>'success'='true','5b: the same captain is approved with the switch OFF: '||a::text;
 -- The predicate is read as the session user, not as authenticated (see ON half).
 PERFORM set_config('role','none',true);
 ASSERT public.driver_approval_documents_ready(d4) = (a->>'success'='true'),
  '5b: readiness and approval disagree with an expired licence while OFF';
 ASSERT (SELECT is_verified FROM public.drivers WHERE id=d4),'5b: d4 verified';
 -- A delivery user cannot flip the setter; a non-owner ADMIN cannot write
 -- the column directly. The UPDATE policy on platform_settings is
 -- _is_country_admin_uid (367), not is_admin(): this admin is a country
 -- admin (region assignment above), so the policy passes and the row
 -- matches -- but he is not the owner, so the guard trigger must refuse.
 -- (A delivery user is not a country admin, so his UPDATE would match 0
 -- rows and prove RLS, not the guard; the column-write attempt uses the
 -- country admin instead.)
 PERFORM set_config('request.jwt.claim.sub',u::text,true);
 PERFORM set_config('role','authenticated',true);
 BEGIN
  a:=public.set_require_captain_vehicle_documents(true);
  RAISE EXCEPTION 'non-owner flip allowed';
 EXCEPTION WHEN raise_exception THEN
  IF SQLERRM='non-owner flip allowed' THEN RAISE; END IF;
 END;
 PERFORM set_config('request.jwt.claim.sub',admin2::text,true);
 BEGIN
  UPDATE public.platform_settings SET require_captain_vehicle_documents=true WHERE id='default';
  RAISE EXCEPTION 'non-owner column write allowed';
 EXCEPTION WHEN raise_exception THEN
  -- The guard raises plain RAISE EXCEPTION (P0001), not insufficient_privilege.
  IF SQLERRM='non-owner column write allowed' THEN RAISE; END IF;
  IF SQLERRM NOT LIKE '%Only the platform owner can change driver licence requirements%' THEN RAISE; END IF;
 END;
 PERFORM set_config('role','none',true);
 ASSERT NOT public._captain_vehicle_documents_required(),'switch still OFF after the column-write attempt';

 -- A non-owner ADMIN cannot reach the column through the setter either: the
 -- RPC checks the owner itself, before any column write. Same shape as the
 -- cases above - a setter that answers ok:false without raising fails the
 -- case rather than passing it, and the switch is read after the attempt so a
 -- silent flip is caught even if a handler swallowed the exception.
 PERFORM set_config('request.jwt.claim.sub',admin2::text,true);
 PERFORM set_config('role','authenticated',true);
 BEGIN
  a:=public.set_require_captain_vehicle_documents(true);
  RAISE EXCEPTION 'non-owner admin flip allowed';
 EXCEPTION WHEN raise_exception THEN
  IF SQLERRM='non-owner admin flip allowed' THEN RAISE; END IF;
  IF SQLERRM NOT LIKE '%Only the platform owner can change driver licence requirements%' THEN RAISE; END IF;
 END;
 PERFORM set_config('role','none',true);
 ASSERT NOT public._captain_vehicle_documents_required(),'switch still OFF after non-owner admin setter call';

 -- service_role, carrying the OWNER's subject. This case records what the role
 -- does and does not buy, and the answer is not "service_role is refused": the
 -- setter's owner check reads the uid claim, not the role, so a service_role
 -- session presenting the owner's uid flips the switch exactly as the owner
 -- does. That is correct rather than a hole. service_role is the server's own
 -- key, it carries BYPASSRLS, and anything holding it can write this column
 -- directly anyway - this guard was never what defends against it. What the
 -- guard does defend is a non-owner admin and a delivery user, which are the
 -- cases above. And the uid claim is signed by the platform, so a client cannot
 -- present the owner's uid to reach this path.
 PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
 PERFORM set_config('role','service_role',true);
 a:=public.set_require_captain_vehicle_documents(true);
 ASSERT a->>'ok'='true','service_role carrying the owner subject flips the switch: '||a::text;
 PERFORM set_config('role','none',true);
 ASSERT public._captain_vehicle_documents_required(),'switch reads ON after the service_role flip';
 -- And back, so the file ends where it started whatever the case above proved.
 PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
 PERFORM set_config('role','service_role',true);
 a:=public.set_require_captain_vehicle_documents(false);
 ASSERT a->>'ok'='true','service_role flips it back: '||a::text;
 PERFORM set_config('role','none',true);
 ASSERT NOT public._captain_vehicle_documents_required(),'switch reads OFF again';

 -- What is deliberately NOT asserted here, stated so it is a fact rather than a
 -- gap: the guard trigger returns early when auth.uid() IS NULL, so a
 -- service_role caller writing the column directly, with no JWT, is not
 -- stopped by it. That is the server's own key, and the setter above is the
 -- path every client and job uses, so the direct write is not exercised.
 ASSERT NOT public._captain_vehicle_documents_required(),'switch still OFF at the end of the non-owner and role cases';

 -- 6. The nightly sweep reads the switch (1317; Abqar's decision by
 -- delegation from the Founder). A captain approved under OFF with an expired
 -- licence is not flagged and not held while OFF; the sweep sends the
 -- courtesy notice only. Flip the switch ON and the same captain is flagged,
 -- and held after the 14-day grace. Flip it back OFF and the flag alone
 -- does not hold him, because the licence is optional then.
 PERFORM set_config('request.jwt.claim.sub',u5::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.driver_complete_registration('Captain ID Five','01011122266','motorcycle','ID555',NULL);
 PERFORM set_config('role','none',true);
 d5:=(a->>'driver_id')::uuid;
 IF d5 IS NULL THEN RAISE EXCEPTION 'registration 5 failed: %',a; END IF;
 p:='driver_identity/'||d5::text||'/id.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',p);
 INSERT INTO public.driver_documents(driver_id,doc_type,file_url,status) VALUES(d5,'identity',p,'pending');
 p:='driver_licenses/'||d5::text||'/a.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',p);
 INSERT INTO public.driver_documents(driver_id,doc_type,file_url,status,expires_at,expires_confirmed_at,expires_confirmed_by)
  VALUES(d5,'driving_license',p,'verified',current_date-1,now(),admin_uid);
 p:='driver_vehicles/'||d5::text||'/a.jpg'; INSERT INTO storage.objects(bucket_id,name) VALUES('driver-documents',p);
 INSERT INTO public.driver_documents(driver_id,doc_type,file_url,status,expires_at,expires_confirmed_at,expires_confirmed_by)
  VALUES(d5,'vehicle_registration',p,'verified',current_date+30,now(),admin_uid);
 PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.admin_review_driver_identity(d5,true,'29001012346005',NULL);
 ASSERT a->>'success'='true','6: d5 identity reviewed: '||a::text;
 PERFORM set_config('role','none',true);
 ASSERT NOT public._captain_vehicle_documents_required(),'6: switch reads OFF';
 PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.review_driver_application(d5,true,NULL);
 ASSERT a->>'success'='true','6: d5 approved with an expired licence while OFF: '||a::text;
 PERFORM set_config('role','none',true);
 UPDATE public.drivers SET accepts_deliveries=true WHERE id=d5;
 -- OFF: the sweep does not flag the expired licence and does not hold him.
 -- It sends the courtesy notice only.
 n:=public.enforce_driver_holds_791();
 ASSERT (SELECT doc_expiry_flagged_at IS NULL AND offers_hold_at IS NULL AND accepts_deliveries FROM public.drivers WHERE id=d5),'6: no flag and no hold while OFF';
 ASSERT (SELECT count(*)=1 FROM public.notifications WHERE idempotency_key LIKE 'driver_doc_expired_courtesy_791:'||d5||':%'),'6: courtesy notice sent while OFF';
 ASSERT (SELECT count(*)=0 FROM public.notifications WHERE idempotency_key LIKE 'driver_doc_expired_791:'||d5||':%'),'6: no hold-backed notice while OFF';
 -- ON: the same sweep flags him.
 PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.set_require_captain_vehicle_documents(true);
 ASSERT a->>'ok'='true','6: owner flips switch ON: '||a::text;
 PERFORM set_config('role','none',true);
 ASSERT public._captain_vehicle_documents_required(),'6: switch reads ON';
 n:=public.enforce_driver_holds_791();
 ASSERT (SELECT doc_expiry_flagged_at IS NOT NULL AND offers_hold_at IS NULL AND accepts_deliveries FROM public.drivers WHERE id=d5),'6: flagged, no hold yet while ON';
 ASSERT (SELECT count(*)=1 FROM public.notifications WHERE idempotency_key LIKE 'driver_doc_expired_791:'||d5||':%'),'6: hold-backed notice sent while ON';
 -- After the 14-day grace, the hold follows while ON.
 UPDATE public.drivers SET doc_expiry_flagged_at=now()-interval '15 days' WHERE id=d5;
 n:=public.enforce_driver_holds_791();
 ASSERT (SELECT offers_hold_reason='document_expiry' AND NOT accepts_deliveries AND is_verified FROM public.drivers WHERE id=d5),'6: held after grace while ON';
 -- Release on a new expiry, so the flip-back half starts clean.
 PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.admin_set_driver_document_expiry(d5,'driving_license',current_date+365);
 PERFORM set_config('role','none',true);
 ASSERT (SELECT offers_hold_at IS NULL AND accepts_deliveries AND doc_expiry_flagged_at IS NULL FROM public.drivers WHERE id=d5),'6: released on new expiry';
 -- Flag him again while ON, then flip the switch OFF: the flag alone does not
 -- hold him, because the licence is optional then.
 UPDATE public.driver_documents SET expires_at=current_date-1 WHERE driver_id=d5 AND doc_type='driving_license';
 n:=public.enforce_driver_holds_791();
 ASSERT (SELECT doc_expiry_flagged_at IS NOT NULL FROM public.drivers WHERE id=d5),'6: flagged again while ON';
 UPDATE public.drivers SET doc_expiry_flagged_at=now()-interval '15 days' WHERE id=d5;
 PERFORM set_config('request.jwt.claim.sub',admin_uid::text,true);
 PERFORM set_config('role','authenticated',true);
 a:=public.set_require_captain_vehicle_documents(false);
 ASSERT a->>'ok'='true','6: owner flips switch OFF: '||a::text;
 PERFORM set_config('role','none',true);
 ASSERT NOT public._captain_vehicle_documents_required(),'6: switch reads OFF again';
 n:=public.enforce_driver_holds_791();
 ASSERT (SELECT offers_hold_at IS NULL AND accepts_deliveries FROM public.drivers WHERE id=d5),'6: flag alone does not hold while OFF';
 -- Leave the switch OFF, as the file started.
 ASSERT NOT public._captain_vehicle_documents_required(),'6: switch still OFF at the end';
END $$;

SELECT '1317 assertions passed; fixtures rolled back' AS result;

ROLLBACK;

