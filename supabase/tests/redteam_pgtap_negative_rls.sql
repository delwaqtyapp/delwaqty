-- Delwaqty: negative-case RLS + privilege tests (red team, Nov 23 2026)
-- Run with: supabase test db
-- Requires: usebasejump/supabase-test-helpers (tests.create_supabase_user,
-- tests.authenticate_as, tests.clear_authentication, tests.rls_enabled).
--
-- Every case here was verified by hand against staging (adcgqoccrgauqdoplsgg)
-- and prod (bttnlkmwhorjamzemwda) on 2026-11-23. If one of these fails, a
-- migration has opened a hole. Never "fix" a failure by deleting the test.

begin;

select plan(30);

-- ------------------------------------------------------------------
-- 0. Fixtures: two customers
-- ------------------------------------------------------------------
select tests.create_supabase_user('rls_customer_a', 'rls-a@example.invalid');
select tests.create_supabase_user('rls_customer_b', 'rls-b@example.invalid');

-- ------------------------------------------------------------------
-- 1. RLS is enabled on every real table in public (event trigger
--    rls_auto_enable is a safety net, this test is the gate).
--    Exclusions: spatial_ref_sys (PostGIS reference data),
--    _cashier_keys (internal, no grants to anon/authenticated).
-- ------------------------------------------------------------------
select is(
  coalesce(
    (select string_agg(c.relname, ', ' order by c.relname) from pg_class c
      join pg_namespace n on n.oid = c.relnamespace
     where n.nspname = 'public' and c.relkind = 'r'
       and not c.relrowsecurity
       and c.relname not in ('spatial_ref_sys', '_cashier_keys')),
    ''),
  '',
  'RLS enabled on every public table (excluding spatial_ref_sys, _cashier_keys)'
);

-- _cashier_keys must never become readable by clients.
select ok(
  not has_table_privilege('authenticated', 'public._cashier_keys', 'SELECT')
  and not has_table_privilege('anon', 'public._cashier_keys', 'SELECT'),
  '_cashier_keys has no client SELECT grant'
);

-- ------------------------------------------------------------------
-- 1b. The grants half: no table outside the baseline may gain REFERENCES
--    or TRIGGER for authenticated.
--    Case 1 proves RLS. RLS does not apply to TRUNCATE, and it does not
--    stop REFERENCES or TRIGGER, so those are the privileges case 1
--    cannot see. Measured on the production v7 shape dump (248 tables,
--    2026-12-07): no anon or authenticated grant anywhere carries
--    TRUNCATE, so that half is clean. REFERENCES and TRIGGER for
--    authenticated are carried by 100 objects (100 with REFERENCES, 99
--    of those also with TRIGGER, 0 carrying two separate statements).
--
--    Neither privilege is reachable through PostgREST today - the API
--    exposes tables and RPCs, not DDL - so this is a privilege surface
--    that becomes exploitable the day anything gets a raw SQL path.
--
--    A SUBSET assertion, not a count: a count lets one table gain the
--    grant as another loses it and stays green. The list below is an
--    allowlist that may only shrink; anything outside it fails.
--
--    service_reviews_public is on the list and is a VIEW (587), so the
--    relkind = 'r' enumeration here never reaches it; its entry is
--    inert. It is kept because the dump's list carries it and dropping
--    a name from an allowlist is a decision, not a tidy-up.
--
--    spatial_ref_sys is here because CI measured it: it is the PostGIS
--    reference table, created by the extension rather than by any
--    migration of ours, and case 1 already excludes it by name for the
--    same reason. It was not in the dump's 100 because the dump does not
--    carry extension-owned grants; CI's schema does, and the first run of
--    this case found it - which is the case doing its job on its first
--    outing.
--
--    The list is production's, and CI builds its schema from the
--    migrations, so the two may differ. A failure here names the tables
--    that are outside the list, which is the fact worth having either
--    way.
-- ------------------------------------------------------------------
select is(
  coalesce(
    (select string_agg(c.relname, ', ' order by c.relname) from pg_class c
       join pg_namespace n on n.oid = c.relnamespace
      where n.nspname = 'public' and c.relkind = 'r'
        and (has_table_privilege('authenticated', c.oid, 'REFERENCES')
          or has_table_privilege('authenticated', c.oid, 'TRIGGER'))
        and c.relname not in (
     'activity_logs', 'admin_appointment_grants', 'admin_receiving_wallets', 'admin_users',
     'audit_log', 'branches', 'cashier_license_events', 'cashier_licenses',
     'cashier_user_licenses', 'catalog_categories', 'categories', 'chat_escalations',
     'chat_messages', 'chat_rooms', 'chat_typing', 'commission_rate_missing_events',
     'commission_rate_watch', 'complaints', 'coupon_redemptions', 'coupons',
     'delivery_pricing', 'delivery_zones', 'driver_documents', 'driver_earnings',
     'driver_locations', 'driver_obligations', 'drivers', 'drug_catalog', 'escalation_events',
     'favorite_drivers', 'favorites', 'financial_permissions', 'financial_receiving_accounts',
     'grace_accounts', 'grace_audit_log', 'live_share_sessions', 'location_updates',
     'member_events', 'member_rewards', 'merchant_ledger', 'merchant_payout_requests',
     'merchants', 'notifications', 'offers', 'order_dispatch', 'order_items', 'order_tracking',
     'orders', 'payment_transactions', 'platform_receiving_accounts', 'platform_settings',
     'platform_settlements', 'pos_customers', 'pos_debt_ledger', 'pos_insurance_companies',
     'pos_insurance_sales', 'pos_price_history', 'pos_sale_payments', 'pos_sales',
     'pos_shifts', 'pos_stock_moves', 'product_inventory', 'product_lead_times',
     'product_modifier_groups', 'product_modifier_options', 'product_modifiers',
     'product_selling_units', 'products', 'promo_codes', 'promo_redemptions',
     'provider_business_profiles', 'provider_documents', 'regional_collections',
     'reservations', 'restaurant_settings', 'retention_policies', 'reviews', 'ride_ratings',
     'ride_requests', 'sanctions', 'saved_places', 'service_audio_logs', 'service_bookings',
     'service_categories', 'service_category_pricing', 'service_providers', 'service_reviews',
     'service_reviews_public', 'spatial_ref_sys', 'topup_requests', 'trip_events', 'trusted_contacts',
     'user_addresses', 'users', 'vehicles', 'verification_attempts', 'wallet_funding_requests',
     'wallet_transactions', 'wallets', 'withdrawal_requests', 'working_hours'
        )),
    ''),
  '',
  'no table outside the baseline carries REFERENCES/TRIGGER for authenticated'
);

-- ------------------------------------------------------------------
-- 2. Anon can read nothing personal.
-- ------------------------------------------------------------------
select tests.clear_authentication();
set request.jwt.claims to '{"role":"anon"}';  -- belt and braces

select is_empty(
  $$ select * from public.users limit 1 $$,
  'anon: users unreadable');
select is_empty(
  $$ select * from public.orders limit 1 $$,
  'anon: orders unreadable');
select is_empty(
  $$ select * from public.wallets limit 1 $$,
  'anon: wallets unreadable');
select throws_ok(
  $$ select * from public.whatsapp_otp_verifications limit 1 $$,
  '42501', null,
  'anon: whatsapp_otp_verifications unreadable (no grant)');
select is_empty(
  $$ select * from public.chat_messages limit 1 $$,
  'anon: chat_messages unreadable');
select is_empty(
  $$ select * from public.admin_management limit 1 $$,
  'anon: admin_management unreadable');

-- ------------------------------------------------------------------
-- 3. Customer A sees self only; customer B cannot reach across.
-- ------------------------------------------------------------------
select tests.authenticate_as('rls_customer_a');

select is(
  (select count(*)::int from public.users),
  1,
  'customer: users SELECT returns self only');

select is_empty(
  $$ select * from public.wallets where user_id <> tests.get_supabase_uid('rls_customer_a') $$,
  'customer: no foreign wallets');

select is_empty(
  $$ select * from public.orders where user_id <> tests.get_supabase_uid('rls_customer_a') $$,
  'customer: no foreign orders');

select is_empty(
  $$ select * from public.notifications where user_id <> tests.get_supabase_uid('rls_customer_a') $$,
  'customer: no foreign notifications');

select is_empty(
  $$ select * from public.chat_messages $$,
  'customer: no chat messages without room membership');

-- Wallet forgery: direct inserts stay impossible.
select throws_like(
  $$ insert into public.wallets (user_id, balance)
     values (tests.get_supabase_uid('rls_customer_a'), 100) $$,
  '%WALLET_LEDGER_GUARD: wallets rows must start at balance 0%',
  'customer: cannot self-create wallet with balance');

select throws_like(
  $$ insert into public.wallet_transactions (wallet_id, type, amount)
     values (gen_random_uuid(), 'credit', 50) $$,
  '%permission denied for table wallet_transactions%',
  'customer: cannot insert wallet_transactions directly');

-- Account-field guards: role and phone are not client-writable.
select throws_like(
  format($$ update public.users set role = 'admin'
            where id = %L $$, tests.get_supabase_uid('rls_customer_a')),
  '%Role is managed by the admin lifecycle RPCs%',
  'customer: self role escalation blocked by users_guard_account_fields');

select throws_like(
  format($$ update public.users set phone = '+201999999999'
            where id = %L $$, tests.get_supabase_uid('rls_customer_a')),
  '%Phone number is managed by the WhatsApp-verified claim_phone_change RPC%',
  'customer: self phone change blocked by users_guard_account_fields');

select tests.authenticate_as('rls_customer_b');
select is_empty(
  format($$ select * from public.orders
            where user_id = %L $$, tests.get_supabase_uid('rls_customer_a')),
  'customer B: cannot read A orders (IDOR)');

-- ------------------------------------------------------------------
-- 4. Dangerous RPCs are not executable by client roles at all.
--    (Verified 2026-11-23: all revoked. wallet_pay/wallet_topup legacy
--    overloads must stay revoked regardless of their internal checks.)
-- ------------------------------------------------------------------
select tests.clear_authentication();

select ok(
  not has_function_privilege('authenticated',
    'public.wallet_topup(numeric, text, text, text)', 'EXECUTE'),
  'wallet_topup(4-arg) not executable by authenticated');

select ok(
  not has_function_privilege('authenticated',
    'public.wallet_topup(uuid, numeric, text, text, uuid)', 'EXECUTE'),
  'wallet_topup(5-arg) not executable by authenticated');

select ok(
  not has_function_privilege('authenticated',
    'public._wallet_credit(uuid, numeric, text, text, uuid)', 'EXECUTE'),
  '_wallet_credit not executable by authenticated');

-- 601 dropped wallet_refund entirely (fail-open, no live caller); the
-- function must not exist at all now (has_function_privilege would error
-- on a missing function, so check the catalog instead).
select ok(
  to_regprocedure('public.wallet_refund(uuid, numeric, text, text, uuid)') IS NULL,
  'wallet_refund dropped (601)');

select ok(
  not has_function_privilege('authenticated',
    'public._platform_credit_grant(uuid, numeric, uuid)', 'EXECUTE'),
  '_platform_credit_grant not executable by authenticated');

select ok(
  not has_function_privilege('authenticated',
    'public._admin_exec_role(uuid, uuid, text, text)', 'EXECUTE'),
  '_admin_exec_role not executable by authenticated');

select ok(
  not has_function_privilege('authenticated',
    'public._admin_exec_create(uuid, uuid, uuid, uuid, text)', 'EXECUTE'),
  '_admin_exec_create not executable by authenticated');

select ok(
  not has_function_privilege('authenticated',
    'public._price_order_line(uuid, jsonb, boolean)', 'EXECUTE'),
  '_price_order_line not executable by authenticated (stock-sabotage path)');

select ok(
  not has_function_privilege('authenticated',
    'public.apply_coupon(text, numeric)', 'EXECUTE'),
  'apply_coupon not executable by authenticated (coupon-burn path)');

-- Owner-only gates hold for the granted money RPCs.
select tests.authenticate_as('rls_customer_a');
select is(
  (select (public.admin_direct_topup('customer',
     tests.get_supabase_uid('rls_customer_a'), 1000, null) ->> 'code')),
  'FORBIDDEN_OWNER_ONLY',
  'admin_direct_topup rejects non-owner');

select is(
  (select (public.approve_topup_request(gen_random_uuid()) ->> 'code')),
  'FORBIDDEN_OWNER_ONLY',
  'approve_topup_request rejects non-owner');

-- finish(true) raises on any failure or plan mismatch: without it a
-- "not ok" line still lets psql exit 0 and the CI gate would be hollow
-- (#287).
select * from finish(true);
rollback;
