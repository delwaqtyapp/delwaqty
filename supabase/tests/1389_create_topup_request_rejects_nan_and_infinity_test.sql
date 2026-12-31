-- 1389: the composed body, certified - and the three bodies it refuses, built and named.
--
-- 1389 writes nothing, so its test has to prove two different things: that the green
-- state behaves (a payer NaN refused, a customer refused earlier, a real amount still
-- accepted), and that the guard can fail - that each body 1389 refuses is a body this
-- test can build exactly and watch misbehave. The red worlds below build those bodies by
-- reversing the one edit that separates them from the green one, assert the rebuilt body
-- is byte-for-byte the pinned state 1389 names (so the test cannot pass against a
-- reconstruction production never ran), and assert the misbehaviour the refusal exists
-- for. The carrier's refusal itself is proven by its predicates: each red body is shown
-- to land in exactly one of 1389's refusal branches, by the same length/md5 reads the
-- carrier performs. A psql \i cannot catch the carrier's RAISE inside this transaction,
-- so the branch predicates are asserted directly and the green path is run through \i.
--
-- Everything is inside one transaction that rolls back, so the chain is untouched.

BEGIN;

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims',
    CASE WHEN u IS NULL THEN '' ELSE json_build_object('sub',u,'role','authenticated')::text END, true);
  PERFORM set_config('request.jwt.claim.sub', coalesce(u::text,''), true);
END $f$;

-- ── world 1: the composed body the chain runs ───────────────────────────────
DO $w1$
DECLARE
  m     uuid := gen_random_uuid();
  c     uuid := gen_random_uuid();
  v_src text;
  j     jsonb;
  n     int;
BEGIN
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure;
  ASSERT v_src IS NOT NULL, '1389: create_topup_request is missing after the chain';
  ASSERT length(rtrim(v_src, E'\n')) = 5472
     AND md5(rtrim(v_src, E'\n')) = 'fd031641c5d7c113b553a466bb866a1d',
    format('1389: the installed body is stripped length %s / md5 %s, not the composed 1380 body 5472 / 264320b8...',
           length(rtrim(v_src, E'\n')), md5(rtrim(v_src, E'\n')));
  ASSERT position('-Infinity' in v_src) > 0 AND position('TOPUP_DISABLED' in v_src) > 0,
    '1389: the composed body is missing the predicate or the customer refusal';
  ASSERT position('IF p_amount IS NULL OR p_amount <= 0 THEN' in v_src) = 0,
    '1389: the one-line guard is in the body after the chain';

  INSERT INTO auth.users(id,email) VALUES (m, m::text || '@example.invalid'), (c, c::text || '@example.invalid');
  -- The signup trigger may already have written these profile rows with its own
  -- default role; the roles this test claims have to be the roles stored, so the
  -- conflict updates instead of keeping whatever the trigger wrote.
  INSERT INTO public.users(id,email,role) SELECT id, email, 'merchant' FROM auth.users WHERE id = m
  ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
  INSERT INTO public.users(id,email,role) SELECT id, email, 'customer' FROM auth.users WHERE id = c
  ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
  ASSERT (SELECT role FROM public.users WHERE id = m) = 'merchant'
     AND (SELECT role FROM public.users WHERE id = c) = 'customer',
    '1389: the seeded profile roles are not the roles this test claims, so the payer/customer answers below would prove nothing';

  -- Payer path: NaN and both infinities refused as amounts, no row written.
  PERFORM pg_temp.as_user(m);
  j := public.create_topup_request('NaN'::numeric);
  ASSERT j->>'code' = 'INVALID_AMOUNT',
    format('1389: a merchant NaN amount returned %s', j::text);
  j := public.create_topup_request('Infinity'::numeric);
  ASSERT j->>'code' = 'INVALID_AMOUNT',
    format('1389: a merchant Infinity amount returned %s', j::text);
  j := public.create_topup_request('-Infinity'::numeric);
  ASSERT j->>'code' = 'INVALID_AMOUNT',
    format('1389: a merchant -Infinity amount returned %s', j::text);
  SELECT count(*) INTO n FROM public.topup_requests WHERE account_id = m;
  ASSERT n = 0, format('1389: a refused amount wrote %s topup_requests row(s)', n);

  -- A real amount still works for the payer: the guard refuses values, not callers.
  j := public.create_topup_request(25::numeric);
  ASSERT j->>'ok' = 'true',
    format('1389: a valid merchant 25 amount returned %s - the predicate refuses everything', j::text);

  -- Customer path: refused before the amount is read, so even NaN answers TOPUP_DISABLED.
  PERFORM pg_temp.as_user(c);
  j := public.create_topup_request(25::numeric);
  ASSERT j->>'code' = 'TOPUP_DISABLED',
    format('1389: a customer amount returned %s, not TOPUP_DISABLED', j::text);
  j := public.create_topup_request('NaN'::numeric);
  ASSERT j->>'code' = 'TOPUP_DISABLED',
    format('1389: a customer NaN amount returned %s - the refusal order moved', j::text);
  SELECT count(*) INTO n FROM public.topup_requests WHERE account_id = c;
  ASSERT n = 0, format('1389: a customer request wrote %s row(s)', n);
  RAISE NOTICE '1389: the composed body refuses payer NaN/Infinity, refuses the customer first, and still accepts a real payer amount';
END $w1$;

-- ── world 2 (red): the predicate stripped, the customer refusal kept ────────
-- The regression 1389 exists to catch: a whole-body install that kept 1380's refusal and
-- lost 1266's predicate. Built by reversing the predicate edit inside the live
-- definition; the rebuilt body is asserted to be the exact drifted digest, then watched
-- accepting a NaN row (red), then restored.
DO $w2$
DECLARE
  v_def  text;
  v_src  text;
  m      uuid := gen_random_uuid();
  j      jsonb;
  n      int;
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
     OR p_amount <= 0
     OR round(p_amount, 2) <> p_amount THEN$new$ in v_def) = 0 THEN
    RAISE EXCEPTION '1389: the predicate is not in the installed definition, so this test cannot build the drifted body from it';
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
     OR p_amount <= 0
     OR round(p_amount, 2) <> p_amount THEN$new$, $old$  IF p_amount IS NULL OR p_amount <= 0 THEN$old$);
  EXECUTE v_def;

  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure;
  ASSERT length(rtrim(v_src, E'\n')) = 4912
     AND md5(rtrim(v_src, E'\n')) = '2123be34eefce5db1347a066ae180b9a',
    format('1389: the drifted body is stripped length %s / md5 %s, not the pinned drift 4912 / 2123be34... - this test would prove the refusal against a body nobody built',
           length(rtrim(v_src, E'\n')), md5(rtrim(v_src, E'\n')));
  ASSERT position('TOPUP_DISABLED' in v_src) > 0 AND position('-Infinity' in v_src) = 0,
    '1389: the drifted body is not the predicate-less composition this world names';
  -- 1389's branch predicates, read the way the carrier reads them: this body is none of
  -- the three named states, so the carrier's final refusal is the branch it lands in.
  ASSERT NOT (length(rtrim(v_src, E'\n')) = 5472 AND md5(rtrim(v_src, E'\n')) = 'fd031641c5d7c113b553a466bb866a1d')
     AND NOT (length(rtrim(v_src, E'\n')) = 4589 AND md5(rtrim(v_src, E'\n')) = '0a048a545c7ef0b2547711941024eec5')
     AND NOT (length(v_src) BETWEEN 4069 AND 4071 AND md5(rtrim(v_src, E'\n')) = '1f92b3307d4ac0e5b7191a9b091e6285'),
    '1389: the drifted body matches a named state, so the carrier would not refuse it as drift';

  INSERT INTO auth.users(id,email) VALUES (m, m::text || '@example.invalid');
  INSERT INTO public.users(id,email,role) SELECT id, email, 'merchant' FROM auth.users WHERE id = m
  ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
  ASSERT (SELECT role FROM public.users WHERE id = m) = 'merchant',
    '1389: the seeded merchant role is not stored, so the red world below would be refused for the wrong reason';
  PERFORM pg_temp.as_user(m);
  j := public.create_topup_request('NaN'::numeric);
  SELECT count(*) INTO n FROM public.topup_requests WHERE account_id = m;
  ASSERT j->>'ok' = 'true' AND n = 1,
    format('1389: the predicate-less body returned %s with %s row(s) - the red state did not misbehave, so this test proves nothing about the refusal', j::text, n);
  RAISE NOTICE '1389: red proven - without the predicate a merchant NaN writes a topup_requests row';
END $w2$;

-- Restore the composed body by re-running 1380's install shape: the saved definition is
-- rebuilt from the drifted one by reversing this world's edit, and the pin is re-asserted
-- before the carrier runs.
DO $w2r$
DECLARE
  v_def text;
  v_src text;
BEGIN
  v_def := pg_get_functiondef('public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure);
  v_def := replace(v_def, $old$  IF p_amount IS NULL OR p_amount <= 0 THEN$old$, $new$  -- 1266: numeric has two values that are neither null nor <= 0, so the old
  -- one-line guard could not fire on them. 'NaN' <= 0 is FALSE, not NULL: NaN sorts
  -- above every number, so the comparison is false and the guard does not fire.
  -- 'Infinity' <= 0 is false for the same reason, and only the numeric(12,2) column
  -- refuses it, as a raw column error out of a SECURITY DEFINER function.
  IF p_amount IS NULL
     OR p_amount = 'NaN'::numeric
     OR p_amount = 'Infinity'::numeric
     OR p_amount = '-Infinity'::numeric
     OR p_amount <= 0
     OR round(p_amount, 2) <> p_amount THEN$new$);
  EXECUTE v_def;
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure;
  ASSERT length(rtrim(v_src, E'\n')) = 5472
     AND md5(rtrim(v_src, E'\n')) = 'fd031641c5d7c113b553a466bb866a1d',
    format('1389: the restored body is stripped length %s / md5 %s, not the composed body - the carrier run below would prove nothing',
           length(rtrim(v_src, E'\n')), md5(rtrim(v_src, E'\n')));
END $w2r$;

-- ── world 3: the carrier on the green body changes nothing ──────────────────
CREATE TEMP TABLE zz1389_before ON COMMIT DROP AS
SELECT p.prosrc AS body FROM pg_proc p
 WHERE p.oid = 'public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure;

\i supabase/migrations/1389_create_topup_request_rejects_nan_and_infinity.sql

DO $w3$
DECLARE
  v_now  text;
  v_then text;
BEGIN
  SELECT p.prosrc INTO v_now FROM pg_proc p
   WHERE p.oid = 'public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure;
  SELECT body INTO v_then FROM zz1389_before;
  ASSERT v_now = v_then,
    '1389: the carrier changed the composed body; a certifying carrier writes nothing';
  ASSERT position('-Infinity' in v_now) > 0 AND position('TOPUP_DISABLED' in v_now) > 0,
    '1389: the predicate or the customer refusal is gone after the carrier';
END $w3$;

-- ── world 4 (red): the 1266 body alone, and the pre-1266 body ───────────────
-- Each is built exactly and shown to land in the refusal branch 1389 names for it. The
-- 1266 body is the composed body minus 1380's declaration and refusal block; the
-- pre-1266 body is that minus the predicate. Both reconstructions are asserted against
-- the pins 1266 and 1346 published, so the branches are proven against the real bodies.
DO $w4$
DECLARE
  v_def text;
  v_src text;
BEGIN
  v_def := pg_get_functiondef('public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure);
  v_def := replace(v_def, $d$  v_uid    uuid := auth.uid();
  v_role   text;$d$, $d2$  v_uid    uuid := auth.uid();$d2$);
  v_def := replace(v_def, $r$  -- 1380: customer top-up is closed
  -- while no screen can spend a balance - the client flag
  -- kWalletTopUpEnabled is false and hides every entry, but a crafted RPC
  -- call does not run the client, so the door is closed here too. The
  -- refusal is on the customer role only (read from public.users.role the
  -- way 794 reads it): merchant, driver, provider and delivery funding of
  -- commission/insurance wallets keeps working through this same RPC. A
  -- caller with no profile row is refused as well - fail closed. Lift
  -- this guard in the same change that flips the client flag and lands
  -- the wallet debit.
  SELECT u.role INTO v_role FROM public.users u WHERE u.id = v_uid;
  IF v_role IS NULL OR v_role = 'customer' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'TOPUP_DISABLED');
  END IF;
$r$, '');
  EXECUTE v_def;
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure;
  ASSERT length(rtrim(v_src, E'\n')) = 4589
     AND md5(rtrim(v_src, E'\n')) = '0a048a545c7ef0b2547711941024eec5',
    format('1389: the rebuilt 1266 body is stripped length %s / md5 %s, not 4589 / 0a048a54... - the state-2 branch would not fire on it',
           length(rtrim(v_src, E'\n')), md5(rtrim(v_src, E'\n')));
  ASSERT position('TOPUP_DISABLED' in v_src) = 0 AND position('-Infinity' in v_src) > 0,
    '1389: the rebuilt body is not the predicate-without-refusal state';
  RAISE NOTICE '1389: state 2 proven - the 1266 body alone lands in the apply-1380-first refusal';

  v_def := pg_get_functiondef('public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure);
  v_def := replace(v_def, $new$  -- 1266: numeric has two values that are neither null nor <= 0, so the old
  -- one-line guard could not fire on them. 'NaN' <= 0 is FALSE, not NULL: NaN sorts
  -- above every number, so the comparison is false and the guard does not fire.
  -- 'Infinity' <= 0 is false for the same reason, and only the numeric(12,2) column
  -- refuses it, as a raw column error out of a SECURITY DEFINER function.
  IF p_amount IS NULL
     OR p_amount = 'NaN'::numeric
     OR p_amount = 'Infinity'::numeric
     OR p_amount = '-Infinity'::numeric
     OR p_amount <= 0
     OR round(p_amount, 2) <> p_amount THEN$new$, $old$  IF p_amount IS NULL OR p_amount <= 0 THEN$old$);
  EXECUTE v_def;
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure;
  ASSERT length(v_src) = 4069
     AND md5(rtrim(v_src, E'\n')) = '1f92b3307d4ac0e5b7191a9b091e6285',
    format('1389: the rebuilt pre-1266 body is raw length %s / stripped md5 %s, not 4069 / 1f92b330... - the state-3 branch would not fire on it',
           length(v_src), md5(rtrim(v_src, E'\n')));
  RAISE NOTICE '1389: state 3 proven - the pre-1266 body lands in the broken-chain-order refusal';
END $w4$;

ROLLBACK;
