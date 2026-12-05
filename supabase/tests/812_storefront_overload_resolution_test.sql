-- Run after 812. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
--
-- The merchant storefront save names only the arguments both overloads shared.
-- With both functions present the server could not choose between them and the
-- save failed before the 479 guard ran; after 812 exactly one candidate is
-- left, so the same call resolves.
BEGIN;
DO $$
DECLARE
  u uuid := gen_random_uuid(); m uuid; t uuid;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (u, 'z812.m@example.invalid');
  UPDATE public.users SET role = 'merchant', user_type = 'merchant', verification_status = 'approved' WHERE id = u;
  INSERT INTO public.merchants(owner_user_id, name, email, type, status, is_open, delivery_fee, min_order, delivery_time_min, rating)
    VALUES (u, 'z812 shop', 'z812.m@example.invalid', 'restaurant', 'active', true, 15, 50, 30, 5.0) RETURNING id INTO m;
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
  PERFORM set_config('role', 'authenticated', true);
  ASSERT NOT public.is_admin(), '812 fixture: merchant must not be admin';

  ASSERT (SELECT count(*) FROM pg_proc p
           WHERE p.pronamespace = 'public'::regnamespace
             AND p.proname = 'update_my_storefront') = 1,
    '812 a: exactly one update_my_storefront overload may remain';

  -- The storefront save's own shape: shared arguments only, no p_is_open, no p_type.
  t := public.update_my_storefront(
         p_name := 'z812 renamed', p_description := 'd', p_address := 'a',
         p_latitude := 30.1, p_longitude := 31.2);
  ASSERT t = m, '812 b: a save naming only the shared arguments must resolve';

  -- The admin-managed values were not in the call and must be untouched.
  PERFORM set_config('role', 'postgres', true);
  ASSERT (SELECT name = 'z812 renamed' AND delivery_fee = 15 AND min_order = 50
                 AND delivery_time_min = 30 AND type = 'restaurant'
            FROM public.merchants WHERE id = m),
    '812 c: the save must land, and the guarded values must stay as they were';

  -- A call that names a 13-argument-only parameter still reaches the same function.
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
  PERFORM set_config('role', 'authenticated', true);
  t := public.update_my_storefront(p_name := 'z812 again', p_is_open := true);
  ASSERT t = m, '812 d: the p_is_open call shape must still resolve';
  PERFORM set_config('request.jwt.claim.sub', '', true);
END $$;
ROLLBACK;
