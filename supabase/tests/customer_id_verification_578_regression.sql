-- Run after 578. Fixtures rolled back.
BEGIN;
DO $$
DECLARE
  c uuid := gen_random_uuid(); o uuid := gen_random_uuid(); x uuid := gen_random_uuid();
  ad_in uuid := gen_random_uuid(); ad_out uuid := gen_random_uuid();
  rg1 uuid := gen_random_uuid(); rg2 uuid := gen_random_uuid();
  v uuid; p text; n int; ok boolean; msg text;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (c,c::text||'@x.invalid'),(o,o::text||'@x.invalid'),(x,x::text||'@x.invalid');
  UPDATE public.users SET role='owner' WHERE id=o;
  UPDATE public.users SET full_name='Cust One', phone='01000000001' WHERE id=c;
  -- storage.objects has an FK to storage.buckets; create the bucket first
  -- (pk on id, so ON CONFLICT DO NOTHING is safe), as in 474/477/478/481.
  INSERT INTO storage.buckets(id, name) VALUES ('identity-documents','identity-documents') ON CONFLICT DO NOTHING;
  p := c::text || '/verification/id_card-1.jpg';
  INSERT INTO storage.objects(bucket_id, name) VALUES ('identity-documents', p);

  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated')::text, true);
  SET LOCAL ROLE authenticated;

  -- submit: row pending, the owner is notified, the file is locked
  v := public.submit_customer_id_verification(p);
  ASSERT v IS NOT NULL, '578: no id';
  RESET ROLE;
  ASSERT (SELECT status FROM public.customer_id_verifications WHERE id=v) = 'pending', '578: not pending';
  SELECT count(*) INTO n FROM public.notifications WHERE user_id=o AND title='طلب توثيق حساب جديد';
  ASSERT n = 1, format('578: owner notifications %s', n);
  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  ASSERT public._identity_doc_locked(p), '578: pending file not locked';

  -- a second submit is refused; a foreign path is refused; an own path
  -- outside /verification/ is refused
  ok := true;
  BEGIN PERFORM public.submit_customer_id_verification(p); EXCEPTION WHEN raise_exception THEN ok := false; END;
  ASSERT NOT ok, '578: second pending accepted';
  ok := true;
  BEGIN PERFORM public.submit_customer_id_verification(o::text || '/verification/x.jpg'); EXCEPTION WHEN raise_exception THEN ok := false; END;
  ASSERT NOT ok, '578: foreign path accepted';
  ok := true;
  BEGIN PERFORM public.submit_customer_id_verification(c::text || '/work_request/id_card.jpg'); EXCEPTION WHEN raise_exception THEN ok := false; END;
  ASSERT NOT ok, '578: non-verification path accepted';

  -- the customer sees their status; a stranger sees nothing
  ASSERT (SELECT count(*) FROM public.my_id_verification() WHERE status='pending') = 1, '578: my status';
  PERFORM set_config('request.jwt.claim.sub', x::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',x,'role','authenticated')::text, true);
  ASSERT (SELECT count(*) FROM public.list_id_verifications('pending')) = 0, '578: stranger listed';
  ASSERT (SELECT count(*) FROM public.get_id_verification_detail(v)) = 0, '578: stranger detail';
  RESET ROLE;

  -- Region scope: a regional moderator with MEMBER_VIEW_DOCUMENTS sees only
  -- their own region's customers (parity with the storage read of the same
  -- image); out-of-region sees nothing and a denied open is not audited.
  INSERT INTO public.regions(id,code,type,name_ar,name_en)
  VALUES (rg1,'ZZ578A','city','578A','zz578A'),(rg2,'ZZ578B','city','578B','zz578B');
  INSERT INTO auth.users(id,email) VALUES (ad_in,ad_in::text||'@x.invalid'),(ad_out,ad_out::text||'@x.invalid');
  UPDATE public.users SET role='admin', user_type='admin' WHERE id IN (ad_in, ad_out);
  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active)
  VALUES (ad_in,o,true),(ad_out,o,true);
  INSERT INTO public.admin_region_assignments(admin_id,region_id,scope)
  VALUES (ad_in,rg1,'self'),(ad_out,rg2,'self');
  INSERT INTO public.admin_permission_grants(admin_id,permission,granted_by)
  VALUES (ad_in,'MEMBER_VIEW_DOCUMENTS',o),(ad_out,'MEMBER_VIEW_DOCUMENTS',o);
  -- 1424: the customer's authority region is the verified row; 'manual' is discovery only.
  INSERT INTO public.user_region_preferences(user_id,region_id,source) VALUES (c,rg1,'verified');
  PERFORM set_config('request.jwt.claim.sub', ad_in::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',ad_in,'role','authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  ASSERT (SELECT count(*) FROM public.list_id_verifications('pending')) = 1, '578: in-region list';
  ASSERT (SELECT count(*) FROM public.get_id_verification_detail(v)) = 1, '578: in-region detail';
  RESET ROLE;
  ASSERT (SELECT count(*) FROM public.activity_logs WHERE action='ID_VERIFICATION_VIEWED' AND resource_id=v::text) = 1, '578: view not audited';
  PERFORM set_config('request.jwt.claim.sub', ad_out::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',ad_out,'role','authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  ASSERT (SELECT count(*) FROM public.list_id_verifications('pending')) = 0, '578: out-of-region list';
  ASSERT (SELECT count(*) FROM public.get_id_verification_detail(v)) = 0, '578: out-of-region detail';
  RESET ROLE;
  ASSERT (SELECT count(*) FROM public.activity_logs WHERE action='ID_VERIFICATION_VIEWED' AND resource_id=v::text) = 1, '578: denied view audited';

  -- the owner reviews: reject needs a reason, then reject notifies and unlocks resubmission
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',o,'role','authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  ASSERT (SELECT count(*) FROM public.list_id_verifications('pending')) = 1, '578: owner list';
  ASSERT (SELECT full_name FROM public.get_id_verification_detail(v)) = 'Cust One', '578: owner detail';
  ok := true;
  BEGIN PERFORM public.decide_id_verification(v, 'reject'); EXCEPTION WHEN raise_exception THEN ok := false; END;
  ASSERT NOT ok, '578: reasonless reject accepted';
  PERFORM public.decide_id_verification(v, 'reject', 'الصورة مش واضحة');
  RESET ROLE;
  ASSERT (SELECT status FROM public.customer_id_verifications WHERE id=v) = 'rejected', '578: not rejected';
  SELECT count(*) INTO n FROM public.notifications WHERE user_id=c AND title='تعذر توثيق حسابك';
  ASSERT n = 1, '578: no reject notice';
  SELECT count(*) INTO n FROM public.activity_logs WHERE action='ID_VERIFICATION_REJECTED' AND resource_id=v::text;
  ASSERT n = 1, '578: no reject audit';

  -- resubmit and approve
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated')::text, true);
  INSERT INTO storage.objects(bucket_id, name) VALUES ('identity-documents', c::text || '/verification/id_card-2.jpg');
  v := public.submit_customer_id_verification(c::text || '/verification/id_card-2.jpg');
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',o,'role','authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  PERFORM public.decide_id_verification(v, 'approve');
  RESET ROLE;
  ASSERT (SELECT status FROM public.customer_id_verifications WHERE id=v) = 'verified', '578: not verified';
  SELECT count(*) INTO n FROM public.notifications WHERE user_id=c AND title='حسابك اتوثق';
  ASSERT n = 1, '578: no approve notice';

  -- no resubmission after verified; the verified file stays locked. The
  -- file exists, so ALREADY_VERIFIED (not FILE_NOT_FOUND) must be what fires.
  INSERT INTO storage.objects(bucket_id, name) VALUES ('identity-documents', c::text || '/verification/id_card-3.jpg');
  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  ok := true;
  msg := NULL;
  BEGIN PERFORM public.submit_customer_id_verification(c::text || '/verification/id_card-3.jpg'); EXCEPTION WHEN raise_exception THEN ok := false; msg := SQLERRM; END;
  ASSERT NOT ok, '578: resubmit after verified accepted';
  ASSERT msg = 'ALREADY_VERIFIED', format('578: resubmit refused for the wrong reason: %s', msg);
  ASSERT public._identity_doc_locked(c::text || '/verification/id_card-2.jpg'), '578: verified file not locked';
  RESET ROLE;
  ASSERT NOT has_function_privilege('anon','public.submit_customer_id_verification(text)','EXECUTE'), '578: anon exec';
END $$;
ROLLBACK;
