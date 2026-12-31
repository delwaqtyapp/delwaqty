-- Run after migration 525. Everything is rolled back.
-- Customer applies as area admin -> owner approves -> a profile only: users.role stays
-- customer, is_admin() and has_permission() stay false, the admin-only paths (receiving
-- wallets, suggestions triage, appeals) refuse them. Share config clamps at the cap and a
-- computed period never changes; background check flow; purge with configurable
-- retention; new tables have no client access.
BEGIN;
DO $$
DECLARE
  ow uuid := gen_random_uuid();
  c1 uuid := gen_random_uuid();
  c2 uuid := gen_random_uuid();
  root uuid;
  reg uuid := gen_random_uuid();
  req uuid;
  v_err text;
  v_n numeric;
  v_b boolean;
  v_path text;
  v_bg text;
BEGIN
  SELECT id INTO root FROM public.regions WHERE parent_region_id IS NULL ORDER BY created_at LIMIT 1;
  IF root IS NULL THEN RAISE EXCEPTION 'no root region'; END IF;
  INSERT INTO public.regions(id, code, parent_region_id, type, name_ar, name_en, is_active)
  VALUES (reg, 'T525-' || reg::text, root, 'village', 'قرية اختبار', 'Test Village', true);
  INSERT INTO auth.users(id,email) VALUES
    (ow,ow::text||'@example.invalid'),(c1,c1::text||'@example.invalid'),(c2,c2::text||'@example.invalid');
  INSERT INTO public.users(id,email) VALUES
    (ow,ow::text||'@example.invalid'),(c1,c1::text||'@example.invalid'),(c2,c2::text||'@example.invalid')
    ON CONFLICT(id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = ow;
  v_path := c1::text || '/idcard-0000000000000000.jpg';
  v_bg := c1::text || '/background/check-0000000000000.pdf';
  INSERT INTO storage.buckets(id, name) VALUES ('identity-documents', 'identity-documents') ON CONFLICT DO NOTHING;
  INSERT INTO storage.objects(bucket_id, name) VALUES ('identity-documents', v_path), ('identity-documents', v_bg);

  PERFORM set_config('role','none',true);
  PERFORM set_config('request.jwt.claim.sub', c1::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', c1::text, 'role', 'authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);

  -- the old entry point still refuses the new type
  BEGIN PERFORM public.submit_work_request('area_admin', 'x', 'Name One'); v_err := NULL;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS DISTINCT FROM 'INVALID_ACCOUNT_TYPE' THEN RAISE EXCEPTION 'old entry point: %', v_err; END IF;
  -- the reason is required (1432), and checked before the region and the terms
  BEGIN PERFORM public.submit_area_admin_request(p_display_name => 'Ahmed Ali', p_id_card_path => v_path,
                                                  p_region_id => reg, p_terms_version => '1'); v_err := NULL;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS DISTINCT FROM 'WHY_REQUIRED' THEN RAISE EXCEPTION 'why missing: %', v_err; END IF;
  BEGIN PERFORM public.submit_area_admin_request(p_display_name => 'Ahmed Ali', p_id_card_path => v_path,
                                                  p_region_id => reg, p_terms_version => '1',
                                                  p_why => repeat('س', 1001)); v_err := NULL;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS DISTINCT FROM 'WHY_TOO_LONG' THEN RAISE EXCEPTION 'why too long: %', v_err; END IF;
  BEGIN PERFORM public.submit_area_admin_request(p_display_name => 'Ahmed Ali', p_id_card_path => v_path,
                                                  p_region_id => reg, p_terms_version => '1',
                                                  p_why => '   '); v_err := NULL;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS DISTINCT FROM 'WHY_REQUIRED' THEN RAISE EXCEPTION 'why blank: %', v_err; END IF;
  -- terms required, region validated
  BEGIN PERFORM public.submit_area_admin_request(p_display_name => 'Ahmed Ali', p_id_card_path => v_path, p_region_id => reg, p_terms_version => '', p_why => 'عشان أشتغل معاكم'); v_err := NULL;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS DISTINCT FROM 'TERMS_REQUIRED' THEN RAISE EXCEPTION 'terms: %', v_err; END IF;
  BEGIN PERFORM public.submit_area_admin_request(p_display_name => 'Ahmed Ali', p_id_card_path => v_path, p_region_id => root, p_terms_version => '1', p_why => 'عشان أشتغل معاكم'); v_err := NULL;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS DISTINCT FROM 'INVALID_REGION' THEN RAISE EXCEPTION 'region: %', v_err; END IF;
  BEGIN PERFORM public.submit_area_admin_request(p_display_name => 'Ahmed Ali', p_id_card_path => c2::text || '/x/idcard-0000000000000000.jpg', p_region_id => reg, p_terms_version => '1', p_why => 'عشان أشتغل معاكم'); v_err := NULL;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS DISTINCT FROM 'ID_CARD_REQUIRED' THEN RAISE EXCEPTION 'path: %', v_err; END IF;
  req := public.submit_area_admin_request(p_display_name => 'Ahmed Ali', p_id_card_path => v_path, p_region_id => reg, p_terms_version => '1', p_why => 'عشان أشتغل معاكم');
  IF req IS NULL THEN RAISE EXCEPTION 'submit failed'; END IF;
  BEGIN PERFORM public.submit_area_admin_request(p_display_name => 'Ahmed Ali', p_id_card_path => v_path, p_region_id => reg, p_terms_version => '1', p_why => 'عشان أشتغل معاكم'); v_err := NULL;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS DISTINCT FROM 'REQUEST_ALREADY_PENDING' THEN RAISE EXCEPTION 'pending: %', v_err; END IF;
  -- applicants cannot decide, set the region or list
  BEGIN PERFORM public.decide_work_request(req, 'approve', NULL); v_err := NULL;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS NULL THEN RAISE EXCEPTION 'applicant decided own request'; END IF;
  BEGIN PERFORM public.set_work_request_region(req, reg); v_err := NULL;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS DISTINCT FROM 'Not authorized' THEN RAISE EXCEPTION 'set region: %', v_err; END IF;
  SELECT count(*) INTO v_n FROM public.list_area_admin_requests('all');
  IF v_n <> 0 THEN RAISE EXCEPTION 'non-owner listed requests'; END IF;

  -- owner approves
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', ow::text, 'role', 'authenticated')::text, true);
  PERFORM public.decide_work_request(req, 'approve', NULL);
  PERFORM set_config('role','none',true);
  IF NOT EXISTS (SELECT 1 FROM public.users WHERE id = c1 AND role = 'customer' AND user_type = 'customer')
     OR EXISTS (SELECT 1 FROM public.admin_management WHERE admin_id = c1)
     OR EXISTS (SELECT 1 FROM public.admin_region_assignments WHERE admin_id = c1)
     OR NOT EXISTS (SELECT 1 FROM public.area_admin_profiles WHERE user_id = c1 AND background_check_status = 'not_required') THEN
    RAISE EXCEPTION 'approval must create a profile only';
  END IF;

  -- not an admin anywhere
  PERFORM set_config('request.jwt.claim.sub', c1::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', c1::text, 'role', 'authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  IF public.is_admin() OR public.is_admin_for_region(reg) OR public.has_permission('MEMBER_VIEW', reg) THEN
    RAISE EXCEPTION 'area admin passes an admin check';
  END IF;
  BEGIN PERFORM public.admin_create_receiving_wallet(reg, 'wallet', '01000000000', 'X', 'vodafone'); v_err := NULL;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS NULL THEN RAISE EXCEPTION 'area admin created a receiving wallet'; END IF;
  BEGIN PERFORM public.admin_list_suggestions(NULL, 50, 0, NULL); v_err := NULL;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS NULL THEN RAISE EXCEPTION 'area admin listed all suggestions'; END IF;
  IF (public.decide_appeal(gen_random_uuid(), true, 'x')->>'ok') IS DISTINCT FROM 'false' THEN
    RAISE EXCEPTION 'area admin decided an appeal';
  END IF;
  BEGIN PERFORM public.submit_area_admin_request(p_display_name => 'Ahmed Ali', p_id_card_path => v_path, p_region_id => reg, p_terms_version => '1', p_why => 'عشان أشتغل معاكم'); v_err := NULL;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS DISTINCT FROM 'ALREADY_AREA_ADMIN' THEN RAISE EXCEPTION 'resubmit: %', v_err; END IF;

  -- share config: owner only, clamp at the cap, a period never changes
  BEGIN PERFORM public.owner_set_area_admin_terms(); v_err := NULL;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS DISTINCT FROM 'Not authorized' THEN RAISE EXCEPTION 'terms by non-owner: %', v_err; END IF;
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', ow::text, 'role', 'authenticated')::text, true);
  BEGIN PERFORM public.owner_set_area_admin_terms(60, 50); v_err := NULL;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS DISTINCT FROM 'INVALID_SHARE' THEN RAISE EXCEPTION 'bad terms: %', v_err; END IF;
  BEGIN PERFORM public.owner_set_area_admin_terms(33.33, 50, NULL, NULL, 3); v_err := NULL;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS DISTINCT FROM 'INVALID_SHARE' THEN RAISE EXCEPTION 'bad retention: %', v_err; END IF;
  PERFORM public.owner_set_area_admin_terms(33.33, 50, NULL, NULL, 30);
  SELECT admin_base_share_pct INTO v_n FROM public.area_admin_terms_active();
  IF v_n <> 33.33 THEN RAISE EXCEPTION 'base share default %', v_n; END IF;
  PERFORM public.owner_upsert_area_admin_rule('rating', 1, 3, 5, 10);
  PERFORM public.owner_upsert_area_admin_rule('merchants_signed', 2, 0, 10, 100);
  v_n := public.owner_compute_area_admin_share(c1, '2026-10-15', '{"rating":4}'::jsonb);
  IF v_n <> 38.33 THEN RAISE EXCEPTION 'share %', v_n; END IF;
  BEGIN PERFORM public.owner_compute_area_admin_share(c1, '2026-10-03', '{"rating":5}'::jsonb); v_err := NULL;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS DISTINCT FROM 'PERIOD_ALREADY_COMPUTED' THEN RAISE EXCEPTION 'period recompute: %', v_err; END IF;
  v_n := public.owner_compute_area_admin_share(c1, '2026-09-01', '{"rating":5,"merchants_signed":50}'::jsonb);
  IF v_n <> 50.00 THEN RAISE EXCEPTION 'cap not applied: %', v_n; END IF;

  -- background check
  PERFORM set_config('request.jwt.claim.sub', c1::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', c1::text, 'role', 'authenticated')::text, true);
  BEGIN PERFORM public.submit_area_admin_background_check(v_bg); v_err := NULL;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS DISTINCT FROM 'BACKGROUND_CHECK_NOT_REQUESTED' THEN RAISE EXCEPTION 'bg early: %', v_err; END IF;
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', ow::text, 'role', 'authenticated')::text, true);
  IF public.owner_require_area_admin_background_check(current_date) < 1 THEN RAISE EXCEPTION 'nobody flipped'; END IF;
  PERFORM set_config('request.jwt.claim.sub', c1::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', c1::text, 'role', 'authenticated')::text, true);
  BEGIN PERFORM public.submit_area_admin_background_check(v_path); v_err := NULL;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS DISTINCT FROM 'INVALID_DOCUMENT_PATH' THEN RAISE EXCEPTION 'bg wrong folder: %', v_err; END IF;
  PERFORM public.submit_area_admin_background_check(v_bg);
  IF (SELECT background_check_status FROM public.my_area_admin_profile()) <> 'submitted' THEN
    RAISE EXCEPTION 'bg not submitted';
  END IF;

  -- no direct table access, purge is not callable by clients
  BEGIN PERFORM 1 FROM public.area_admin_terms; v_err := NULL;
  EXCEPTION WHEN insufficient_privilege THEN v_err := 'denied'; END;
  IF v_err IS DISTINCT FROM 'denied' THEN RAISE EXCEPTION 'terms readable by clients'; END IF;
  BEGIN PERFORM public.purge_area_admin_requests(); v_err := NULL;
  EXCEPTION WHEN insufficient_privilege THEN v_err := 'denied'; END;
  IF v_err IS DISTINCT FROM 'denied' THEN RAISE EXCEPTION 'purge callable by clients'; END IF;

  -- suggestions accept the new category and still refuse others
  PERFORM public.submit_suggestion('Idea', 'Fix X in my village', 'area', 'customer');
  BEGIN PERFORM public.submit_suggestion('Idea', 'Fix X', 'nope', 'customer'); v_err := NULL;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS DISTINCT FROM 'invalid category' THEN RAISE EXCEPTION 'category: %', v_err; END IF;

  -- retention purge
  PERFORM set_config('role','none',true);
  INSERT INTO public.work_requests(user_id, account_type, service, display_name, id_card_path, region_id,
         terms_accepted_at, status, rejection_reason, updated_at, why_text)
  VALUES (c2, 'area_admin', 'area_admin', 'Old One', c2::text || '/idcard-0000000000000000.jpg', reg,
          now(), 'rejected', 'x', now() - interval '91 days', 'عشان أشتغل معاكم'),
         (c2, 'area_admin', 'area_admin', 'Mid One', c2::text || '/idcard-0000000000000000.jpg', reg,
          now(), 'rejected', 'x', now() - interval '40 days', 'عشان أشتغل معاكم'),
         (c2, 'area_admin', 'area_admin', 'New One', c2::text || '/idcard-0000000000000000.jpg', reg,
          now(), 'rejected', 'x', now() - interval '10 days', 'عشان أشتغل معاكم');
  IF public.purge_area_admin_requests() <> 2 THEN RAISE EXCEPTION 'purge count (30 day retention)'; END IF;
  -- deactivation is owner-only and removes the profile from my_area_admin_profile
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', ow::text, 'role', 'authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  PERFORM public.owner_deactivate_area_admin(c1, 'test');
  PERFORM set_config('request.jwt.claim.sub', c1::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', c1::text, 'role', 'authenticated')::text, true);
  IF EXISTS (SELECT 1 FROM public.my_area_admin_profile()) THEN RAISE EXCEPTION 'profile still active'; END IF;
END $$;
ROLLBACK;
