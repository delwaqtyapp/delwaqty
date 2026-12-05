-- Run after migration 555. Every fixture and resulting row is rolled back.
-- Verifies the application-inbox read gate:
--   1. an applicant reads their own work_requests rows directly (the 474
--      own-row policy is unchanged);
--   2. the owner reads everything through list_work_requests and
--      get_work_request_detail (and directly, via the unchanged owner
--      policy);
--   3. a regional admin WITHOUT an explicit MEMBER_MODERATE grant gets
--      nothing from list, detail or a direct SELECT - has_permission's
--      default in-scope matrix must NOT open the gate;
--   4. with an explicit MEMBER_MODERATE grant on region r1, the same admin
--      sees r1 requests only - never r2, and (874) never a region-less
--      request either, because he cannot place it in his region. Detail
--      follows the same rule.
BEGIN;
DO $$
DECLARE
  o uuid := gen_random_uuid();
  u1 uuid := gen_random_uuid();
  u2 uuid := gen_random_uuid();
  u3 uuid := gen_random_uuid();
  a1 uuid := gen_random_uuid();
  r1 uuid := gen_random_uuid();
  r2 uuid := gen_random_uuid();
  w1 uuid := gen_random_uuid(); -- region NULL (normal for a pending request)
  w2 uuid := gen_random_uuid(); -- region r1
  w3 uuid := gen_random_uuid(); -- region r2
  n int;
BEGIN
  -- fixtures as migration role (auth.uid() NULL): wrapper gates and RLS
  -- stay out of the way
  INSERT INTO auth.users(id,email) VALUES
    (o,o::text||'@example.invalid'),(u1,u1::text||'@example.invalid'),
    (u2,u2::text||'@example.invalid'),(u3,u3::text||'@example.invalid'),
    (a1,a1::text||'@example.invalid');
  -- handle_new_user pre-creates the public.users rows as 'customer' when the
  -- auth.users rows land, so force the fixture roles explicitly
  UPDATE public.users SET role = 'owner' WHERE id = o;
  UPDATE public.users SET role = 'admin' WHERE id = a1;
  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active,created_by)
    VALUES (a1,o,true,o);
  INSERT INTO public.regions(id,code,type,name_ar) VALUES
    (r1,'TST-1','city','اختبار ١'),(r2,'TST-2','city','اختبار ٢');
  INSERT INTO public.admin_region_assignments(admin_id,region_id,created_by,scope)
    VALUES (a1,r1,o,'descendants');
  -- one applicant per row: work_requests_one_pending_per_user is unique
  INSERT INTO public.work_requests(id,user_id,account_type,service,display_name,status,region_id)
    VALUES
    (w1,u1,'merchant','Store','ShowMasr Store','pending',NULL),
    (w2,u2,'driver','Delivery','Captain Ahmed','pending',r1),
    (w3,u3,'merchant','Store','Other Region Co','pending',r2);

  -- 1. applicant reads own rows directly (RLS as authenticated)
  PERFORM set_config('request.jwt.claims', json_build_object('sub',u1,'role','authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', u1::text, true);
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM public.work_requests WHERE user_id = u1;
  IF n <> 1 THEN RAISE EXCEPTION 'applicant should read their own row, got %', n; END IF;
  RESET ROLE;

  -- 2. owner reads all through the RPCs and directly
  PERFORM set_config('request.jwt.claims', json_build_object('sub',o,'role','authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  SELECT count(*) INTO n FROM public.list_work_requests('pending');
  IF n <> 3 THEN RAISE EXCEPTION 'owner list should return 3, got %', n; END IF;
  SELECT count(*) INTO n FROM public.get_work_request_detail(w2);
  IF n <> 1 THEN RAISE EXCEPTION 'owner detail should return 1, got %', n; END IF;
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM public.work_requests;
  IF n <> 3 THEN RAISE EXCEPTION 'owner direct select should return 3, got %', n; END IF;
  RESET ROLE;

  -- 3. regional admin without an explicit grant: nothing anywhere
  PERFORM set_config('request.jwt.claims', json_build_object('sub',a1,'role','authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', a1::text, true);
  SELECT count(*) INTO n FROM public.list_work_requests('pending');
  IF n <> 0 THEN RAISE EXCEPTION 'ungranted admin list should be empty, got %', n; END IF;
  SELECT count(*) INTO n FROM public.get_work_request_detail(w1);
  IF n <> 0 THEN RAISE EXCEPTION 'ungranted admin detail should be empty, got %', n; END IF;
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM public.work_requests;
  IF n <> 0 THEN RAISE EXCEPTION 'ungranted admin direct select should be empty, got %', n; END IF;
  RESET ROLE;

  -- 4. explicit MEMBER_MODERATE grant on r1: in-scope rows only
  INSERT INTO public.admin_permission_grants(admin_id,permission,granted_by,region_id)
    VALUES (a1,'MEMBER_MODERATE',o,r1);
  SELECT count(*) INTO n FROM public.list_work_requests('pending');
  IF n <> 1 THEN
    RAISE EXCEPTION '874: granted admin list should return 1 (r1 only), got %', n;
  END IF;
  SELECT count(*) INTO n FROM public.get_work_request_detail(w1);
  IF n <> 0 THEN RAISE EXCEPTION '874: granted admin must not read the region-less request'; END IF;
  SELECT count(*) INTO n FROM public.get_work_request_detail(w2);
  IF n <> 1 THEN RAISE EXCEPTION 'granted admin should read the r1 request'; END IF;
  SELECT count(*) INTO n FROM public.get_work_request_detail(w3);
  IF n <> 0 THEN RAISE EXCEPTION 'granted admin must not read the r2 request'; END IF;
  -- direct SELECT stays closed even with the grant: reviewers read via RPCs
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM public.work_requests;
  IF n <> 0 THEN RAISE EXCEPTION 'granted admin direct select should stay empty, got %', n; END IF;
  RESET ROLE;

  RAISE NOTICE '555 regression: all cases passed';
END;
$$;
ROLLBACK;
