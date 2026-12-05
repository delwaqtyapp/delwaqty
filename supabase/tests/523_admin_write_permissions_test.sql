-- Run after migration 523. Every fixture and resulting row is rolled back.
-- A country-scope admin with no MERCHANT_EDIT grant (view-only) cannot delete
-- products, merchants or reviews and cannot feature products; with the grant
-- they can. Unknown and real ids answer the same way for callers without the
-- permission (no existence oracle). create_order caps the order note.
BEGIN;
DO $$
DECLARE
  ow uuid := gen_random_uuid();
  ad uuid := gen_random_uuid();
  cu uuid := gen_random_uuid();
  mu uuid := gen_random_uuid();
  mid uuid := gen_random_uuid();
  pid uuid := gen_random_uuid();
  root uuid;
  v_err text;
  v_a jsonb;
  v_b jsonb;
  v_ok boolean;
BEGIN
  SELECT id INTO root FROM public.regions WHERE parent_region_id IS NULL ORDER BY created_at LIMIT 1;
  IF root IS NULL THEN RAISE EXCEPTION 'no root region'; END IF;
  INSERT INTO auth.users(id,email) VALUES
    (ow,ow::text||'@example.invalid'),(ad,ad::text||'@example.invalid'),
    (cu,cu::text||'@example.invalid'),(mu,mu::text||'@example.invalid');
  INSERT INTO public.users(id,email) VALUES
    (ow,ow::text||'@example.invalid'),(ad,ad::text||'@example.invalid'),
    (cu,cu::text||'@example.invalid'),(mu,mu::text||'@example.invalid')
    ON CONFLICT(id) DO NOTHING;
  UPDATE public.users SET role = 'admin' WHERE id = ad;
  UPDATE public.users SET role = 'owner' WHERE id = ow;
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active) VALUES (ad, ow, true);
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope) VALUES (ad, root, 'descendants');
  INSERT INTO public.merchants(id, owner_user_id, name, status) VALUES (mid, mu, 'Fixture Merchant', 'active');
  INSERT INTO public.products(id, merchant_id, name, price) VALUES (pid, mid, 'Fixture Product', 5);

  -- view-only admin: every write is refused
  PERFORM set_config('role','none',true);
  PERFORM set_config('request.jwt.claim.sub', ad::text, true);
  PERFORM set_config('role','authenticated',true);
  v_err := NULL;
  BEGIN PERFORM public.admin_delete_product(pid); EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS NULL THEN RAISE EXCEPTION 'view-only admin deleted a product'; END IF;
  v_err := NULL;
  BEGIN PERFORM public.admin_delete_merchant(mid); EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS NULL THEN RAISE EXCEPTION 'view-only admin deleted a merchant'; END IF;
  v_err := NULL;
  BEGIN PERFORM public.admin_delete_merchant_review(gen_random_uuid()); EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS NULL THEN RAISE EXCEPTION 'view-only admin deleted a merchant review'; END IF;
  v_err := NULL;
  BEGIN PERFORM public.admin_delete_service_review(gen_random_uuid()); EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS NULL THEN RAISE EXCEPTION 'view-only admin deleted a service review'; END IF;
  v_a := public.admin_set_product_featured(pid, true);
  IF v_a->>'code' IS DISTINCT FROM 'FORBIDDEN' THEN RAISE EXCEPTION 'view-only admin featured a product: %', v_a; END IF;

  -- no existence oracle: real and unknown ids answer the same for a customer and a view-only admin
  PERFORM set_config('role','none',true);
  PERFORM set_config('request.jwt.claim.sub', cu::text, true);
  PERFORM set_config('role','authenticated',true);
  v_a := public.admin_set_product_featured(pid, true);
  v_b := public.admin_set_product_featured(gen_random_uuid(), true);
  IF v_a IS DISTINCT FROM v_b OR v_a->>'code' IS DISTINCT FROM 'FORBIDDEN' THEN RAISE EXCEPTION 'featured existence oracle: % vs %', v_a, v_b; END IF;
  PERFORM set_config('role','none',true);
  PERFORM set_config('request.jwt.claim.sub', ad::text, true);
  PERFORM set_config('role','authenticated',true);
  v_b := public.admin_set_product_featured(gen_random_uuid(), true);
  IF v_b->>'code' IS DISTINCT FROM 'FORBIDDEN' THEN RAISE EXCEPTION 'view-only admin sees NOT_FOUND: %', v_b; END IF;

  -- granted admin: allowed
  PERFORM set_config('role','none',true);
  INSERT INTO public.admin_permission_grants(admin_id, permission) VALUES (ad, 'MERCHANT_EDIT');
  PERFORM set_config('request.jwt.claim.sub', ad::text, true);
  PERFORM set_config('role','authenticated',true);
  v_a := public.admin_set_product_featured(pid, true);
  IF NOT (v_a->>'ok')::boolean THEN RAISE EXCEPTION 'granted admin could not feature: %', v_a; END IF;
  v_ok := public.admin_delete_product(pid);
  IF NOT v_ok THEN RAISE EXCEPTION 'granted admin could not delete product'; END IF;
  v_ok := public.admin_delete_merchant(mid);
  IF NOT v_ok THEN RAISE EXCEPTION 'granted admin could not delete merchant'; END IF;

  -- order note cap is in the live body
  PERFORM set_config('role','none',true);
  -- 783 split create_order into a wrapper and _create_order_impl; the cap lives
  -- in the implementation, so read whichever one exists.
  IF position('left(p_special_instructions, 500)' IN pg_get_functiondef(COALESCE(
       to_regprocedure('public._create_order_impl(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)'),
       'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)'::regprocedure))) = 0 THEN
    RAISE EXCEPTION 'create_order note is not capped';
  END IF;
END;
$$;
ROLLBACK;
