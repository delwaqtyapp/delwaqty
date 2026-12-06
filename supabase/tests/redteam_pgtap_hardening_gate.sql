-- Delwaqty: pgTAP gate for the 439..451 hardening postures (builder, Nov 26 2026)
-- Run by CI job "pgTAP RLS negative tests" after redteam_pgtap_negative_rls.sql.
-- Requires: usebasejump/supabase-test-helpers (same setup as the redteam suite).
--
-- Every expectation was verified against the deterministic 439..451 chain
-- (h435_template + 439..448 + prod PostGIS posture + 449 + 451) on 2026-11-26.
-- If one of these fails, a migration has reopened a hole or dropped a revoke.
-- Never "fix" a failure by deleting the test.
--
-- Deliberately NOT pinned here (known, intentional, tracked elsewhere):
--   * base-table SELECT on merchants/products/service_providers (452 HELD)
--   * anon EXECUTE on _merchant_is_active / _owns_merchant_row (policy
--     helpers; revocation is a recorded LOW follow-up)
--   * RLS flags on individual tables (the redteam suite's generic
--     RLS-on-every-table test owns that gate)
--   * scalar policy helpers that read a revoked table on purpose
--     (_owns_merchant_row, _merchant_is_active, _merchant_region_id,
--     _provider_region_id). 556's sweep cannot see through an indirection and
--     neither could this gate until section 9: what section 9 pins is the leak
--     shape, a policy that reaches ROWS of a revoked table through a definer
--     function or a definer view, not a predicate that returns one value.

begin;

select plan(39);

select tests.create_supabase_user('gate_customer', 'gate-customer@example.invalid');

-- ------------------------------------------------------------------
-- 1. 448 anon write lockdown: anon holds no INSERT/UPDATE/DELETE on
--    the money / PII / staff tables (9 tests).
-- ------------------------------------------------------------------
select ok(
  not has_table_privilege('anon', 'public.wallets', 'INSERT')
  and not has_table_privilege('anon', 'public.wallets', 'UPDATE')
  and not has_table_privilege('anon', 'public.wallets', 'DELETE'),
  'anon: no INSERT/UPDATE/DELETE on wallets');
select ok(
  not has_table_privilege('anon', 'public.wallet_transactions', 'INSERT')
  and not has_table_privilege('anon', 'public.wallet_transactions', 'UPDATE')
  and not has_table_privilege('anon', 'public.wallet_transactions', 'DELETE'),
  'anon: no INSERT/UPDATE/DELETE on wallet_transactions');
select ok(
  not has_table_privilege('anon', 'public.orders', 'INSERT')
  and not has_table_privilege('anon', 'public.orders', 'UPDATE')
  and not has_table_privilege('anon', 'public.orders', 'DELETE'),
  'anon: no INSERT/UPDATE/DELETE on orders');
select ok(
  not has_table_privilege('anon', 'public.users', 'INSERT')
  and not has_table_privilege('anon', 'public.users', 'UPDATE')
  and not has_table_privilege('anon', 'public.users', 'DELETE'),
  'anon: no INSERT/UPDATE/DELETE on users');
select ok(
  not has_table_privilege('anon', 'public.audit_log', 'INSERT')
  and not has_table_privilege('anon', 'public.audit_log', 'UPDATE')
  and not has_table_privilege('anon', 'public.audit_log', 'DELETE'),
  'anon: no INSERT/UPDATE/DELETE on audit_log');
select ok(
  not has_table_privilege('anon', 'public.coupons', 'INSERT')
  and not has_table_privilege('anon', 'public.coupons', 'UPDATE')
  and not has_table_privilege('anon', 'public.coupons', 'DELETE'),
  'anon: no INSERT/UPDATE/DELETE on coupons');
select ok(
  not has_table_privilege('anon', 'public.merchant_staff', 'INSERT')
  and not has_table_privilege('anon', 'public.merchant_staff', 'UPDATE')
  and not has_table_privilege('anon', 'public.merchant_staff', 'DELETE'),
  'anon: no INSERT/UPDATE/DELETE on merchant_staff');
select ok(
  not has_table_privilege('anon', 'public.staff_provisioning', 'INSERT')
  and not has_table_privilege('anon', 'public.staff_provisioning', 'UPDATE')
  and not has_table_privilege('anon', 'public.staff_provisioning', 'DELETE'),
  'anon: no INSERT/UPDATE/DELETE on staff_provisioning');
select ok(
  not has_table_privilege('anon', 'public.staff_admin_refusals', 'INSERT')
  and not has_table_privilege('anon', 'public.staff_admin_refusals', 'UPDATE')
  and not has_table_privilege('anon', 'public.staff_admin_refusals', 'DELETE'),
  'anon: no INSERT/UPDATE/DELETE on staff_admin_refusals');

-- ------------------------------------------------------------------
-- 2. Staff/internal tables are not client-readable at all (4 tests).
-- ------------------------------------------------------------------
select ok(
  not has_table_privilege('anon', 'public.staff_provisioning', 'SELECT'),
  'anon: staff_provisioning unreadable');
select ok(
  not has_table_privilege('authenticated', 'public.staff_provisioning', 'SELECT'),
  'authenticated: staff_provisioning unreadable');
select ok(
  not has_table_privilege('anon', 'public.staff_admin_refusals', 'SELECT'),
  'anon: staff_admin_refusals unreadable');
select ok(
  not has_table_privilege('authenticated', 'public.staff_admin_refusals', 'SELECT'),
  'authenticated: staff_admin_refusals unreadable');

-- ------------------------------------------------------------------
-- 3. Function EXECUTE postures (14 tests).
-- ------------------------------------------------------------------
-- 451 owner/admin surfaces: executable by signed-in users, never anon.
select ok(
  not has_function_privilege('anon', 'public.get_my_merchant_profile(uuid)', 'EXECUTE')
  and has_function_privilege('authenticated', 'public.get_my_merchant_profile(uuid)', 'EXECUTE'),
  '451: get_my_merchant_profile(uuid) authenticated-only');
select ok(
  not has_function_privilege('anon', 'public.get_my_products_count(uuid)', 'EXECUTE')
  and has_function_privilege('authenticated', 'public.get_my_products_count(uuid)', 'EXECUTE'),
  '451: get_my_products_count(uuid) authenticated-only');
select ok(
  not has_function_privilege('anon', 'public.get_my_products_by_ids(uuid,uuid[])', 'EXECUTE')
  and has_function_privilege('authenticated', 'public.get_my_products_by_ids(uuid,uuid[])', 'EXECUTE'),
  '451: get_my_products_by_ids(uuid,uuid[]) authenticated-only');
select ok(
  not has_function_privilege('anon', 'public.admin_get_merchants_count()', 'EXECUTE')
  and has_function_privilege('authenticated', 'public.admin_get_merchants_count()', 'EXECUTE'),
  '451: admin_get_merchants_count() authenticated-only');
-- 449 zero-arg profile: never anon.
select ok(
  not has_function_privilege('anon', 'public.get_my_merchant_profile()', 'EXECUTE'),
  '449: get_my_merchant_profile() not executable by anon');
-- 445 cashier-type helper: never anon.
select ok(
  not has_function_privilege('anon', 'public.is_cashier_type(text)', 'EXECUTE'),
  '445: is_cashier_type(text) not executable by anon');
-- 444 service-only attestation: neither client role.
select ok(
  not has_function_privilege('anon', 'public._staff_sync_attested(uuid,uuid,text)', 'EXECUTE')
  and not has_function_privilege('authenticated', 'public._staff_sync_attested(uuid,uuid,text)', 'EXECUTE'),
  '444: _staff_sync_attested service-only');
-- 444 caller-JWT executors: anon must never reach them.
select ok(
  not has_function_privilege('anon', 'public.staff_admin_provision_begin(uuid,text,text,text,uuid,text)', 'EXECUTE'),
  '444: staff_admin_provision_begin not executable by anon');
select ok(
  not has_function_privilege('anon', 'public.staff_admin_provision_complete(uuid,uuid)', 'EXECUTE'),
  '444: staff_admin_provision_complete not executable by anon');
select ok(
  not has_function_privilege('anon', 'public.staff_admin_provision_abort(uuid,text)', 'EXECUTE'),
  '444: staff_admin_provision_abort not executable by anon');
select ok(
  not has_function_privilege('anon', 'public.staff_admin_sync_complete(uuid,uuid)', 'EXECUTE')
  and not has_function_privilege('anon', 'public.staff_admin_sync_failed(uuid,uuid)', 'EXECUTE'),
  '444: staff_admin_sync_complete/sync_failed not executable by anon');
select ok(
  not has_function_privilege('anon', 'public.staff_admin_mark_password_rotated(uuid,uuid)', 'EXECUTE')
  and not has_function_privilege('anon', 'public.staff_admin_record_password_reset(uuid)', 'EXECUTE'),
  '444: staff_admin password-proof RPCs not executable by anon');
-- 448 POS sale path: never anon.
select ok(
  not has_function_privilege('anon', 'public.staff_create_walk_in_sale(jsonb,jsonb,uuid,numeric,uuid,uuid,text)', 'EXECUTE'),
  '448: staff_create_walk_in_sale not executable by anon');
-- account deletion engine: service-only.
select ok(
  not has_function_privilege('anon', 'public.delete_user_data(uuid,text)', 'EXECUTE')
  and not has_function_privilege('authenticated', 'public.delete_user_data(uuid,text)', 'EXECUTE'),
  'delete_user_data(uuid,text) service-only');

-- ------------------------------------------------------------------
-- 4. 449 public view surface drift (2 tests). merchants_public may keep
--    phone/address/coords (public by design); it must never gain email,
--    owner_user_id or staff_settings. products_public must never gain
--    stock_quantity (inventory counts stay merchant-private).
-- ------------------------------------------------------------------
select is(
  (select count(*)::int from information_schema.columns
    where table_schema = 'public' and table_name = 'merchants_public'
      and column_name in ('email','owner_user_id','staff_settings')),
  0,
  'merchants_public: no email/owner_user_id/staff_settings columns');
select is(
  (select count(*)::int from information_schema.columns
    where table_schema = 'public' and table_name = 'products_public'
      and column_name in ('stock_quantity')),
  0,
  'products_public: no stock_quantity column');

-- ------------------------------------------------------------------
-- 5. Behavioral negatives as a signed-in non-owner (5 tests... see plan):
-- ------------------------------------------------------------------
select tests.authenticate_as('gate_customer');

-- the admin count RPC refuses non-admins
select throws_like(
  $$ select public.admin_get_merchants_count() $$,
  '%not authorized%',
  'customer: admin_get_merchants_count() raises not authorized');

-- a non-owner never gets a merchant profile
select is(
  (select public.get_my_merchant_profile()),
  null,
  'customer: get_my_merchant_profile() returns NULL');

-- merchant_staff direct reads are revoked from client roles (42501)
select throws_like(
  $$ select * from public.merchant_staff limit 1 $$,
  '%permission denied%',
  'customer: merchant_staff direct SELECT denied');
-- the 444 column-grant set drifts only through review: exactly these 15
-- columns are client-readable, never the whole table
select is(
  (select string_agg(a.attname, ',' order by a.attname)
     from pg_attribute a
    where a.attrelid = 'public.merchant_staff'::regclass and a.attacl is not null
      and exists (select 1 from aclexplode(a.attacl) x
                   where x.grantee = 'authenticated'::regrole
                     and x.privilege_type = 'SELECT')),
  'branch_id,created_at,created_by,disabled_at,disabled_by,full_name,id,is_active,merchant_id,must_change_password,phone,role,updated_at,user_id,username',
  'merchant_staff: authenticated column SELECT stays exactly the 444 set');

select tests.clear_authentication();
set request.jwt.claims to '{"role":"anon"}';

-- anon: staff tables deny even before RLS
select throws_like(
  $$ select * from public.staff_provisioning limit 1 $$,
  '%permission denied%',
  'anon: staff_provisioning direct SELECT denied');

select throws_like(
  $$ select public.get_my_products_count(gen_random_uuid()) $$,
  '%permission denied%',
  'anon: get_my_products_count(uuid) EXECUTE denied');

-- ------------------------------------------------------------------
-- 9. indirection: a policy that reaches ROWS of a revoked table through
--    a SECURITY DEFINER function or a definer view (2 tests).
--
-- 556 revoked SELECT on merchants, products and service_providers from
-- authenticated, and its postcheck refuses a policy expression that names one
-- of those tables. That sweep reads the expression, so it cannot see an
-- indirection: the policy names a function or a view and the table is one hop
-- away. Neither could this gate, until now.
--
-- What is pinned is the leak shape, not the existence of a helper. A scalar
-- predicate that reads a revoked table on purpose - _owns_merchant_row,
-- _merchant_is_active, _merchant_region_id - is the sanctioned replacement for
-- the subquery 449 removed, and it is not a finding. A function that returns
-- ROWS of the revoked table, called from a policy, hands the caller rows the
-- policy was supposed to filter. Same for a view that is not security_invoker:
-- it runs as its owner, so a policy reading it reads the table with the
-- owner's rights.
--
-- Each test reports the offenders as its value, so a failure names the policy,
-- the function or view, and the table in the diagnostic line.
-- ------------------------------------------------------------------
select is(
  coalesce((
    select string_agg(distinct format('policy %s on %s calls SECURITY DEFINER %s, which returns rows of %s',
                                      pol.polname, pol.pol_table, f.proname, r.tbl), '; ')
    from (
      select p.polname, pc.relname as pol_table,
             coalesce(pg_get_expr(p.polqual, p.polrelid), '') as q,
             coalesce(pg_get_expr(p.polwithcheck, p.polrelid), '') as wc
      from pg_policy p
      join pg_class pc on pc.oid = p.polrelid
      join pg_namespace n on n.oid = pc.relnamespace
      where n.nspname = 'public'
    ) pol
    cross join (values ('merchants', 'public.merchants'::regclass),
                       ('products', 'public.products'::regclass),
                       ('service_providers', 'public.service_providers'::regclass)) as r(tbl, rel)
    join pg_proc f on f.pronamespace = 'public'::regnamespace
         and f.prosecdef
         and (f.proretset or f.prorettype = (select t.typrelid::regtype::oid from pg_type t where t.typrelid = r.rel))
         and f.prosrc ~* ('(from|join)[[:space:]]+(public\.)?' || r.tbl || '([^_a-z]|$)')
    where pol.q ~* ('(^|[^_a-z_])' || f.proname || '([^_a-z]|$)')
       or pol.wc ~* ('(^|[^_a-z_])' || f.proname || '([^_a-z]|$)')
  ), ''),
  '',
  'no policy reaches rows of a revoked table through a SECURITY DEFINER function');

select is(
  coalesce((
    select string_agg(distinct format('policy %s on %s reads revoked table %s through view %s, which is not security_invoker',
                                      pol.polname, pol.pol_table, r.tbl, v.relname), '; ')
    from (
      select p.polname, pc.relname as pol_table,
             coalesce(pg_get_expr(p.polqual, p.polrelid), '') as q,
             coalesce(pg_get_expr(p.polwithcheck, p.polrelid), '') as wc
      from pg_policy p
      join pg_class pc on pc.oid = p.polrelid
      join pg_namespace n on n.oid = pc.relnamespace
      where n.nspname = 'public'
    ) pol
    cross join (values ('merchants'), ('products'), ('service_providers')) as r(tbl)
    join pg_class v on v.relnamespace = 'public'::regnamespace
         and v.relkind = 'v'
         and coalesce(v.reloptions::text, '') NOT LIKE '%security_invoker%'
    join pg_rewrite rw on rw.ev_class = v.oid
    join pg_depend d on d.classid = 'pg_rewrite'::regclass
         and d.objid = rw.oid
         and d.refclassid = 'pg_class'::regclass
    join pg_class rt on rt.oid = d.refobjid and rt.relname = r.tbl
    where pol.q ~* ('(^|[^_a-z_])' || v.relname || '([^_a-z]|$)')
       or pol.wc ~* ('(^|[^_a-z_])' || v.relname || '([^_a-z]|$)')
  ), ''),
  '',
  'no policy reads a revoked table through a view that is not security_invoker');

-- ------------------------------------------------------------------
-- 10. the uid-taking helpers are called with the caller, not with a row
--     (2 tests).
--
-- Four helpers take a user id as an argument instead of reading auth.uid():
-- _is_owner_uid, _is_active_admin_uid, _is_country_admin_uid and the
-- one-argument is_admin. That shape is fine where the argument IS the subject,
-- and it is a hole in a policy: is_admin(some_row.user_id) answers "is that
-- other user an admin", which is not a statement about the caller at all. The
-- hazard is latent today - no policy does it - and a policy written next week
-- could make it live without anyone touching these functions. That is exactly
-- the kind of change a gate is for.
--
-- Deliberately NOT constrained here: the scope helpers (_merchant_region_id,
-- _provider_region_id, _point_region_id, _product_merchant_id and the rest),
-- whose argument is a row they scope rather than a caller they authenticate.
-- A test over those would fire on the sanctioned pattern.
-- ------------------------------------------------------------------
select is(
  coalesce((
    select string_agg(distinct format('policy %s on %s calls is_admin with an argument', pol.polname, pol.t), '; ')
    from (
      select p.polname, pc.relname as t,
             coalesce(pg_get_expr(p.polqual, p.polrelid), '') as q,
             coalesce(pg_get_expr(p.polwithcheck, p.polrelid), '') as wc
      from pg_policy p
      join pg_class pc on pc.oid = p.polrelid
      join pg_namespace n on n.oid = pc.relnamespace
      where n.nspname = 'public'
    ) pol
    where pol.q ~* '(?<![_a-z])is_admin[[:space:]]*\([[:space:]]*[^[:space:])]'
       or pol.wc ~* '(?<![_a-z])is_admin[[:space:]]*\([[:space:]]*[^[:space:])]'
  ), ''),
  '',
  'no policy calls is_admin with an argument, which would ask about another user');

select is(
  coalesce((
    select string_agg(distinct format('policy %s on %s calls %s(%s)', c.polname, c.t, c.fn, c.arg), '; ')
    from (
      select pol.polname, pol.t, m[1] as fn, btrim(m[2]) as arg
      from (
        select p.polname, pc.relname as t,
               coalesce(pg_get_expr(p.polqual, p.polrelid), '') as q,
               coalesce(pg_get_expr(p.polwithcheck, p.polrelid), '') as wc
        from pg_policy p
        join pg_class pc on pc.oid = p.polrelid
        join pg_namespace n on n.oid = pc.relnamespace
        where n.nspname = 'public'
      ) pol,
      lateral regexp_matches(pol.q || ' ' || pol.wc,
        '(?<![_a-z])(_is_owner_uid|_is_active_admin_uid|_is_country_admin_uid)[[:space:]]*\(([^()]*(?:\([^()]*\))?[^()]*)\)', 'g') m
    ) c
    where lower(replace(replace(c.arg, ' ', ''), '(select', '(')) not in ('auth.uid()', '(auth.uid())')
  ), ''),
  '',
  'every policy call to a uid-taking helper passes auth.uid(), not a row column');

-- finish(true) raises on any failure or plan mismatch: without it a
-- "not ok" line still lets psql exit 0 and the CI gate would be hollow
-- (#287).
select * from finish(true);
rollback;
