-- Run after 481. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
BEGIN;
DO $$
DECLARE
  u uuid := gen_random_uuid(); ad uuid := gen_random_uuid(); o uuid := gen_random_uuid(); m uuid := gen_random_uuid();
  rej text; n int; st jsonb;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (u, 'z481.u@example.invalid'), (ad, 'z481.ad@example.invalid'),
    (o, 'z481.o@example.invalid'), (m, 'z481.m@example.invalid');
  UPDATE public.users SET role = 'owner', user_type = 'customer' WHERE id = o;
  UPDATE public.users SET role = 'admin', user_type = 'admin' WHERE id = ad;
  INSERT INTO public.admin_management(admin_id, supervisor_id) VALUES (ad, o);
  UPDATE public.users SET role = 'provider', user_type = 'provider', verification_status = 'pending' WHERE id = u;
  UPDATE public.users SET role = 'driver', user_type = 'driver', verification_status = 'approved' WHERE id = m;
  rej := u::text || '/work_request/rej.jpg';
  INSERT INTO storage.buckets(id, name) VALUES ('identity-documents', 'identity-documents') ON CONFLICT DO NOTHING;
  INSERT INTO storage.objects(bucket_id, name) VALUES ('identity-documents', rej);
  INSERT INTO public.work_requests(user_id, account_type, service, display_name, id_card_path, status, rejection_reason)
    VALUES (u, 'driver', 'motorcycle', 'Rejected 481', rej, 'rejected', 'blurry');

  PERFORM set_config('request.jwt.claim.sub', u::text, true);
  PERFORM set_config('role', 'authenticated', true);
  PERFORM set_config('storage.allow_delete_query', 'true', true);
  -- rejected request file cannot be deleted
  DELETE FROM storage.objects WHERE bucket_id = 'identity-documents' AND name = rej;
  GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 0, '481 a: rejected request file must be locked, got ' || n;
  -- cancelling the request frees its file again
  PERFORM set_config('role', 'postgres', true);
  UPDATE public.work_requests SET status = 'cancelled' WHERE user_id = u;
  PERFORM set_config('role', 'authenticated', true);
  DELETE FROM storage.objects WHERE bucket_id = 'identity-documents' AND name = rej;
  GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 1, '481 b: cancelled request file must be deletable, got ' || n;

  -- badge status: plain admin sees no document names, owner does
  PERFORM set_config('request.jwt.claim.sub', ad::text, true);
  st := public.get_verified_badge_status(m);
  ASSERT st ? 'missing_documents' AND st->'missing_documents' = 'null'::jsonb AND (st->>'can_grant')::boolean IS FALSE,
    '481 e: plain admin must not see missing documents, got ' || st::text;
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  st := public.get_verified_badge_status(m);
  ASSERT jsonb_typeof(st->'missing_documents') = 'array' AND (st->>'can_grant')::boolean IS TRUE,
    '481 f: owner must see missing documents, got ' || st::text;
  PERFORM set_config('role', 'postgres', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
END $$;
ROLLBACK;
