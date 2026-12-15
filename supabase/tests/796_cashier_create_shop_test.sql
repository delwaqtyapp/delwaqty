-- Run after 796. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
--
-- cashier_create_shop is the only way an account names its own shop, and the
-- till's whole linking path rests on five promises: one shop per account, the
-- same id on a retry, pending and closed so no customer can see it, no shop
-- at all for an account the platform has suspended, and a type the cashier
-- is not sold for refused by name - never silently stored as 'general'
-- (the shop-types alignment; the full type matrix lives in
-- shop_types_alignment_test.sql).
--
-- Every expected refusal asserts the intended reason, not just "an error".
--
-- The call is made as `authenticated`, because that is who makes it in the app.
-- The rows it leaves behind are read as postgres: authenticated holds no SELECT
-- on public.merchants or public.cashier_accounts by design (556, 757) - the till
-- learns its shop through the definer resolver, never by a table read - so a
-- fixture read made as that role would fail with 42501 and prove nothing. The
-- ids cross from the call to the check through transaction-local settings.
BEGIN;

CREATE TEMP TABLE t796 (buyer uuid, other uuid, suspended uuid) ON COMMIT DROP;
INSERT INTO t796 VALUES (gen_random_uuid(), gen_random_uuid(), gen_random_uuid());

INSERT INTO auth.users(id, email)
  SELECT buyer, 'z796.buyer@example.invalid' FROM t796
  UNION ALL SELECT other, 'z796.other@example.invalid' FROM t796
  UNION ALL SELECT suspended, 'z796.suspended@example.invalid' FROM t796;

UPDATE public.users SET account_status = 'active'
 WHERE id IN (SELECT buyer FROM t796 UNION SELECT other FROM t796);
UPDATE public.users SET account_status = 'suspended'
 WHERE id IN (SELECT suspended FROM t796);

SELECT set_config('z796.buyer', buyer::text, true),
       set_config('z796.other', other::text, true),
       set_config('z796.suspended', suspended::text, true)
  FROM t796;

-- 1-2: the happy path and the retry, called as the signed-in account
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
  v_owner uuid := current_setting('z796.buyer')::uuid;
  v_shop uuid;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

  r := public.cashier_create_shop('بقالة النور', 'grocery');
  ASSERT (r->>'ok')::boolean, '796 a: create refused: ' || r::text;
  ASSERT (r->>'created')::boolean, '796 b: the first call must create';
  v_shop := (r->>'shop_id')::uuid;
  PERFORM set_config('z796.buyer_shop', v_shop::text, true);

  -- The retry: a lost answer, a second tap, a restart. Same shop, no second row.
  r := public.cashier_create_shop('اسم تاني', 'general');
  ASSERT (r->>'created')::boolean = false, '796 e: the retry created a second shop';
  ASSERT (r->>'shop_id')::uuid = v_shop, '796 f: the retry returned a different shop';
END $$;
RESET ROLE;

-- 3-4: what the call left behind - pending, closed, one shop, labelled cashier
DO $$
DECLARE
  v_owner uuid := current_setting('z796.buyer')::uuid;
  v_shop uuid := current_setting('z796.buyer_shop')::uuid;
  v_status text;
  v_open boolean;
BEGIN
  SELECT status, is_open INTO v_status, v_open FROM public.merchants WHERE id = v_shop;
  ASSERT v_status = 'pending', '796 c: a cashier shop must start pending, got ' || coalesce(v_status, 'null');
  ASSERT NOT v_open, '796 d: a pending shop must not be open';
  ASSERT (SELECT count(*) FROM public.merchants WHERE owner_user_id = v_owner) = 1,
    '796 g: the account owns more than one shop';
  ASSERT EXISTS (SELECT 1 FROM public.cashier_accounts WHERE user_id = v_owner),
    '796 h: the account is not labelled a cashier account';
END $$;

-- 5: a name the shop cannot use is refused before anything is created
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
  v_owner uuid := current_setting('z796.other')::uuid;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

  r := public.cashier_create_shop('x', 'grocery');
  ASSERT (r->>'ok')::boolean = false AND r->>'reason' = 'NAME_REQUIRED',
    '796 i: a one-character name was accepted: ' || r::text;
END $$;
RESET ROLE;

DO $$
BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM public.merchants
                      WHERE owner_user_id = current_setting('z796.other')::uuid),
    '796 j: the refused call still created a shop';
END $$;

-- 6: an unknown type is refused by name and creates nothing. The silent
-- fallback to 'general' this section used to pin hid every mis-typed shop;
-- the alignment migration replaced it with a loud refusal, and 1387
-- names an unknown spelling UNKNOWN_SHOP_TYPE.
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
  v_owner uuid := current_setting('z796.other')::uuid;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

  r := public.cashier_create_shop('محل', 'not_a_real_type');
  ASSERT (r->>'ok')::boolean = false AND r->>'reason' = 'UNKNOWN_SHOP_TYPE',
    '796 k: an unknown type was not refused loudly: ' || r::text;
END $$;
RESET ROLE;

DO $$
BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM public.merchants
                      WHERE owner_user_id = current_setting('z796.other')::uuid),
    '796 l: the refused type still created a shop';
END $$;

-- 7: a suspended account names nothing
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
  v_owner uuid := current_setting('z796.suspended')::uuid;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

  r := public.cashier_create_shop('محل مقفول', 'grocery');
  ASSERT (r->>'ok')::boolean = false AND r->>'reason' = 'ACCOUNT_NOT_ACTIVE',
    '796 m: a suspended account was not refused: ' || r::text;
END $$;
RESET ROLE;

DO $$
BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM public.merchants
                      WHERE owner_user_id = current_setting('z796.suspended')::uuid),
    '796 n: a suspended account now owns a shop';
END $$;

-- 8: no identity at all
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  v_msg text;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', '', true);
  BEGIN
    PERFORM public.cashier_create_shop('بلا مستخدم', 'grocery');
    RAISE EXCEPTION 'z796 sentinel: an unauthenticated call returned';
  EXCEPTION WHEN SQLSTATE 'P0001' THEN
    GET STACKED DIAGNOSTICS v_msg = MESSAGE_TEXT;
    ASSERT v_msg = 'Not authenticated', '796 o: wrong refusal: ' || v_msg;
  END;
END $$;
RESET ROLE;

ROLLBACK;
