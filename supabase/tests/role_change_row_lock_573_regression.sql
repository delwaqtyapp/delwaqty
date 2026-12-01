-- Run after 573. Fixtures rolled back.
BEGIN;
DO $$
DECLARE
  o uuid := gen_random_uuid(); a uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users(id,email) VALUES (o,o::text||'@x.invalid'),(a,a::text||'@x.invalid');
  UPDATE public.users SET role='owner' WHERE id=o;
  UPDATE public.users SET role='admin' WHERE id=a;
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active) VALUES (a, o, true);
  INSERT INTO public.admin_permission_grants(admin_id, permission) VALUES (a, 'P_ORDERS');

  ASSERT position('FOR UPDATE' in pg_get_functiondef('public._admin_exec_role(uuid,uuid,text,text)'::regprocedure)) > 0, '573: no lock in _admin_exec_role';
  ASSERT position('FOR UPDATE' in pg_get_functiondef('public._admin_exec_deactivate(uuid,uuid,text)'::regprocedure)) > 0, '573: no lock in _admin_exec_deactivate';

  -- a role change still works under the lock
  PERFORM public._admin_exec_role(o, a, 'customer', 'x573');
  ASSERT (SELECT role FROM public.users WHERE id=a) = 'customer', '573: role change broke';
  ASSERT NOT EXISTS (SELECT 1 FROM public.admin_permission_grants WHERE admin_id=a), '573: 553 cleanup broke';
END $$;
ROLLBACK;
