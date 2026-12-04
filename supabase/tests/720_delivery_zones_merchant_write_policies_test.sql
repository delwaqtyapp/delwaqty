-- Run after 720. Fixtures rolled back.
-- Verifies:
--   A. the three merchant write policies exist with the pinned shape
--      (cmd + authenticated role + _is_merchant_owner_only(merchant_id)),
--      and the two public SELECT policies survive untouched;
--   B. the owning merchant can INSERT / UPDATE / DELETE their own zone
--      as an authenticated client (the R4-M03 403 is gone);
--   C. another merchant's owner CANNOT insert a zone for the first
--      merchant, and CANNOT update or delete the first merchant's zone
--      (0 rows touched, row unchanged);
--   D. a plain customer CANNOT insert a zone for any merchant;
--   E. public SELECT still works (anon reads the table through the
--      baseline policies).
--
-- The role switch below is the 672 pattern: set_config jwt sub + claims
-- + role 'authenticated' makes auth.uid() the fixture user, so the RLS
-- policies evaluate exactly as they do for a real client.
BEGIN;

DO $$
DECLARE
  own_u    uuid := gen_random_uuid();
  other_u  uuid := gen_random_uuid();
  cust     uuid := gen_random_uuid();
  m_own    uuid := gen_random_uuid();
  m_other  uuid := gen_random_uuid();
  v_zone   uuid;
  v_err    text;
  v_n      int;
  v_name   text;
BEGIN
  INSERT INTO auth.users(id,email)
    SELECT z, z::text||'@x.invalid' FROM unnest(ARRAY[own_u,other_u,cust]) z;
  INSERT INTO public.users(id,email,role)
    SELECT z, z::text||'@x.invalid','customer' FROM unnest(ARRAY[own_u,other_u,cust]) z
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role='owner' WHERE id IN (own_u, other_u);

  INSERT INTO public.merchants(id,owner_user_id,name,status,is_open,latitude,longitude) VALUES
    (m_own, own_u, 'zz720 own', 'active', true, 30.04440000, 31.23570000),
    (m_other, other_u, 'zz720 other', 'active', true, 30.04440000, 31.23570000);

  -- A: the policies are the pinned shape
  ASSERT (SELECT count(*) FROM pg_policies
           WHERE schemaname = 'public' AND tablename = 'delivery_zones') = 5,
    '720: expected 5 delivery_zones policies after apply';
  ASSERT EXISTS (SELECT 1 FROM pg_policies
                  WHERE schemaname = 'public' AND tablename = 'delivery_zones'
                    AND policyname = 'delivery_zones_insert_merchant'
                    AND cmd = 'INSERT' AND roles = '{authenticated}'
                    AND position('_is_merchant_owner_only(merchant_id)' in coalesce(with_check, '')) > 0),
    '720: insert policy is not the pinned shape';
  ASSERT EXISTS (SELECT 1 FROM pg_policies
                  WHERE schemaname = 'public' AND tablename = 'delivery_zones'
                    AND policyname = 'delivery_zones_update_merchant'
                    AND cmd = 'UPDATE' AND roles = '{authenticated}'
                    AND position('_is_merchant_owner_only(merchant_id)' in coalesce(qual, '')) > 0),
    '720: update policy is not the pinned shape';
  ASSERT EXISTS (SELECT 1 FROM pg_policies
                  WHERE schemaname = 'public' AND tablename = 'delivery_zones'
                    AND policyname = 'delivery_zones_delete_merchant'
                    AND cmd = 'DELETE' AND roles = '{authenticated}'
                    AND position('_is_merchant_owner_only(merchant_id)' in coalesce(qual, '')) > 0),
    '720: delete policy is not the pinned shape';
  ASSERT EXISTS (SELECT 1 FROM pg_policies
                  WHERE schemaname = 'public' AND tablename = 'delivery_zones'
                    AND policyname = 'delivery_zones_select_public' AND cmd = 'SELECT'),
    '720: the public SELECT policy is gone';
  ASSERT EXISTS (SELECT 1 FROM pg_policies
                  WHERE schemaname = 'public' AND tablename = 'delivery_zones'
                    AND policyname = 'dz_view' AND cmd = 'SELECT'),
    '720: dz_view is gone';

  -- B: the owner writes their own zone
  PERFORM set_config('request.jwt.claim.sub', own_u::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',own_u,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  INSERT INTO public.delivery_zones(merchant_id,name,radius_km,delivery_fee,minimum_order,estimated_minutes,is_active)
    VALUES (m_own,'zz720 zone',5.50,10.00,50.00,30,true)
    RETURNING id INTO v_zone;
  ASSERT v_zone IS NOT NULL, '720: the owner insert returned no id';
  UPDATE public.delivery_zones SET name = 'zz720 zone renamed' WHERE id = v_zone;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  ASSERT v_n = 1, format('720: the owner update touched %s rows (expected 1)', v_n);
  PERFORM set_config('role','none',true);
  SELECT name INTO v_name FROM public.delivery_zones WHERE id = v_zone;
  ASSERT v_name = 'zz720 zone renamed', '720: the owner update did not stick';

  -- C1: the other merchant cannot insert for the first merchant
  PERFORM set_config('request.jwt.claim.sub', other_u::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',other_u,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  v_err := null;
  BEGIN
    INSERT INTO public.delivery_zones(merchant_id,name,radius_km)
      VALUES (m_own,'zz720 hostile',5.00);
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err IS NOT NULL AND position('row-level security' in v_err) > 0,
    format('720: a foreign insert was not refused by RLS (%s)', coalesce(v_err,'<no error>'));

  -- C2: the other merchant cannot update or delete the first merchant's zone
  UPDATE public.delivery_zones SET name = 'zz720 hostile rename' WHERE id = v_zone;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  ASSERT v_n = 0, format('720: a foreign update touched %s rows (expected 0)', v_n);
  DELETE FROM public.delivery_zones WHERE id = v_zone;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  ASSERT v_n = 0, format('720: a foreign delete touched %s rows (expected 0)', v_n);
  PERFORM set_config('role','none',true);
  SELECT name INTO v_name FROM public.delivery_zones WHERE id = v_zone;
  ASSERT v_name = 'zz720 zone renamed', '720: a foreign write changed the row';

  -- D: a plain customer cannot insert a zone for any merchant
  PERFORM set_config('request.jwt.claim.sub', cust::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',cust,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  v_err := null;
  BEGIN
    INSERT INTO public.delivery_zones(merchant_id,name,radius_km)
      VALUES (m_own,'zz720 customer',5.00);
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err IS NOT NULL AND position('row-level security' in v_err) > 0,
    format('720: a customer insert was not refused by RLS (%s)', coalesce(v_err,'<no error>'));
  PERFORM set_config('role','none',true);

  -- E: public SELECT still works
  PERFORM set_config('role','anon',true);
  SELECT count(*) INTO v_n FROM public.delivery_zones;
  ASSERT v_n >= 1, '720: anon cannot read delivery_zones any more';
  PERFORM set_config('role','none',true);

  -- B (end): the owner deletes their own zone
  PERFORM set_config('request.jwt.claim.sub', own_u::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',own_u,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  DELETE FROM public.delivery_zones WHERE id = v_zone;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  ASSERT v_n = 1, format('720: the owner delete touched %s rows (expected 1)', v_n);
  PERFORM set_config('role','none',true);
  ASSERT NOT EXISTS (SELECT 1 FROM public.delivery_zones WHERE id = v_zone),
    '720: the owner delete did not remove the row';
END $$;

ROLLBACK;
