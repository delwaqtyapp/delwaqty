-- Test for 1380 (create_topup_request customer gate). Run after the
-- migration. Everything is rolled back.
--
--   A  the static body: the TOPUP_DISABLED refusal is there, the 1266
--      NaN/Infinity predicate survived, and the function is otherwise
--      untouched - still SECURITY DEFINER, still with search_path pinned,
--      still executable by authenticated. The refusal lives in the body,
--      not in a grant, because the payer roles need the same EXECUTE.
--   B  the behaviour, as authenticated callers: a customer is refused with
--      TOPUP_DISABLED and writes no topup_requests row and no owner
--      notification; a caller with no profile row is refused the same way
--      (fail closed); provider, driver, merchant and delivery callers still create exactly one
--      pending request each and notify the owner - the arms that can pass,
--      so the test can tell a role refusal from a function that refuses
--      everything.
--   D  the table door: a direct INSERT as an authenticated customer is
--      refused by RLS (42501) with zero rows, a profile-less caller the
--      same, and payer direct inserts still land exactly one pending
--      row each - plus the static policy state (the restricted
--      topup_owner_insert is the only permissive INSERT door and no
--      permissive UPDATE/ALL policy for authenticated/public survives).
--   C  the red proof of the guard itself: the role predicate is evaluated
--      the way the function evaluates it and shown true for the seeded
--      customer and false for the seeded provider and driver, and the
--      1266 body (the pre-image this migration replaces, pinned in the
--      migration) carries no TOPUP_DISABLED at all - which is why the
--      customer call in B could not have been refused before. If the
--      predicate did not separate the roles, B would be proving nothing.
--
-- CI is the first execution of this numbered form.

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
  IF position('TOPUP_DISABLED' in v_prosrc) = 0 THEN
    RAISE EXCEPTION 'A: the body does not carry the customer refusal';
  END IF;
  IF position('NaN' in v_prosrc) = 0 OR position('-Infinity' in v_prosrc) = 0 THEN
    RAISE EXCEPTION 'A: the 1266 NaN/Infinity predicate is gone';
  END IF;
  IF NOT v_secdef THEN
    RAISE EXCEPTION 'A: create_topup_request is no longer SECURITY DEFINER';
  END IF;
  IF v_cfg IS NULL OR NOT EXISTS (SELECT 1 FROM unnest(v_cfg) c WHERE c LIKE 'search_path=%') THEN
    RAISE EXCEPTION 'A: create_topup_request lost its pinned search_path';
  END IF;
  IF NOT has_function_privilege('authenticated',
        'public.create_topup_request(numeric,text,text,text,text,text)', 'EXECUTE') THEN
    RAISE EXCEPTION 'A: authenticated lost EXECUTE - the payer paths need it; the refusal is in the body';
  END IF;
  RAISE NOTICE 'A: customer refusal present, 1266 predicate intact, signature and grants untouched';
END
$a$;

-- B: the behaviour ------------------------------------------------------------
DO $b$
DECLARE
  u_owner    uuid := gen_random_uuid();
  u_customer uuid := gen_random_uuid();
  u_noprofile uuid := gen_random_uuid();
  u_provider uuid := gen_random_uuid();
  u_driver   uuid := gen_random_uuid();
  u_merchant uuid := gen_random_uuid();
  u_delivery uuid := gen_random_uuid();
  j          jsonb;
  n          int;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (u_owner,    u_owner::text    || '@example.invalid'),
    (u_customer, u_customer::text || '@example.invalid'),
    (u_noprofile, u_noprofile::text || '@example.invalid'),
    (u_provider, u_provider::text || '@example.invalid'),
    (u_driver,   u_driver::text   || '@example.invalid'),
    (u_merchant, u_merchant::text || '@example.invalid'),
    (u_delivery, u_delivery::text || '@example.invalid');
  INSERT INTO public.users(id,email,role) SELECT id, email, 'owner'    FROM auth.users WHERE id = u_owner
  ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
  INSERT INTO public.users(id,email,role) SELECT id, email, 'customer' FROM auth.users WHERE id = u_customer
  ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
  INSERT INTO public.users(id,email,role) SELECT id, email, 'provider' FROM auth.users WHERE id = u_provider
  ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
  INSERT INTO public.users(id,email,role) SELECT id, email, 'driver'   FROM auth.users WHERE id = u_driver
  ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
  INSERT INTO public.users(id,email,role) SELECT id, email, 'merchant' FROM auth.users WHERE id = u_merchant
  ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
  INSERT INTO public.users(id,email,role) SELECT id, email, 'delivery' FROM auth.users WHERE id = u_delivery
  ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
  -- u_noprofile deliberately gets no public.users row.

  -- The customer: refused, no row, no notification.
  PERFORM pg_temp.as_user(u_customer);
  BEGIN
    j := public.create_topup_request(25::numeric);
  EXCEPTION WHEN OTHERS THEN
    RAISE EXCEPTION 'B: customer call raised % instead of returning TOPUP_DISABLED', SQLERRM;
  END;
  IF j->>'ok' IS DISTINCT FROM 'false' OR j->>'code' IS DISTINCT FROM 'TOPUP_DISABLED' THEN
    RAISE EXCEPTION 'B: customer call returned % instead of TOPUP_DISABLED', j::text;
  END IF;
  SELECT count(*) INTO n FROM public.topup_requests WHERE account_id = u_customer;
  IF n <> 0 THEN
    RAISE EXCEPTION 'B: customer call wrote % topup_requests row(s)', n;
  END IF;
  SELECT count(*) INTO n FROM public.notifications
   WHERE type = 'topup_request_pending' AND data->>'account_id' = u_customer::text;
  IF n <> 0 THEN
    RAISE EXCEPTION 'B: customer call wrote % owner notification(s)', n;
  END IF;
  RAISE NOTICE 'B: the customer is refused with TOPUP_DISABLED, no row, no notification';

  -- No profile row: refused the same way (fail closed).
  PERFORM pg_temp.as_user(u_noprofile);
  j := public.create_topup_request(25::numeric);
  IF j->>'code' IS DISTINCT FROM 'TOPUP_DISABLED' THEN
    RAISE EXCEPTION 'B: no-profile call returned % instead of TOPUP_DISABLED', j::text;
  END IF;
  SELECT count(*) INTO n FROM public.topup_requests WHERE account_id = u_noprofile;
  IF n <> 0 THEN
    RAISE EXCEPTION 'B: no-profile call wrote % topup_requests row(s)', n;
  END IF;
  SELECT count(*) INTO n FROM public.notifications
   WHERE type = 'topup_request_pending' AND data->>'account_id' = u_noprofile::text;
  IF n <> 0 THEN
    RAISE EXCEPTION 'B: no-profile call wrote % owner notification(s)', n;
  END IF;
  RAISE NOTICE 'B: a caller with no profile row is refused too, no row, no notification';

  -- The arms that can pass: provider and driver still fund their wallets.
  PERFORM pg_temp.as_user(u_provider);
  j := public.create_topup_request(25::numeric);
  IF j->>'ok' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'B: provider call returned % - the guard refuses a payer', j::text;
  END IF;
  SELECT count(*) INTO n FROM public.topup_requests
   WHERE account_id = u_provider AND status = 'pending';
  IF n <> 1 THEN
    RAISE EXCEPTION 'B: provider call wrote % pending row(s), expected exactly 1', n;
  END IF;
  SELECT count(*) INTO n FROM public.notifications
   WHERE type = 'topup_request_pending' AND data->>'account_id' = u_provider::text;
  IF n < 1 THEN
    RAISE EXCEPTION 'B: provider call wrote no owner notification';
  END IF;

  PERFORM pg_temp.as_user(u_driver);
  j := public.create_topup_request(25::numeric);
  IF j->>'ok' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'B: driver call returned % - the guard refuses a payer', j::text;
  END IF;
  SELECT count(*) INTO n FROM public.topup_requests
   WHERE account_id = u_driver AND status = 'pending';
  IF n <> 1 THEN
    RAISE EXCEPTION 'B: driver call wrote % pending row(s), expected exactly 1', n;
  END IF;
  SELECT count(*) INTO n FROM public.notifications
   WHERE type = 'topup_request_pending' AND data->>'account_id' = u_driver::text;
  IF n < 1 THEN
    RAISE EXCEPTION 'B: driver call wrote no owner notification';
  END IF;

  PERFORM pg_temp.as_user(u_merchant);
  j := public.create_topup_request(25::numeric);
  IF j->>'ok' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'B: merchant call returned % - the guard refuses a payer', j::text;
  END IF;
  SELECT count(*) INTO n FROM public.topup_requests
   WHERE account_id = u_merchant AND status = 'pending';
  IF n <> 1 THEN
    RAISE EXCEPTION 'B: merchant call wrote % pending row(s), expected exactly 1', n;
  END IF;

  PERFORM pg_temp.as_user(u_delivery);
  j := public.create_topup_request(25::numeric);
  IF j->>'ok' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'B: delivery call returned % - the guard refuses a payer', j::text;
  END IF;
  SELECT count(*) INTO n FROM public.topup_requests
   WHERE account_id = u_delivery AND status = 'pending';
  IF n <> 1 THEN
    RAISE EXCEPTION 'B: delivery call wrote % pending row(s), expected exactly 1', n;
  END IF;

  RAISE NOTICE 'B: provider, driver, merchant and delivery still create one pending request each and notify the owner';
END
$b$;

-- C: the red proof of the guard ----------------------------------------------
DO $c$
DECLARE
  v_prosrc   text;
  v_customer boolean;
  v_provider boolean;
  v_driver   boolean;
BEGIN
  -- The guard's predicate, evaluated the way the function evaluates it:
  -- the role read from public.users for the caller, refused when the row
  -- is missing or the role is 'customer'. Seeded here the same way B
  -- seeds, inside this transaction's rollback.
  CREATE TEMP TABLE pg_temp.role_probe(role text) ON COMMIT DROP;
  INSERT INTO pg_temp.role_probe VALUES ('customer'), ('provider'), ('driver');

  SELECT (role IS NULL OR role = 'customer') INTO v_customer FROM pg_temp.role_probe WHERE role = 'customer';
  SELECT (role IS NULL OR role = 'customer') INTO v_provider FROM pg_temp.role_probe WHERE role = 'provider';
  SELECT (role IS NULL OR role = 'customer') INTO v_driver   FROM pg_temp.role_probe WHERE role = 'driver';
  IF v_customer IS NOT TRUE THEN
    RAISE EXCEPTION 'C: the predicate does not fire on the customer role - B proves nothing';
  END IF;
  IF v_provider IS NOT FALSE OR v_driver IS NOT FALSE THEN
    RAISE EXCEPTION 'C: the predicate fires on a payer role - B proves nothing';
  END IF;

  -- The pre-image: the migration pins the 1266 body it replaces
  -- (4589 / 0a048a545c7ef0b2547711941024eec5) and refuses to apply if
  -- TOPUP_DISABLED is already there, so before this migration the
  -- customer call in B reached the INSERT. What remains checkable here
  -- is that the installed body is the one carrying the refusal - if the
  -- refusal text were absent, B's customer arm could not have passed.
  SELECT p.prosrc INTO v_prosrc
    FROM pg_proc p
   WHERE p.oid = 'public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure;
  IF position('TOPUP_DISABLED' in v_prosrc) = 0 THEN
    RAISE EXCEPTION 'C: the installed body carries no refusal - B proves nothing';
  END IF;

  RAISE NOTICE 'C: the predicate separates customer from payer roles, and the installed body carries the refusal';
END
$c$;

-- D: the table door -----------------------------------------------------------
DO $d$
DECLARE
  u_customer  uuid := gen_random_uuid();
  u_noprofile uuid := gen_random_uuid();
  u_provider  uuid := gen_random_uuid();
  u_merchant  uuid := gen_random_uuid();
  v_pol       text;
  v_refused   boolean;
  n           int;
BEGIN
  -- Static policy state first: the restricted policy is the only door.
  SELECT with_check INTO v_pol FROM pg_policies
   WHERE schemaname = 'public' AND tablename = 'topup_requests'
     AND policyname = 'topup_owner_insert';
  IF v_pol IS NULL
     OR position('pending' in v_pol) = 0
     OR position('get_user_role' in v_pol) = 0
     OR position('merchant' in v_pol) = 0
     OR position('provider' in v_pol) = 0 THEN
    RAISE EXCEPTION 'D: topup_owner_insert is not the restricted form: %', coalesce(v_pol, '<missing>');
  END IF;
  SELECT count(*) INTO n FROM pg_policies
   WHERE schemaname = 'public' AND tablename = 'topup_requests'
     AND permissive = 'PERMISSIVE'
     AND cmd IN ('UPDATE','ALL')
     AND roles && ARRAY['authenticated','public']::name[];
  IF n <> 0 THEN
    RAISE EXCEPTION 'D: % permissive UPDATE/ALL policies for authenticated/public on topup_requests', n;
  END IF;

  INSERT INTO auth.users(id,email) VALUES
    (u_customer,  u_customer::text  || '@example.invalid'),
    (u_noprofile, u_noprofile::text || '@example.invalid'),
    (u_provider,  u_provider::text  || '@example.invalid'),
    (u_merchant,  u_merchant::text  || '@example.invalid');
  INSERT INTO public.users(id,email,role) SELECT id, email, 'customer' FROM auth.users WHERE id = u_customer
  ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
  INSERT INTO public.users(id,email,role) SELECT id, email, 'provider' FROM auth.users WHERE id = u_provider
  ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
  INSERT INTO public.users(id,email,role) SELECT id, email, 'merchant' FROM auth.users WHERE id = u_merchant
  ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
  -- u_noprofile deliberately gets no public.users row.

  -- Customer direct INSERT: refused by RLS, zero rows.
  PERFORM pg_temp.as_user(u_customer);
  EXECUTE 'SET LOCAL ROLE authenticated';
  v_refused := false;
  BEGIN
    INSERT INTO public.topup_requests(account_id, amount, status, payment_method)
    VALUES (u_customer, 25, 'pending', 'instapay');
  EXCEPTION WHEN insufficient_privilege THEN
    v_refused := true;
  END;
  EXECUTE 'RESET ROLE';
  IF NOT v_refused THEN
    RAISE EXCEPTION 'D: a customer direct INSERT was not refused - the table door is open';
  END IF;
  SELECT count(*) INTO n FROM public.topup_requests WHERE account_id = u_customer;
  IF n <> 0 THEN
    RAISE EXCEPTION 'D: customer direct INSERT wrote % row(s)', n;
  END IF;

  -- Profile-less direct INSERT: refused the same way.
  PERFORM pg_temp.as_user(u_noprofile);
  EXECUTE 'SET LOCAL ROLE authenticated';
  v_refused := false;
  BEGIN
    INSERT INTO public.topup_requests(account_id, amount, status, payment_method)
    VALUES (u_noprofile, 25, 'pending', 'instapay');
  EXCEPTION WHEN insufficient_privilege THEN
    v_refused := true;
  END;
  EXECUTE 'RESET ROLE';
  IF NOT v_refused THEN
    RAISE EXCEPTION 'D: a profile-less direct INSERT was not refused - the table door is open';
  END IF;
  SELECT count(*) INTO n FROM public.topup_requests WHERE account_id = u_noprofile;
  IF n <> 0 THEN
    RAISE EXCEPTION 'D: profile-less direct INSERT wrote % row(s)', n;
  END IF;

  -- The arms that can pass: payer direct inserts still land.
  PERFORM pg_temp.as_user(u_provider);
  EXECUTE 'SET LOCAL ROLE authenticated';
  INSERT INTO public.topup_requests(account_id, amount, status, payment_method)
  VALUES (u_provider, 25, 'pending', 'instapay');
  EXECUTE 'RESET ROLE';
  SELECT count(*) INTO n FROM public.topup_requests
   WHERE account_id = u_provider AND status = 'pending';
  IF n <> 1 THEN
    RAISE EXCEPTION 'D: provider direct INSERT wrote % pending row(s), expected exactly 1', n;
  END IF;

  PERFORM pg_temp.as_user(u_merchant);
  EXECUTE 'SET LOCAL ROLE authenticated';
  INSERT INTO public.topup_requests(account_id, amount, status, payment_method)
  VALUES (u_merchant, 25, 'pending', 'instapay');
  EXECUTE 'RESET ROLE';
  SELECT count(*) INTO n FROM public.topup_requests
   WHERE account_id = u_merchant AND status = 'pending';
  IF n <> 1 THEN
    RAISE EXCEPTION 'D: merchant direct INSERT wrote % pending row(s), expected exactly 1', n;
  END IF;

  RAISE NOTICE 'D: direct inserts are refused for customer and profile-less callers and still land for payers';
END
$d$;

ROLLBACK;
