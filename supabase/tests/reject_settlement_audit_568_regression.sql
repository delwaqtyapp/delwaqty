-- Run after 568. Fixtures rolled back.
BEGIN;
DO $$
DECLARE
  o uuid := gen_random_uuid(); a uuid := gen_random_uuid(); b uuid := gen_random_uuid();
  s uuid := gen_random_uuid(); r jsonb; n int; st text;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (o,o::text||'@example.invalid'),(a,a::text||'@example.invalid'),(b,b::text||'@example.invalid');
  UPDATE public.users SET role='owner' WHERE id=o;
  UPDATE public.users SET role='admin' WHERE id=a;
  INSERT INTO public.platform_settlements(id, admin_id, amount, status) VALUES (s, a, 250, 'pending');

  -- a non-owner is refused and leaves no audit row
  PERFORM set_config('request.jwt.claim.sub', a::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',a,'role','authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  r := public.reject_settlement_request(s, 'no');
  ASSERT r->>'code' = 'FORBIDDEN', format('568: non-owner got %s', r);
  RESET ROLE;
  SELECT count(*) INTO n FROM public.activity_logs WHERE action='SETTLEMENT_REJECTED' AND resource_id = s::text;
  ASSERT n = 0, '568: audit row written for a refused call';

  -- the owner rejects: row updated and audited once, with the reason
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',o,'role','authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  r := public.reject_settlement_request(s, 'zz568 reason');
  ASSERT (r->>'ok')::boolean, format('568: owner reject failed %s', r);
  RESET ROLE;
  SELECT status INTO st FROM public.platform_settlements WHERE id = s;
  ASSERT st = 'rejected', '568: status not rejected';
  SELECT count(*) INTO n FROM public.activity_logs
   WHERE action='SETTLEMENT_REJECTED' AND resource='platform_settlements'
     AND resource_id = s::text AND user_id = o::text
     AND details->>'reason' = 'zz568 reason' AND details->>'admin' = a::text;
  ASSERT n = 1, format('568: expected one audit row, got %s', n);

  -- a repeat is ALREADY_PROCESSED and adds no second audit row
  SET LOCAL ROLE authenticated;
  r := public.reject_settlement_request(s, 'again');
  ASSERT r->>'code' = 'ALREADY_PROCESSED', format('568: repeat got %s', r);
  RESET ROLE;
  SELECT count(*) INTO n FROM public.activity_logs WHERE action='SETTLEMENT_REJECTED' AND resource_id = s::text;
  ASSERT n = 1, '568: repeat wrote a second audit row';
END $$;
ROLLBACK;
