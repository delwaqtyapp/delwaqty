-- Run after 572. Fixtures rolled back.
BEGIN;
DO $$
DECLARE
  o uuid := gen_random_uuid(); d uuid := gen_random_uuid(); e uuid := gen_random_uuid(); f uuid := gen_random_uuid();
  n int;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (o,o::text||'@x.invalid'),(d,d::text||'@x.invalid'),(e,e::text||'@x.invalid'),(f,f::text||'@x.invalid');
  UPDATE public.users SET role='owner' WHERE id=o;
  UPDATE public.users SET role='driver' WHERE id IN (d,e,f);
  INSERT INTO public.user_roles(user_id, role) VALUES (d,'merchant'),(d,'provider'),(e,'merchant'),(f,'merchant');
  INSERT INTO public.user_active_role(user_id, role) VALUES (d,'merchant'),(e,'merchant'),(f,'merchant');
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active) VALUES (d, o, true);

  -- d: driver (+merchant, provider) -> admin: every extra goes, active role cleared, one audit row
  PERFORM public._admin_exec_role(o, d, 'admin', 'x572');
  ASSERT (SELECT count(*) FROM public.user_roles WHERE user_id=d) = 0, '572: extras left on admin';
  ASSERT NOT EXISTS (SELECT 1 FROM public.user_active_role WHERE user_id=d), '572: active role left on admin';
  SELECT count(*) INTO n FROM public.activity_logs WHERE action='USER_ROLES_CLEARED_ON_ROLE_CHANGE' AND resource_id=d::text;
  ASSERT n = 1, format('572: expected one audit row, got %s', n);

  -- e: driver (+merchant) -> merchant: the duplicate goes, active role = new primary is kept
  PERFORM public._admin_exec_role(o, e, 'merchant', 'x572');
  ASSERT (SELECT count(*) FROM public.user_roles WHERE user_id=e) = 0, '572: duplicate of primary left';
  ASSERT (SELECT role FROM public.user_active_role WHERE user_id=e) = 'merchant', '572: active role should stay merchant';

  -- f: driver (+merchant) -> customer: the valid extra is untouched, no audit row, active role kept
  PERFORM public._admin_exec_role(o, f, 'customer', 'x572');
  ASSERT (SELECT count(*) FROM public.user_roles WHERE user_id=f AND role='merchant') = 1, '572: valid extra removed';
  ASSERT (SELECT role FROM public.user_active_role WHERE user_id=f) = 'merchant', '572: active role of valid extra removed';
  SELECT count(*) INTO n FROM public.activity_logs WHERE action='USER_ROLES_CLEARED_ON_ROLE_CHANGE' AND resource_id=f::text;
  ASSERT n = 0, '572: audit row for untouched extras';

  ASSERT NOT has_function_privilege('authenticated','public._admin_exec_role(uuid,uuid,text,text)','EXECUTE'), '572: authenticated exec';
END $$;
ROLLBACK;
