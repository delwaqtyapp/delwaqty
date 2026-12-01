-- Run after 561. Fixtures rolled back.
BEGIN;
DO $$
DECLARE
  o uuid := gen_random_uuid(); a uuid := gen_random_uuid(); b uuid := gen_random_uuid();
  ok boolean;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (o,o::text||'@example.invalid'),(a,a::text||'@example.invalid'),(b,b::text||'@example.invalid');
  UPDATE public.users SET role='owner' WHERE id=o;
  UPDATE public.users SET role='admin' WHERE id=a;
  INSERT INTO public.financial_permissions(user_id, permission, granted_by)
    VALUES (a, 'manage_receiving_accounts', o);

  -- backend (no JWT): old behaviour
  PERFORM set_config('request.jwt.claim.sub', '', true);
  ASSERT public.has_financial_permission(a, 'manage_receiving_accounts'), '561: backend lookup broke';
  ASSERT public.has_financial_permission(o, 'anything'), '561: backend owner lookup broke';

  -- self call keeps working
  PERFORM set_config('request.jwt.claim.sub', a::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',a,'role','authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  ASSERT public.has_financial_permission(a, 'manage_receiving_accounts'), '561: self call broke';
  ASSERT NOT public.has_financial_permission(a, 'other'), '561: self call overgrants';
  -- asking about someone else: FALSE, even for the real owner id
  ASSERT NOT public.has_financial_permission(o, 'x'), '561: leaked owner identity';
  ASSERT NOT public.has_financial_permission(b, 'x'), '561: cross lookup not false';
  RESET ROLE;

  -- a plain user cannot probe an admin's grant
  PERFORM set_config('request.jwt.claim.sub', b::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',b,'role','authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  ASSERT NOT public.has_financial_permission(a, 'manage_receiving_accounts'), '561: grant enumeration still works';
  RESET ROLE;

  -- the owner may ask about anyone
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',o,'role','authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  ASSERT public.has_financial_permission(a, 'manage_receiving_accounts'), '561: owner cross lookup broke';
  ASSERT NOT public.has_financial_permission(b, 'x'), '561: owner cross lookup overgrants';
  -- get_commission_rate is no longer callable by clients
  BEGIN
    PERFORM public.get_commission_rate('driver', NULL, a);
    RAISE EXCEPTION 'ZZ561' USING ERRCODE = 'ZZ561';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  RESET ROLE;
  SET LOCAL ROLE anon;
  BEGIN
    PERFORM public.get_commission_rate('driver', NULL, a);
    RAISE EXCEPTION 'ZZ561' USING ERRCODE = 'ZZ561';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  RESET ROLE;
  -- definer path still works for the backend
  PERFORM public.get_commission_rate('driver', NULL, a);
END $$;
ROLLBACK;
