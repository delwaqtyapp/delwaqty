-- Run after migration 803. Everything is rolled back.
-- Fixtures: a synthetic region admin with zero explicit grants (A), one with an
-- explicit MEMBER_MODERATE grant (B), one with two region assignments (C), a
-- member (M), a pending-verification member (M2), a suspended member with no
-- sanctions (M3), a provider, a service booking, a ride and a complaint.
BEGIN;

INSERT INTO public.regions(id, code, type, name_ar, name_en)
SELECT '80300000-0000-4000-8000-00000000000a', '803A', 'governorate', '803A', '803 Region A'
WHERE NOT EXISTS (SELECT 1 FROM public.regions WHERE id='80300000-0000-4000-8000-00000000000a');
INSERT INTO public.regions(id, code, type, name_ar, name_en)
SELECT '80300000-0000-4000-8000-00000000000b', '803B', 'governorate', '803B', '803 Region B'
WHERE NOT EXISTS (SELECT 1 FROM public.regions WHERE id='80300000-0000-4000-8000-00000000000b');

INSERT INTO auth.users(id, email) VALUES
 ('80300000-0000-4000-8000-0000000000a1','803-admin-a@803.invalid'),
 ('80300000-0000-4000-8000-0000000000b1','803-admin-b@803.invalid'),
 ('80300000-0000-4000-8000-0000000000c1','803-admin-c@803.invalid'),
 ('80300000-0000-4000-8000-0000000000e1','803-member@803.invalid'),
 ('80300000-0000-4000-8000-0000000000e2','803-member2@803.invalid'),
 ('80300000-0000-4000-8000-0000000000e3','803-member3@803.invalid'),
 ('80300000-0000-4000-8000-0000000000e4','803-member4@803.invalid'),
 ('80300000-0000-4000-8000-0000000000e5','803-member5@803.invalid');

UPDATE public.users SET role='admin', user_type='admin', account_status='active'
 WHERE id IN ('80300000-0000-4000-8000-0000000000a1','80300000-0000-4000-8000-0000000000b1',
              '80300000-0000-4000-8000-0000000000c1');
UPDATE public.users SET region_id='80300000-0000-4000-8000-00000000000a'
 WHERE id IN ('80300000-0000-4000-8000-0000000000e1','80300000-0000-4000-8000-0000000000e2');
UPDATE public.users SET account_status='suspended', region_id='80300000-0000-4000-8000-00000000000a'
 WHERE id='80300000-0000-4000-8000-0000000000e3';
UPDATE public.users SET region_id='80300000-0000-4000-8000-00000000000b', verification_status='pending',
       id_card_url='x', profile_photo_url='y'
 WHERE id='80300000-0000-4000-8000-0000000000e4';
UPDATE public.users SET verification_status='pending', id_card_url='x', profile_photo_url='y'
 WHERE id='80300000-0000-4000-8000-0000000000e2';

UPDATE public.users SET account_status='restricted'
 WHERE id='80300000-0000-4000-8000-0000000000e5';

-- The owner has to exist in THIS database before anything references him:
-- admin_management.supervisor_id/created_by and admin_permission_grants.granted_by
-- are foreign keys into users(id), and a clean CI database seeds no owner.
INSERT INTO auth.users(id, email) VALUES ('8a23b719-a923-4a18-bd6e-04972097fb4b','803-owner@803.invalid')
ON CONFLICT (id) DO NOTHING;
UPDATE public.users SET role='owner' WHERE id='8a23b719-a923-4a18-bd6e-04972097fb4b'
  AND role IS DISTINCT FROM 'owner';

INSERT INTO public.admin_management(admin_id, supervisor_id, is_active, created_by) VALUES
 ('80300000-0000-4000-8000-0000000000a1','8a23b719-a923-4a18-bd6e-04972097fb4b',true,'8a23b719-a923-4a18-bd6e-04972097fb4b'),
 ('80300000-0000-4000-8000-0000000000b1','8a23b719-a923-4a18-bd6e-04972097fb4b',true,'8a23b719-a923-4a18-bd6e-04972097fb4b'),
 ('80300000-0000-4000-8000-0000000000c1','8a23b719-a923-4a18-bd6e-04972097fb4b',true,'8a23b719-a923-4a18-bd6e-04972097fb4b');

INSERT INTO public.admin_region_assignments(admin_id, region_id, scope) VALUES
 ('80300000-0000-4000-8000-0000000000a1','80300000-0000-4000-8000-00000000000a','self'),
 ('80300000-0000-4000-8000-0000000000b1','80300000-0000-4000-8000-00000000000a','self'),
 ('80300000-0000-4000-8000-0000000000c1','80300000-0000-4000-8000-00000000000a','self'),
 ('80300000-0000-4000-8000-0000000000c1','80300000-0000-4000-8000-00000000000b','self');
INSERT INTO public.admin_permission_grants(admin_id, permission, region_id, granted_by)
VALUES ('80300000-0000-4000-8000-0000000000b1','MEMBER_MODERATE',NULL,'8a23b719-a923-4a18-bd6e-04972097fb4b'),
       ('80300000-0000-4000-8000-0000000000b1','MEMBER_VIEW_LOCATION',NULL,'8a23b719-a923-4a18-bd6e-04972097fb4b');

INSERT INTO public.user_region_preferences(user_id, region_id, source)
VALUES ('80300000-0000-4000-8000-0000000000e1','80300000-0000-4000-8000-00000000000a','manual'),
       ('80300000-0000-4000-8000-0000000000e2','80300000-0000-4000-8000-00000000000a','manual'),
       ('80300000-0000-4000-8000-0000000000e3','80300000-0000-4000-8000-00000000000a','manual'),
       ('80300000-0000-4000-8000-0000000000e4','80300000-0000-4000-8000-00000000000b','manual');

INSERT INTO public.service_providers(id, user_id, name, category_type, is_available)
VALUES ('80300000-0000-4000-8000-0000000000f1','80300000-0000-4000-8000-0000000000e1','803 Provider','plumbing',true);
INSERT INTO public.service_bookings(id, user_id, provider_id, provider_name, category_type, scheduled_date, scheduled_time, status, estimated_price)
VALUES ('80300000-0000-4000-8000-0000000000f2','80300000-0000-4000-8000-0000000000e1',
        '80300000-0000-4000-8000-0000000000f1','803 Provider','plumbing',current_date,'10:00','pending',100);

INSERT INTO public.rides(id, rider_id, pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude, status)
VALUES ('80300000-0000-4000-8000-0000000000f3','80300000-0000-4000-8000-0000000000e1',
        30.0,31.0,30.1,31.1,'inTrip');

INSERT INTO public.complaints(id, complainant_id, description, status)
VALUES ('80300000-0000-4000-8000-0000000000f4','80300000-0000-4000-8000-0000000000e1','803 complaint','pending');

INSERT INTO public.service_bookings(id, user_id, provider_id, provider_name, category_type, scheduled_date, scheduled_time, status, estimated_price)
VALUES ('80300000-0000-4000-8000-0000000000f5','80300000-0000-4000-8000-0000000000e1',
        '80300000-0000-4000-8000-0000000000f1','803 Provider','plumbing',current_date,'11:00','pending',100);
INSERT INTO public.rides(id, rider_id, pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude, status)
VALUES ('80300000-0000-4000-8000-0000000000f6','80300000-0000-4000-8000-0000000000e1',
        30.2,31.2,30.3,31.3,'inTrip');

DO $$
DECLARE
  v_a uuid := '80300000-0000-4000-8000-0000000000a1';
  v_b uuid := '80300000-0000-4000-8000-0000000000b1';
  v_c uuid := '80300000-0000-4000-8000-0000000000c1';
  v_m uuid := '80300000-0000-4000-8000-0000000000e1';
  v_m2 uuid := '80300000-0000-4000-8000-0000000000e2';
  v_m3 uuid := '80300000-0000-4000-8000-0000000000e3';
  v_m4 uuid := '80300000-0000-4000-8000-0000000000e4';
  v_m5 uuid := '80300000-0000-4000-8000-0000000000e5';
  v_owner uuid := '8a23b719-a923-4a18-bd6e-04972097fb4b';
  v_booking uuid := '80300000-0000-4000-8000-0000000000f2';
  v_booking2 uuid := '80300000-0000-4000-8000-0000000000f5';
  v_ride uuid := '80300000-0000-4000-8000-0000000000f3';
  v_ride2 uuid := '80300000-0000-4000-8000-0000000000f6';
  v_complaint uuid := '80300000-0000-4000-8000-0000000000f4';
  v_res jsonb;
  v_dob date;
  v_status text;
BEGIN
  -- T1 has_permission with a NULL region: one assignment resolves, two refuse
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_a,'role','authenticated')::text, true);
  ASSERT public.has_permission('MEMBER_VIEW', NULL) IS TRUE,
    '803 FAIL: a one-region admin lost the resolved default for MEMBER_VIEW';
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_c,'role','authenticated')::text, true);
  ASSERT public.has_permission('MEMBER_VIEW', NULL) IS FALSE,
    '803 FAIL: a two-region admin still passed a NULL-region check';
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_m,'role','authenticated')::text, true);
  ASSERT public.has_permission('MEMBER_VIEW', NULL) IS FALSE,
    '803 FAIL: a non-admin passed a NULL-region check';
  -- T2 _has_explicit_grant: the default matrix does not count
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_owner,'role','authenticated')::text, true);
  ASSERT public._has_explicit_grant(v_owner,'MEMBER_MODERATE',NULL) IS TRUE,
    '803 FAIL: the owner is not admitted by _has_explicit_grant';
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_a,'role','authenticated')::text, true);
  ASSERT public._has_explicit_grant(v_a,'MEMBER_MODERATE','80300000-0000-4000-8000-00000000000a') IS FALSE,
    '803 FAIL: a zero-grant admin passed the explicit-grant check on the default matrix';
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_b,'role','authenticated')::text, true);
  ASSERT public._has_explicit_grant(v_b,'MEMBER_MODERATE','80300000-0000-4000-8000-00000000000a') IS TRUE,
    '803 FAIL: an explicitly granted admin failed the explicit-grant check';

  -- T2b an unscoped grant does not leave the actor's own assignments: admin B is
  -- assigned to region A only, so his unscoped MEMBER_MODERATE must not reach B
  ASSERT public._has_explicit_grant(v_b,'MEMBER_MODERATE','80300000-0000-4000-8000-00000000000b') IS FALSE,
    '803 FAIL: an unscoped grant reached a region the admin is not assigned to';

  -- T2c a platform-wide question from a multi-region admin needs an explicit
  -- unscoped grant; the default right is not enough, and the grant is enough
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_c,'role','authenticated')::text, true);
  ASSERT public.has_permission('PLATFORM_REVENUE') IS FALSE,
    '803 FAIL: a two-region admin passed a platform-wide check with no grant';
  INSERT INTO public.admin_permission_grants(admin_id, permission, region_id, granted_by)
  VALUES (v_c,'PLATFORM_REVENUE',NULL,v_owner);
  ASSERT public.has_permission('PLATFORM_REVENUE') IS TRUE,
    '803 FAIL: an explicit platform-wide grant stopped authorizing a multi-region admin';

  -- T3 update_member_dob: explicit grant only, and it is audited. MEMBER_MODERATE
  -- is in the default matrix, so the earlier has_permission form gated nothing
  -- and the zero-grant admin wrote a DOB in the audit probe.
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_a,'role','authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  BEGIN
    PERFORM public.update_member_dob('1991-02-03'::date, v_m);
    RAISE EXCEPTION '803 FAIL: a zero-grant admin wrote a member''s date of birth';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  EXECUTE 'RESET ROLE';
  SELECT date_of_birth INTO v_dob FROM public.users WHERE id = v_m;
  ASSERT v_dob IS DISTINCT FROM '1991-02-03'::date, '803 FAIL: the refused DOB write landed';
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_b,'role','authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  PERFORM public.update_member_dob('1991-02-03'::date, v_m);
  EXECUTE 'RESET ROLE';
  SELECT date_of_birth INTO v_dob FROM public.users WHERE id = v_m;
  ASSERT v_dob = '1991-02-03'::date, '803 FAIL: an explicitly granted admin could not write a DOB';
  ASSERT EXISTS (SELECT 1 FROM public.audit_log WHERE action='MEMBER_DOB_CHANGED' AND resource_id=v_m::text AND actor=v_b),
    '803 FAIL: no audit row for the date-of-birth write';
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_owner,'role','authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  PERFORM public.update_member_dob('1992-04-05'::date, v_m);
  EXECUTE 'RESET ROLE';
  SELECT date_of_birth INTO v_dob FROM public.users WHERE id = v_m;
  ASSERT v_dob = '1992-04-05'::date, '803 FAIL: the owner could not write a DOB';
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_m2,'role','authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  BEGIN
    PERFORM public.update_member_dob('1990-01-01'::date, v_m);
    RAISE EXCEPTION '803 FAIL: a non-admin wrote another member''s date of birth';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  EXECUTE 'RESET ROLE';

  -- T3b a member with no region is country-scope business. The same governorate
  -- admin is refused on the two gates that used to read the raw NULL region
  -- (update_member_dob and restore_user) as well as on the three that already
  -- mapped NULL to the root region.
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_a,'role','authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  BEGIN
    PERFORM public.update_member_dob('1993-06-07'::date, v_m5);
    RAISE EXCEPTION '803 FAIL: a governorate admin wrote the DOB of a member with no region';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  BEGIN
    PERFORM public.restore_user(v_m5,'803');
    RAISE EXCEPTION '803 FAIL: a governorate admin restored a member with no region';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  EXECUTE 'RESET ROLE';
  SELECT account_status INTO v_status FROM public.users WHERE id = v_m5;
  ASSERT v_status = 'restricted', '803 FAIL: the refused region-less restore changed account_status';

  -- T4 decide_user_verification: explicit grant only
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_a,'role','authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  BEGIN
    PERFORM public.decide_user_verification(v_m2,'approve','803');
    RAISE EXCEPTION '803 FAIL: a zero-grant admin approved a verification';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  EXECUTE 'RESET ROLE';
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_b,'role','authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  PERFORM public.decide_user_verification(v_m2,'approve','803');
  EXECUTE 'RESET ROLE';
  SELECT verification_status INTO v_status FROM public.users WHERE id = v_m2;
  ASSERT v_status = 'approved', '803 FAIL: an explicitly granted admin could not approve a verification';
  -- T4b the same admin, whose only assignment is region A, cannot reach a member
  -- in region B even though his MEMBER_MODERATE grant is unscoped
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_b,'role','authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  BEGIN
    PERFORM public.decide_user_verification(v_m4,'approve','803');
    RAISE EXCEPTION '803 FAIL: an admin assigned to region A approved a region-B member';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  EXECUTE 'RESET ROLE';
  SELECT verification_status INTO v_status FROM public.users WHERE id = v_m4;
  ASSERT v_status = 'pending', '803 FAIL: a region-B member was approved by a region-A admin';

  -- T5 update_service_booking_status: explicit grant only, audited
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_a,'role','authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  v_res := public.update_service_booking_status(v_booking,'cancelled',NULL);
  EXECUTE 'RESET ROLE';
  ASSERT v_res->>'reason' = 'NOT_YOUR_BOOKING',
    format('803 FAIL: a zero-grant admin cancelled a booking (%s)', v_res::text);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_b,'role','authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  v_res := public.update_service_booking_status(v_booking,'cancelled',NULL);
  EXECUTE 'RESET ROLE';
  ASSERT v_res->>'ok' = 'true', format('803 FAIL: an explicitly granted admin could not cancel (%s)', v_res::text);
  ASSERT EXISTS (SELECT 1 FROM public.audit_log WHERE action='SERVICE_BOOKING_STATUS_CHANGED' AND resource_id=v_booking::text),
    '803 FAIL: no audit row for the admin booking change';
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_owner,'role','authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  v_res := public.update_service_booking_status(v_booking2,'cancelled',NULL);
  EXECUTE 'RESET ROLE';
  ASSERT v_res->>'ok' = 'true', format('803 FAIL: the owner could not cancel a booking (%s)', v_res::text);

  -- T6 live share: explicit grant only, owner still succeeds
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_a,'role','authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  v_res := public.start_live_share(v_ride, 30);
  EXECUTE 'RESET ROLE';
  ASSERT v_res->>'reason' = 'FORBIDDEN', format('803 FAIL: a zero-grant admin started a live share (%s)', v_res::text);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_b,'role','authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  v_res := public.start_live_share(v_ride, 30);
  EXECUTE 'RESET ROLE';
  ASSERT v_res->>'success' = 'true', format('803 FAIL: an explicitly granted admin could not start a live share (%s)', v_res::text);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_owner,'role','authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  v_res := public.start_live_share(v_ride2, 30);
  EXECUTE 'RESET ROLE';
  ASSERT v_res->>'success' = 'true', format('803 FAIL: the owner could not start a live share (%s)', v_res::text);

  -- T7 admin_update_member_profile: default right kept, audited, owner admitted
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_a,'role','authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  PERFORM public.admin_update_member_profile(v_m,'803 Name',NULL);
  EXECUTE 'RESET ROLE';
  ASSERT EXISTS (SELECT 1 FROM public.audit_log WHERE action='MEMBER_PROFILE_UPDATED_BY_ADMIN' AND resource_id=v_m::text),
    '803 FAIL: no audit row for the admin profile update';
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_owner,'role','authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  PERFORM public.admin_update_member_profile(v_m,'803 Name Owner',NULL);
  EXECUTE 'RESET ROLE';

  -- T8 get_or_create_grace: default right kept, creation audited
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_a,'role','authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  PERFORM public.get_or_create_grace(v_m);
  EXECUTE 'RESET ROLE';
  ASSERT EXISTS (SELECT 1 FROM public.audit_log WHERE action='GRACE_ACCOUNT_CREATED' AND resource_id=v_m::text),
    '803 FAIL: no audit row for the created grace account';

  -- T9 add_admin_note: default right kept, audited, owner admitted
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_a,'role','authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  PERFORM public.add_admin_note(v_complaint,'803 note');
  EXECUTE 'RESET ROLE';
  ASSERT EXISTS (SELECT 1 FROM public.audit_log WHERE action='COMPLAINT_ADMIN_NOTE' AND resource_id=v_complaint::text),
    '803 FAIL: no audit row for the admin complaint note';
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_owner,'role','authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  PERFORM public.add_admin_note(v_complaint,'803 owner note');
  EXECUTE 'RESET ROLE';

  -- T10 restore_user on the empty-sanction path: explicit grant only
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_a,'role','authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  BEGIN
    PERFORM public.restore_user(v_m3,'803');
    RAISE EXCEPTION '803 FAIL: a zero-grant admin restored a suspended member with no sanctions';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  EXECUTE 'RESET ROLE';
  SELECT account_status INTO v_status FROM public.users WHERE id = v_m3;
  ASSERT v_status = 'suspended', '803 FAIL: the refused restore still changed account_status';
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_b,'role','authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  PERFORM public.restore_user(v_m3,'803');
  EXECUTE 'RESET ROLE';
  SELECT account_status INTO v_status FROM public.users WHERE id = v_m3;
  ASSERT v_status = 'active', '803 FAIL: an explicitly granted admin could not restore a member';
END $$;

ROLLBACK;
