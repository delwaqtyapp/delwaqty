-- Run after migration 874. Every fixture and resulting row is rolled back.
-- Region scoping on the application inbox now fails closed. The assertions are
-- per surface, and they are positive: each one states what a reviewer granted
-- Giza may read, not only that a stranger is refused.
--
--   * a request with no region is absent from a Giza reviewer's list, absent
--     from his counts, refused on detail, and refused on decision;
--   * the same reviewer still reads his own region's request on every surface,
--     and the count agrees with the list (a panel that says twelve pending over
--     an empty table is the bug this pins);
--   * an unscoped reviewer and the owner still read everything;
--   * the applicant still reads his own request.
--
-- Mutation, in words: put back `p_region_id IS NULL OR` in the gate and
-- assertions 1 to 5 fail, because the region-less request reappears in the list,
-- the counts and the detail. Widen the equality arm to `g.region_id IS NULL OR
-- ...` and assertion 12 fails, because the Cairo reviewer starts reading Giza's.
BEGIN;

SELECT plan(14);

CREATE FUNCTION pg_temp.as_uid(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', u, 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
END $f$;

DO $fx$
DECLARE
  o  uuid := '00000000-0000-4000-8000-000000000001';
  ag uuid := '00000000-0000-4000-8000-0000000000a1'; -- Giza grant
  an uuid := '00000000-0000-4000-8000-0000000000a2'; -- unscoped grant
  ac uuid := '00000000-0000-4000-8000-0000000000a3'; -- Cairo grant
  u1 uuid := '00000000-0000-4000-8000-000000000011';
  u2 uuid := '00000000-0000-4000-8000-000000000012';
  u3 uuid := '00000000-0000-4000-8000-000000000013';
  gz uuid := '00000000-0000-4000-8000-0000000000f1'; -- Giza
  ca uuid := '00000000-0000-4000-8000-0000000000f2'; -- Cairo
  w0 uuid := '00000000-0000-4000-8000-0000000000d0'; -- no region
  wg uuid := '00000000-0000-4000-8000-0000000000d1'; -- Giza
  wc uuid := '00000000-0000-4000-8000-0000000000d2'; -- Cairo
BEGIN
  INSERT INTO auth.users(id, email) VALUES
    (o,  '874-owner@example.invalid'),
    (ag, '874-giza@example.invalid'),
    (an, '874-national@example.invalid'),
    (ac, '874-cairo@example.invalid'),
    (u1, '874-u1@example.invalid'),
    (u2, '874-u2@example.invalid'),
    (u3, '874-u3@example.invalid');
  -- handle_new_user pre-creates these as customers; force the fixture roles
  UPDATE public.users SET role = 'owner' WHERE id = o;
  UPDATE public.users SET role = 'admin' WHERE id IN (ag, an, ac);
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active, created_by)
    VALUES (ag, o, true, o), (an, o, true, o), (ac, o, true, o);
  INSERT INTO public.regions(id, code, type, name_ar) VALUES
    (gz, '874-GZ', 'governorate', 'الجيزة ٨٧٤'),
    (ca, '874-CA', 'governorate', 'القاهرة ٨٧٤');
  INSERT INTO public.admin_permission_grants(admin_id, permission, granted_by, region_id)
    VALUES (ag, 'MEMBER_MODERATE', o, gz),
           (an, 'MEMBER_MODERATE', o, NULL),
           (ac, 'MEMBER_MODERATE', o, ca);
  -- one pending request per applicant (work_requests_one_pending_per_user)
  INSERT INTO public.work_requests(id, user_id, account_type, service, display_name, status, region_id)
    VALUES (w0, u1, 'merchant', 'Store', '874 No Region', 'pending', NULL),
           (wg, u2, 'driver', 'Delivery', '874 Giza Captain', 'pending', gz),
           (wc, u3, 'merchant', 'Store', '874 Cairo Store', 'pending', ca);
END $fx$;

-- ---- a Giza reviewer: his region only, on every surface ----
SELECT pg_temp.as_uid('00000000-0000-4000-8000-0000000000a1');

SELECT is((SELECT count(*) FROM public.list_work_requests('pending')),
          1::bigint,
          '874 Giza reviewer: the list holds only his region''s request');
SELECT is((SELECT count(*) FROM public.list_work_requests('pending')
            WHERE id = '00000000-0000-4000-8000-0000000000d0'),
          0::bigint,
          '874 Giza reviewer: the region-less request is absent from the list');
SELECT is((SELECT coalesce(sum(pending), 0)::bigint FROM public.pending_work_request_counts()),
          (SELECT count(*) FROM public.list_work_requests('pending')),
          '874 Giza reviewer: the counts agree with the list');
SELECT is((SELECT count(*) FROM public.get_work_request_detail('00000000-0000-4000-8000-0000000000d0')),
          0::bigint,
          '874 Giza reviewer: the region-less request is refused on detail');
SELECT is((SELECT count(*) FROM public.get_work_request_detail('00000000-0000-4000-8000-0000000000d1')),
          1::bigint,
          '874 Giza reviewer: his own region''s request is readable');
SELECT throws_ok(
  $q$SELECT public.decide_work_request('00000000-0000-4000-8000-0000000000d0', 'approve')$q$,
  'P0001', 'Not authorized',
  '874 Giza reviewer: the region-less request cannot be decided');
SELECT throws_ok(
  $q$SELECT public.decide_work_request('00000000-0000-4000-8000-0000000000d1', 'approve')$q$,
  'P0001', 'Not authorized',
  '874 Giza reviewer: deciding stays owner-only even in his own region');

-- ---- an unscoped reviewer: everything, as before ----
SELECT pg_temp.as_uid('00000000-0000-4000-8000-0000000000a2');

SELECT is((SELECT count(*) FROM public.list_work_requests('pending')),
          3::bigint,
          '874 unscoped reviewer: the list holds all three requests');
SELECT is((SELECT coalesce(sum(pending), 0)::bigint FROM public.pending_work_request_counts()),
          3::bigint,
          '874 unscoped reviewer: the counts hold all three');
SELECT is((SELECT count(*) FROM public.get_work_request_detail('00000000-0000-4000-8000-0000000000d0')),
          1::bigint,
          '874 unscoped reviewer: the region-less request is readable');

-- ---- a Cairo reviewer: his region only, and never Giza's ----
SELECT pg_temp.as_uid('00000000-0000-4000-8000-0000000000a3');

SELECT is((SELECT count(*) FROM public.list_work_requests('pending')),
          1::bigint,
          '874 Cairo reviewer: one request, and it is not Giza''s');
SELECT is((SELECT count(*) FROM public.list_work_requests('pending')
            WHERE id = '00000000-0000-4000-8000-0000000000d1'),
          0::bigint,
          '874 Cairo reviewer: the Giza request stays out of his list');

-- ---- the owner and the applicant ----
SELECT pg_temp.as_uid('00000000-0000-4000-8000-000000000001');

SELECT is((SELECT count(*) FROM public.list_work_requests('pending')),
          3::bigint,
          '874 owner: the list still holds all three requests');

SELECT pg_temp.as_uid('00000000-0000-4000-8000-000000000011');

SELECT is((SELECT count(*) FROM public.get_work_request_detail('00000000-0000-4000-8000-0000000000d0')),
          1::bigint,
          '874 applicant: he still reads his own request');

SELECT * FROM finish();
ROLLBACK;
