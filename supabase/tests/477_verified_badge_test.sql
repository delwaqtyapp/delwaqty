-- Run after 477. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
BEGIN;
DO $$
DECLARE
  o uuid := gen_random_uuid(); ad uuid := gen_random_uuid(); ad2 uuid := gen_random_uuid();
  d uuid := gen_random_uuid(); c uuid := gen_random_uuid(); p uuid := gen_random_uuid();
  c3 uuid := gen_random_uuid(); c4 uuid := gen_random_uuid();
  v_msg text; v_b boolean; v_n int; v_st jsonb; v_drv uuid;
BEGIN
  INSERT INTO auth.users(id, email) VALUES
    (o, 'z477.o@example.invalid'), (ad, 'z477.ad@example.invalid'), (ad2, 'z477.ad2@example.invalid'),
    (d, 'z477.d@example.invalid'), (c, 'z477.c@example.invalid'), (p, 'z477.p@example.invalid'),
    (c3, 'z477.c3@example.invalid'), (c4, 'z477.c4@example.invalid');
  UPDATE public.users SET role = 'owner', user_type = 'customer' WHERE id = o;
  UPDATE public.users SET role = 'admin', user_type = 'admin' WHERE id IN (ad, ad2);
  INSERT INTO public.admin_management(admin_id, supervisor_id) VALUES (ad, o), (ad2, o);
  -- an approved, working captain and an approved provider (as decide_work_request leaves them)
  UPDATE public.users SET role = 'driver', user_type = 'driver', verification_status = 'approved',
         id_card_url = d::text || '/id.jpg' WHERE id = d;
  INSERT INTO public.drivers(user_id, full_name, is_verified, verification_status, is_active, status)
    VALUES (d, 'Captain 477', true, 'verified', true, 'offline') RETURNING id INTO v_drv;
  INSERT INTO storage.buckets(id, name) VALUES ('identity-documents', 'identity-documents') ON CONFLICT DO NOTHING;
  INSERT INTO storage.objects(bucket_id, name) VALUES
    ('identity-documents', d::text || '/id.jpg'), ('identity-documents', d::text || '/lic.jpg'),
    ('identity-documents', p::text || '/id.jpg');
  INSERT INTO public.work_requests(user_id, account_type, service, display_name, id_card_path, status, decided_by, decided_at)
    VALUES (d, 'driver', 'motorcycle', 'Captain 477', d::text || '/id.jpg', 'approved', o, now());
  UPDATE public.users SET role = 'provider', user_type = 'provider', verification_status = 'approved' WHERE id = p;
  INSERT INTO public.service_providers(user_id, name, category_type, is_verified, is_available)
    VALUES (p, 'Provider 477', 'other', true, true);

  -- a: everyone starts without the badge, working accounts keep operating flags
  ASSERT (SELECT NOT bool_or(verified_badge) FROM public.users WHERE id IN (o, ad, d, c, p)), '477 a: no badge by default';
  ASSERT (SELECT is_verified AND verification_status = 'verified' FROM public.drivers WHERE id = v_drv), '477 a2: driver operating flag';
  ASSERT (SELECT is_verified FROM public.service_providers_with_effective_pricing WHERE name = 'Provider 477') = false, '477 a3: view shows badge, not operating flag';

  -- b: an admin without the permission cannot grant
  PERFORM set_config('request.jwt.claim.sub', ad::text, true);
  PERFORM set_config('role', 'authenticated', true);
  ASSERT public.can_grant_verified_badge() = false, '477 b0: can_grant false';
  BEGIN PERFORM public.set_verified_badge(d, true); v_msg := NULL;
  EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE 'Not authorized%', '477 b: no permission: ' || coalesce(v_msg, 'ok');
  PERFORM set_config('role', 'postgres', true);

  -- c: only the owner can assign VERIFICATION_GRANT (direct insert path too)
  PERFORM set_config('request.jwt.claim.sub', ad::text, true);
  BEGIN INSERT INTO public.admin_permission_grants(admin_id, permission, granted_by) VALUES (ad2, 'VERIFICATION_GRANT', ad); v_msg := NULL;
  EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE 'Only the owner%', '477 c: admin insert: ' || coalesce(v_msg, 'ok');
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  PERFORM set_config('role', 'authenticated', true);
  PERFORM public.grant_admin_permission(ad, 'VERIFICATION_GRANT');
  PERFORM set_config('role', 'postgres', true);
  ASSERT EXISTS (SELECT 1 FROM public.admin_permission_grants WHERE admin_id = ad AND permission = 'VERIFICATION_GRANT'), '477 c2: owner granted';
  -- the holder cannot pass it on
  PERFORM set_config('request.jwt.claim.sub', ad::text, true);
  PERFORM set_config('role', 'authenticated', true);
  BEGIN PERFORM public.grant_admin_permission(ad2, 'VERIFICATION_GRANT'); v_msg := NULL;
  EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg IS NOT NULL, '477 c3: holder re-grant must fail';
  PERFORM set_config('role', 'postgres', true);
  ASSERT NOT EXISTS (SELECT 1 FROM public.admin_permission_grants WHERE admin_id = ad2 AND permission = 'VERIFICATION_GRANT'), '477 c4: ad2 has none';

  -- d: holder cannot grant while documents are missing (captain: driving licence), then can
  PERFORM set_config('request.jwt.claim.sub', ad::text, true);
  PERFORM set_config('role', 'authenticated', true);
  BEGIN PERFORM public.set_verified_badge(d, true); v_msg := NULL;
  EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE 'DOCUMENTS_INCOMPLETE%', '477 d: docs missing: ' || coalesce(v_msg, 'ok');
  v_st := public.get_verified_badge_status(d);
  ASSERT (v_st->>'eligible')::boolean = false AND v_st->'missing_documents' ? 'driving_license', '477 d2: status lists missing doc';
  PERFORM set_config('role', 'postgres', true);
  -- a member-written URL does not count as a document
  UPDATE public.users SET driving_license_url = d::text || '/lic.jpg' WHERE id = d;
  PERFORM set_config('role', 'authenticated', true);
  BEGIN PERFORM public.set_verified_badge(d, true); v_msg := NULL;
  EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE 'DOCUMENTS_INCOMPLETE%', '477 d2b: junk users url must not count: ' || coalesce(v_msg, 'ok');
  PERFORM set_config('role', 'postgres', true);
  -- a path in the request but no file in storage does not count either
  UPDATE public.work_requests SET driving_license_path = d::text || '/ghost.jpg' WHERE user_id = d;
  PERFORM set_config('role', 'authenticated', true);
  BEGIN PERFORM public.set_verified_badge(d, true); v_msg := NULL;
  EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE 'DOCUMENTS_INCOMPLETE%', '477 d2c: missing file must not count: ' || coalesce(v_msg, 'ok');
  PERFORM set_config('role', 'postgres', true);
  UPDATE public.work_requests SET driving_license_path = d::text || '/lic.jpg' WHERE user_id = d;
  PERFORM set_config('role', 'authenticated', true);
  PERFORM public.set_verified_badge(d, true, 'docs checked');
  PERFORM set_config('role', 'postgres', true);
  ASSERT (SELECT verified_badge AND verified_badge_by = ad FROM public.users WHERE id = d), '477 d3: badge granted by ad';
  -- the badge never touches the operating flags
  ASSERT (SELECT is_verified AND verification_status = 'verified' FROM public.drivers WHERE id = v_drv), '477 d4: dispatch flags intact';

  -- e: a customer / incomplete review is refused even for the owner
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  PERFORM set_config('role', 'authenticated', true);
  BEGIN PERFORM public.set_verified_badge(c, true); v_msg := NULL;
  EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE 'REVIEW_INCOMPLETE%', '477 e: customer: ' || coalesce(v_msg, 'ok');
  PERFORM set_config('role', 'postgres', true);

  -- f: a member cannot write the badge columns, nor sign up with them
  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  PERFORM set_config('role', 'authenticated', true);
  BEGIN UPDATE public.users SET verified_badge = true WHERE id = c; v_msg := NULL;
  EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE '%managed by set_verified_badge%', '477 f: self badge: ' || coalesce(v_msg, 'ok');
  PERFORM set_config('role', 'postgres', true);

  -- g: provider badge shows in the listing view only after the grant
  INSERT INTO public.work_requests(user_id, account_type, service, display_name, id_card_path, status, decided_by, decided_at)
    VALUES (p, 'provider', 'other', 'Provider 477', p::text || '/id.jpg', 'approved', o, now());
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  PERFORM set_config('role', 'authenticated', true);
  PERFORM public.set_verified_badge(p, true);
  PERFORM set_config('role', 'postgres', true);
  ASSERT (SELECT is_verified FROM public.service_providers_with_effective_pricing WHERE name = 'Provider 477'), '477 g: view shows granted badge';
  ASSERT (SELECT is_verified FROM public.service_providers WHERE user_id = p), '477 g2: provider operating flag intact';

  -- h: revoke, and only the owner can remove the permission
  PERFORM set_config('request.jwt.claim.sub', ad::text, true);
  PERFORM set_config('role', 'authenticated', true);
  PERFORM public.set_verified_badge(d, false);
  PERFORM set_config('role', 'postgres', true);
  ASSERT (SELECT NOT verified_badge AND verified_badge_by IS NULL FROM public.users WHERE id = d), '477 h: revoked';
  ASSERT (SELECT is_verified FROM public.drivers WHERE id = v_drv), '477 h2: driver still operating';
  PERFORM set_config('request.jwt.claim.sub', ad2::text, true);
  BEGIN DELETE FROM public.admin_permission_grants WHERE admin_id = ad AND permission = 'VERIFICATION_GRANT'; v_msg := NULL;
  EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE 'Only the owner%', '477 h3: admin removal: ' || coalesce(v_msg, 'ok');
  -- renaming the permission away by UPDATE is refused too
  BEGIN UPDATE public.admin_permission_grants SET permission = 'MEMBER_VIEW' WHERE admin_id = ad AND permission = 'VERIFICATION_GRANT'; v_msg := NULL;
  EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE 'Only the owner%', '477 h3b: admin UPDATE away: ' || coalesce(v_msg, 'ok');
  ASSERT EXISTS (SELECT 1 FROM public.admin_permission_grants WHERE admin_id = ad AND permission = 'VERIFICATION_GRANT'), '477 h3c: still held';
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  PERFORM set_config('role', 'authenticated', true);
  PERFORM public.revoke_admin_permission(ad, 'VERIFICATION_GRANT');
  PERFORM set_config('role', 'postgres', true);
  ASSERT NOT EXISTS (SELECT 1 FROM public.admin_permission_grants WHERE permission = 'VERIFICATION_GRANT'), '477 h4: owner removed';

  -- i: requirement flags drive submit_work_request
  INSERT INTO storage.buckets(id, name) VALUES ('identity-documents', 'identity-documents') ON CONFLICT DO NOTHING;
  INSERT INTO storage.objects(bucket_id, name) VALUES
    ('identity-documents', c::text || '/id.jpg'), ('identity-documents', c3::text || '/id.jpg'),
    ('identity-documents', c4::text || '/id.jpg');
  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  PERFORM set_config('role', 'authenticated', true);
  PERFORM public.submit_work_request('driver', 'motorcycle', 'Captain 477', c::text || '/id.jpg');
  BEGIN PERFORM public.submit_work_request('merchant', 'cafe', 'Shop 477'); v_msg := NULL;
  EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg IS NOT NULL, '477 i: second request rejected';
  PERFORM set_config('request.jwt.claim.sub', c3::text, true);
  BEGIN PERFORM public.submit_work_request('driver', 'motorcycle', 'Captain 477'); v_msg := NULL;
  EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE 'ID_CARD_REQUIRED%', '477 i2: ID card still required: ' || coalesce(v_msg, 'ok');
  PERFORM set_config('role', 'postgres', true);
  UPDATE public.document_requirements SET required_to_operate = true WHERE account_type = 'driver' AND doc_key = 'driving_license';
  PERFORM set_config('request.jwt.claim.sub', c3::text, true);
  PERFORM set_config('role', 'authenticated', true);
  BEGIN PERFORM public.submit_work_request('driver', 'motorcycle', 'Captain 477', c3::text || '/id.jpg'); v_msg := NULL;
  EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE 'DOCUMENT_REQUIRED%', '477 i3: flag switched on: ' || coalesce(v_msg, 'ok');
  PERFORM set_config('role', 'postgres', true);
  -- grace date in the future: not enforced yet
  UPDATE public.document_requirements SET enforce_from = now() + interval '30 days' WHERE account_type = 'driver' AND doc_key = 'driving_license';
  PERFORM set_config('request.jwt.claim.sub', c3::text, true);
  PERFORM set_config('role', 'authenticated', true);
  PERFORM public.submit_work_request('driver', 'motorcycle', 'Captain 477', c3::text || '/id.jpg');
  PERFORM set_config('role', 'postgres', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);

  -- j: requirement table is read-only for clients
  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  PERFORM set_config('role', 'authenticated', true);
  BEGIN UPDATE public.document_requirements SET required_to_operate = false; v_msg := NULL;
  EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE '%permission denied%', '477 j: requirements read-only: ' || coalesce(v_msg, 'ok');
  PERFORM set_config('role', 'postgres', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
END $$;
ROLLBACK;
