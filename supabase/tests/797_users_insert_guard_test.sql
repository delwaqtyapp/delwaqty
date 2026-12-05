-- Run after migration 797. Everything is rolled back.
-- 797 closes the client INSERT path into public.users and forces the
-- authority-bearing columns to their signup defaults at INSERT time.
-- Tested as an exploit, not as a description: the pre-797 shape (policy +
-- grant, no INSERT guard) let a JWT with no public.users row insert itself
-- as role='owner' and become the owner.
BEGIN;

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims',
    CASE WHEN u IS NULL THEN '' ELSE json_build_object('sub',u,'role','authenticated')::text END, true);
  PERFORM set_config('request.jwt.claim.sub', coalesce(u::text,''), true);
END $f$;

DO $$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_cust  uuid := gen_random_uuid();
  v_belt  uuid := gen_random_uuid();
  v_sign  uuid := gen_random_uuid();
  v_role text; v_ut text; v_as text; v_vs text; v_st text; v_rk text; v_reg uuid;
  v_blocked boolean := false;
  v_refused boolean := false;
BEGIN
  -- T0: the path itself is gone
  ASSERT NOT EXISTS (
    SELECT 1 FROM pg_policies
     WHERE schemaname = 'public' AND tablename = 'users' AND cmd = 'INSERT'
  ), '797 FAIL: a users INSERT policy is still present';
  ASSERT NOT has_table_privilege('authenticated', 'public.users', 'INSERT'),
    '797 FAIL: authenticated still holds INSERT on public.users';
  ASSERT NOT has_table_privilege('anon', 'public.users', 'INSERT'),
    '797 FAIL: anon still holds INSERT on public.users';

  -- T1: a signed-in client cannot insert a users row at all
  INSERT INTO auth.users(id, email) VALUES (v_cust, v_cust::text || '@797.invalid');
  DELETE FROM public.users WHERE id = v_cust;
  PERFORM pg_temp.as_user(v_cust);
  EXECUTE 'SET LOCAL ROLE authenticated';
  BEGIN
    INSERT INTO public.users(id, role, email)
    VALUES (v_cust, 'owner', v_cust::text || '@797.invalid');
    RAISE EXCEPTION '797 FAIL: authenticated insert into public.users was allowed';
  EXCEPTION WHEN insufficient_privilege THEN
    v_blocked := true;
  END;
  EXECUTE 'RESET ROLE';
  ASSERT v_blocked, '797 FAIL: expected insufficient_privilege for a client insert';

  -- T2: the belt. Even with the grant restored, an owner request lands as a
  -- plain customer row and is not the owner.
  -- restore both halves of the pre-797 shape for this one probe, so the
  -- trigger is what decides, not the missing grant or policy
  CREATE POLICY "797 belt probe" ON public.users
    FOR INSERT TO public WITH CHECK (auth.uid() = id);
  GRANT INSERT ON TABLE public.users TO authenticated;
  PERFORM pg_temp.as_user(v_belt);
  EXECUTE 'SET LOCAL ROLE authenticated';
  INSERT INTO public.users(id, role, user_type, account_status, verification_status,
                           status, role_key, region_id, email)
  VALUES (v_belt, 'owner', 'admin', 'suspended', 'rejected',
          'suspended', 'SUPER_ADMIN', NULL, v_belt::text || '@797.invalid');
  EXECUTE 'RESET ROLE';
  REVOKE INSERT ON TABLE public.users FROM authenticated;
  DROP POLICY "797 belt probe" ON public.users;

  SELECT role, user_type, account_status, verification_status, status, role_key, region_id
    INTO v_role, v_ut, v_as, v_vs, v_st, v_rk, v_reg
    FROM public.users WHERE id = v_belt;
  ASSERT v_role = 'customer' AND v_ut = 'customer' AND v_as = 'active'
     AND v_vs = 'approved' AND v_st = 'active' AND v_rk IS NULL AND v_reg IS NULL,
    format('797 FAIL: belt did not force defaults: role=%s user_type=%s account_status=%s verification_status=%s status=%s role_key=%s region=%s',
           v_role, v_ut, v_as, v_vs, v_st, v_rk, v_reg);
  ASSERT NOT public._is_owner_uid(v_belt), '797 FAIL: a client-inserted row is the owner';
  ASSERT NOT public._is_active_admin_uid(v_belt), '797 FAIL: a client-inserted row is an active admin';

  -- T3: the signup path still creates the customer row
  INSERT INTO auth.users(id, email) VALUES (v_sign, v_sign::text || '@797.invalid');
  SELECT role INTO v_role FROM public.users WHERE id = v_sign;
  ASSERT v_role = 'customer',
    format('797 FAIL: handle_new_user did not create a customer row (role=%s)', coalesce(v_role, '<no row>'));

  -- T4: the admin path still sets roles. The actor has to be an owner row in
  -- THIS database: on a fresh database the prod owner uuid has no public.users
  -- row, so the RPC refuses it ('Not authorized for this admin') and the
  -- assertion below is never reached - the PERFORM raises first. Build the
  -- owner here instead.
  PERFORM pg_temp.as_user(NULL);
  INSERT INTO auth.users(id, email) VALUES (v_owner, v_owner::text || '@797.invalid');
  UPDATE public.users SET role = 'owner' WHERE id = v_owner;
  ASSERT public._is_owner_uid(v_owner), '797 FAIL: the fixture owner row is not the owner';

  -- T4a: the same call from a signed-in member with no admin authority is
  -- refused (live: 'Not authorized for this admin'), so the owner in T4b is
  -- what authorizes the role change, not a missing check.
  PERFORM pg_temp.as_user(v_sign);
  BEGIN
    PERFORM public._admin_exec_role(v_sign, v_belt, 'merchant', '797 test');
  EXCEPTION WHEN others THEN
    v_refused := true;
  END;
  PERFORM pg_temp.as_user(NULL);
  ASSERT v_refused, '797 FAIL: a member with no admin authority changed a role';
  SELECT role INTO v_role FROM public.users WHERE id = v_belt;
  ASSERT v_role = 'customer',
    format('797 FAIL: a member with no admin authority changed a role (role=%s)', coalesce(v_role, '<null>'));

  -- T4b: the owner still sets the role through the admin RPC
  PERFORM pg_temp.as_user(v_owner);
  PERFORM public._admin_exec_role(v_owner, v_belt, 'merchant', '797 test');
  PERFORM pg_temp.as_user(NULL);
  SELECT role INTO v_role FROM public.users WHERE id = v_belt;
  ASSERT v_role = 'merchant',
    format('797 FAIL: _admin_exec_role could not set a role after 797 (role=%s)', coalesce(v_role, '<null>'));
END $$;

ROLLBACK;
