-- Shared fixtures for the 449 harness: applied IDENTICALLY to the pre DB
-- (439..448) and the post DB (439..449) before the equal-behavior battery,
-- and used by the 449 suite. Synthetic only. DISPOSABLE-DB-ONLY.
--
-- Personas: owner (merchant owner), cashier (active staff), customer,
-- customer2, provider_user (service_providers.id = users.id convention),
-- admin_user (users.role = 'owner', satisfies _is_active_admin_uid).
-- Data: one active merchant + branch + product (+ modifier group/option),
-- one suspended merchant + product, orders/tracking/pos_sale/review/offer,
-- service provider + booking + document, driver + location, campaign
-- (draft, created_by owner), staff row, staff settings row.
--
-- RE-RUNNABLE, and this is the whole design of the file.
--
-- The harness applies the seed in its own session for the 449 suite and again
-- for the 451 suite, and it drops public.zz449 first so the second consumer
-- starts clean. That drop removes the id table and nothing else, so a seed that
-- draws fresh ids on every apply re-inserts the same six personas under new
-- uuids and dies on users_email_partial_key. A guard cannot help: the pre-sql
-- guarantees zz449 is absent, so "is zz449 here" is false on every apply.
--
-- So every id below is derived from a fixed label with md5, which means the
-- second apply asks the database to insert rows that are already there, under
-- the ids they already have, and ON CONFLICT DO NOTHING makes that a no-op.
-- Nothing is ever deleted and nothing is ever re-keyed, so the rows the first
-- apply made are the rows the suites read on the second.
--
-- ON CONFLICT DO NOTHING belongs in this file and nowhere else: in a test,
-- swallowing a conflict is usually swallowing the bug.

BEGIN;

-- Permanent (not TEMP) so the seed, the battery and the suite can run in
-- separate psql sessions on the same disposable DB. Harness drops the DB.
create table if not exists public.zz449(
  owner uuid, cashier uuid, customer uuid, customer2 uuid, provider_user uuid,
  admin_user uuid,
  shop uuid, shop_suspended uuid, branch1 uuid, product1 uuid, product2 uuid,
  mgroup1 uuid, moption1 uuid, order1 uuid, provider uuid, booking1 uuid,
  driver1 uuid, campaign1 uuid
);
insert into zz449
select md5('zz449:owner')::uuid, md5('zz449:cashier')::uuid,
       md5('zz449:customer')::uuid, md5('zz449:customer2')::uuid,
       md5('zz449:provider_user')::uuid, md5('zz449:admin_user')::uuid,
       md5('zz449:shop')::uuid, md5('zz449:shop_suspended')::uuid,
       md5('zz449:branch1')::uuid, md5('zz449:product1')::uuid,
       md5('zz449:product2')::uuid, md5('zz449:mgroup1')::uuid,
       md5('zz449:moption1')::uuid, md5('zz449:order1')::uuid,
       md5('zz449:provider')::uuid, md5('zz449:booking1')::uuid,
       md5('zz449:driver1')::uuid, md5('zz449:campaign1')::uuid
-- zz449 has no key to conflict on, so the id row is guarded by hand: one row,
-- however many times this runs, even if the harness did not drop it first.
where not exists (select 1 from zz449);
grant select on table zz449 to authenticated, anon;

insert into auth.users(id, email)
select u, 'zz449.' || n || '@example.invalid'
from (values ((select owner from zz449), 'owner'),
             ((select cashier from zz449), 'cashier'),
             ((select customer from zz449), 'customer'),
             ((select customer2 from zz449), 'customer2'),
             ((select provider_user from zz449), 'provider'),
             ((select admin_user from zz449), 'admin')) as x(u, n)
on conflict do nothing;

-- The role goes on AFTER the insert on purpose: in the real schema
-- handle_new_user() has already created these as customers, so a fixture that
-- inserted role = 'owner' up front would hit ON CONFLICT DO NOTHING and leave
-- the row a customer.
insert into public.users(id, email, role, user_type, verification_status, username, account_status)
select u, 'zz449.' || n || '@example.invalid', r, 'customer', 'approved',
       'zz449' || n, 'active'
from (values ((select owner from zz449), 'owner', 'customer'),
             ((select cashier from zz449), 'cashier', 'customer'),
             ((select customer from zz449), 'customer', 'customer'),
             ((select customer2 from zz449), 'customer2', 'customer'),
             ((select provider_user from zz449), 'provider', 'customer'),
             ((select admin_user from zz449), 'admin', 'owner')) as x(u, n, r)
on conflict (id) do update set username = excluded.username, account_status = 'active', role = excluded.role;

insert into public.merchants(id, name, owner_user_id, type, status, delivery_fee, min_order, delivery_time_min, email, phone) values
  ((select shop from zz449), 'zz449-cafe', (select owner from zz449), 'cafe', 'active', 15, 50, 30, 'zz449-shop@example.invalid', '01000000449'),
  ((select shop_suspended from zz449), 'zz449-closed', (select owner from zz449), 'cafe', 'suspended', 15, 50, 30, NULL, NULL)
on conflict do nothing;
insert into public.branches(id, merchant_id, name, is_primary) values
  ((select branch1 from zz449), (select shop from zz449), 'zz449-b1', true)
on conflict do nothing;
insert into public.products(id, merchant_id, name, name_ar, price, stock_quantity, barcode, sku) values
  ((select product1 from zz449), (select shop from zz449), 'zz449-item', 'صنف', 100, 7, '6224490001', 'ZZ449SKU'),
  ((select product2 from zz449), (select shop_suspended from zz449), 'zz449-item2', 'صنف', 200, 3, '6224490002', 'ZZ449SKB')
on conflict do nothing;
insert into public.product_modifier_groups(id, product_id, name) values
  ((select mgroup1 from zz449), (select product1 from zz449), 'zz449-size')
on conflict do nothing;
insert into public.product_modifier_options(id, group_id, name, price_adjustment) values
  ((select moption1 from zz449), (select mgroup1 from zz449), 'zz449-large', 10)
on conflict do nothing;
insert into public.orders(id, user_id, merchant_id, status, subtotal, total_amount) values
  ((select order1 from zz449), (select customer from zz449), (select shop from zz449), 'pending', 235, 250)
on conflict do nothing;
insert into public.order_tracking(id, order_id, status) values
  (md5('zz449:order_tracking:1')::uuid, (select order1 from zz449), 'pending')
on conflict do nothing;
insert into public.reviews(id, user_id, merchant_id, product_id, rating) values
  (md5('zz449:review:1')::uuid, (select customer from zz449), (select shop from zz449), (select product1 from zz449), 5)
on conflict do nothing;
insert into public.offers(id, merchant_id, title, discount_type, discount_value, is_active) values
  (md5('zz449:offer:1')::uuid, (select shop from zz449), 'zz449-offer', 'percentage', 10, true)
on conflict do nothing;
insert into public.pos_sales(id, merchant_id, branch_id, cashier_user_id, total_amount, items, subtotal, status) values
  (md5('zz449:pos_sale:1')::uuid, (select shop from zz449), (select branch1 from zz449), (select cashier from zz449),
   115, '[{"product_id":"x","name":"zz449-item","qty":1,"unit_price":100}]'::jsonb, 115, 'completed')
on conflict do nothing;
insert into public.service_providers(id, user_id, name, category_type, is_available, latitude, longitude) values
  ((select provider_user from zz449), (select provider_user from zz449), 'zz449-plumber', 'plumbing',
   true, 30.0444196, 31.2357116)
on conflict do nothing;
insert into public.service_bookings(id, user_id, provider_id, provider_name, category_type, scheduled_date, scheduled_time, status) values
  ((select booking1 from zz449), (select customer from zz449), (select provider_user from zz449),
   'zz449-plumber', 'plumbing', current_date + 1, '10:00', 'pending')
on conflict do nothing;
insert into public.provider_documents(id, provider_id, doc_type) values
  (md5('zz449:provider_document:1')::uuid, (select provider_user from zz449), 'license')
on conflict do nothing;
insert into public.drivers(id, user_id, full_name, phone, is_online) values
  ((select driver1 from zz449), (select customer2 from zz449), 'zz449-driver', '01000000449', true)
on conflict do nothing;
insert into public.driver_locations(driver_id, latitude, longitude) values
  ((select driver1 from zz449), 30.05, 31.24)
on conflict do nothing;
insert into public.campaigns(id, code, name_en, name_ar, campaign_type, status, created_by, benefit) values
  ((select campaign1 from zz449), 'ZZ449C', 'zz449-campaign', 'حملة', 'offer', 'draft', (select owner from zz449), '{}'::jsonb)
on conflict do nothing;
insert into public.merchant_staff(merchant_id, user_id, username, full_name, role, branch_id, is_active, must_change_password) values
  ((select shop from zz449), (select cashier from zz449), 'zz449cashier', 'Cashier', 'cashier', (select branch1 from zz449), true, false)
on conflict do nothing;
insert into public.merchant_staff_settings(merchant_id, settings) values
  ((select shop from zz449), '{"cashier_custom_lines": true}'::jsonb)
on conflict do nothing;

-- The re-runnability check. These hold after one apply and after any number of
-- them, so a second apply that half-did something fails here, at the seed,
-- instead of surfacing as a mystery inside whichever suite ran next. They run
-- on every apply, including the one where every insert above was a no-op.
DO $$
BEGIN
  ASSERT (SELECT count(*) FROM public.zz449) = 1,
    '449 seed: zz449 must hold exactly one row, however many times the seed ran';
  ASSERT (SELECT count(*) FROM public.users WHERE email LIKE 'zz449.%@example.invalid') = 6,
    '449 seed: expected six seeded users';
  ASSERT (SELECT count(*) FROM public.merchants WHERE name LIKE 'zz449-%') = 2,
    '449 seed: expected two seeded merchants';
  ASSERT (SELECT count(*) FROM public.products WHERE name LIKE 'zz449-%') = 2,
    '449 seed: expected two seeded products';
  ASSERT (SELECT count(*) FROM public.orders WHERE id = (SELECT order1 FROM public.zz449)) = 1,
    '449 seed: the seeded order must appear once';
  ASSERT (SELECT count(*) FROM public.merchant_staff WHERE username = 'zz449cashier') = 1,
    '449 seed: the seeded staff row must appear once';
END $$;

COMMIT;
