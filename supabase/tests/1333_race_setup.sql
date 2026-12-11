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
-- ── preflight: refuse to run on a database that still carries an earlier run ──
-- Every id below is fixed, and the settlement writes money rows keyed by those ids that no
-- foreign key ties to them. _dwallet_post and _mwallet_post insert with ON CONFLICT (order_id, kind)
-- DO NOTHING and return NULL when the row is already there, so a run against a half-torn-down
-- database re-posts the merchant commission leg onto the previous balance while the driver leg
-- silently no-ops - and still prints PASS, because the lock order it measures is unaffected. That is
-- a fixture that lies about money, so the harness refuses to start instead: this raises DIRTY1333RACE
-- naming every table it found a leftover in, and the driver reports it as a setup failure rather than
-- as anything to do with locks. The teardown is the remedy; it is not run for a setup that failed,
-- because the rows may belong to a run that is still in flight.
DO $dirty$
DECLARE
  v_dirty text := '';
  v_n integer;
BEGIN
  SELECT count(*) INTO v_n FROM public.regions WHERE id = '13330000-0000-0000-0000-000000000001';
  IF v_n > 0 THEN v_dirty := v_dirty || 'regions '; END IF;
  SELECT count(*) INTO v_n FROM auth.users
   WHERE id IN ('13330000-0000-0000-0000-000000000002','13330000-0000-0000-0000-000000000003',
                '13330000-0000-0000-0000-000000000004','13330000-0000-0000-0000-000000000005',
                '13330000-0000-0000-0000-00000000000b');
  IF v_n > 0 THEN v_dirty := v_dirty || 'auth.users '; END IF;
  SELECT count(*) INTO v_n FROM public.users
   WHERE id IN ('13330000-0000-0000-0000-000000000002','13330000-0000-0000-0000-000000000003',
                '13330000-0000-0000-0000-000000000004','13330000-0000-0000-0000-000000000005',
                '13330000-0000-0000-0000-00000000000b');
  IF v_n > 0 THEN v_dirty := v_dirty || 'users '; END IF;
  SELECT count(*) INTO v_n FROM public.merchants WHERE id = '13330000-0000-0000-0000-000000000006';
  IF v_n > 0 THEN v_dirty := v_dirty || 'merchants '; END IF;
  SELECT count(*) INTO v_n FROM public.drivers WHERE id = '13330000-0000-0000-0000-000000000007';
  IF v_n > 0 THEN v_dirty := v_dirty || 'drivers '; END IF;
  SELECT count(*) INTO v_n FROM public.orders WHERE id = '13330000-0000-0000-0000-000000000008';
  IF v_n > 0 THEN v_dirty := v_dirty || 'orders '; END IF;
  SELECT count(*) INTO v_n FROM public.driver_obligations WHERE id = '13330000-0000-0000-0000-000000000009';
  IF v_n > 0 THEN v_dirty := v_dirty || 'driver_obligations '; END IF;
  SELECT count(*) INTO v_n FROM public.cash_settlement_queue WHERE id = '13330000-0000-0000-0000-00000000000a';
  IF v_n > 0 THEN v_dirty := v_dirty || 'cash_settlement_queue '; END IF;
  SELECT count(*) INTO v_n FROM public.driver_commission_accounts WHERE driver_id = '13330000-0000-0000-0000-000000000007';
  IF v_n > 0 THEN v_dirty := v_dirty || 'driver_commission_accounts '; END IF;
  SELECT count(*) INTO v_n FROM public.merchant_commission_accounts WHERE merchant_id = '13330000-0000-0000-0000-000000000006';
  IF v_n > 0 THEN v_dirty := v_dirty || 'merchant_commission_accounts '; END IF;
  SELECT count(*) INTO v_n FROM public.driver_commission_ledger
   WHERE order_id = '13330000-0000-0000-0000-000000000008' OR driver_id = '13330000-0000-0000-0000-000000000007';
  IF v_n > 0 THEN v_dirty := v_dirty || 'driver_commission_ledger '; END IF;
  SELECT count(*) INTO v_n FROM public.merchant_commission_ledger
   WHERE order_id = '13330000-0000-0000-0000-000000000008' OR merchant_id = '13330000-0000-0000-0000-000000000006';
  IF v_n > 0 THEN v_dirty := v_dirty || 'merchant_commission_ledger '; END IF;
  SELECT count(*) INTO v_n FROM public.merchant_cash_ledger
   WHERE order_id = '13330000-0000-0000-0000-000000000008' OR merchant_id = '13330000-0000-0000-0000-000000000006';
  IF v_n > 0 THEN v_dirty := v_dirty || 'merchant_cash_ledger '; END IF;
  SELECT count(*) INTO v_n FROM public.merchant_cash_balances WHERE merchant_id = '13330000-0000-0000-0000-000000000006';
  IF v_n > 0 THEN v_dirty := v_dirty || 'merchant_cash_balances '; END IF;
  SELECT count(*) INTO v_n FROM public.platform_commissions WHERE reference_id = '13330000-0000-0000-0000-000000000008';
  IF v_n > 0 THEN v_dirty := v_dirty || 'platform_commissions '; END IF;
  SELECT count(*) INTO v_n FROM public.driver_wallet_notices WHERE driver_id = '13330000-0000-0000-0000-000000000007';
  IF v_n > 0 THEN v_dirty := v_dirty || 'driver_wallet_notices '; END IF;
  SELECT count(*) INTO v_n FROM public.notifications
   WHERE user_id IN ('13330000-0000-0000-0000-000000000002','13330000-0000-0000-0000-000000000003',
                     '13330000-0000-0000-0000-000000000004','13330000-0000-0000-0000-000000000005',
                     '13330000-0000-0000-0000-00000000000b');
  IF v_n > 0 THEN v_dirty := v_dirty || 'notifications '; END IF;

  IF v_dirty <> '' THEN
    RAISE EXCEPTION 'DIRTY1333RACE: fixtures from an earlier run are still present in: %. A run on this database would measure the previous run''s balances, so nothing was inserted. Clean them with supabase/harness/1333_lock_order_race_teardown.sql and run again.', btrim(v_dirty);
  END IF;
END $dirty$;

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
