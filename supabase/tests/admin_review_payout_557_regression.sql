-- Run after migration 557. Everything is rolled back.
-- admin_review_payout and admin_list_payout_requests: the owner and an explicitly granted country admin pass
-- the gate; a country admin without FINANCIAL_SETTLEMENT_APPROVE, a regional
-- admin, a customer and an anonymous caller get FORBIDDEN. The gate runs
-- before any lookup, so a request id that does not exist returns
-- INVALID_STATE for callers that pass it and FORBIDDEN for the rest.
BEGIN;

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims', CASE WHEN u IS NULL THEN '' ELSE json_build_object('sub',u,'role','authenticated')::text END, true);
  PERFORM set_config('request.jwt.claim.sub', coalesce(u::text,''), true);
END $f$;

DO $$
DECLARE
  o  uuid := gen_random_uuid();   -- owner
  ca uuid := gen_random_uuid();   -- country admin, no grant
  cg uuid := gen_random_uuid();   -- country admin with the grant
  ra uuid := gen_random_uuid();   -- regional admin (child region) with the grant
  c1 uuid := gen_random_uuid();   -- customer
  root uuid := gen_random_uuid();
  child uuid := gen_random_uuid();
  nope uuid := gen_random_uuid();
  j jsonb;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (o,o::text||'@example.invalid'),(ca,ca::text||'@example.invalid'),
    (cg,cg::text||'@example.invalid'),(ra,ra::text||'@example.invalid'),
    (c1,c1::text||'@example.invalid');
  INSERT INTO public.users(id,email,role)
    SELECT id, email, 'customer' FROM auth.users WHERE id IN (o,ca,cg,ra,c1)
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = o;
  UPDATE public.users SET role = 'admin' WHERE id IN (ca,cg,ra);
  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active,created_by) VALUES
    (ca,o,true,o),(cg,o,true,o),(ra,o,true,o);
  INSERT INTO public.regions(id,code,type,name_ar,parent_region_id) VALUES
    (root,'T557-R','country','اختبار ٥٥٧',NULL),
    (child,'T557-C','city','اختبار ٥٥٧ ج',root);
  INSERT INTO public.admin_region_assignments(admin_id,region_id,created_by,scope) VALUES
    (ca,root,o,'descendants'),(cg,root,o,'descendants'),(ra,child,o,'descendants');
  INSERT INTO public.admin_permission_grants(admin_id,permission,granted_by) VALUES
    (cg,'FINANCIAL_SETTLEMENT_APPROVE',o),
    (ra,'FINANCIAL_SETTLEMENT_APPROVE',o);

  -- owner passes the gate
  PERFORM pg_temp.as_user(o);
  j := public.admin_review_payout(nope, true, NULL);
  IF j->>'code' <> 'INVALID_STATE' THEN RAISE EXCEPTION 'owner should pass the gate, got %', j; END IF;

  -- 1022: the gate is the owner now, so a granted country admin is refused
  -- too. The grant stays in the fixture on purpose: it proves the refusal is
  -- about who may approve, not about a missing permission code.
  PERFORM pg_temp.as_user(cg);
  j := public.admin_review_payout(nope, false, 'x');
  IF j->>'code' <> 'FORBIDDEN' THEN RAISE EXCEPTION '1022: a granted country admin must be refused, got %', j; END IF;

  -- country admin WITHOUT the grant is refused (approve and reject)
  PERFORM pg_temp.as_user(ca);
  j := public.admin_review_payout(nope, true, NULL);
  IF j->>'code' <> 'FORBIDDEN' THEN RAISE EXCEPTION 'country admin without grant must be refused, got %', j; END IF;
  j := public.admin_review_payout(nope, false, 'x');
  IF j->>'code' <> 'FORBIDDEN' THEN RAISE EXCEPTION 'reject without grant must be refused, got %', j; END IF;

  -- regional admin is refused even with the grant (not country level)
  PERFORM pg_temp.as_user(ra);
  j := public.admin_review_payout(nope, true, NULL);
  IF j->>'code' <> 'FORBIDDEN' THEN RAISE EXCEPTION 'regional admin must be refused, got %', j; END IF;

  -- customer and anonymous are refused
  PERFORM pg_temp.as_user(c1);
  j := public.admin_review_payout(nope, true, NULL);
  IF j->>'code' <> 'FORBIDDEN' THEN RAISE EXCEPTION 'customer must be refused, got %', j; END IF;
  PERFORM pg_temp.as_user(NULL);
  j := public.admin_review_payout(nope, true, NULL);
  IF j->>'code' <> 'FORBIDDEN' THEN RAISE EXCEPTION 'anonymous must be refused, got %', j; END IF;

  -- the list RPC follows the same gate
  PERFORM pg_temp.as_user(o);
  j := public.admin_list_payout_requests('pending', 5);
  IF (j->>'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION 'owner list should work, got %', j; END IF;
  PERFORM pg_temp.as_user(cg);
  j := public.admin_list_payout_requests('pending', 5);
  IF j->>'code' <> 'FORBIDDEN' THEN RAISE EXCEPTION '1022: a granted country admin must not list payouts, got %', j; END IF;
  PERFORM pg_temp.as_user(ca);
  j := public.admin_list_payout_requests('pending', 5);
  IF j->>'code' <> 'FORBIDDEN' THEN RAISE EXCEPTION 'list without grant must be refused, got %', j; END IF;
  PERFORM pg_temp.as_user(ra);
  j := public.admin_list_payout_requests('pending', 5);
  IF j->>'code' <> 'FORBIDDEN' THEN RAISE EXCEPTION 'regional admin list must be refused, got %', j; END IF;
  PERFORM pg_temp.as_user(c1);
  j := public.admin_list_payout_requests('pending', 5);
  IF j->>'code' <> 'FORBIDDEN' THEN RAISE EXCEPTION 'customer list must be refused, got %', j; END IF;

  -- 1022: this case used to prove that revoking the grant removed access. The
  -- grant no longer decides who may approve, so the refusal after the revoke
  -- no longer proves the revoke did it; it is kept as a guard that a revoked
  -- admin is not re-admitted by accident. The rule itself is asserted in
  -- supabase/tests/1022_admin_payout_owner_only_test.sql.
  DELETE FROM public.admin_permission_grants WHERE admin_id = cg AND permission = 'FINANCIAL_SETTLEMENT_APPROVE';
  PERFORM pg_temp.as_user(cg);
  j := public.admin_review_payout(nope, true, NULL);
  IF j->>'code' <> 'FORBIDDEN' THEN RAISE EXCEPTION 'revoked country admin must be refused, got %', j; END IF;
END
$$;

ROLLBACK;
