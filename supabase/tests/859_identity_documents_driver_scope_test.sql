-- 859 pgTAP: a captain's ID photo is DRIVER_VERIFY, everyone else keeps
-- MEMBER_VIEW_DOCUMENTS. Rolls everything back.
BEGIN;
DO $$
DECLARE
 ucap uuid:=gen_random_uuid(); uwr uuid:=gen_random_uuid();
 uad uuid:=gen_random_uuid(); uow uuid:=gen_random_uuid();
 reg uuid:=gen_random_uuid();
 cap_doc text; wr_doc text; n int;
BEGIN
 INSERT INTO auth.users(id,email) VALUES
  (ucap,ucap::text||'@example.invalid'),(uwr,uwr::text||'@example.invalid'),
  (uad,uad::text||'@example.invalid'),(uow,uow::text||'@example.invalid');
 INSERT INTO public.users(id,email,role,role_key) VALUES
  (ucap,ucap::text||'@example.invalid','delivery',NULL),
  (uwr,uwr::text||'@example.invalid','customer',NULL),
  (uad,uad::text||'@example.invalid','admin',NULL),
  (uow,uow::text||'@example.invalid','owner','owner')
  ON CONFLICT(id) DO UPDATE SET role=excluded.role,role_key=excluded.role_key;
 UPDATE public.users SET user_type='delivery',verification_status='pending',account_status='active',status='active' WHERE id=ucap;
 UPDATE public.users SET user_type='customer',verification_status='pending',account_status='active',status='active' WHERE id=uwr;
 UPDATE public.users SET user_type='admin',verification_status='approved',account_status='active',status='active' WHERE id=uad;
 INSERT INTO public.regions(id,code,type,name_ar,name_en) VALUES(reg,'ZZ859R','city','859R','zz859R');
 INSERT INTO public.admin_management(admin_id,supervisor_id,is_active) VALUES(uad,uow,true);
 INSERT INTO public.admin_region_assignments(admin_id,region_id,scope) VALUES(uad,reg,'self');
 INSERT INTO public.user_region_preferences(user_id,region_id,source) VALUES(ucap,reg,'manual');
 INSERT INTO public.user_region_preferences(user_id,region_id,source) VALUES(uwr,reg,'manual');

 -- the captain exists as a driver; the applicant does not
 PERFORM set_config('request.jwt.claim.sub',ucap::text,true);
 PERFORM set_config('role','authenticated',true);
 PERFORM public.driver_complete_registration('Captain V','01077770021','motorcycle','TV1',NULL);
 PERFORM set_config('role','none',true);

 cap_doc:=ucap::text||'/id-card-1.jpg';
 wr_doc:=uwr::text||'/id-card-2.jpg';
 -- TEMPORARY: no migration creates the identity-documents bucket yet (it was made in the dashboard on prod). Migration 866 will create it; remove this insert in the PR that lands 866. ON CONFLICT keeps it harmless until then.
 INSERT INTO storage.buckets(id,name,public) VALUES('identity-documents','identity-documents',false) ON CONFLICT (id) DO NOTHING;
 INSERT INTO storage.objects(bucket_id,name) VALUES('identity-documents',cap_doc);
 INSERT INTO storage.objects(bucket_id,name) VALUES('identity-documents',wr_doc);

 -- 1. an admin with document viewing but not verification cannot open the captain's ID
 INSERT INTO public.admin_permission_grants(admin_id,permission,granted_by) VALUES(uad,'MEMBER_VIEW_DOCUMENTS',uow);
 PERFORM set_config('request.jwt.claim.sub',uad::text,true);
 PERFORM set_config('role','authenticated',true);
 SELECT count(*) INTO n FROM storage.objects WHERE bucket_id='identity-documents' AND name=cap_doc;
 ASSERT n=0,'859: a captain ID must not open on MEMBER_VIEW_DOCUMENTS alone, saw '||n;
 -- 2. the same admin still opens a non-driver applicant's photo
 SELECT count(*) INTO n FROM storage.objects WHERE bucket_id='identity-documents' AND name=wr_doc;
 ASSERT n=1,'859: a work-request photo must still open on MEMBER_VIEW_DOCUMENTS, saw '||n;
 PERFORM set_config('role','none',true);
 -- 3. verification rights open the captain's ID
 INSERT INTO public.admin_permission_grants(admin_id,permission,granted_by) VALUES(uad,'DRIVER_VERIFY',uow);
 PERFORM set_config('request.jwt.claim.sub',uad::text,true);
 PERFORM set_config('role','authenticated',true);
 SELECT count(*) INTO n FROM storage.objects WHERE bucket_id='identity-documents' AND name=cap_doc;
 ASSERT n=1,'859: a captain ID must open with DRIVER_VERIFY, saw '||n;
 PERFORM set_config('role','none',true);
 -- 4. the captain still opens his own photo
 PERFORM set_config('request.jwt.claim.sub',ucap::text,true);
 PERFORM set_config('role','authenticated',true);
 SELECT count(*) INTO n FROM storage.objects WHERE bucket_id='identity-documents' AND name=cap_doc;
 ASSERT n=1,'859: the owner must still read his own ID, saw '||n;
 PERFORM set_config('role','none',true);
END $$;
SELECT '859 assertions passed; fixtures rolled back' result;
ROLLBACK;
