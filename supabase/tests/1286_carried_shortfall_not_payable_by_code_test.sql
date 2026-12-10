-- 1286: a carried shortfall is not payable by the delivery code.
--
-- The defect this proves: `captain_confirm_delivery_code` settles an order's open goods
-- obligation at its full amount, and 1256 leaves an open goods obligation on an order
-- whose delivery already happened - a shortfall the captain still owes. Settled by a
-- code, that debt is recorded as collected when nothing was collected.
--
-- Two facts are asserted, and the second matters as much as the first:
--   1. the code refuses the carried row, and the refusal is asserted BY NAME. A bare
--      error, a 42501 from a missing grant or a 42703 from a missing column would all
--      pass a looser test for the wrong reason.
--   2. an ordinary order's code still settles. A guard that refuses everything passes
--      the first assertion.
--
-- Everything rolls back.
BEGIN;

DO $$
DECLARE
  mo uuid := gen_random_uuid();          -- merchant owner
  du uuid := gen_random_uuid();          -- captain's user
  cu uuid := gen_random_uuid();          -- customer
  dr uuid := gen_random_uuid();          -- captain
  m1 uuid := gen_random_uuid();
  o_plain uuid := gen_random_uuid();     -- the ordinary order: the delivery created its obligation
  o_carried uuid := gen_random_uuid();   -- the delivered order whose shortfall was carried
  ob_plain uuid := gen_random_uuid();
  ob_settled uuid := gen_random_uuid();
  ob_carried uuid := gen_random_uuid();
  v jsonb; st text; n integer; used timestamptz;
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[mo,du,cu]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid', 'customer', '1286 fixture',
           '+2010928'||lpad((row_number() over ())::text,5,'0')
      FROM unnest(ARRAY[mo,du,cu]) x ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, status, is_open, delivery_fee, min_order,
                               latitude, longitude)
    VALUES (m1, mo, '1286 shop', 'active', true, 20, 20, 30.00000000, 31.00000000);
  INSERT INTO public.drivers(id, user_id, full_name, status, is_verified, is_active,
                             accepts_deliveries, service_types, max_delivery_distance_km,
                             max_weight_kg, current_latitude, current_longitude, location_updated_at)
    VALUES (dr, du, '1286 captain', 'approved', true, true, true, ARRAY['parcel']::text[],
            15, 20, 30.01000000, 31.01000000, now());

  -- own commission rules, so the ordinary settle has a rate to resolve and does not
  -- depend on what the database already holds (rolled back with the rest)
  UPDATE public.commission_rules SET is_active = false
   WHERE entity_type = 'account_type' AND entity_key IN ('merchant','driver');
  INSERT INTO public.commission_rules(entity_type, entity_key, rate, currency, effective_from, is_active)
    VALUES ('account_type','merchant',3,'EGP',CURRENT_DATE - 30,true),
           ('account_type','driver',7,'EGP',CURRENT_DATE - 30,true);

  -- two paid cash orders, each with a delivery code nobody has used
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status,
                            payment_status, payment_method, subtotal, delivery_fee, total_amount,
                            delivery_code)
    VALUES (o_plain,   cu, m1, '1286 shop', dr, 'delivering', 'paid', 'cash', 100, 20, 120, '128601'),
           (o_carried, cu, m1, '1286 shop', dr, 'delivered',  'paid', 'cash', 100, 20, 120, '128602');

  -- the ordinary order: one open goods obligation, unmarked, because the delivery made it
  INSERT INTO public.driver_obligations(id, driver_id, order_id, merchant_id, kind, amount,
                                        owed_to, due_at)
    VALUES (ob_plain, dr, o_plain, m1, 'goods', 100, 'merchant', now() + interval '2 hours');

  -- the carried order: the delivery's own obligation settled by the remittance QR path
  -- with a shortfall, and the shortfall carried as a second, open row - the shape 1256
  -- creates. Both rows exist for the same order, which is what the partial unique index
  -- on status = 'open' allows. The carry is written first because 1289's closure
  -- constraint requires a shortfall to name the artefact that resolved it, and this one
  -- was carried.
  INSERT INTO public.driver_obligations(id, driver_id, order_id, merchant_id, kind, amount,
                                        owed_to, due_at, carried_at)
    VALUES (ob_carried, dr, o_carried, m1, 'goods', 40, 'merchant', now() + interval '24 hours',
            now());
  INSERT INTO public.driver_obligations(id, driver_id, order_id, merchant_id, kind, amount,
                                        owed_to, due_at, status, settled_at, settled_via,
                                        actual_amount, settled_amount, shortfall,
                                        shortfall_resolution, shortfall_carry_id)
    VALUES (ob_settled, dr, o_carried, m1, 'goods', 100, 'merchant', now() - interval '2 hours',
            'settled', now(), 'stop_remittance', 60, 60, 40, 'carried', ob_carried);

  -- ── 1. the carried row is refused, by name, and nothing moves ─────────────
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.captain_confirm_delivery_code(o_carried, '128602');
  PERFORM set_config('role', 'none', true);
  ASSERT v IS NOT NULL, '1286: the delivery code raised instead of answering on a carried row';
  ASSERT (v->>'ok')::boolean IS FALSE,
    '1286: the delivery code accepted a carried shortfall, got '||v::text;
  ASSERT (v->>'code') = 'CARRIED_SHORTFALL_NOT_PAYABLE_BY_CODE',
    '1286: the refusal must name the carried shortfall, got '||coalesce(v->>'code','null');
  SELECT status INTO st FROM public.driver_obligations WHERE id = ob_carried;
  ASSERT st = 'open', '1286: the refusal settled the carried row, status '||coalesce(st,'null');
  SELECT delivery_code_used_at INTO used FROM public.orders WHERE id = o_carried;
  ASSERT used IS NULL,
    '1286: the refusal consumed the delivery code, used_at '||coalesce(used::text,'null');
  SELECT count(*) INTO n FROM public.driver_earnings WHERE order_id = o_carried;
  ASSERT n = 0, '1286: the refusal wrote '||n||' driver_earnings row(s) on the carried order';
  SELECT count(*) INTO n FROM public.driver_obligations
   WHERE order_id = o_carried AND status = 'open';
  ASSERT n = 1, '1286: the carried order has '||n||' open obligation(s) after the refusal, not 1';

  -- ── 2. an ordinary order's code still settles, for its full amount ────────
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.captain_confirm_delivery_code(o_plain, '128601');
  PERFORM set_config('role', 'none', true);
  ASSERT COALESCE((v->>'ok')::boolean, false),
    '1286: an ordinary order''s code must still settle, got '||v::text;
  ASSERT COALESCE((v->>'settled')::boolean, false),
    '1286: the ordinary order was not settled, got '||v::text;
  ASSERT (v->>'settled_amount')::numeric = 100,
    '1286: the ordinary order settled '||coalesce(v->>'settled_amount','null')||' not 100';
  SELECT status INTO st FROM public.driver_obligations WHERE id = ob_plain;
  ASSERT st = 'settled',
    '1286: the ordinary obligation is '||coalesce(st,'null')||' after the code';
  SELECT delivery_code_used_at INTO used FROM public.orders WHERE id = o_plain;
  ASSERT used IS NOT NULL, '1286: the ordinary order''s code was not consumed';

  RAISE NOTICE '1286 test: all assertions passed';
END $$;

ROLLBACK;
