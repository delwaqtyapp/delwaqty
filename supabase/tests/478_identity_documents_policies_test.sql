-- Run after 478. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
BEGIN;
DO $$
DECLARE
  u uuid := gen_random_uuid(); o uuid := gen_random_uuid();
  n int; v_msg text;
  held text; free text; ver text;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (u, 'z478.u@example.invalid'), (o, 'z478.o@example.invalid');
  held := u::text || '/work_request/1_id_card.jpg';
  free := u::text || '/work_request/2_orphan.jpg';
  ver  := u::text || '/verification/id.jpg';
  INSERT INTO storage.buckets(id, name) VALUES ('identity-documents', 'identity-documents') ON CONFLICT DO NOTHING;
  INSERT INTO storage.objects(bucket_id, name) VALUES
    ('identity-documents', held), ('identity-documents', free), ('identity-documents', ver);
  INSERT INTO public.work_requests(user_id, account_type, service, display_name, id_card_path, status)
    VALUES (u, 'driver', 'motorcycle', 'Captain 478', held, 'pending');

  PERFORM set_config('request.jwt.claim.sub', u::text, true);
  PERFORM set_config('role', 'authenticated', true);
  PERFORM set_config('storage.allow_delete_query', 'true', true);

  -- #415: overwriting a file a pending request points to, or any work_request file, is filtered out
  UPDATE storage.objects SET metadata = '{"x":1}'::jsonb WHERE bucket_id = 'identity-documents' AND name = held;
  GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 0, '478 a: update of a referenced file must touch 0 rows, got ' || n;
  UPDATE storage.objects SET metadata = '{"x":1}'::jsonb WHERE bucket_id = 'identity-documents' AND name = free;
  GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 0, '478 b: update under work_request/ must touch 0 rows, got ' || n;
  -- provider verification re-upload (upsert) still works
  UPDATE storage.objects SET metadata = '{"x":1}'::jsonb WHERE bucket_id = 'identity-documents' AND name = ver;
  GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 1, '478 c: verification re-upload must still work, got ' || n;

  -- #408: an orphan (not referenced) can be deleted, a referenced file cannot
  DELETE FROM storage.objects WHERE bucket_id = 'identity-documents' AND name = held;
  GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 0, '478 d: referenced file must not be deletable, got ' || n;
  DELETE FROM storage.objects WHERE bucket_id = 'identity-documents' AND name = free;
  GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 1, '478 e: orphan must be deletable, got ' || n;

  -- another member cannot touch these files
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  DELETE FROM storage.objects WHERE bucket_id = 'identity-documents' AND name = ver;
  GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 0, '478 f: foreign delete must touch 0 rows, got ' || n;
  UPDATE storage.objects SET metadata = '{"y":1}'::jsonb WHERE bucket_id = 'identity-documents' AND name = ver;
  GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 0, '478 g: foreign update must touch 0 rows, got ' || n;

  -- once the request is cancelled the file is free again
  PERFORM set_config('role', 'postgres', true);
  UPDATE public.work_requests SET status = 'cancelled' WHERE user_id = u;
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
  PERFORM set_config('role', 'authenticated', true);
  DELETE FROM storage.objects WHERE bucket_id = 'identity-documents' AND name = held;
  GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 1, '478 h: file of a cancelled request is deletable, got ' || n;
  PERFORM set_config('role', 'postgres', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
END $$;
ROLLBACK;
