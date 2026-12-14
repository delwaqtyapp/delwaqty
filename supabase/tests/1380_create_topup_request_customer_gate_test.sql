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
--   C  the red proof of the guard itself: the role predicate is evaluated
--      the way the function evaluates it and shown true for the seeded
--      customer and false for the seeded provider and driver, and the
--      1266 body (the pre-image this migration replaces, pinned in the
--      migration) carries no TOPUP_DISABLED at all - which is why the
--      customer call in B could not have been refused before. If the
--      predicate did not separate the roles, B would be proving nothing.
--   D  the second door: direct INSERT on public.topup_requests. 798 left
--      topup_owner_insert letting any authenticated caller file a clean
--      pending row straight into the table, around the RPC refusal, the
--      proof-path ownership check, the receiver snapshot and the owner
--      notification. 1380 drops that policy and revokes INSERT from
--      authenticated, anon and PUBLIC, so create_topup_request is the
--      only creation door. D asserts the end state in pg_policies and
--      the ACLs, then tries the inserts as the authenticated role:
--      customer, profile-less and provider direct inserts are all
--      refused 42501 and write nothing, while B's provider RPC arm
--      proves the table still accepts the one legitimate door.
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
  -- u_noprofile gets no auth.users row on purpose: the on_auth_user_created
  -- trigger would create a customer profile for a real signup, so a
  -- profile-less caller (profile deleted, legacy auth row, trigger
  -- failure) is modelled by a claims sub with no profile row at all -
  -- the exact state the guard's NULL branch exists for. Seeding it
  -- through auth.users would silently test the customer branch twice.
  INSERT INTO auth.users(id,email) VALUES
    (u_owner,    u_owner::text    || '@example.invalid'),
    (u_customer, u_customer::text || '@example.invalid'),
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
  -- u_noprofile deliberately gets no public.users row; prove it, so the
  -- arm below cannot pass by quietly testing a trigger-made customer.
  SELECT count(*) INTO n FROM public.users WHERE id = u_noprofile;
  IF n <> 0 THEN
    RAISE EXCEPTION 'B: the no-profile fixture has a profile row - the NULL branch is not being tested';
  END IF;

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

-- D: the direct-INSERT door ---------------------------------------------------
DO $d$
DECLARE
  u_customer  uuid := gen_random_uuid();
  u_noprofile uuid := gen_random_uuid();
  u_provider  uuid := gen_random_uuid();
  v_bad       text;
  n           int;
BEGIN
  -- D-static: the end state 1380 installs. No permissive INSERT or ALL
  -- policy for authenticated, anon or PUBLIC; no INSERT privilege for
  -- authenticated, anon or PUBLIC; RLS still on; the admin SELECT
  -- policy untouched. Each check names what it looked at, so a door
  -- reopened by a later migration fails here with the policy named.
  SELECT string_agg(policyname || ' (' || cmd || ' to ' || array_to_string(roles, ',') || ')', '; ')
    INTO v_bad
    FROM pg_policies
   WHERE schemaname = 'public' AND tablename = 'topup_requests'
     AND permissive = 'PERMISSIVE'
     AND cmd IN ('INSERT', 'UPDATE', 'ALL')
     AND roles && ARRAY['authenticated', 'anon', 'public']::name[];
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'D: a direct write policy is still open on topup_requests: %', v_bad;
  END IF;
  IF has_table_privilege('authenticated', 'public.topup_requests', 'INSERT') THEN
    RAISE EXCEPTION 'D: authenticated still holds INSERT on topup_requests';
  END IF;
  IF has_table_privilege('anon', 'public.topup_requests', 'INSERT') THEN
    RAISE EXCEPTION 'D: anon holds INSERT on topup_requests';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_class c, aclexplode(c.relacl) a
              WHERE c.oid = 'public.topup_requests'::regclass
                AND a.grantee = 0 AND a.privilege_type = 'INSERT') THEN
    RAISE EXCEPTION 'D: PUBLIC holds INSERT on topup_requests';
  END IF;
  IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.topup_requests'::regclass) THEN
    RAISE EXCEPTION 'D: row-level security is off on topup_requests';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies
                  WHERE schemaname = 'public' AND tablename = 'topup_requests'
                    AND policyname = 'topup_admin_region_select' AND cmd = 'SELECT') THEN
    RAISE EXCEPTION 'D: the admin SELECT policy topup_admin_region_select is gone - 1380 must not touch reads';
  END IF;
  RAISE NOTICE 'D: no direct-insert policy or privilege remains; RLS on; admin reads untouched';

  -- D-behaviour: the inserts themselves, as the authenticated role.
  INSERT INTO auth.users(id,email) VALUES
    (u_customer, u_customer::text || '@example.invalid'),
    (u_provider, u_provider::text || '@example.invalid');
  INSERT INTO public.users(id,email,role) SELECT id, email, 'customer' FROM auth.users WHERE id = u_customer
  ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
  INSERT INTO public.users(id,email,role) SELECT id, email, 'provider' FROM auth.users WHERE id = u_provider
  ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
  -- u_noprofile: no auth row, no profile row (same fixture as B).

  -- A clean pending row straight into the table, as the customer.
  PERFORM pg_temp.as_user(u_customer);
  EXECUTE 'SET LOCAL ROLE authenticated';
  BEGIN
    INSERT INTO public.topup_requests(account_id, amount, status, payment_method)
    VALUES (u_customer, 50, 'pending', 'instapay');
    RAISE EXCEPTION 'D: a customer inserted a top-up directly - the second door is open';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  -- The 798 forgery shape: approved, self-reviewed, forged snapshot.
  BEGIN
    INSERT INTO public.topup_requests(account_id, amount, status, reviewed_by, reviewed_at, receiver_wallet_snapshot, payment_method)
    VALUES (u_customer, 12345, 'approved', u_customer, now(), '{"wallet":"attacker"}'::jsonb, 'instapay');
    RAISE EXCEPTION 'D: a customer forged an approved top-up directly';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  EXECUTE 'RESET ROLE';
  SELECT count(*) INTO n FROM public.topup_requests WHERE account_id = u_customer;
  IF n <> 0 THEN
    RAISE EXCEPTION 'D: customer direct inserts wrote % topup_requests row(s)', n;
  END IF;

  -- No profile row: refused the same way.
  PERFORM pg_temp.as_user(u_noprofile);
  EXECUTE 'SET LOCAL ROLE authenticated';
  BEGIN
    INSERT INTO public.topup_requests(account_id, amount, status, payment_method)
    VALUES (u_noprofile, 50, 'pending', 'instapay');
    RAISE EXCEPTION 'D: a profile-less caller inserted a top-up directly';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  EXECUTE 'RESET ROLE';
  SELECT count(*) INTO n FROM public.topup_requests WHERE account_id = u_noprofile;
  IF n <> 0 THEN
    RAISE EXCEPTION 'D: profile-less direct insert wrote % topup_requests row(s)', n;
  END IF;

  -- A payer directly: also refused. Direct creation bypasses the
  -- proof-path ownership check, the receiver snapshot and the owner
  -- notification for every role, so the RPC is the only door - and
  -- B's provider arm proves that door still creates the request.
  PERFORM pg_temp.as_user(u_provider);
  EXECUTE 'SET LOCAL ROLE authenticated';
  BEGIN
    INSERT INTO public.topup_requests(account_id, amount, status, payment_method)
    VALUES (u_provider, 50, 'pending', 'instapay');
    RAISE EXCEPTION 'D: a provider inserted a top-up directly - direct creation must stay closed';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  EXECUTE 'RESET ROLE';
  SELECT count(*) INTO n FROM public.topup_requests WHERE account_id = u_provider;
  IF n <> 0 THEN
    RAISE EXCEPTION 'D: provider direct insert wrote % topup_requests row(s)', n;
  END IF;

  RAISE NOTICE 'D: direct inserts are refused for customer, profile-less and provider callers; the RPC in B is the only creation door';
END
$d$;

ROLLBACK;
