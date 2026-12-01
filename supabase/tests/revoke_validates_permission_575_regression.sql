-- Run after 575. Fixtures rolled back.
BEGIN;
DO $$
DECLARE
  o uuid := gen_random_uuid(); a uuid := gen_random_uuid(); ok boolean; sqlstate_seen text;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (o,o::text||'@x.invalid'),(a,a::text||'@x.invalid');
  UPDATE public.users SET role='owner' WHERE id=o;
  UPDATE public.users SET role='admin' WHERE id=a;
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active) VALUES (a, o, true);
  INSERT INTO public.admin_permission_grants(admin_id, permission) VALUES (a, 'ORDER_VIEW'), (a, 'MEMBER_MODERATE');

  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',o,'role','authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  ok := true;
  BEGIN
    PERFORM public.revoke_admin_permission(a, 'NO_SUCH_CODE');
  EXCEPTION WHEN OTHERS THEN ok := false; sqlstate_seen := SQLSTATE;
  END;
  ASSERT NOT ok, '575: invalid code accepted';
  ASSERT sqlstate_seen = '22023', format('575: invalid code refused with %s', sqlstate_seen);
  -- the valid-revoke path: only the named code goes
  PERFORM public.revoke_admin_permission(a, 'ORDER_VIEW');
  RESET ROLE;
  ASSERT NOT EXISTS (SELECT 1 FROM public.admin_permission_grants WHERE admin_id=a AND permission='ORDER_VIEW'), '575: valid revoke broke';
  ASSERT EXISTS (SELECT 1 FROM public.admin_permission_grants WHERE admin_id=a AND permission='MEMBER_MODERATE'), '575: revoke removed another grant';
END $$;
ROLLBACK;
