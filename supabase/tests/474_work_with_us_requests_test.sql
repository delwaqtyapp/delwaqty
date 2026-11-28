-- Run after 474. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
BEGIN;
DO $$
DECLARE
  c uuid := gen_random_uuid(); c2 uuid := gen_random_uuid(); c3 uuid := gen_random_uuid();
  c4 uuid := gen_random_uuid(); ad uuid := gen_random_uuid(); c5 uuid := gen_random_uuid(); c6 uuid := gen_random_uuid(); o uuid := gen_random_uuid();
  r1 uuid; r2 uuid; r3 uuid; r4 uuid; r5 uuid; r6 uuid; r7 uuid;
  v_msg text; v_n int; svc text; pu uuid; pr uuid;
  card_c text; card_c2 text;
BEGIN
  INSERT INTO auth.users(id, email) VALUES
    (c,  'z474.c@example.invalid'),  (c2, 'z474.c2@example.invalid'),
    (c3, 'z474.c3@example.invalid'), (c4, 'z474.c4@example.invalid'),
    (o,  'z474.o@example.invalid'), (ad, 'z474.ad@example.invalid'), (c5, 'z474.c5@example.invalid'), (c6, 'z474.c6@example.invalid');
  UPDATE public.users SET role = 'owner', user_type = 'customer' WHERE id = o;
  UPDATE public.users SET role = 'admin', user_type = 'admin' WHERE id = ad;
  INSERT INTO public.admin_management(admin_id, supervisor_id) VALUES (ad, o);
  card_c  := c::text  || '/id-card.jpg';
  card_c2 := c2::text || '/id-card.jpg';
  -- storage fixtures: only card_c2 and the c5 card exist; card_c is created later
  INSERT INTO storage.buckets(id, name) VALUES ('identity-documents', 'identity-documents') ON CONFLICT DO NOTHING;
  INSERT INTO storage.objects(bucket_id, name) VALUES
    ('identity-documents', card_c2), ('identity-documents', c5::text || '/id-card.jpg'),
    ('identity-documents', c6::text || '/id-card.jpg');

  -- CI databases have no seeded service_categories; prod has acMaintenance. Seed it
  -- here (rolled back) so the canonical-spelling assertion means the same thing.
  INSERT INTO public.service_categories(name_ar, name_en, type, is_active)
    SELECT 'تكييف', 'AC maintenance', 'acMaintenance', true
     WHERE NOT EXISTS (SELECT 1 FROM public.service_categories WHERE type = 'acMaintenance');
  -- everyone starts as a customer
  ASSERT (SELECT bool_and(role = 'customer' AND user_type = 'customer') FROM public.users WHERE id IN (c, c2, c3, c4)), '474 a: new accounts are customers';

  -- anon cannot call anything
  PERFORM set_config('role', 'anon', true);
  BEGIN PERFORM public.submit_work_request('driver', 'motorcycle', 'Test', card_c); v_msg := NULL;
  EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE '%permission denied%', '474 b: anon submit: ' || coalesce(v_msg, 'ok');
  PERFORM set_config('role', 'postgres', true);

  -- customer c: driver request
  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  PERFORM set_config('role', 'authenticated', true);
  -- ID card is mandatory for driver
  BEGIN PERFORM public.submit_work_request('driver', 'motorcycle', 'Captain Test'); v_msg := NULL;
  EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE 'ID_CARD_REQUIRED%', '474 c: driver without ID card: ' || coalesce(v_msg, 'ok');
  -- ID card from someone else's folder is refused
  BEGIN PERFORM public.submit_work_request('driver', 'motorcycle', 'Captain Test', card_c2); v_msg := NULL;
  EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE 'ID_CARD_REQUIRED%', '474 d: foreign path: ' || coalesce(v_msg, 'ok');
  -- bad vehicle
  BEGIN PERFORM public.submit_work_request('driver', 'bicycle', 'Captain Test', card_c); v_msg := NULL;
  EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE 'INVALID_SERVICE%', '474 e: invalid vehicle: ' || coalesce(v_msg, 'ok');
  -- path in the right folder but no such file in storage
  BEGIN PERFORM public.submit_work_request('driver', 'motorcycle', 'Captain Test', card_c); v_msg := NULL;
  EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE 'ID_CARD_REQUIRED%', '474 e2: ID card not in storage: ' || coalesce(v_msg, 'ok');
  PERFORM set_config('role', 'postgres', true);
  INSERT INTO storage.objects(bucket_id, name) VALUES ('identity-documents', card_c);
  PERFORM set_config('role', 'authenticated', true);
  -- optional licence that does not exist is refused, one that exists is accepted below
  BEGIN PERFORM public.submit_work_request('driver', 'motorcycle', 'Captain Test', card_c, c::text || '/licence.jpg'); v_msg := NULL;
  EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE 'INVALID_DOCUMENT_PATH%', '474 e3: missing optional licence file: ' || coalesce(v_msg, 'ok');
  -- licence is optional: none given, still accepted
  r1 := public.submit_work_request('driver', 'motorcycle', 'Captain Test', card_c);
  ASSERT r1 IS NOT NULL, '474 f: driver request without licence accepted';
  BEGIN PERFORM public.submit_work_request('provider', 'plumbing', 'Again'); v_msg := NULL;
  EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE 'REQUEST_ALREADY_PENDING%', '474 g: second pending: ' || coalesce(v_msg, 'ok');
  -- no direct writes
  BEGIN UPDATE public.work_requests SET status = 'approved' WHERE id = r1; v_msg := NULL;
  EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE '%permission denied%', '474 h: direct update: ' || coalesce(v_msg, 'ok');
  BEGIN INSERT INTO public.work_requests(user_id, account_type, service, display_name, id_card_path)
        VALUES (c, 'driver', 'car', 'Direct', card_c); v_msg := NULL;
  EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE '%permission denied%', '474 i: direct insert: ' || coalesce(v_msg, 'ok');
  ASSERT (SELECT count(*) FROM public.work_requests) = 1, '474 j: owner sees own request';
  -- a customer cannot decide or list
  BEGIN PERFORM public.decide_work_request(r1, 'approve'); v_msg := NULL;
  EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE '%Not authorized%', '474 k: customer decide: ' || coalesce(v_msg, 'ok');
  ASSERT (SELECT count(*) FROM public.list_work_requests('all')) = 0, '474 l: customer list is empty';
  PERFORM set_config('role', 'postgres', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);

  -- other users: merchant needs ID card, provider does not
  PERFORM set_config('request.jwt.claim.sub', c2::text, true);
  PERFORM set_config('role', 'authenticated', true);
  ASSERT (SELECT count(*) FROM public.work_requests) = 0, '474 m: other user cannot see c request';
  BEGIN PERFORM public.submit_work_request('merchant', 'restaurant', 'Shop'); v_msg := NULL;
  EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE 'ID_CARD_REQUIRED%', '474 n: merchant without ID card: ' || coalesce(v_msg, 'ok');
  BEGIN PERFORM public.submit_work_request('merchant', 'pharmacy', 'Shop', card_c2); v_msg := NULL;
  EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE 'INVALID_SERVICE%', '474 o: invalid merchant type: ' || coalesce(v_msg, 'ok');
  r2 := public.submit_work_request('merchant', 'restaurant', 'Shop 474', card_c2);
  PERFORM set_config('role', 'postgres', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);

  PERFORM set_config('request.jwt.claim.sub', c3::text, true);
  PERFORM set_config('role', 'authenticated', true);
  r3 := public.submit_work_request('provider', 'plumbing', 'Plumber 474');
  PERFORM set_config('role', 'postgres', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);

  PERFORM set_config('request.jwt.claim.sub', c4::text, true);
  PERFORM set_config('role', 'authenticated', true);
  r5 := public.submit_work_request('provider', 'ac_maintenance', 'AC Tech 474');
  PERFORM set_config('role', 'postgres', true);
  PERFORM set_config('request.jwt.claim.sub', c5::text, true);
  PERFORM set_config('role', 'authenticated', true);
  r6 := public.submit_work_request('merchant', 'cafe', 'Cafe 474', c5::text || '/id-card.jpg');
  PERFORM set_config('role', 'postgres', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);

  PERFORM set_config('request.jwt.claim.sub', c6::text, true);
  PERFORM set_config('role', 'authenticated', true);
  BEGIN PERFORM public.submit_work_request('merchant', 'other', 'Other Shop 474', c6::text || '/id-card.jpg'); v_msg := NULL;
  EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE 'INVALID_SERVICE%', '474 h0: merchant other is not offered: ' || coalesce(v_msg, 'ok');
  r7 := public.submit_work_request('merchant', 'general', 'General Shop 474', c6::text || '/id-card.jpg');
  -- helpers are not callable by clients
  BEGIN PERFORM public._work_request_file_exists(c6::text || '/id-card.jpg'); v_msg := NULL;
  EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE '%permission denied%', '474 h1: file_exists helper callable by client: ' || coalesce(v_msg, 'ok');
  BEGIN PERFORM public._work_request_path_ok('x', c6); v_msg := NULL;
  EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE '%permission denied%', '474 h2: path_ok helper callable by client: ' || coalesce(v_msg, 'ok');
  PERFORM set_config('role', 'postgres', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);

  -- an active NON-owner admin with no region permission: sees nothing, cannot decide
  PERFORM set_config('request.jwt.claim.sub', ad::text, true);
  PERFORM set_config('role', 'authenticated', true);
  ASSERT public.is_admin(), '474 p0: fixture admin is active';
  ASSERT (SELECT count(*) FROM public.list_work_requests('all')) = 0, '474 p1: non-owner admin without scope lists nothing';
  ASSERT (SELECT count(*) FROM public.work_requests) = 0, '474 p2: non-owner admin cannot read rows directly';
  BEGIN PERFORM public.decide_work_request(r1, 'approve'); v_msg := NULL;
  EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE '%Not authorized%', '474 p3: non-owner admin decide: ' || coalesce(v_msg, 'ok');
  BEGIN PERFORM public.decide_work_request(r1, 'reject', 'x'); v_msg := NULL;
  EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE '%Not authorized%', '474 p4: non-owner admin reject: ' || coalesce(v_msg, 'ok');
  PERFORM set_config('role', 'postgres', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  ASSERT (SELECT status FROM public.work_requests WHERE id = r1) = 'pending', '474 p5: request untouched';

  -- owner: lists, decides (members here have no region: only the owner decides)
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  PERFORM set_config('role', 'authenticated', true);
  ASSERT (SELECT count(*) FROM public.list_work_requests('pending') WHERE id IN (r1, r2, r3)) = 3, '474 p: admin lists pending';
  BEGIN PERFORM public.decide_work_request(r3, 'reject'); v_msg := NULL;
  EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE '%Rejection requires a reason%', '474 q: reject without reason: ' || coalesce(v_msg, 'ok');
  PERFORM public.decide_work_request(r1, 'approve');
  PERFORM public.decide_work_request(r2, 'approve');
  PERFORM public.decide_work_request(r5, 'approve');
  PERFORM public.decide_work_request(r6, 'approve');
  PERFORM public.decide_work_request(r7, 'approve');
  PERFORM public.decide_work_request(r3, 'reject', 'صورة غير واضحة');
  BEGIN PERFORM public.decide_work_request(r1, 'approve'); v_msg := NULL;
  EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE '%already decided%', '474 r: second decision: ' || coalesce(v_msg, 'ok');
  PERFORM set_config('role', 'postgres', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);

  -- provisioning
  ASSERT (SELECT role = 'driver' AND user_type = 'driver' AND id_card_url = card_c FROM public.users WHERE id = c), '474 s: driver provisioned on users';
  ASSERT EXISTS (SELECT 1 FROM public.drivers WHERE user_id = c AND is_verified AND verification_status = 'verified' AND is_active AND vehicle_type = 'motorcycle'), '474 t: drivers row';
  ASSERT (SELECT role = 'merchant' FROM public.users WHERE id = c2), '474 u: merchant role';
  ASSERT EXISTS (SELECT 1 FROM public.merchants WHERE owner_user_id = c2 AND name = 'Shop 474' AND status = 'active' AND type = 'restaurant'), '474 v: merchants row';
  ASSERT (SELECT role = 'customer' FROM public.users WHERE id = c3), '474 w: rejected user stays customer';
  ASSERT NOT EXISTS (SELECT 1 FROM public.service_providers WHERE user_id = c3), '474 x: no provider row on reject';
  ASSERT (SELECT status FROM public.work_requests WHERE id = r3) = 'rejected', '474 y: rejected status';
  -- provider with a multi-word category: canonical spelling, rating 5.0, available, invitation fires
  ASSERT (SELECT role = 'provider' FROM public.users WHERE id = c4), '474 s2: provider role';
  ASSERT EXISTS (SELECT 1 FROM public.service_providers WHERE user_id = c4 AND category_type = 'acMaintenance'
                   AND rating = 5.0 AND is_available AND is_verified AND name = 'AC Tech 474'), '474 s3: canonical provider row';
  ASSERT EXISTS (SELECT 1 FROM public.app_invitation_deliveries WHERE user_id = c4 AND channel = 'provider'), '474 s4: provider invitation';
  -- merchant type other than restaurant
  ASSERT EXISTS (SELECT 1 FROM public.merchants WHERE owner_user_id = c5 AND type = 'cafe' AND status = 'active' AND rating = 5.0), '474 s5: cafe merchant';
  ASSERT EXISTS (SELECT 1 FROM public.app_invitation_deliveries WHERE user_id = c5 AND channel = 'provider'), '474 s6: merchant invitation';
  -- a merchant always gets a merchants row, never a service provider
  ASSERT EXISTS (SELECT 1 FROM public.merchants WHERE owner_user_id = c6 AND type = 'general' AND name = 'General Shop 474'), '474 s7: merchant general row';
  ASSERT NOT EXISTS (SELECT 1 FROM public.service_providers WHERE user_id = c6), '474 s8: no provider row for a merchant';
  -- every offered provider service yields a service_providers row and no merchants row
  FOR svc IN SELECT unnest(ARRAY['plumbing','electrical','cleaning','handyman','carpentry','ac_maintenance','painting',
      'pest_control','appliance_repair','doctor','clinic','home_services','other']) LOOP
    pu := gen_random_uuid();
    INSERT INTO auth.users(id, email) VALUES (pu, 'z474.p.' || svc || '@example.invalid');
    PERFORM set_config('request.jwt.claim.sub', pu::text, true);
    PERFORM set_config('role', 'authenticated', true);
    pr := public.submit_work_request('provider', svc, 'Prov ' || svc);
    PERFORM set_config('request.jwt.claim.sub', o::text, true);
    PERFORM public.decide_work_request(pr, 'approve');
    PERFORM set_config('role', 'postgres', true);
    PERFORM set_config('request.jwt.claim.sub', '', true);
    ASSERT EXISTS (SELECT 1 FROM public.service_providers WHERE user_id = pu AND is_verified AND is_available AND rating = 5.0), '474 s9: provider row for ' || svc;
    ASSERT NOT EXISTS (SELECT 1 FROM public.merchants WHERE owner_user_id = pu), '474 s10: no merchant row for provider ' || svc;
    ASSERT (SELECT role FROM public.users WHERE id = pu) = 'provider', '474 s11: provider role for ' || svc;
    ASSERT EXISTS (SELECT 1 FROM public.app_invitation_deliveries WHERE user_id = pu AND channel = 'provider'), '474 s12: invitation for ' || svc;
  END LOOP;
  -- notifications: decision + existing app invitation fired by the existing triggers
  ASSERT EXISTS (SELECT 1 FROM public.notifications WHERE user_id = c AND idempotency_key = 'work-request-decided-' || r1), '474 z: approval notification';
  ASSERT EXISTS (SELECT 1 FROM public.app_invitation_deliveries WHERE user_id = c AND channel = 'driver'), '474 z1: driver invitation delivered';
  ASSERT EXISTS (SELECT 1 FROM public.app_invitation_deliveries WHERE user_id = c2 AND channel = 'provider'), '474 z2: merchant invitation delivered';
  ASSERT EXISTS (SELECT 1 FROM public.notifications WHERE user_id = c3 AND idempotency_key = 'work-request-decided-' || r3), '474 z3: rejection notification';
  -- a provisioned member can no longer file a customer work request
  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  PERFORM set_config('role', 'authenticated', true);
  BEGIN PERFORM public.submit_work_request('merchant', 'general', 'Second', card_c); v_msg := NULL;
  EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE 'NOT_ELIGIBLE%', '474 z4: non-customer submit: ' || coalesce(v_msg, 'ok');
  PERFORM set_config('role', 'postgres', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);

  -- rejected member can try again, and cancel
  PERFORM set_config('request.jwt.claim.sub', c3::text, true);
  PERFORM set_config('role', 'authenticated', true);
  r4 := public.submit_work_request('provider', 'electrical', 'Electrician 474');
  PERFORM public.cancel_work_request(r4);
  BEGIN PERFORM public.cancel_work_request(r4); v_msg := NULL;
  EXCEPTION WHEN OTHERS THEN v_msg := SQLERRM; END;
  ASSERT v_msg LIKE 'REQUEST_NOT_PENDING%', '474 z5: double cancel: ' || coalesce(v_msg, 'ok');
  PERFORM set_config('role', 'postgres', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
END $$;
ROLLBACK;
