-- Run after 734. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
BEGIN;
DO $$
DECLARE
  u_m uuid := gen_random_uuid(); -- merchant owner
  u_c uuid := gen_random_uuid(); -- customer
  u_s uuid := gen_random_uuid(); -- stranger
  m1 uuid;
  o1 uuid := gen_random_uuid();
  o2 uuid := gen_random_uuid();
  res jsonb;
BEGIN
  INSERT INTO auth.users(id, email) VALUES
    (u_m, 'z734.m@example.invalid'),
    (u_c, 'z734.c@example.invalid'),
    (u_s, 'z734.s@example.invalid');
  UPDATE public.users SET role = 'merchant', user_type = 'merchant', verification_status = 'approved' WHERE id = u_m;

  INSERT INTO public.merchants(owner_user_id, name, email, type, status, is_open)
    VALUES (u_m, 'z734 shop', 'z734.m@example.invalid', 'restaurant', 'active', true)
    RETURNING id INTO m1;

  INSERT INTO public.orders(id, user_id, merchant_id, status, payment_status, payment_method, subtotal, total_amount)
    VALUES
    (o1, u_c, m1, 'pending', 'pending', 'cash', 50, 50),
    (o2, u_c, m1, 'pending', 'pending', 'cash', 50, 50);

  PERFORM set_config('request.jwt.claim.sub', u_m::text, true);
  PERFORM set_config('role', 'authenticated', true);
  ASSERT NOT public.is_admin(), '734 fixture: merchant must not be admin';

  -- First confirm succeeds, the repeat is refused (was: silent ok:true).
  res := public.update_order_status(o1, 'confirmed');
  ASSERT (res->>'ok')::boolean AND (res->>'code') = 'OK', '734 a: first confirm must succeed';
  ASSERT (SELECT status FROM public.orders WHERE id = o1) = 'confirmed', '734 a: order must be confirmed';
  res := public.update_order_status(o1, 'confirmed');
  ASSERT (res->>'ok')::boolean = false AND (res->>'code') = 'ALREADY_IN_STATUS', '734 a: repeat confirm must get ALREADY_IN_STATUS';
  ASSERT (SELECT status FROM public.orders WHERE id = o1) = 'confirmed', '734 a: repeat confirm must not move the order';

  -- The valid next step still works, and repeats of it are refused too.
  res := public.update_order_status(o1, 'preparing');
  ASSERT (res->>'ok')::boolean, '734 b: preparing after confirm must succeed';
  res := public.update_order_status(o1, 'preparing');
  ASSERT (res->>'ok')::boolean = false AND (res->>'code') = 'ALREADY_IN_STATUS', '734 b: repeat preparing must get ALREADY_IN_STATUS';

  -- The RPC still validates transitions (a jump is refused, not silent).
  res := public.update_order_status(o2, 'ready');
  ASSERT (res->>'ok')::boolean = false AND (res->>'code') = 'INVALID_TRANSITION', '734 c: pending -> ready must get INVALID_TRANSITION';

  -- Guards are unchanged.
  PERFORM set_config('request.jwt.claim.sub', u_s::text, true);
  res := public.update_order_status(o1, 'ready');
  ASSERT (res->>'ok')::boolean = false AND (res->>'code') = 'FORBIDDEN', '734 d: stranger must get FORBIDDEN';
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM set_config('role', 'postgres', true);
  res := public.update_order_status(o1, 'ready');
  ASSERT (res->>'ok')::boolean = false AND (res->>'code') = 'UNAUTHENTICATED', '734 d: unauthenticated must get UNAUTHENTICATED';

  PERFORM set_config('request.jwt.claim.sub', '', true);
END $$;
ROLLBACK;
