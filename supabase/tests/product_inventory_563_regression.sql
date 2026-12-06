-- Run after 563. Fixtures rolled back.
BEGIN;
DO $$
DECLARE
  o uuid := gen_random_uuid(); s uuid := gen_random_uuid(); c uuid := gen_random_uuid();
  m uuid := gen_random_uuid(); p uuid := gen_random_uuid(); n int;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (o,o::text||'@example.invalid'),(s,s::text||'@example.invalid'),(c,c::text||'@example.invalid');
  INSERT INTO public.merchants(id, owner_user_id, name, status,latitude,longitude) VALUES (m, o, 'zz563', 'active',30.0444,31.2357);
  INSERT INTO public.products(id, merchant_id, name, price) VALUES (p, m, 'zz563', 5);
  INSERT INTO public.product_inventory(product_id, merchant_id, stock_quantity)
    VALUES (p, m, 7) ON CONFLICT (product_id) DO UPDATE SET stock_quantity = 7;
  INSERT INTO public.merchant_staff(merchant_id, user_id, username, full_name, role, is_active)
    VALUES (m, s, 'zz563', 'zz563', 'branch_manager', true);

  -- a customer sees nothing
  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM public.product_inventory WHERE merchant_id = m;
  ASSERT n = 0, '563: customer reads inventory';
  RESET ROLE;
  -- owner and active staff read it
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',o,'role','authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM public.product_inventory WHERE merchant_id = m;
  ASSERT n = 1, '563: owner cannot read own inventory';
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub', s::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',s,'role','authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM public.product_inventory WHERE merchant_id = m;
  ASSERT n = 1, '563: active staff cannot read inventory';
  RESET ROLE;
  -- a deactivated staff member loses it
  UPDATE public.merchant_staff SET is_active = false WHERE user_id = s;
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM public.product_inventory WHERE merchant_id = m;
  ASSERT n = 0, '563: inactive staff reads inventory';
  RESET ROLE;
  -- anon sees nothing
  SET LOCAL ROLE anon;
  PERFORM set_config('request.jwt.claim.sub', '', true);
  SELECT count(*) INTO n FROM public.product_inventory;
  ASSERT n = 0, '563: anon reads inventory';
  RESET ROLE;
END $$;
ROLLBACK;
