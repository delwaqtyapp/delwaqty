-- Run after migration 1360. Everything is rolled back.
-- why_text: the applicant's own words, asked once on the fourth door. The
-- fourth account type itself is 525's subject (supabase/tests/525_area_admin_test.sql);
-- this file proves the column, its cap, the two functions that carry it, and
-- that the other three account types are untouched.
BEGIN;
DO $$
DECLARE
  ow uuid := gen_random_uuid();
  c1 uuid := gen_random_uuid();
  c2 uuid := gen_random_uuid();
  root uuid;
  reg uuid := gen_random_uuid();
  probe uuid;
  req1 uuid;
  req2 uuid;
  v_err text;
  v_path text;
  v_path2 text;
  v_why text;
  v_n integer;
BEGIN
  SELECT id INTO root FROM public.regions WHERE parent_region_id IS NULL ORDER BY created_at LIMIT 1;
  IF root IS NULL THEN RAISE EXCEPTION 'no root region'; END IF;
  INSERT INTO public.regions(id, code, parent_region_id, type, name_ar, name_en, is_active)
  VALUES (reg, 'T1360-' || reg::text, root, 'village', 'قرية اختبار', 'Test Village', true);
  INSERT INTO auth.users(id,email) VALUES
    (ow,ow::text||'@example.invalid'),(c1,c1::text||'@example.invalid'),
    (c2,c2::text||'@example.invalid');
  INSERT INTO public.users(id,email) VALUES
    (ow,ow::text||'@example.invalid'),(c1,c1::text||'@example.invalid'),
    (c2,c2::text||'@example.invalid')
    ON CONFLICT(id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = ow;
  v_path := c1::text || '/idcard-0000000000000000.jpg';
  v_path2 := c2::text || '/idcard-0000000000000000.jpg';
  INSERT INTO storage.buckets(id, name) VALUES ('identity-documents', 'identity-documents') ON CONFLICT DO NOTHING;
  INSERT INTO storage.objects(bucket_id, name) VALUES
    ('identity-documents', v_path), ('identity-documents', v_path2);

  -- 1. the column: present, nullable, and nothing was backfilled into it
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'work_requests'
       AND column_name = 'why_text' AND is_nullable = 'YES'
  ) THEN
    RAISE EXCEPTION '1360: why_text is missing or NOT NULL';
  END IF;
  IF EXISTS (SELECT 1 FROM public.work_requests WHERE why_text IS NOT NULL) THEN
    RAISE EXCEPTION '1360: why_text was backfilled';
  END IF;

  -- 2. the five-argument signature is gone, so PostgREST cannot see two
  --    candidates for a call that omits p_why
  IF to_regprocedure('public.submit_area_admin_request(text,text,uuid,text,text)') IS NOT NULL THEN
    RAISE EXCEPTION '1360: the five-argument signature still exists';
  END IF;
  IF to_regprocedure('public.submit_area_admin_request(text,text,uuid,text,text,text)') IS NULL THEN
    RAISE EXCEPTION '1360: the six-argument signature is missing';
  END IF;

  -- 3. grants survived the drop and recreate
  IF has_function_privilege('anon',
       'public.submit_area_admin_request(text,text,uuid,text,text,text)', 'execute') THEN
    RAISE EXCEPTION '1360: anon can send an area-admin request';
  END IF;
  IF NOT has_function_privilege('authenticated',
       'public.submit_area_admin_request(text,text,uuid,text,text,text)', 'execute') THEN
    RAISE EXCEPTION '1360: authenticated cannot send an area-admin request';
  END IF;
  IF has_function_privilege('anon', 'public.get_work_request_detail(uuid)', 'execute') THEN
    RAISE EXCEPTION '1360: anon can read a request detail';
  END IF;
  IF NOT has_function_privilege('authenticated',
       'public.get_work_request_detail(uuid)', 'execute') THEN
    RAISE EXCEPTION '1360: authenticated cannot read a request detail';
  END IF;

  -- 4. the cap, at the column
  -- Decided, not pending. The row exists to carry a why_text through the length
  -- constraint; it is inserted for the same customer the submission below runs as, and
  -- submit_area_admin_request refuses when that customer already has a pending request
  -- (status defaults to 'pending'), so a pending probe would abort this file before it
  -- reached the rule it is testing. 'rejected' keeps every column assertion below and
  -- takes the row out of the one-pending-request count.
  -- 'rejected' is also the one status that carries a second requirement: the
  -- work_requests_reject_reason constraint (474_work_with_us_requests.sql) refuses a
  -- rejected row whose rejection_reason is null or blank. So the probe supplies a
  -- reason. Leaving it out does not weaken the test, it stops it: the insert is refused
  -- before a single assertion below runs, and the job reports an error rather than a
  -- failure.
  INSERT INTO public.work_requests(user_id, account_type, service, display_name, id_card_path, status, rejection_reason)
  VALUES (c1, 'merchant', 'general', 'Cap Probe', v_path, 'rejected', '1360 probe row: carries a why_text through the length cap')
  RETURNING id INTO probe;
  BEGIN
    UPDATE public.work_requests SET why_text = repeat('x', 601) WHERE id = probe;
    v_err := NULL;
  EXCEPTION WHEN check_violation THEN v_err := 'check_violation';
  END;
  IF v_err IS DISTINCT FROM 'check_violation' THEN
    RAISE EXCEPTION '1360: 601 characters were accepted';
  END IF;
  UPDATE public.work_requests SET why_text = repeat('x', 600) WHERE id = probe;
  SELECT char_length(why_text) INTO v_n FROM public.work_requests WHERE id = probe;
  IF v_n <> 600 THEN RAISE EXCEPTION '1360: 600 characters were not stored (got %)', v_n; END IF;
  BEGIN
    UPDATE public.work_requests SET why_text = '   ' WHERE id = probe;
    v_err := NULL;
  EXCEPTION WHEN check_violation THEN v_err := 'check_violation';
  END;
  IF v_err IS DISTINCT FROM 'check_violation' THEN
    RAISE EXCEPTION '1360: whitespace-only why was stored';
  END IF;
  UPDATE public.work_requests SET why_text = NULL WHERE id = probe;

  -- 5. the function trims the applicant's words
  PERFORM set_config('role','none',true);
  PERFORM set_config('request.jwt.claim.sub', c1::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', c1::text, 'role', 'authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  req1 := public.submit_area_admin_request('Ahmed Ali', v_path, reg, '1', NULL,
                                           '  عايز أشتغل معاكم في منطقتي  ');
  SELECT why_text INTO v_why FROM public.work_requests WHERE id = req1;
  IF v_why IS DISTINCT FROM 'عايز أشتغل معاكم في منطقتي' THEN
    RAISE EXCEPTION '1360: why was not trimmed (%)', v_why;
  END IF;
  -- the rest of the row is exactly what 525 wrote
  IF NOT EXISTS (
    SELECT 1 FROM public.work_requests
     WHERE id = req1 AND account_type = 'area_admin' AND service = 'area_admin'
       AND region_id = reg AND terms_version = '1' AND terms_accepted_at IS NOT NULL
  ) THEN
    RAISE EXCEPTION '1360: the area-admin row changed';
  END IF;

  -- 6. empty and whitespace-only become NULL, not an empty string
  PERFORM set_config('request.jwt.claim.sub', c2::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', c2::text, 'role', 'authenticated')::text, true);
  -- no active terms: the client omits the version and the row records NULL
  BEGIN PERFORM public.submit_area_admin_request('Sara Ali', v_path2, reg, '', NULL, 'x');
    v_err := NULL;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS DISTINCT FROM 'TERMS_REQUIRED' THEN
    RAISE EXCEPTION '1360: a blank version was accepted with no terms published (%)', v_err;
  END IF;
  req2 := public.submit_area_admin_request('Sara Ali', v_path2, reg, NULL, NULL, '   ');
  IF (SELECT terms_version FROM public.work_requests WHERE id = req2) IS NOT NULL THEN
    RAISE EXCEPTION '1360: terms_version is not NULL when no terms are published';
  END IF;
  SELECT why_text INTO v_why FROM public.work_requests WHERE id = req2;
  IF v_why IS NOT NULL THEN RAISE EXCEPTION '1360: empty why stored as %', v_why; END IF;
  -- and a request that never sent one stays NULL
  PERFORM set_config('request.jwt.claim.sub', c1::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', c1::text, 'role', 'authenticated')::text, true);

  -- 7. the reviewer read carries the field, and the applicant can read it too
  SELECT d.why_text INTO v_why FROM public.get_work_request_detail(req1) d;
  IF v_why IS DISTINCT FROM 'عايز أشتغل معاكم في منطقتي' THEN
    RAISE EXCEPTION '1360: the applicant cannot read their own why (%)', v_why;
  END IF;
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', ow::text, 'role', 'authenticated')::text, true);
  SELECT d.why_text INTO v_why FROM public.get_work_request_detail(req1) d;
  IF v_why IS DISTINCT FROM 'عايز أشتغل معاكم في منطقتي' THEN
    RAISE EXCEPTION '1360: the reviewer cannot read the why (%)', v_why;
  END IF;
  -- the column is in the detail's return type, not only in the row
  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public' AND p.proname = 'get_work_request_detail'
       AND 'why_text' = ANY(p.proargnames)
  ) THEN
    RAISE EXCEPTION '1360: get_work_request_detail does not return why_text';
  END IF;

  -- 8. the other three doors are untouched: submit_work_request still refuses
  --    area_admin, and a merchant row carries no why
  PERFORM set_config('request.jwt.claim.sub', c1::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', c1::text, 'role', 'authenticated')::text, true);
  BEGIN PERFORM public.submit_work_request('area_admin', 'x', 'Name One'); v_err := NULL;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS DISTINCT FROM 'INVALID_ACCOUNT_TYPE' THEN
    RAISE EXCEPTION '1360: submit_work_request changed (%)', v_err;
  END IF;
  IF (SELECT why_text FROM public.work_requests WHERE id = probe) IS NOT NULL THEN
    RAISE EXCEPTION '1360: a non-area-admin row carries a why';
  END IF;
END $$;

-- ── the terms rule, second half: once a version IS published, a mismatch is refused ──
-- The first half is above (:134): with nothing published the row records NULL. This is the
-- other side of the same rule, and it is the side that makes the NULL window safe rather
-- than permanent - the moment a version is published, an applicant who has not accepted it
-- is refused instead of silently recorded as having accepted nothing.
DO $$
DECLARE
  c3 uuid := gen_random_uuid();
  v_err text;
  v_req uuid;
BEGIN
  -- The block above left the session as `authenticated` (set_config('role',...) is
  -- transaction-local and this file is one transaction), and an authenticated session
  -- cannot insert into auth.users. Drop back to the owner for the setup rows, then take
  -- the role back for the calls, exactly as the earlier block does.
  PERFORM set_config('role','none',true);
  INSERT INTO auth.users(id,email) VALUES (c3, c3::text||'@example.invalid');
  INSERT INTO public.users(id,email) VALUES (c3, c3::text||'@example.invalid')
    ON CONFLICT(id) DO NOTHING;
  INSERT INTO storage.objects(bucket_id, name)
    VALUES ('identity-documents', c3::text || '/idcard-0000000000000000.jpg');
  -- Publish a version while the owner still holds the session, with the setup rows above and for
  -- the same reason: an authenticated session has no INSERT on this table, so doing it after the
  -- role change is a permission denial rather than the state the calls below need. The unique index
  -- allows one active row, so this is the whole state.
  INSERT INTO public.area_admin_terms(version, active) VALUES (7, true);
  PERFORM set_config('role','authenticated',true);
  PERFORM set_config('request.jwt.claim.sub', c3::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', c3::text, 'role', 'authenticated')::text, true);

  -- A stale version is refused, and it is refused as TERMS_REQUIRED rather than as a
  -- constraint error, because the client already handles that code.
  BEGIN
    PERFORM public.submit_area_admin_request('Name Three', c3::text || '/idcard-0000000000000000.jpg',
                                             reg, '3', NULL, 'why three');
    v_err := NULL;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS DISTINCT FROM 'TERMS_REQUIRED' THEN
    RAISE EXCEPTION '1360: a stale terms version was not refused (%)', v_err;
  END IF;

  -- A missing version is refused too, once one is published: NULL is only acceptable while
  -- there is nothing to accept.
  BEGIN
    PERFORM public.submit_area_admin_request('Name Three', c3::text || '/idcard-0000000000000000.jpg',
                                             reg, NULL, NULL, 'why three');
    v_err := NULL;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS DISTINCT FROM 'TERMS_REQUIRED' THEN
    RAISE EXCEPTION '1360: a NULL terms version was accepted while a version is published (%)', v_err;
  END IF;

  -- And the published version is accepted, with the why recorded.
  v_req := public.submit_area_admin_request('Name Three', c3::text || '/idcard-0000000000000000.jpg',
                                            reg, '7', NULL, 'why three');
  IF (SELECT terms_version FROM public.work_requests WHERE id = v_req) IS DISTINCT FROM '7' THEN
    RAISE EXCEPTION '1360: the accepted version was not recorded';
  END IF;
  IF (SELECT why_text FROM public.work_requests WHERE id = v_req) IS DISTINCT FROM 'why three' THEN
    RAISE EXCEPTION '1360: why_text was not recorded on the accepted row';
  END IF;
END $$;
ROLLBACK;
