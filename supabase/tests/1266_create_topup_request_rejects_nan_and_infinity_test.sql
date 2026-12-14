-- Test for 1266. Run after the migration. Everything is rolled back.
--
--   A  the static body: the one-line guard is gone, the NaN/Infinity predicate is
--      there, and the function is otherwise untouched - still SECURITY DEFINER, still
--      with search_path pinned, still executable by authenticated. This file changes
--      one guard, so a test that would pass because the function was dropped is not a
--      pass.
--   B  the behaviour, as an authenticated payer (provider): NULL, NaN, +Infinity, -Infinity and
--      a negative amount each come back INVALID_AMOUNT and write no row; a real amount
--      comes back ok and writes exactly one. The last case is there so the arm can pass:
--      a test where every input is refused cannot tell a working guard from a function
--      that refuses everything.
--   C  the red proof of the guard itself. The old predicate is evaluated on NaN and on
--      Infinity and shown to be unable to fire - NaN <= 0 is false, because NaN sorts
--      above every other number, and Infinity <= 0 is false - which is why the NaN case
--      in B could not have been caught before this migration. The assertion is that the
--      old predicate is NOT TRUE, which is what "does not fire" means for a plpgsql IF;
--      the first head of this file asserted IS NOT NULL and went red on a correct
--      database, because the comparison is false rather than unknown. It also probes the column: numeric(12,2) stores NaN and refuses
--      Infinity, so before 1266 a NaN request row was written and an Infinity request
--      died on the column instead of on the guard. If the old predicate could refuse
--      NaN, this block raises: the assertion in B would then be proving nothing.
--
-- Written, not yet run: there is no PostgreSQL server in this environment. CI is the
-- first execution.

BEGIN;

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims',
    CASE WHEN u IS NULL THEN '' ELSE json_build_object('sub',u,'role','authenticated')::text END, true);
  PERFORM set_config('request.jwt.claim.sub', coalesce(u::text,''), true);
END $f$;

-- A: the static body ----------------------------------------------------------
DO $a$
DECLARE
  v_prosrc text;
  v_secdef boolean;
  v_cfg    text[];
BEGIN
  SELECT p.prosrc, p.prosecdef, p.proconfig
    INTO v_prosrc, v_secdef, v_cfg
    FROM pg_proc p
   WHERE p.oid = 'public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure;

  IF v_prosrc IS NULL THEN
    RAISE EXCEPTION 'A: create_topup_request is missing';
  END IF;
  IF position('IF p_amount IS NULL OR p_amount <= 0 THEN' in v_prosrc) > 0 THEN
    RAISE EXCEPTION 'A: the one-line guard is still in the body';
  END IF;
  IF position('NaN' in v_prosrc) = 0 THEN
    RAISE EXCEPTION 'A: the body does not mention NaN';
  END IF;
  IF position('-Infinity' in v_prosrc) = 0 THEN
    RAISE EXCEPTION 'A: the body does not mention -Infinity';
  END IF;
  IF NOT v_secdef THEN
    RAISE EXCEPTION 'A: create_topup_request is no longer SECURITY DEFINER';
  END IF;
  IF v_cfg IS NULL OR NOT EXISTS (SELECT 1 FROM unnest(v_cfg) c WHERE c LIKE 'search_path=%') THEN
    RAISE EXCEPTION 'A: create_topup_request lost its pinned search_path';
  END IF;
  IF NOT has_function_privilege('authenticated',
        'public.create_topup_request(numeric,text,text,text,text,text)', 'EXECUTE') THEN
    RAISE EXCEPTION 'A: authenticated lost EXECUTE - 1266 changes no grant';
  END IF;
  RAISE NOTICE 'A: new predicate present, old guard gone, signature and grants untouched';
END
$a$;

-- B: the behaviour, as an authenticated payer ----------------------------------
-- The caller is a provider, not a customer: 1380 refuses the customer
-- role before the amount guard (TOPUP_DISABLED), so a customer caller
-- can no longer reach the amount predicate this file exists to prove.
-- The amount guard itself is unchanged; only the caller's role moves
-- to one the RPC still serves.
DO $b$
DECLARE
  u         uuid := gen_random_uuid();
  j         jsonb;
  n         int;
  case_name text;
  cases     text[] := ARRAY['null','nan','inf','-inf','negative'];
  v         numeric;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (u, u::text || '@example.invalid');
  INSERT INTO public.users(id,email,role) SELECT id, email, 'provider' FROM auth.users WHERE id = u
  ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;

  PERFORM pg_temp.as_user(u);

  FOREACH case_name IN ARRAY cases LOOP
    v := CASE case_name
           WHEN 'null'     THEN NULL
           WHEN 'nan'      THEN 'NaN'::numeric
           WHEN 'inf'      THEN 'Infinity'::numeric
           WHEN '-inf'     THEN '-Infinity'::numeric
           WHEN 'negative' THEN -5::numeric
         END;

    BEGIN
      j := public.create_topup_request(v);
    EXCEPTION WHEN OTHERS THEN
      RAISE EXCEPTION 'B: % amount raised % instead of returning INVALID_AMOUNT', case_name, SQLERRM;
    END;

    IF j->>'code' IS DISTINCT FROM 'INVALID_AMOUNT' THEN
      RAISE EXCEPTION 'B: % amount returned % instead of INVALID_AMOUNT', case_name, j::text;
    END IF;

    SELECT count(*) INTO n FROM public.topup_requests WHERE account_id = u;
    IF n <> 0 THEN
      RAISE EXCEPTION 'B: % amount wrote % topup_requests row(s)', case_name, n;
    END IF;
  END LOOP;

  RAISE NOTICE 'B: NULL, NaN, +Infinity, -Infinity and a negative amount are all refused, and none wrote a row';

  -- The arm that can pass: a real amount still works.
  j := public.create_topup_request(25::numeric);
  IF j->>'ok' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'B: a valid 25 amount returned % - the guard refuses everything', j::text;
  END IF;
  SELECT count(*) INTO n FROM public.topup_requests WHERE account_id = u;
  IF n <> 1 THEN
    RAISE EXCEPTION 'B: a valid amount wrote % rows, expected exactly 1', n;
  END IF;
  IF (SELECT amount FROM public.topup_requests WHERE account_id = u) <> 25 THEN
    RAISE EXCEPTION 'B: the stored amount is not 25';
  END IF;

  RAISE NOTICE 'B: a valid amount still creates exactly one request for 25';
END
$b$;

-- C: the red proof of the guard ----------------------------------------------
DO $c$
DECLARE
  v_old_on_nan boolean;
  v_old_on_inf boolean;
  v_new_on_nan boolean;
  v_new_on_inf boolean;
  v_stored     numeric;
  v_inf_stored boolean := false;
BEGIN
  -- The old predicate, evaluated the way plpgsql evaluates an IF condition.
  v_old_on_nan := ('NaN'::numeric IS NULL OR 'NaN'::numeric <= 0);
  v_old_on_inf := ('Infinity'::numeric IS NULL OR 'Infinity'::numeric <= 0);
  IF v_old_on_nan IS NOT FALSE THEN
    RAISE EXCEPTION 'C: the old predicate fires on NaN, or cannot be shown not to - then B proves nothing and this file is wrong about the hole';
  END IF;
  IF v_old_on_inf IS NOT FALSE THEN
    RAISE EXCEPTION 'C: the old predicate fires on Infinity - then B proves nothing and this file is wrong about the hole';
  END IF;

  -- The new predicate, same inputs.
  v_new_on_nan := ('NaN'::numeric IS NULL
                   OR 'NaN'::numeric = 'NaN'::numeric
                   OR 'NaN'::numeric = 'Infinity'::numeric
                   OR 'NaN'::numeric = '-Infinity'::numeric
                   OR 'NaN'::numeric <= 0);
  v_new_on_inf := ('Infinity'::numeric IS NULL
                   OR 'Infinity'::numeric = 'NaN'::numeric
                   OR 'Infinity'::numeric = 'Infinity'::numeric
                   OR 'Infinity'::numeric = '-Infinity'::numeric
                   OR 'Infinity'::numeric <= 0);
  IF v_new_on_nan IS NOT TRUE OR v_new_on_inf IS NOT TRUE THEN
    RAISE EXCEPTION 'C: the new predicate does not fire on NaN/Infinity';
  END IF;

  -- The column: NaN is storable, Infinity is not. That is why the pre-1266 NaN
  -- request was written and the Infinity one died on the column, not on the guard.
  CREATE TEMP TABLE pg_temp.amount_probe(a numeric(12,2));
  INSERT INTO pg_temp.amount_probe VALUES ('NaN'::numeric);
  SELECT a INTO v_stored FROM pg_temp.amount_probe;
  IF (v_stored = v_stored) IS NOT TRUE THEN
    RAISE EXCEPTION 'C: numeric(12,2) did not store NaN - the header claim is wrong';
  END IF;
  BEGIN
    INSERT INTO pg_temp.amount_probe VALUES ('Infinity'::numeric);
    v_inf_stored := true;
  EXCEPTION WHEN numeric_value_out_of_range THEN
    v_inf_stored := false;
  END;
  IF v_inf_stored THEN
    RAISE EXCEPTION 'C: numeric(12,2) stored Infinity - the header claim is wrong';
  END IF;

  RAISE NOTICE 'C: the old guard could not fire on NaN or Infinity, the new one does, and the column stores NaN';
END
$c$;

ROLLBACK;
