-- 1444: a shop created through the cashier belongs to the merchant it was created for.
--
-- This file proves the POINT rather than the mechanism: a shop created by the platform owner for a second
-- person belongs to that person, that person can sell on it, and the operator who created it cannot. The
-- refusal is asserted rather than left to be discovered, because after 1444 it is the actual state of the
-- world: merchant_staff refuses the platform owner (442:66-80, "the shop owner and platform admins are not
-- staff"), so during setup the merchant signs in on their own device and runs the till themselves.
--
-- What each section pins, in the order the money would leak:
--   A  the platform owner cannot create a shop without naming the merchant (OWNER_REQUIRED), so the old
--      default - owner_user_id = whoever pressed the button - is gone from the door the cashier calls;
--   B  naming the merchant puts ownership on the merchant, and the shop starts pending and closed as before;
--   C  a retry returns the same shop instead of creating a second one, and the merchant owns exactly one;
--   D  a merchant creating their own shop is unchanged: they own it, as they always did;
--   E  a non-owner cannot name somebody else as the owner (OWNER_NOT_PERMITTED), so the parameter is not a
--      general-purpose grant;
--   F  the operator is REFUSED by _cashier_actor on the shop he created, and the merchant is admitted as its
--      owner - the negative half is as load-bearing as the positive one;
--   G  the merchant's own sale lands on that shop, and the shop's owner is still the merchant afterwards.
--
-- Executed, not merely cut. Run on a PostgreSQL 17.11 harness with the migration chain built from this head:
-- 17 of 17, plan declared and recorded results equal to it. It also ran in CI at b83bbbb8 - step 14 reports
-- "mode=tap plan=17 ok=17 not_ok=0 mismatch=0". The caveat that survives is the harness, not the CI gap: that
-- harness applies 555 of 561 migrations and its six holes (906, 1236, 1287, 1392 compare against a fixed residue
-- set from the real Supabase base image, and 1412 and 1439 cascade) are not caused by this patch.
--
-- Fixtures are named z1444 and everything rolls back.

BEGIN;
SELECT plan(17);

CREATE TEMP TABLE _t1444 (owner uuid, villager uuid, other uuid, shop uuid, own_shop uuid,
                          r_required jsonb, r_created jsonb, r_replay jsonb, r_other jsonb, r_self jsonb);

SELECT lives_ok($t$
DO $f$
DECLARE
  v_owner    uuid := gen_random_uuid();
  v_villager uuid := gen_random_uuid();
  v_other    uuid := gen_random_uuid();
  v_r        jsonb;
BEGIN
  INSERT INTO auth.users(id, email) VALUES
    (v_owner,    'z1444.owner@example.invalid'),
    (v_villager, 'z1444.villager@example.invalid'),
    (v_other,    'z1444.other@example.invalid');
  INSERT INTO public.users(id, email, role) VALUES
    (v_owner,    'z1444.owner@example.invalid',    'owner'),
    (v_villager, 'z1444.villager@example.invalid', 'customer'),
    (v_other,    'z1444.other@example.invalid',    'merchant')
    -- 1444: the baseline's on_auth_user_created trigger has already created these rows, so an
    -- ON CONFLICT DO NOTHING here would leave every account at the trigger's default role and
    -- the platform owner would not be an owner. Restate the role instead.
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;

  -- A. the platform owner, naming nobody: refused, and nothing is created.
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  v_r := public.cashier_create_shop('z1444 unnamed', 'general');

  -- B. the platform owner, naming the villager: the shop is the villager's.
  INSERT INTO _t1444(owner, villager, other, r_required)
  VALUES (v_owner, v_villager, v_other, v_r);

  UPDATE _t1444 SET r_created = public.cashier_create_shop('z1444 villager shop', 'general', v_villager);

  -- C. the same call again: the replay, not a second shop.
  UPDATE _t1444 SET r_replay = public.cashier_create_shop('z1444 villager shop', 'general', v_villager);

  -- D. a merchant creating their own shop: unchanged, they own it.
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_other, 'role', 'authenticated')::text, true);
  UPDATE _t1444 SET r_self = public.cashier_create_shop('z1444 own shop', 'general');

  -- E. a merchant naming somebody else: refused.
  UPDATE _t1444 SET r_other = public.cashier_create_shop('z1444 not mine', 'general', v_villager);

  UPDATE _t1444 SET shop = (r_created->>'shop_id')::uuid,
                     own_shop = (r_self->>'shop_id')::uuid;

  -- F/G fixture: a licence, a product and an open shift on the villager's shop, so the merchant can sell.
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, pro, status, grace_days)
    SELECT shop, '1444-K1', 'core_monthly', true, 'active', 3 FROM _t1444;
  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity)
    SELECT gen_random_uuid(), shop, 'z1444 widget', 100, 10 FROM _t1444;
  INSERT INTO public.pos_shifts(id, merchant_id, opened_by, opened_at, opening_float)
    SELECT gen_random_uuid(), shop, villager, now() - interval '30 minutes', 0 FROM _t1444;
END $f$;
$t$, 'z1444: the fixture and the five creation calls run');

-- A. the old default is gone from the door the cashier calls.
SELECT is((SELECT r_required->>'reason' FROM _t1444), 'OWNER_REQUIRED',
  'A: the platform owner cannot create a shop without naming the merchant');
SELECT is((SELECT count(*) FROM public.merchants m JOIN _t1444 t ON m.name = 'z1444 unnamed'), 0::bigint,
  'A: the refused call created no shop at all');

-- B. ownership lands on the merchant, and the shop is pending and closed as before.
SELECT ok((SELECT (r_created->>'ok')::boolean FROM _t1444), 'B: naming the merchant creates the shop');
SELECT is((SELECT (r_created->>'owner_user_id')::uuid FROM _t1444), (SELECT villager FROM _t1444),
  'B: the answer names the merchant as the owner');
SELECT is((SELECT m.owner_user_id FROM public.merchants m JOIN _t1444 t ON m.id = t.shop),
          (SELECT villager FROM _t1444),
  'B: the shop row belongs to the merchant, not to the operator who created it');
SELECT is((SELECT m.status || '/' || m.is_open::text FROM public.merchants m JOIN _t1444 t ON m.id = t.shop),
          'pending/false',
  'B: the shop still starts pending and closed, as before');

-- C. the retry is a replay, and the merchant owns exactly one shop.
SELECT ok((SELECT NOT (r_replay->>'created')::boolean AND (r_replay->>'shop_id')::uuid = shop FROM _t1444),
  'C: a retry returns the same shop instead of creating a second one');
SELECT is((SELECT count(*) FROM public.merchants m JOIN _t1444 t ON m.owner_user_id = t.villager), 1::bigint,
  'C: the merchant owns exactly one shop');

-- D. the merchant's own path is untouched.
SELECT ok((SELECT (r_self->>'ok')::boolean AND (r_self->>'owner_user_id')::uuid = other FROM _t1444),
  'D: a merchant creating their own shop still owns it');
SELECT isnt((SELECT own_shop FROM _t1444), (SELECT shop FROM _t1444),
  'D: the merchant own shop is a different shop from the one created for the villager');

-- E. the parameter is not a general-purpose grant.
SELECT is((SELECT r_other->>'reason' FROM _t1444), 'OWNER_NOT_PERMITTED',
  'E: a non-owner cannot name somebody else as the shop owner');

-- F. the negative half: the operator is refused on the shop he created; the merchant is admitted as owner.
SELECT set_config('request.jwt.claim.sub', (SELECT owner::text FROM _t1444), true);
SELECT throws_ok(
  format('SELECT public._cashier_actor(%L, NULL, NULL, NULL, false)', (SELECT shop FROM _t1444)),
  '42501', 'NOT_ALLOWED',
  'F: the operator who created the shop is refused by _cashier_actor');

SELECT set_config('request.jwt.claim.sub', (SELECT villager::text FROM _t1444), true);
SELECT is((SELECT (public._cashier_actor(shop, NULL, NULL, NULL, false)).actor_kind FROM _t1444), 'owner',
  'F: the merchant is admitted as the shop owner');

-- G. the merchant sells on it, and the money lands on the merchant's shop.
SELECT lives_ok($g$
DO $f$
DECLARE
  t record;
  v_r jsonb;
BEGIN
  SELECT * INTO t FROM _t1444;
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', t.villager, 'role', 'authenticated')::text, true);
  v_r := public.cashier_sync_push(t.shop, jsonb_build_array(jsonb_build_object(
    'type', 'sale', 'op_id', gen_random_uuid(), 'created_offline_at', now() - interval '5 minutes',
    'payload', jsonb_build_object(
      'shift_id', (SELECT id FROM public.pos_shifts WHERE merchant_id = t.shop ORDER BY opened_at DESC LIMIT 1),
      'items', jsonb_build_array(jsonb_build_object(
        'product_id', (SELECT id FROM public.products WHERE merchant_id = t.shop LIMIT 1),
        'qty', 1, 'unit_price', 100)),
      'payments', jsonb_build_array(jsonb_build_object('method', 'cash', 'amount', 100))))));
  ASSERT (v_r->'results'->0->>'ok')::boolean,
    format('G: the merchant sale must be accepted: %s', v_r::text);
END $f$;
$g$, 'G: the merchant sells on the shop created for them');

SELECT is((SELECT count(*) FROM public.pos_sales s JOIN _t1444 t ON s.merchant_id = t.shop), 1::bigint,
  'G: the sale landed on that shop and on no other');
SELECT is((SELECT m.owner_user_id FROM public.merchants m JOIN _t1444 t ON m.id = t.shop),
          (SELECT villager FROM _t1444),
  'G: the shop still belongs to the merchant after the sale');

SELECT * FROM finish();
ROLLBACK;
