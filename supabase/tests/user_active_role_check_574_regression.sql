-- Run after 574. Fixtures rolled back.
BEGIN;
DO $$
DECLARE
  u uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users(id,email) VALUES (u,u::text||'@x.invalid');
  INSERT INTO public.user_active_role(user_id, role) VALUES (u, 'merchant');
  BEGIN
    UPDATE public.user_active_role SET role = 'wizard' WHERE user_id = u;
    RAISE EXCEPTION '574: invalid role accepted';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  ASSERT (SELECT role FROM public.user_active_role WHERE user_id = u) = 'merchant', '574: row changed';
  -- admin-tier roles (users_role_check vocabulary) are storable
  UPDATE public.user_active_role SET role = 'country_admin' WHERE user_id = u;
  ASSERT (SELECT role FROM public.user_active_role WHERE user_id = u) = 'country_admin', '574: admin-tier role rejected';
END $$;
ROLLBACK;
