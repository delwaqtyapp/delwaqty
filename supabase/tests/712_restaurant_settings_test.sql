-- Run after 712. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
BEGIN;
DO $$
DECLARE
  u1 uuid := gen_random_uuid(); -- merchant owner
  u5 uuid := gen_random_uuid(); -- stranger, no merchant
  m1 uuid;
  res jsonb;
BEGIN
  INSERT INTO auth.users(id, email) VALUES
    (u1, 'z712.m@example.invalid'),
    (u5, 'z712.s@example.invalid');
  UPDATE public.users SET role = 'merchant', user_type = 'merchant', verification_status = 'approved' WHERE id = u1;

  INSERT INTO public.merchants(owner_user_id, name, email, type, status, is_open)
    VALUES (u1, 'z712 shop', 'z712.m@example.invalid', 'restaurant', 'active', true)
    RETURNING id INTO m1;

  PERFORM set_config('request.jwt.claim.sub', u1::text, true);
  PERFORM set_config('role', 'authenticated', true);
  ASSERT NOT public.is_admin(), '712 fixture: merchant must not be admin';

  -- No row yet: get answers the same default create_order sees (false).
  res := public.get_my_restaurant_settings();
  ASSERT (res->>'ok')::boolean AND (res->>'auto_accept_orders')::boolean IS FALSE,
    '712 a: no row yet must read as auto-accept off';

  -- Set on: get reads it back, and only one row exists.
  res := public.set_my_restaurant_settings(true);
  ASSERT (res->>'ok')::boolean AND (res->>'auto_accept_orders')::boolean IS TRUE,
    '712 b: set on must succeed';
  res := public.get_my_restaurant_settings();
  ASSERT (res->>'auto_accept_orders')::boolean IS TRUE,
    '712 b: get must read back on';
  ASSERT (SELECT count(*) FROM public.restaurant_settings WHERE merchant_id = m1) = 1,
    '712 b: exactly one settings row per merchant';

  -- Set off: upsert updates the same row, it does not add a second one.
  res := public.set_my_restaurant_settings(false);
  ASSERT (res->>'ok')::boolean AND (res->>'auto_accept_orders')::boolean IS FALSE,
    '712 c: set off must succeed';
  ASSERT (SELECT count(*) FROM public.restaurant_settings WHERE merchant_id = m1) = 1,
    '712 c: still exactly one row after the second set';
  res := public.get_my_restaurant_settings();
  ASSERT (res->>'auto_accept_orders')::boolean IS FALSE,
    '712 c: get must read back off';

  -- A second row for the same merchant cannot be inserted directly.
  BEGIN
    INSERT INTO public.restaurant_settings (merchant_id, auto_accept_orders)
      VALUES (m1, true);
    RAISE EXCEPTION '712 d: duplicate settings row must fail';
  EXCEPTION WHEN unique_violation THEN
    NULL; -- expected: the unique index holds
  END;

  -- NULL is not a setting.
  res := public.set_my_restaurant_settings(NULL);
  ASSERT (res->>'ok')::boolean = false AND (res->>'code') = 'INVALID_VALUE',
    '712 e: NULL must get INVALID_VALUE';

  -- A stranger with no merchant gets NO_MERCHANT and changes nothing.
  PERFORM set_config('request.jwt.claim.sub', u5::text, true);
  res := public.get_my_restaurant_settings();
  ASSERT (res->>'ok')::boolean = false AND (res->>'code') = 'NO_MERCHANT',
    '712 f: stranger get must get NO_MERCHANT';
  res := public.set_my_restaurant_settings(true);
  ASSERT (res->>'ok')::boolean = false AND (res->>'code') = 'NO_MERCHANT',
    '712 f: stranger set must get NO_MERCHANT';
  ASSERT (SELECT count(*) FROM public.restaurant_settings WHERE merchant_id = m1) = 1,
    '712 f: stranger must not add a row';

  -- Unauthenticated: no identity, no data.
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM set_config('role', 'postgres', true);
  res := public.get_my_restaurant_settings();
  ASSERT (res->>'ok')::boolean = false AND (res->>'code') = 'UNAUTHENTICATED',
    '712 g: unauthenticated get must get UNAUTHENTICATED';
  res := public.set_my_restaurant_settings(true);
  ASSERT (res->>'ok')::boolean = false AND (res->>'code') = 'UNAUTHENTICATED',
    '712 g: unauthenticated set must get UNAUTHENTICATED';

  PERFORM set_config('request.jwt.claim.sub', '', true);
END $$;
ROLLBACK;
