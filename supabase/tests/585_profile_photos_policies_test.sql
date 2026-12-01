-- Run after 585. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
BEGIN;
DO $$
DECLARE
  u uuid := gen_random_uuid(); o uuid := gen_random_uuid(); n int;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (u, 'z585.u@example.invalid'), (o, 'z585.o@example.invalid');
  INSERT INTO storage.buckets(id, name, public) VALUES ('profile-photos', 'profile-photos', true) ON CONFLICT DO NOTHING;
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
  PERFORM set_config('role', 'authenticated', true);
  PERFORM set_config('storage.allow_delete_query', 'true', true);

  -- own-folder uploads work in the three legitimate folders: <uid>/<folder>/<file>
  INSERT INTO storage.objects(bucket_id, name) VALUES ('profile-photos', u::text || '/storefront/1_logo.jpg');
  INSERT INTO storage.objects(bucket_id, name) VALUES ('profile-photos', u::text || '/products/2.jpg');
  INSERT INTO storage.objects(bucket_id, name) VALUES ('profile-photos', u::text || '/profile_photos/me.jpg');

  -- S8: a misrouted identity document must NOT land in the public bucket
  BEGIN
    INSERT INTO storage.objects(bucket_id, name) VALUES ('profile-photos', u::text || '/documents/id_card.jpg');
    RAISE EXCEPTION '585 a1: documents-folder insert must fail';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  -- any other unknown folder is denied too
  BEGIN
    INSERT INTO storage.objects(bucket_id, name) VALUES ('profile-photos', u::text || '/random/x.jpg');
    RAISE EXCEPTION '585 a2: unknown-folder insert must fail';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  -- another member's folder is rejected
  BEGIN
    INSERT INTO storage.objects(bucket_id, name) VALUES ('profile-photos', o::text || '/storefront/3_logo.jpg');
    RAISE EXCEPTION '585 a3: foreign-folder insert must fail';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;

  -- own update/delete work
  UPDATE storage.objects SET name = u::text || '/storefront/1b_logo.jpg'
   WHERE bucket_id = 'profile-photos' AND name = u::text || '/storefront/1_logo.jpg';
  GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 1, '585 b: own update must work, got ' || n;
  DELETE FROM storage.objects WHERE bucket_id = 'profile-photos' AND name = u::text || '/products/2.jpg';
  GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 1, '585 c: own delete must work, got ' || n;

  -- a stranger cannot touch or list the files
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  UPDATE storage.objects SET name = u::text || '/storefront/1c.jpg'
   WHERE bucket_id = 'profile-photos' AND name = u::text || '/storefront/1b_logo.jpg';
  GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 0, '585 d: foreign update must touch 0 rows, got ' || n;
  DELETE FROM storage.objects WHERE bucket_id = 'profile-photos' AND name = u::text || '/storefront/1b_logo.jpg';
  GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 0, '585 e: foreign delete must touch 0 rows, got ' || n;
  SELECT count(*) INTO n FROM storage.objects WHERE bucket_id = 'profile-photos';
  ASSERT n = 0, '585 f: stranger must not list the files, got ' || n;

  -- the owner still sees their own files
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
  SELECT count(*) INTO n FROM storage.objects WHERE bucket_id = 'profile-photos';
  ASSERT n = 2, '585 g: owner must see their own files, got ' || n;

  -- anon lists nothing through the API (public URLs still work: the bucket is public)
  PERFORM set_config('role', 'anon', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  SELECT count(*) INTO n FROM storage.objects WHERE bucket_id = 'profile-photos';
  ASSERT n = 0, '585 h: anon must list 0 rows, got ' || n;
END $$;
SELECT 'PASS585: profile-photos owner+folder scoped reads and writes' result;
ROLLBACK;
