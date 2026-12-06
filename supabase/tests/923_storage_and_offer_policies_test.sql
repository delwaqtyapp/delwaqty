-- Run after 923 (and 922). Everything is rolled back.
-- Fixtures: a zero-grant region admin (A), an admin with an explicit
-- OFFER_CREATE grant (B), a member who owns the folders (M), a merchant in the
-- admin's region, a complaint M filed, and a chat room M is in.
BEGIN;

INSERT INTO auth.users(id, email) VALUES
 ('80400000-0000-4000-8000-0000000000a1','804-admin-a@804.invalid'),
 ('80400000-0000-4000-8000-0000000000b1','804-admin-b@804.invalid'),
 ('80400000-0000-4000-8000-0000000000e1','804-member@804.invalid');

UPDATE public.users SET role='admin', user_type='admin', account_status='active'
 WHERE id IN ('80400000-0000-4000-8000-0000000000a1','80400000-0000-4000-8000-0000000000b1');
UPDATE public.users SET region_id='a9d7bc64-4ce6-5fda-b741-8d9ba45841f1'
 WHERE id='80400000-0000-4000-8000-0000000000e1';

INSERT INTO public.admin_management(admin_id, supervisor_id, is_active, created_by) VALUES
 ('80400000-0000-4000-8000-0000000000a1','8a23b719-a923-4a18-bd6e-04972097fb4b',true,'8a23b719-a923-4a18-bd6e-04972097fb4b'),
 ('80400000-0000-4000-8000-0000000000b1','8a23b719-a923-4a18-bd6e-04972097fb4b',true,'8a23b719-a923-4a18-bd6e-04972097fb4b');
INSERT INTO public.admin_region_assignments(admin_id, region_id, scope) VALUES
 ('80400000-0000-4000-8000-0000000000a1','a9d7bc64-4ce6-5fda-b741-8d9ba45841f1','self'),
 ('80400000-0000-4000-8000-0000000000b1','a9d7bc64-4ce6-5fda-b741-8d9ba45841f1','self');
INSERT INTO public.admin_permission_grants(admin_id, permission, region_id, granted_by)
VALUES ('80400000-0000-4000-8000-0000000000b1','OFFER_CREATE',NULL,'8a23b719-a923-4a18-bd6e-04972097fb4b');

INSERT INTO public.user_region_preferences(user_id, region_id, source)
VALUES ('80400000-0000-4000-8000-0000000000e1','a9d7bc64-4ce6-5fda-b741-8d9ba45841f1','manual');

-- The merchant's region comes from its coordinates, the same way
-- _merchant_region_id resolves a real one.
INSERT INTO public.merchants(id, name, latitude, longitude)
VALUES ('80400000-0000-4000-8000-0000000000f1','804 Merchant',30.056,31.344);
INSERT INTO public.offers(id, merchant_id, title, discount_type, discount_value, is_active)
VALUES ('80400000-0000-4000-8000-0000000000f2','80400000-0000-4000-8000-0000000000f1','804 Offer','percentage',10,true);

INSERT INTO public.complaints(id, complainant_id, description, status)
VALUES ('80400000-0000-4000-8000-0000000000f3','80400000-0000-4000-8000-0000000000e1','804 complaint','pending');

INSERT INTO public.chat_rooms(id, participant_ids, room_type)
VALUES ('80400000-0000-4000-8000-0000000000f4', ARRAY['80400000-0000-4000-8000-0000000000e1']::uuid[], 'general');

DO $$
DECLARE
  v_a uuid := '80400000-0000-4000-8000-0000000000a1';
  v_b uuid := '80400000-0000-4000-8000-0000000000b1';
  v_m uuid := '80400000-0000-4000-8000-0000000000e1';
  v_owner uuid := '8a23b719-a923-4a18-bd6e-04972097fb4b';
  v_offer uuid := '80400000-0000-4000-8000-0000000000f2';
  v_n int;
BEGIN
  -- T1 profiles bucket: the folder owner writes, a default-right admin cannot
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_m,'role','authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  INSERT INTO storage.objects(bucket_id, name) VALUES ('profiles','avatars/'||v_m||'/804.jpg');
  EXECUTE 'RESET ROLE';
  ASSERT (SELECT count(*) FROM storage.objects WHERE bucket_id='profiles' AND name='avatars/'||v_m||'/804.jpg') = 1,
    '923 FAIL: the folder owner could not write their own profile object';
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_a,'role','authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  BEGIN
    INSERT INTO storage.objects(bucket_id, name) VALUES ('profiles','avatars/'||v_m||'/planted.jpg');
    RAISE EXCEPTION '923 FAIL: a zero-grant admin inserted a profile object into a member folder';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  UPDATE storage.objects SET name = name WHERE bucket_id='profiles' AND name='avatars/'||v_m||'/804.jpg';
  GET DIAGNOSTICS v_n = ROW_COUNT;
  ASSERT v_n = 0, '923 FAIL: a zero-grant admin updated a member profile object';
  EXECUTE 'RESET ROLE';
  -- prod blocks DELETE on the storage tables, so the delete policy is asserted
  -- from its definition: the admin helper is gone and the owner predicate stays.
  ASSERT NOT EXISTS (
    SELECT 1 FROM pg_policies
     WHERE schemaname='storage' AND tablename='objects'
       AND policyname IN ('profiles_delete_owner','profiles_insert_owner','profiles_update_owner',
                          'complaints_insert_owner','chat_attachments_insert_participant')
       AND (coalesce(qual,'') || coalesce(with_check,'')) LIKE '%_storage_doc_admin_scope%'
  ), '923 FAIL: a storage policy still admits the admin helper';
  ASSERT NOT EXISTS (
    SELECT 1 FROM pg_policies
     WHERE schemaname='storage' AND tablename='objects'
       AND policyname IN ('profiles_delete_owner','profiles_insert_owner','profiles_update_owner',
                          'complaints_insert_owner','chat_attachments_insert_participant')
       AND (coalesce(qual,'') || coalesce(with_check,'')) LIKE '%has_permission%'
  ), '923 FAIL: a storage policy still asks has_permission';
  ASSERT (SELECT count(*) FROM pg_policies
           WHERE schemaname='storage' AND tablename='objects'
             AND policyname IN ('profiles_delete_owner','profiles_insert_owner','profiles_update_owner',
                                'complaints_insert_owner','chat_attachments_insert_participant')) = 5,
    '923 FAIL: a narrowed storage policy is missing';

  -- T2 complaints bucket
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_m,'role','authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  INSERT INTO storage.objects(bucket_id, name) VALUES ('complaints','80400000-0000-4000-8000-0000000000f3/804.jpg');
  EXECUTE 'RESET ROLE';
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_a,'role','authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  BEGIN
    INSERT INTO storage.objects(bucket_id, name) VALUES ('complaints','80400000-0000-4000-8000-0000000000f3/planted.jpg');
    RAISE EXCEPTION '923 FAIL: a zero-grant admin inserted a complaint object';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  EXECUTE 'RESET ROLE';

  -- T3 chat attachments
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_m,'role','authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  INSERT INTO storage.objects(bucket_id, name) VALUES ('chat_attachments','80400000-0000-4000-8000-0000000000f4/804.jpg');
  EXECUTE 'RESET ROLE';
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_a,'role','authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  BEGIN
    INSERT INTO storage.objects(bucket_id, name) VALUES ('chat_attachments','80400000-0000-4000-8000-0000000000f4/planted.jpg');
    RAISE EXCEPTION '923 FAIL: a zero-grant admin inserted a chat attachment';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  EXECUTE 'RESET ROLE';

  -- T4 offers: the owner and an explicit grant may write, a default right may not
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_a,'role','authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  BEGIN
    INSERT INTO public.offers(merchant_id, title, discount_type, discount_value)
    VALUES ('80400000-0000-4000-8000-0000000000f1','804 admin offer','percentage',90);
    RAISE EXCEPTION '923 FAIL: a zero-grant admin inserted an offer';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  UPDATE public.offers SET discount_value = 99 WHERE id = v_offer;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  ASSERT v_n = 0, '923 FAIL: a zero-grant admin updated an offer';
  DELETE FROM public.offers WHERE id = v_offer;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  ASSERT v_n = 0, '923 FAIL: a zero-grant admin deleted an offer';
  EXECUTE 'RESET ROLE';
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_b,'role','authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  INSERT INTO public.offers(merchant_id, title, discount_type, discount_value)
  VALUES ('80400000-0000-4000-8000-0000000000f1','804 granted offer','percentage',20);
  EXECUTE 'RESET ROLE';
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_owner,'role','authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  INSERT INTO public.offers(merchant_id, title, discount_type, discount_value)
  VALUES ('80400000-0000-4000-8000-0000000000f1','804 owner offer','percentage',30);
  EXECUTE 'RESET ROLE';
  ASSERT (SELECT count(*) FROM public.offers WHERE merchant_id='80400000-0000-4000-8000-0000000000f1') = 3,
    '923 FAIL: the owner or the explicitly granted admin could not insert an offer';
END $$;

ROLLBACK;
