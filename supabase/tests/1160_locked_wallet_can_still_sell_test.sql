-- A merchant whose wallet is locked can still take a sale.
--
-- A wallet lock stops money moving: payouts, settlement, changing the terms. It
-- is not a shop closure, and nothing in the suite said so until this file. The
-- wallet trigger refuses any products write by a locked merchant except a change
-- confined to stock_quantity and updated_at, so the moment the stock accountant
-- started deriving availability from stock, every sale by a locked merchant would
-- have raised WALLET_LOCKED.
--
-- What this file discriminates: it is green on master, because a master sale
-- changes nothing but stock_quantity, and green with the widened exemption. It is
-- red on a tree that carries the stock accountant's availability work without
-- that exemption - which is the tree the stock series would otherwise merge.
-- Asserted here because nobody would find that in a review: the failure is a
-- wallet error on a sale, and nothing in it names stock.
--
-- Rolled back. Fixtures are named zz1160w so nothing collides.
BEGIN;

create temporary table zz1160w(owner uuid, cashier uuid, merchant uuid, branch uuid, tea uuid);
insert into zz1160w select gen_random_uuid(), gen_random_uuid(), gen_random_uuid(),
  gen_random_uuid(), gen_random_uuid();
grant select on table zz1160w to authenticated;

insert into auth.users(id, email)
select u, 'zz1160w.' || n || '@example.invalid'
from (values ((select owner from zz1160w), 'owner'),
             ((select cashier from zz1160w), 'cashier')) as x(u, n);

insert into public.users(id, email, role, user_type, verification_status, username, account_status)
select u, 'zz1160w.' || n || '@example.invalid', 'customer', 'customer', 'approved',
       'zz1160w' || n, 'active'
from (values ((select owner from zz1160w), 'owner'),
             ((select cashier from zz1160w), 'cashier')) as x(u, n)
on conflict (id) do update set username = excluded.username, account_status = 'active';

insert into public.merchants(id, name, owner_user_id, type, status) values
  ((select merchant from zz1160w), 'zz1160w-shop', (select owner from zz1160w), 'food', 'active');
insert into public.branches(id, merchant_id, name, is_primary) values
  ((select branch from zz1160w), (select merchant from zz1160w), 'zz1160w-b1', true);
insert into public.products(id, merchant_id, name, name_ar, price, stock_quantity) values
  ((select tea from zz1160w), (select merchant from zz1160w), 'zz1160w-tea', 'شاي', 25, 10);
insert into public.merchant_staff(merchant_id, user_id, username, full_name, phone, role, branch_id, must_change_password) values
  ((select merchant from zz1160w), (select cashier from zz1160w), 'zz1160wcashier', 'zz1160w Cashier',
   '01055550201', 'cashier', (select branch from zz1160w), false);

UPDATE public.platform_settings
   SET feature_flags = feature_flags || '{"staff_accounts":true,"cashier_mode_mobile":true}'::jsonb
 WHERE id = 'default';

-- Lock the wallet the way a debt episode does: a negative balance past the debt
-- cap with an episode open. Nothing here writes a lock directly.
insert into public.merchant_wallet_settings(id) values (1) on conflict (id) do nothing;
update public.merchant_wallet_settings set lock_enabled = true where id = 1;
insert into public.merchant_commission_accounts(merchant_id, balance, grace_started_at)
values ((select merchant from zz1160w), -1000, now() - interval '30 days');

-- ============ 1) the fixture really is locked ============
DO $$
BEGIN
  ASSERT public._merchant_lock_state((SELECT merchant FROM zz1160w))->>'state' = 'locked',
    'zz1160w: the fixture did not lock the wallet, so nothing below measures a locked shop: '
      || public._merchant_lock_state((SELECT merchant FROM zz1160w))::text;
END $$;

-- ============ 2) a locked shop still takes money for a sale ============
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', jsonb_build_object('sub', (SELECT cashier FROM zz1160w))::text, true);
SELECT public.staff_shift_open(50, gen_random_uuid());

DO $$
DECLARE
  v_res jsonb;
BEGIN
  BEGIN
    v_res := public.staff_create_walk_in_sale(
      ('[{"product_id":"' || (SELECT tea FROM zz1160w) || '","qty":1}]')::jsonb,
      '[{"method":"cash","amount":25}]', '11600000-0000-4000-8000-000000000001');
  EXCEPTION WHEN others THEN
    RAISE EXCEPTION 'zz1160w: a locked wallet refused a sale: % (%)', SQLERRM, SQLSTATE;
  END;
  ASSERT (v_res ->> 'id') IS NOT NULL, format('zz1160w: the sale returned no id: %s', v_res);
  ASSERT (v_res ->> 'total')::numeric = 25,
    format('zz1160w: the sale charged %s where it should charge 25', v_res ->> 'total');
END $$;
RESET ROLE;

-- ============ 3) and the sale is a sale: row, payment, stock ============
DO $$
DECLARE
  v_stock int;
BEGIN
  ASSERT EXISTS (
    SELECT 1 FROM public.pos_sales
     WHERE idempotency_key = '11600000-0000-4000-8000-000000000001'
       AND merchant_id = (SELECT merchant FROM zz1160w)),
    'zz1160w: the sale returned a total but left no pos_sales row';
  ASSERT (SELECT count(*) FROM public.pos_sale_payments p
            JOIN public.pos_sales s ON s.id = p.sale_id
           WHERE s.idempotency_key = '11600000-0000-4000-8000-000000000001'
             AND p.method = 'cash' AND p.amount = 25) = 1,
    'zz1160w: the cash the customer handed over was not recorded';
  SELECT stock_quantity INTO v_stock FROM public.products WHERE id = (SELECT tea FROM zz1160w);
  ASSERT v_stock = 9, format('zz1160w: the locked sale left stock at %s where it should be 9', v_stock);
END $$;

ROLLBACK;
