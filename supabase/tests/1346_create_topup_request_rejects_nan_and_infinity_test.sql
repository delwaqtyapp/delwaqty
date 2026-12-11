-- 1346 on both worlds: the chain it was written into, and production's shape.
--
-- The carrier has to be correct twice. On a fresh chain 1266 already put the predicate in the
-- body, so every branch of 1346 has to be a skip; on production 1266 never ran, so the same file
-- has to install it. A test that only sees the first world proves the skip and nothing else.
--
-- World 2 builds production's shape by reversing the one edit 1266 made: it takes the installed
-- definition, puts the one-line guard back where the predicate is, and executes it. The restored
-- body is then asserted to be the pinned pre-1266 body (raw length 4069, stripped md5
-- 1f92b3307d4ac0e5b7191a9b091e6285), so this test cannot pass on a reconstruction that differs
-- from what production actually runs. Then it runs the carrier with \i and asserts the predicate
-- came back, the digest is the post-image, and a NaN amount is refused with INVALID_AMOUNT. Then
-- it runs the carrier a third time and asserts the body did not move.
--
-- Everything is inside one transaction that rolls back, so the chain is untouched afterwards.

BEGIN;

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims',
    CASE WHEN u IS NULL THEN '' ELSE json_build_object('sub',u,'role','authenticated')::text END, true);
  PERFORM set_config('request.jwt.claim.sub', coalesce(u::text,''), true);
END $f$;

-- ── world 1: the fresh chain ────────────────────────────────────────────────
DO $w1$
DECLARE
  v_src text;
BEGIN
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure;
  ASSERT v_src IS NOT NULL, '1346: create_topup_request is missing after the chain';
  ASSERT position('IF p_amount IS NULL OR p_amount <= 0 THEN' in v_src) = 0,
    '1346: the one-line guard is in the body after the chain';
  ASSERT position('-Infinity' in v_src) > 0,
    '1346: the body does not refuse -Infinity after the chain';
  ASSERT length(v_src) = 4590 AND md5(rtrim(v_src, E'\n')) = '0a048a545c7ef0b2547711941024eec5',
    format('1346: the installed body is raw length %s / stripped md5 %s, not 4590 / 0a048a54...',
           length(v_src), md5(rtrim(v_src, E'\n')));
END $w1$;

-- ── world 2: production's shape, where 1266 never ran ──────────────────────
DO $w2$
DECLARE
  v_def text;
  v_src text;
BEGIN
  v_def := pg_get_functiondef('public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure);
  IF position($new$  -- 1266: numeric has two values that are neither null nor <= 0, so the old
  -- one-line guard could not fire on them. 'NaN' <= 0 is FALSE, not NULL: NaN sorts
  -- above every number, so the comparison is false and the guard does not fire.
  -- 'Infinity' <= 0 is false for the same reason, and only the numeric(12,2) column
  -- refuses it, as a raw column error out of a SECURITY DEFINER function.
  IF p_amount IS NULL
     OR p_amount = 'NaN'::numeric
     OR p_amount = 'Infinity'::numeric
     OR p_amount = '-Infinity'::numeric
     OR p_amount <= 0 THEN$new$ in v_def) = 0 THEN
    RAISE EXCEPTION '1346: the predicate is not in the installed definition, so this test cannot build the pre-1266 body from it';
  END IF;
  v_def := replace(v_def, $new$  -- 1266: numeric has two values that are neither null nor <= 0, so the old
  -- one-line guard could not fire on them. 'NaN' <= 0 is FALSE, not NULL: NaN sorts
  -- above every number, so the comparison is false and the guard does not fire.
  -- 'Infinity' <= 0 is false for the same reason, and only the numeric(12,2) column
  -- refuses it, as a raw column error out of a SECURITY DEFINER function.
  IF p_amount IS NULL
     OR p_amount = 'NaN'::numeric
     OR p_amount = 'Infinity'::numeric
     OR p_amount = '-Infinity'::numeric
     OR p_amount <= 0 THEN$new$, $old$  IF p_amount IS NULL OR p_amount <= 0 THEN$old$);
  EXECUTE v_def;

  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure;
  IF length(v_src) <> 4069 OR md5(rtrim(v_src, E'\n')) <> '1f92b3307d4ac0e5b7191a9b091e6285' THEN
    RAISE EXCEPTION '1346: the restored body is raw length %, stripped md5 %, not the pre-1266 body 4069 / 1f92b3307d4ac0e5b7191a9b091e6285. The production half of this test would be proving the carrier against a body production does not run',
      length(v_src), md5(rtrim(v_src, E'\n'));
  END IF;
  IF position('-Infinity' in v_src) > 0 THEN
    RAISE EXCEPTION '1346: the restored body still carries the predicate, so it is not production''s shape';
  END IF;
  RAISE NOTICE '1346: production''s shape restored (4069, 1f92b3307d4ac0e5b7191a9b091e6285)';
END $w2$;

\i supabase/migrations/1346_create_topup_request_rejects_nan_and_infinity.sql

DO $w3$
DECLARE
  u     uuid := gen_random_uuid();
  v_src text;
  j     jsonb;
  n     int;
BEGIN
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure;
  ASSERT position('-Infinity' in v_src) > 0,
    '1346: the carrier did not install the predicate on a database that never had it - the production path is the one that matters';
  ASSERT position('IF p_amount IS NULL OR p_amount <= 0 THEN' in v_src) = 0,
    '1346: the one-line guard survived the carrier';
  ASSERT length(v_src) = 4590 AND md5(rtrim(v_src, E'\n')) = '0a048a545c7ef0b2547711941024eec5',
    format('1346: the carrier installed raw length %s / stripped md5 %s, not 1266''s post-image 4590 / 0a048a54...',
           length(v_src), md5(rtrim(v_src, E'\n')));

  -- The behaviour, because a body that merely mentions NaN is not a guard: a NaN amount has to
  -- come back INVALID_AMOUNT and write no row, and a real amount still has to work.
  INSERT INTO auth.users(id,email) VALUES (u, u::text || '@example.invalid');
  INSERT INTO public.users(id,email,role) SELECT id, email, 'customer' FROM auth.users WHERE id = u
  ON CONFLICT (id) DO NOTHING;
  PERFORM pg_temp.as_user(u);

  j := public.create_topup_request('NaN'::numeric);
  ASSERT j->>'code' = 'INVALID_AMOUNT',
    format('1346: a NaN amount returned %s on the carrier-installed body', j::text);
  SELECT count(*) INTO n FROM public.topup_requests WHERE account_id = u;
  ASSERT n = 0, format('1346: a NaN amount wrote %s topup_requests row(s)', n);

  j := public.create_topup_request(25::numeric);
  ASSERT j->>'ok' = 'true',
    format('1346: a valid 25 amount returned %s - the carrier installed a guard that refuses everything', j::text);
  RAISE NOTICE '1346: the carrier-installed body refuses NaN and still accepts a real amount';
END $w3$;

-- ── and the third run, which has to change nothing ──────────────────────────
CREATE TEMP TABLE zz1346_before ON COMMIT DROP AS
SELECT p.prosrc AS body FROM pg_proc p
 WHERE p.oid = 'public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure;

\i supabase/migrations/1346_create_topup_request_rejects_nan_and_infinity.sql

DO $w4$
DECLARE
  v_now  text;
  v_then text;
BEGIN
  SELECT p.prosrc INTO v_now FROM pg_proc p
   WHERE p.oid = 'public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure;
  SELECT body INTO v_then FROM zz1346_before;
  ASSERT v_now = v_then,
    '1346: re-applying the carrier changed the body; on a database where 1266 applied it must write nothing';
  ASSERT position('-Infinity' in v_now) > 0, '1346: the predicate is gone after the third run';
END $w4$;

ROLLBACK;
