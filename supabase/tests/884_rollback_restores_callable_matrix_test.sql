-- 884's rollback, run rather than read. Everything rolls back at the end, so the
-- migration state is untouched.
--   A. the rollback script runs in the only state it accepts - 884 applied, 876
--      not undone - and restores the 22-code list 651 wrote.
--   B. the restore puts 651's role boundary back: authenticated may execute the
--      list, anon may not. The list is a constant, but 651 closed it and the
--      rollback has to restore the same access, not just the function.
--   C. get_permission_matrix still answers after the rollback. That is the
--      dependency a review flagged: a restored body that calls a helper the
--      rollback did not bring back fails here at the call, and reading the file
--      would not show it.
BEGIN;

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims', json_build_object('sub',u,'role','authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
END $f$;

-- anon exists in a Supabase database. A plain Postgres may not have it, and both
-- the rollback (its REVOKE names anon) and the assertion below are about anon's
-- privilege, so create it here when it is missing rather than fail inside the
-- rollback for a reason that is not the thing under test. Roles are
-- transactional, so the ROLLBACK at the end removes it again.
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
    CREATE ROLE anon NOLOGIN;
    RAISE NOTICE '884 rollback test: created role anon inside this transaction';
  END IF;
END $$;

-- A. the rollback, executed in this transaction. \ir resolves the path relative
-- to this file, so the test does not depend on the runner's working directory.
\ir ../rollback/884_drop_flat_default_admin_permissions_rollback.sql

DO $$
DECLARE
  o  uuid := gen_random_uuid();
  a1 uuid := gen_random_uuid();
  j  jsonb;
BEGIN
  IF to_regprocedure('public._default_admin_permissions()') IS NULL THEN
    RAISE EXCEPTION '884 rollback: the flat list was not restored';
  END IF;
  IF array_length(public._default_admin_permissions(), 1) <> 22 THEN
    RAISE EXCEPTION '884 rollback: expected the 22-code list, got %',
      array_length(public._default_admin_permissions(), 1);
  END IF;

  -- B. 651's role boundary comes back with it
  IF NOT has_function_privilege('authenticated', 'public._default_admin_permissions()', 'EXECUTE') THEN
    RAISE EXCEPTION '884 rollback: authenticated cannot execute the restored list';
  END IF;
  IF has_function_privilege('anon', 'public._default_admin_permissions()', 'EXECUTE') THEN
    RAISE EXCEPTION '884 rollback: anon can execute the restored list, which 651 closed';
  END IF;

  -- C. the functions around it still answer
  INSERT INTO auth.users(id,email) VALUES
    (o,o::text||'@example.invalid'),(a1,a1::text||'@example.invalid');
  INSERT INTO public.users(id,email,role)
    SELECT id, email, 'customer' FROM auth.users WHERE id IN (o,a1)
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = o;
  UPDATE public.users SET role = 'admin' WHERE id = a1;
  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active,created_by)
    VALUES (a1,o,true,o);

  PERFORM pg_temp.as_user(a1);
  j := public.get_permission_matrix();
  IF j IS NULL OR j->'all' IS NULL OR jsonb_array_length(j->'all') < 40 THEN
    RAISE EXCEPTION '884 rollback: get_permission_matrix does not answer after the rollback: %', j;
  END IF;
  IF NOT (j ? 'defaults') THEN
    RAISE EXCEPTION '884 rollback: get_permission_matrix stopped reporting defaults after the rollback';
  END IF;
END $$;

ROLLBACK;
