-- Run after 731. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
BEGIN;
DO $$
DECLARE
  u1 uuid := gen_random_uuid(); -- merchant owner
  u5 uuid := gen_random_uuid(); -- stranger, no merchant
  m1 uuid;
  res jsonb;
BEGIN
  INSERT INTO auth.users(id, email) VALUES
    (u1, 'z731.m@example.invalid'),
    (u5, 'z731.s@example.invalid');
  UPDATE public.users SET role = 'merchant', user_type = 'merchant', verification_status = 'approved' WHERE id = u1;

  INSERT INTO public.merchants(owner_user_id, name, email, type, status, is_open, logo_url, cover_url)
    VALUES (u1, 'z731 shop', 'z731.m@example.invalid', 'restaurant', 'active', true,
            'https://example.invalid/logo.png', 'https://example.invalid/cover.png')
    RETURNING id INTO m1;

  PERFORM set_config('request.jwt.claim.sub', u1::text, true);
  PERFORM set_config('role', 'authenticated', true);
  ASSERT NOT public.is_admin(), '731 fixture: merchant must not be admin';

  -- A stranger with no merchant gets NO_MERCHANT and nothing changes.
  PERFORM set_config('request.jwt.claim.sub', u5::text, true);
  res := public.clear_my_storefront_image('logo');
  ASSERT (res->>'ok')::boolean = false AND (res->>'code') = 'NO_MERCHANT', '731 a: stranger must get NO_MERCHANT';
  -- 731: role authenticated has no SELECT grant on merchants by design
  -- (reads go through SECURITY DEFINER RPCs), so the state checks below
  -- run as postgres; the RPC calls stay as the merchant.
  PERFORM set_config('role', 'postgres', true);
  ASSERT EXISTS (SELECT 1 FROM public.merchants WHERE id = m1 AND logo_url IS NOT NULL AND cover_url IS NOT NULL),
    '731 a: stranger must not clear anything';
  PERFORM set_config('role', 'authenticated', true);

  PERFORM set_config('request.jwt.claim.sub', u1::text, true);

  -- Invalid kind is refused, nothing changes.
  res := public.clear_my_storefront_image('banner');
  ASSERT (res->>'ok')::boolean = false AND (res->>'code') = 'INVALID_KIND', '731 b: bad kind must get INVALID_KIND';
  PERFORM set_config('role', 'postgres', true);
  ASSERT EXISTS (SELECT 1 FROM public.merchants WHERE id = m1 AND logo_url IS NOT NULL),
    '731 b: bad kind must not clear the logo';
  PERFORM set_config('role', 'authenticated', true);

  -- Clearing the logo clears only the logo.
  res := public.clear_my_storefront_image('logo');
  ASSERT (res->>'ok')::boolean, '731 c: logo clear must succeed';
  PERFORM set_config('role', 'postgres', true);
  ASSERT (SELECT logo_url IS NULL AND cover_url IS NOT NULL FROM public.merchants WHERE id = m1),
    '731 c: logo must be NULL and cover kept';
  PERFORM set_config('role', 'authenticated', true);

  -- Clearing again is a no-op success (idempotent).
  res := public.clear_my_storefront_image('logo');
  ASSERT (res->>'ok')::boolean, '731 d: repeat logo clear must succeed';
  PERFORM set_config('role', 'postgres', true);
  ASSERT (SELECT logo_url IS NULL FROM public.merchants WHERE id = m1),
    '731 d: logo must stay NULL';
  PERFORM set_config('role', 'authenticated', true);

  -- Clearing the cover clears only the cover.
  res := public.clear_my_storefront_image('cover');
  ASSERT (res->>'ok')::boolean, '731 e: cover clear must succeed';
  PERFORM set_config('role', 'postgres', true);
  ASSERT (SELECT cover_url IS NULL FROM public.merchants WHERE id = m1),
    '731 e: cover must be NULL';
  PERFORM set_config('role', 'authenticated', true);

  -- Unauthenticated: no identity, no data.
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM set_config('role', 'postgres', true);
  res := public.clear_my_storefront_image('logo');
  ASSERT (res->>'ok')::boolean = false AND (res->>'code') = 'UNAUTHENTICATED', '731 f: unauthenticated must get UNAUTHENTICATED';

  PERFORM set_config('request.jwt.claim.sub', '', true);
END $$;
ROLLBACK;
