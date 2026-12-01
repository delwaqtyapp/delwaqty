-- 593: profile-photos writes are owner-scoped by the first path segment. Synthetic fixtures, rolled back.
BEGIN;
INSERT INTO storage.buckets(id,name,public) VALUES ('profile-photos','profile-photos',true) ON CONFLICT (id) DO NOTHING;
CREATE TEMP TABLE t593 AS SELECT gen_random_uuid() u1, gen_random_uuid() u2;
INSERT INTO auth.users(id,email,raw_user_meta_data)
SELECT u1,'zz593-1@example.invalid','{"user_type":"customer"}'::jsonb FROM t593 UNION ALL
SELECT u2,'zz593-2@example.invalid','{"user_type":"customer"}'::jsonb FROM t593;
GRANT SELECT ON t593 TO authenticated;
SET LOCAL ROLE authenticated;
DO $$ DECLARE t record; BEGIN
  SELECT * INTO t FROM t593;
  PERFORM set_config('request.jwt.claim.sub',t.u1::text,true);
  PERFORM set_config('request.jwt.claims',json_build_object('sub',t.u1,'role','authenticated')::text,true);
  INSERT INTO storage.objects(bucket_id,name) VALUES ('profile-photos', t.u1::text||'/storefront/logo.png');
  INSERT INTO storage.objects(bucket_id,name) VALUES ('profile-photos', t.u1::text||'/products/p.png');
  -- owner INSERT ... RETURNING works, and the owner can update and delete their own file (checked by count)
  DECLARE v_n int; v_name text; BEGIN
    INSERT INTO storage.objects(bucket_id,name) VALUES ('profile-photos', t.u1::text||'/storefront/ret.png') RETURNING name INTO v_name;
    ASSERT v_name = t.u1::text||'/storefront/ret.png', '593: INSERT RETURNING failed';
    UPDATE storage.objects SET name = t.u1::text||'/storefront/ret2.png' WHERE bucket_id='profile-photos' AND name = v_name;
    GET DIAGNOSTICS v_n = ROW_COUNT; ASSERT v_n = 1, '593: owner update touched '||v_n;
    PERFORM set_config('storage.allow_delete_query','true',true);
    DELETE FROM storage.objects WHERE bucket_id='profile-photos' AND name = t.u1::text||'/storefront/ret2.png';
    GET DIAGNOSTICS v_n = ROW_COUNT; ASSERT v_n = 1, '593: owner delete removed '||v_n;
  END;
  BEGIN INSERT INTO storage.objects(bucket_id,name) VALUES ('profile-photos', t.u2::text||'/storefront/logo.png'); RAISE EXCEPTION 'ZZ593a' USING ERRCODE='ZZ593';
  EXCEPTION WHEN insufficient_privilege THEN NULL; WHEN raise_exception THEN IF SQLERRM LIKE 'ZZ593%' THEN RAISE; END IF; END;
  BEGIN INSERT INTO storage.objects(bucket_id,name) VALUES ('profile-photos', 'loose.png'); RAISE EXCEPTION 'ZZ593b' USING ERRCODE='ZZ593';
  EXCEPTION WHEN insufficient_privilege THEN NULL; WHEN raise_exception THEN IF SQLERRM LIKE 'ZZ593%' THEN RAISE; END IF; END;
  -- another user's file is neither updatable nor deletable
  PERFORM set_config('request.jwt.claim.sub',t.u2::text,true);
  PERFORM set_config('request.jwt.claims',json_build_object('sub',t.u2,'role','authenticated')::text,true);
    DECLARE v_n int; BEGIN
    UPDATE storage.objects SET name = t.u1::text||'/storefront/x.png' WHERE bucket_id='profile-photos' AND name = t.u1::text||'/products/p.png';
    GET DIAGNOSTICS v_n = ROW_COUNT; ASSERT v_n = 0, '593: another user updated a file';
    PERFORM set_config('storage.allow_delete_query','true',true);
    DELETE FROM storage.objects WHERE bucket_id='profile-photos' AND name = t.u1::text||'/products/p.png';
    GET DIAGNOSTICS v_n = ROW_COUNT; ASSERT v_n = 0, '593: another user deleted a file';
  END;
END $$;
RESET ROLE;
DO $$ DECLARE t record; BEGIN
  SELECT * INTO t FROM t593;
  ASSERT (SELECT count(*) FROM storage.objects WHERE bucket_id='profile-photos' AND name LIKE t.u1::text||'/%')=2, '593: owner files missing or another user changed them';
  ASSERT NOT EXISTS (SELECT 1 FROM storage.objects WHERE bucket_id='profile-photos' AND (name LIKE t.u2::text||'/%' OR name='loose.png')), '593: cross-owner or unscoped write landed';
END $$;
SELECT 'PASS593: profile-photos writes owner-scoped' result;
ROLLBACK;
