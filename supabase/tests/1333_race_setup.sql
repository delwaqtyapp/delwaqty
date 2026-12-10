-- Committed fixtures for the two-session 1333 lock-order race. Not a test: it asserts nothing and it
-- is meaningless on its own. The driver is supabase/harness/1333_lock_order_race.sh, and the teardown
-- beside it removes every row this file creates.
--
-- Fixed ids, because the winner, the loser and the teardown are three processes and none of them can
-- read a value the setup generated. The ids are 1333-prefixed so a stray row is identifiable by eye.
--
-- The admin (…0003) holds FINANCIAL_SETTLEMENT_APPROVE in region …0001, which is what
-- admin_settle_for_shop requires; the merchant's owner sits in the same region so _merchant_region()
-- resolves. Everything is a plain insert rather than a sweep, because a sweep would introduce the
-- very timing this harness is measuring.
INSERT INTO public.regions(id, code, type, name_ar)
  VALUES ('13330000-0000-0000-0000-000000000001', 'TEST-1333-RACE', 'governorate', 'منطقة سباق 1333')
  ON CONFLICT (id) DO NOTHING;

INSERT INTO auth.users(id, email)
  SELECT z, z::text || '@example.invalid' FROM unnest(ARRAY[
    '13330000-0000-0000-0000-000000000002'::uuid, -- owner
    '13330000-0000-0000-0000-000000000003'::uuid, -- admin who settles
    '13330000-0000-0000-0000-000000000004'::uuid, -- merchant's user
    '13330000-0000-0000-0000-000000000005'::uuid, -- captain's user
    '13330000-0000-0000-0000-00000000000b'::uuid  -- customer
  ]) z;

INSERT INTO public.users(id, email, role, full_name, phone, region_id)
  VALUES
    ('13330000-0000-0000-0000-000000000002', '13330000-0000-0000-0000-000000000002@example.invalid', 'owner',    'R1333 Owner',   '+201060413300', NULL),
    ('13330000-0000-0000-0000-000000000003', '13330000-0000-0000-0000-000000000003@example.invalid', 'admin',    'R1333 Admin',   '+201060413301', '13330000-0000-0000-0000-000000000001'),
    ('13330000-0000-0000-0000-000000000004', '13330000-0000-0000-0000-000000000004@example.invalid', 'merchant', 'R1333 Merchant','+201060413302', '13330000-0000-0000-0000-000000000001'),
    ('13330000-0000-0000-0000-000000000005', '13330000-0000-0000-0000-000000000005@example.invalid', 'driver',   'R1333 Captain', '+201060413303', '13330000-0000-0000-0000-000000000001'),
    ('13330000-0000-0000-0000-00000000000b', '13330000-0000-0000-0000-00000000000b@example.invalid', 'customer', 'R1333 Customer','+201060413304', NULL)
  ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, full_name = EXCLUDED.full_name,
                                region_id = EXCLUDED.region_id;

INSERT INTO public.admin_management(admin_id, supervisor_id, is_active)
  VALUES ('13330000-0000-0000-0000-000000000003', '13330000-0000-0000-0000-000000000002', true);
INSERT INTO public.admin_region_assignments(admin_id, region_id, scope)
  VALUES ('13330000-0000-0000-0000-000000000003', '13330000-0000-0000-0000-000000000001', 'self');
INSERT INTO public.admin_permission_grants(admin_id, permission, granted_by, region_id)
  VALUES ('13330000-0000-0000-0000-000000000003', 'FINANCIAL_SETTLEMENT_APPROVE',
          '13330000-0000-0000-0000-000000000002', '13330000-0000-0000-0000-000000000001');

INSERT INTO public.merchants(id, owner_user_id, name, status, delivery_fee, latitude, longitude)
  VALUES ('13330000-0000-0000-0000-000000000006', '13330000-0000-0000-0000-000000000004',
          'R1333 Shop', 'active', 20, 30.0, 31.0);
INSERT INTO public.drivers(id, user_id, full_name, status, is_verified, is_active, accepts_deliveries)
  VALUES ('13330000-0000-0000-0000-000000000007', '13330000-0000-0000-0000-000000000005',
          'R1333 Captain', 'online', true, true, true);
INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, subtotal, delivery_fee, discount,
                          total_amount, payment_method, delivery_latitude, delivery_longitude)
  VALUES ('13330000-0000-0000-0000-000000000008', '13330000-0000-0000-0000-00000000000b',
          '13330000-0000-0000-0000-000000000006', '13330000-0000-0000-0000-000000000007',
          'delivered', 100, 20, 0, 120, 'cash', 30.1, 31.1);
INSERT INTO public.driver_obligations(id, driver_id, merchant_id, order_id, kind, amount, currency,
                                      owed_to, status, due_at)
  VALUES ('13330000-0000-0000-0000-000000000009', '13330000-0000-0000-0000-000000000007',
          '13330000-0000-0000-0000-000000000006', '13330000-0000-0000-0000-000000000008',
          'goods', 100, 'EGP', 'merchant', 'open', now() - interval '80 hours');
INSERT INTO public.cash_settlement_queue(id, obligation_id, merchant_id, driver_id, order_id, amount,
                                         state, entered_at)
  VALUES ('13330000-0000-0000-0000-00000000000a', '13330000-0000-0000-0000-000000000009',
          '13330000-0000-0000-0000-000000000006', '13330000-0000-0000-0000-000000000007',
          '13330000-0000-0000-0000-000000000008', 100, 'open', now());

SELECT 'SETUP1333RACE ok' AS result;
