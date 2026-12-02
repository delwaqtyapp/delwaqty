-- 609: residuals of the 2026-12-01 full-platform review. Fixtures roll back.
--   §1 item 6: email lookup is service_role-only.
--   §2 item 15: orders idempotency unique backstop (baseline 000:
--       orders_user_idempotency_uniq; 609 adds no index — see migration).
--   §3 item 4: settlement earnings inserts carry the ON CONFLICT backstop
--       and a race-loser early return (GET DIAGNOSTICS ROW_COUNT).
--   §4 item 24: drivers.earnings_balance mirrors SUM(driver_earnings).
--   §5 item 20: no PUBLIC write-class grants on public base tables.
--   §6 item 22: no _% helper executable by anon outside the documented
--       policy-helper allowlist (588 T4 + pure helpers).
BEGIN;
DO $$
DECLARE
  c uuid := gen_random_uuid(); mo uuid := gen_random_uuid(); du uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); dr uuid := gen_random_uuid();
  o1 uuid := gen_random_uuid(); o2 uuid := gen_random_uuid(); o3 uuid := gen_random_uuid();
  msg text; v_bad text; v_n numeric;
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[c,mo,du]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid', 'customer', 'Fixture '||left(x::text,4), '+2010003'||lpad((row_number() over ())::text,5,'0')
    FROM unnest(ARRAY[c,mo,du]) x ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (m1, mo, '609 Fixture', 15, 20, 'active', true);
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES (dr, du, '609 Driver', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20);

  -- ── §1 item 6: anon/authenticated cannot harvest emails ─────────────
  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  BEGIN
    PERFORM public.lookup_email_by_phone('+201000000000');
    RAISE EXCEPTION 'ZZ609 lookup by phone allowed for authenticated' USING ERRCODE = 'ZZ609';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
            WHEN raise_exception THEN IF SQLERRM LIKE 'ZZ609%' THEN RAISE; END IF;
  END;
  BEGIN
    PERFORM public.lookup_email_by_username('zz609-no-such-user');
    RAISE EXCEPTION 'ZZ609 lookup by username allowed for authenticated' USING ERRCODE = 'ZZ609';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
            WHEN raise_exception THEN IF SQLERRM LIKE 'ZZ609%' THEN RAISE; END IF;
  END;
  RESET ROLE;
  SET LOCAL ROLE anon;
  BEGIN
    PERFORM public.lookup_email_by_phone('+201000000000');
    RAISE EXCEPTION 'ZZ609 lookup by phone allowed for anon' USING ERRCODE = 'ZZ609';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
            WHEN raise_exception THEN IF SQLERRM LIKE 'ZZ609%' THEN RAISE; END IF;
  END;
  RESET ROLE;
  SET LOCAL ROLE service_role;
  -- service_role keeps EXECUTE (any lookup-miss behaviour is out of scope;
  -- only the privilege posture is asserted here).
  BEGIN
    PERFORM public.lookup_email_by_phone('+201000000000');
    PERFORM public.lookup_email_by_username('zz609-no-such-user');
  EXCEPTION WHEN insufficient_privilege THEN
    RAISE EXCEPTION '609: service_role lost EXECUTE on lookup_email_by_*';
  WHEN OTHERS THEN NULL;
  END;
  RESET ROLE;

  -- ── §2 item 15: one order per (user, idempotency_key) ────────────────
  -- The backstop is the BASELINE index orders_user_idempotency_uniq
  -- (000:788); 609 creates no index. Assert it exists, then prove the
  -- duplicate-key rejection it provides.
  ASSERT EXISTS (SELECT 1 FROM pg_index i
                  WHERE i.indexrelid = 'public.orders_user_idempotency_uniq'::regclass
                    AND i.indisunique AND i.indisvalid),
         '609: orders_user_idempotency_uniq is not a valid unique index';
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, status, payment_status, payment_method, subtotal, delivery_fee, total_amount, idempotency_key)
    VALUES (o1, c, m1, '609 Fixture', 'pending', 'pending', 'cash', 100, 15, 115, 'zz609-key-1');
  BEGIN
    INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, status, payment_status, payment_method, subtotal, delivery_fee, total_amount, idempotency_key)
      VALUES (o2, c, m1, '609 Fixture', 'pending', 'pending', 'cash', 100, 15, 115, 'zz609-key-1');
    RAISE EXCEPTION 'ZZ609 duplicate idempotency key accepted' USING ERRCODE = 'ZZ609';
  EXCEPTION WHEN unique_violation THEN NULL;
            WHEN raise_exception THEN IF SQLERRM LIKE 'ZZ609%' THEN RAISE; END IF;
  END;
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, status, payment_status, payment_method, subtotal, delivery_fee, total_amount, idempotency_key)
    VALUES (o2, c, m1, '609 Fixture', 'pending', 'pending', 'cash', 100, 15, 115, 'zz609-key-2');
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, status, payment_status, payment_method, subtotal, delivery_fee, total_amount, idempotency_key)
    VALUES (o3, c, m1, '609 Fixture', 'pending', 'pending', 'cash', 100, 15, 115, NULL);
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, status, payment_status, payment_method, subtotal, delivery_fee, total_amount, idempotency_key)
    VALUES (gen_random_uuid(), c, m1, '609 Fixture', 'pending', 'pending', 'cash', 100, 15, 115, NULL);

  -- ── §3 item 4: ON CONFLICT backstop is in both settlement bodies ─────
  ASSERT position('ON CONFLICT (ride_id) WHERE ride_id IS NOT NULL DO NOTHING' in
                  pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure)) > 0,
         '609: _record_delivery_earnings has no ride_id ON CONFLICT backstop';
  ASSERT position('ON CONFLICT (order_id) WHERE order_id IS NOT NULL DO NOTHING' in
                  pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure)) > 0,
         '609: _record_order_settlement has no order_id ON CONFLICT backstop';
  -- Race loser early-returns after the earnings insert instead of running
  -- the notification/subsidy/audit code below it (duplicate push risk).
  ASSERT position('GET DIAGNOSTICS v_rows = ROW_COUNT' in
                  pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure)) > 0,
         '609: _record_delivery_earnings has no race-loser early return';
  ASSERT position('GET DIAGNOSTICS v_rows = ROW_COUNT' in
                  pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure)) > 0,
         '609: _record_order_settlement has no race-loser early return';

  -- ── §4 item 24: the counter follows the ledger ────────────────────────
  SELECT COALESCE(earnings_balance, 0) INTO v_n FROM public.drivers WHERE id = dr;
  ASSERT v_n = 0, '609: fresh driver balance is not 0: ' || v_n;
  INSERT INTO public.driver_earnings(driver_id, type, amount, description)
    VALUES (dr, 'trip', 120, '609 settlement credit');
  SELECT COALESCE(earnings_balance, 0) INTO v_n FROM public.drivers WHERE id = dr;
  ASSERT v_n = 120, '609: settlement credit did not move earnings_balance: ' || v_n;
  INSERT INTO public.driver_earnings(driver_id, type, amount, description)
    VALUES (dr, 'withdrawal', -30, '609 withdrawal debit');
  SELECT COALESCE(earnings_balance, 0) INTO v_n FROM public.drivers WHERE id = dr;
  ASSERT v_n = 90, '609: withdrawal debit did not move earnings_balance: ' || v_n;
  UPDATE public.driver_earnings SET amount = 150 WHERE driver_id = dr AND type = 'trip';
  SELECT COALESCE(earnings_balance, 0) INTO v_n FROM public.drivers WHERE id = dr;
  ASSERT v_n = 120, '609: earnings update did not resync earnings_balance: ' || v_n;
  DELETE FROM public.driver_earnings WHERE driver_id = dr AND type = 'withdrawal';
  SELECT COALESCE(earnings_balance, 0) INTO v_n FROM public.drivers WHERE id = dr;
  ASSERT v_n = 150, '609: earnings delete did not resync earnings_balance: ' || v_n;

  -- ── §4 (review note 1183): the one-time resync is backup-first ───────
  -- The backup holds the pre-resync balances; it is created by 609 at
  -- apply time (fixtures created inside this test run after apply, so the
  -- table can only be asserted for shape here, not for fixture rows).
  ASSERT to_regclass('public.drivers_earnings_balance_609_backup') IS NOT NULL,
         '609: drivers_earnings_balance_609_backup table missing';
  ASSERT EXISTS (SELECT 1 FROM pg_class c
                  WHERE c.oid = 'public.drivers_earnings_balance_609_backup'::regclass
                    AND c.relrowsecurity),
         '609: drivers_earnings_balance_609_backup has no RLS';
  ASSERT NOT has_table_privilege('anon', 'public.drivers_earnings_balance_609_backup', 'SELECT'),
         '609: anon can read the earnings-balance backup';
  ASSERT NOT has_table_privilege('authenticated', 'public.drivers_earnings_balance_609_backup', 'SELECT'),
         '609: authenticated can read the earnings-balance backup';

  -- ── §5 item 20: no PUBLIC write-class grants on public tables ─────────
  SELECT string_agg(table_name || ':' || privilege_type, ',') INTO v_bad
    FROM information_schema.role_table_grants
   WHERE table_schema = 'public' AND grantee = 'PUBLIC'
     AND privilege_type IN ('INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'TRIGGER');
  ASSERT v_bad IS NULL, '609: PUBLIC still holds write-class grants: ' || v_bad;

  -- ── §6 item 22: anon can execute no _% helper outside the allowlist ───
  SELECT string_agg(p.oid::regprocedure::text, ', ') INTO v_bad
    FROM pg_proc p
   WHERE p.pronamespace = 'public'::regnamespace
     AND p.proname LIKE '\_%'
     AND has_function_privilege('anon', p.oid, 'EXECUTE')
     AND p.oid::regprocedure::text NOT IN (
       'public._merchant_is_active(uuid)',
       'public._owns_merchant_row(uuid)',
       'public._provider_is_owner(uuid)',
       'public._is_home_service_category(text)',
       'public._normalize_egypt_phone(text)',
       'public._storage_doc_admin_scope(uuid, text)');
  ASSERT v_bad IS NULL, '609: anon can execute _% helpers outside the allowlist: ' || v_bad;

  -- money-critical internal helpers are not executable by API roles at all
  FOREACH msg IN ARRAY ARRAY[
    'public._wallet_credit(uuid, numeric, text, text, uuid)',
    'public._direct_commission_post(uuid)',
    'public._record_delivery_earnings(uuid)',
    'public._record_order_settlement(uuid)',
    'public._sync_driver_earnings_balance()'] LOOP
    ASSERT NOT has_function_privilege('anon', msg::regprocedure, 'EXECUTE'), '609: anon can execute ' || msg;
    ASSERT NOT has_function_privilege('authenticated', msg::regprocedure, 'EXECUTE'), '609: authenticated can execute ' || msg;
  END LOOP;
END $$;
ROLLBACK;
SELECT 'PASS609: email lookup service-role-only, orders idempotency backstop (baseline index), settlement ON CONFLICT backstop + race-loser early return, earnings_balance mirrors ledger, no PUBLIC writes, _% anon allowlist' result;
