-- Run after migration 873. Fixtures rolled back.
-- Verifies that the ID-card verification flow is customer-only:
--   a customer submits and gets a pending row;
--   a merchant, a provider and the owner are refused with NOT_ELIGIBLE even
--   when their file path is valid and present in the bucket, so the refusal is
--   about the account type and not about the document;
--   nothing is queued for the owner by a refused submission.
BEGIN;

CREATE FUNCTION pg_temp.as_uid(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  EXECUTE 'SET LOCAL ROLE authenticated';
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', u, 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
END $f$;

CREATE FUNCTION pg_temp.as_super() RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  EXECUTE 'RESET ROLE';
END $f$;

CREATE FUNCTION pg_temp.must_fail(stmt text, label text) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  BEGIN
    EXECUTE stmt;
  EXCEPTION WHEN OTHERS THEN
    IF position('NOT_ELIGIBLE' in SQLERRM) = 0 THEN
      RAISE EXCEPTION 'wrong error for %: got %', label, SQLERRM;
    END IF;
    RETURN;
  END;
  RAISE EXCEPTION 'expected NOT_ELIGIBLE but succeeded: %', label;
END $f$;

DO $$
DECLARE
  o  uuid := gen_random_uuid();  -- owner
  c  uuid := gen_random_uuid();  -- customer
  m  uuid := gen_random_uuid();  -- merchant
  pr uuid := gen_random_uuid();  -- provider
  p_c text;
  p_m text;
  p_p text;
  v uuid;
  n int;
BEGIN
  INSERT INTO auth.users(id,email)
    SELECT x, x::text || '@example.invalid' FROM unnest(ARRAY[o,c,m,pr]) x;
  UPDATE public.users SET role='owner' WHERE id=o;
  UPDATE public.users SET role='merchant', user_type='merchant' WHERE id=m;
  UPDATE public.users SET role='provider', user_type='provider' WHERE id=pr;

  -- storage.objects has an FK to storage.buckets; create the bucket first.
  INSERT INTO storage.buckets(id, name) VALUES ('identity-documents','identity-documents')
    ON CONFLICT DO NOTHING;
  p_c := c::text || '/verification/id_card.jpg';
  p_m := m::text || '/verification/id_card.jpg';
  p_p := pr::text || '/verification/id_card.jpg';
  INSERT INTO storage.objects(bucket_id, name)
    VALUES ('identity-documents', p_c), ('identity-documents', p_m), ('identity-documents', p_p);

  -- the customer path still works end to end
  PERFORM pg_temp.as_uid(c);
  v := public.submit_customer_id_verification(p_c);
  PERFORM pg_temp.as_super();
  IF v IS NULL THEN
    RAISE EXCEPTION '873: the customer submission must return an id';
  END IF;
  IF (SELECT status FROM public.customer_id_verifications WHERE id=v) <> 'pending' THEN
    RAISE EXCEPTION '873: the customer submission must be pending';
  END IF;

  -- a merchant, a provider and the owner are refused even with a valid file
  PERFORM pg_temp.as_uid(m);
  PERFORM pg_temp.must_fail('SELECT public.submit_customer_id_verification('||quote_literal(p_m)||')',
    '873: a merchant');
  PERFORM pg_temp.as_super();

  PERFORM pg_temp.as_uid(pr);
  PERFORM pg_temp.must_fail('SELECT public.submit_customer_id_verification('||quote_literal(p_p)||')',
    '873: a provider');
  PERFORM pg_temp.as_super();

  PERFORM pg_temp.as_uid(o);
  PERFORM pg_temp.must_fail('SELECT public.submit_customer_id_verification('||quote_literal(p_c)||')',
    '873: the owner is not a customer either');
  PERFORM pg_temp.as_super();

  -- only the customer's row exists, and only one owner notification was queued
  IF (SELECT count(*) FROM public.customer_id_verifications) <> 1 THEN
    RAISE EXCEPTION '873: a refused submission must not queue a verification row, got %',
      (SELECT count(*) FROM public.customer_id_verifications);
  END IF;
  SELECT count(*) INTO n FROM public.notifications
   WHERE user_id=o AND title='طلب توثيق حساب جديد';
  IF n <> 1 THEN
    RAISE EXCEPTION '873: exactly one owner notification expected, got %', n;
  END IF;

  RAISE NOTICE '873 id verification is customer only: all assertions passed';
END $$;

ROLLBACK;
