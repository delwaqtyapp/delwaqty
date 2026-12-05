-- Run after migration 605. Everything is rolled back.
-- admin_list_withdrawal_requests: the owner and an explicitly granted
-- country admin pass the gate; a country admin without
-- FINANCIAL_SETTLEMENT_APPROVE, a customer and an anonymous caller get
-- FORBIDDEN. A pending fixture row is listed with its driver name and
-- review columns; status filters exclude it correctly.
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
  c1 uuid := gen_random_uuid();   -- customer
  du uuid := gen_random_uuid();   -- driver user
  dr uuid := gen_random_uuid();   -- driver row
  wr uuid := gen_random_uuid();   -- withdrawal request
  root uuid := gen_random_uuid();
  j jsonb;
  n integer;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (o,o::text||'@example.invalid'),(ca,ca::text||'@example.invalid'),
    (cg,cg::text||'@example.invalid'),(c1,c1::text||'@example.invalid'),
    (du,du::text||'@example.invalid');
  INSERT INTO public.users(id,email,role)
    SELECT id, email, 'customer' FROM auth.users WHERE id IN (o,ca,cg,c1,du)
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = o;
  UPDATE public.users SET role = 'admin' WHERE id IN (ca,cg);
  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active,created_by) VALUES
    (ca,o,true,o),(cg,o,true,o);
  INSERT INTO public.regions(id,code,type,name_ar,parent_region_id) VALUES
    (root,'T605-R','country','اختبار ٦٠٥',NULL);
  INSERT INTO public.admin_region_assignments(admin_id,region_id,created_by,scope) VALUES
    (ca,root,o,'descendants'),(cg,root,o,'descendants');
  INSERT INTO public.admin_permission_grants(admin_id,permission,granted_by) VALUES
    (cg,'FINANCIAL_SETTLEMENT_APPROVE',o);

  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active)
    VALUES (dr,du,'Fixture Driver','approved',true,true);
  INSERT INTO public.withdrawal_requests(id,driver_id,amount,status,method)
    VALUES (wr,dr,150.50,'pending','bank');

  -- anonymous caller is refused
  PERFORM pg_temp.as_user(NULL);
  j := public.admin_list_withdrawal_requests('pending', 50);
  IF j->>'code' <> 'FORBIDDEN' THEN RAISE EXCEPTION 'anon must be refused, got %', j; END IF;

  -- customer is refused
  PERFORM pg_temp.as_user(c1);
  j := public.admin_list_withdrawal_requests('pending', 50);
  IF j->>'code' <> 'FORBIDDEN' THEN RAISE EXCEPTION 'customer must be refused, got %', j; END IF;

  -- country admin WITHOUT the grant is refused
  PERFORM pg_temp.as_user(ca);
  j := public.admin_list_withdrawal_requests('pending', 50);
  IF j->>'code' <> 'FORBIDDEN' THEN RAISE EXCEPTION 'country admin without grant must be refused, got %', j; END IF;

  -- owner passes the gate; invalid status is rejected after the gate
  PERFORM pg_temp.as_user(o);
  j := public.admin_list_withdrawal_requests('bogus', 50);
  IF j->>'code' <> 'INVALID_STATUS' THEN RAISE EXCEPTION 'bad status must be INVALID_STATUS, got %', j; END IF;
  j := public.admin_list_withdrawal_requests('pending', 50);
  IF coalesce((j->>'ok')::boolean, false) IS NOT TRUE THEN RAISE EXCEPTION 'owner list must be ok, got %', j; END IF;
  SELECT count(*) INTO n FROM jsonb_array_elements(j->'requests') WHERE value->>'id' = wr::text;
  IF n <> 1 THEN RAISE EXCEPTION 'owner pending list must contain the fixture row, got %', j; END IF;

  -- granted country admin sees the fixture row with driver name and review columns
  PERFORM pg_temp.as_user(cg);
  j := public.admin_list_withdrawal_requests('pending', 50);
  IF coalesce((j->>'ok')::boolean, false) IS NOT TRUE THEN RAISE EXCEPTION 'granted admin list must be ok, got %', j; END IF;
  SELECT count(*) INTO n FROM jsonb_array_elements(j->'requests')
    WHERE value->>'id' = wr::text
      AND value->>'driver_name' = 'Fixture Driver'
      AND value->>'amount' = '150.50'
      AND value->>'method' = 'bank'
      AND value->>'status' = 'pending'
      AND value->>'reviewed_by' IS NULL
      AND value->>'paid_by' IS NULL;
  IF n <> 1 THEN RAISE EXCEPTION 'fixture row fields wrong, got %', j; END IF;

  -- status filters: approved excludes the pending row, all includes it
  j := public.admin_list_withdrawal_requests('approved', 50);
  SELECT count(*) INTO n FROM jsonb_array_elements(j->'requests') WHERE value->>'id' = wr::text;
  IF n <> 0 THEN RAISE EXCEPTION 'approved list must exclude the pending row, got %', j; END IF;
  j := public.admin_list_withdrawal_requests('all', 50);
  SELECT count(*) INTO n FROM jsonb_array_elements(j->'requests') WHERE value->>'id' = wr::text;
  IF n <> 1 THEN RAISE EXCEPTION 'all list must contain the fixture row, got %', j; END IF;
END
$$;

ROLLBACK;
