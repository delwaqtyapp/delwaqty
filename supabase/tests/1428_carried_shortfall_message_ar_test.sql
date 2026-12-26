-- 1428: the carried-shortfall refusal says why, in Arabic (#1532).
--
-- Failing-first by construction: on the pre-1428 body the refusal
-- carries no message_ar key at all, so section 1's exact-sentence
-- assertion fails there. After 1428 the refusal names the carried
-- debt and the two routes that close it (merchant remittance QR /
-- merchant confirmation), the code and settled flag are unchanged,
-- nothing moves, and section 2 proves an ordinary order's code still
-- settles - a splice that broke the settle would pass section 1.
-- Fixture shape follows the 1286 test. Everything rolls back.
BEGIN;

DO $$
DECLARE
  mo uuid := gen_random_uuid();          -- merchant owner
  du uuid := gen_random_uuid();          -- captain's user
  cu uuid := gen_random_uuid();          -- customer
  dr uuid := gen_random_uuid();          -- captain
  m1 uuid := gen_random_uuid();
  o_plain uuid := gen_random_uuid();
  o_carried uuid := gen_random_uuid();
  ob_plain uuid := gen_random_uuid();
  ob_settled uuid := gen_random_uuid();
  ob_carried uuid := gen_random_uuid();
  v jsonb; st text; used timestamptz;
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[mo,du,cu]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid', 'customer', '1428 fixture',
           '+2010928'||lpad((row_number() over ())::text,5,'0')
      FROM unnest(ARRAY[mo,du,cu]) x ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, status, is_open, delivery_fee, min_order,
                               latitude, longitude)
    VALUES (m1, mo, '1428 shop', 'active', true, 20, 20, 30.00000000, 31.00000000);
  INSERT INTO public.drivers(id, user_id, full_name, status, is_verified, is_active,
                             accepts_deliveries, service_types, max_delivery_distance_km,
                             max_weight_kg, current_latitude, current_longitude, location_updated_at)
    VALUES (dr, du, '1428 captain', 'approved', true, true, true, ARRAY['parcel']::text[],
            15, 20, 30.01000000, 31.01000000, now());

  UPDATE public.commission_rules SET is_active = false
   WHERE entity_type = 'account_type' AND entity_key IN ('merchant','driver');
  INSERT INTO public.commission_rules(entity_type, entity_key, rate, currency, effective_from, is_active)
    VALUES ('account_type','merchant',3,'EGP',CURRENT_DATE - 30,true),
           ('account_type','driver',7,'EGP',CURRENT_DATE - 30,true);

  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status,
                            payment_status, payment_method, subtotal, delivery_fee, total_amount,
                            delivery_code)
    VALUES (o_plain,   cu, m1, '1428 shop', dr, 'delivering', 'paid', 'cash', 100, 20, 120, '142801'),
           (o_carried, cu, m1, '1428 shop', dr, 'delivered',  'paid', 'cash', 100, 20, 120, '142802');

  INSERT INTO public.driver_obligations(id, driver_id, order_id, merchant_id, kind, amount,
                                        owed_to, due_at)
    VALUES (ob_plain, dr, o_plain, m1, 'goods', 100, 'merchant', now() + interval '2 hours');

  -- The carried shape 1256 creates: the shortfall carried as an open,
  -- marked row beside the settled original (1286 fixture order: the
  -- carry first, because 1289's closure constraint requires a
  -- shortfall to name the artefact that resolved it).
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

  -- ── 1. the refusal speaks Arabic, names the route, moves nothing ────
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.captain_confirm_delivery_code(o_carried, '142802');
  PERFORM set_config('role', 'none', true);
  ASSERT (v->>'ok')::boolean IS FALSE
     AND (v->>'code') = 'CARRIED_SHORTFALL_NOT_PAYABLE_BY_CODE'
     AND (v->>'settled')::boolean IS FALSE,
    '1428: the refusal shape changed, got ' || v::text;
  ASSERT (v->>'message_ar') =
    'فيه عجز مرحّل على الطلب ده من تسوية سابقة، وكود التسليم ما يقدرش يقفله. اقفل العجز الأول بمسح QR تحويل التاجر أو بتأكيد التاجر نفسه، وبعدها أكّد التسليم بالكود.',
    '1428: the refusal does not carry its Arabic sentence, got ' || coalesce(v->>'message_ar', '(no message_ar)');
  SELECT status INTO st FROM public.driver_obligations WHERE id = ob_carried;
  ASSERT st = 'open', '1428: the refusal settled the carried row, status ' || coalesce(st, 'null');
  SELECT delivery_code_used_at INTO used FROM public.orders WHERE id = o_carried;
  ASSERT used IS NULL, '1428: the refusal consumed the delivery code';

  -- ── 2. an ordinary order's code still settles ───────────────────────
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.captain_confirm_delivery_code(o_plain, '142801');
  PERFORM set_config('role', 'none', true);
  ASSERT COALESCE((v->>'ok')::boolean, false)
     AND COALESCE((v->>'settled')::boolean, false)
     AND (v->>'settled_amount')::numeric = 100,
    '1428: an ordinary order''s code must still settle in full, got ' || v::text;
  SELECT status INTO st FROM public.driver_obligations WHERE id = ob_plain;
  ASSERT st = 'settled', '1428: the ordinary obligation is ' || coalesce(st, 'null') || ' after the code';

  RAISE NOTICE '1428 test: all assertions passed';
END $$;

ROLLBACK;
