-- Run after 796. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
--
-- cashier_create_shop is the only way an account names its own shop, and the
-- till's whole linking path rests on four promises: one shop per account, the
-- same id on a retry, pending and closed so no customer can see it, and no shop
-- at all for an account the platform has suspended.
--
-- Every expected refusal asserts the intended reason, not just "an error".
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

-- 1-4: the happy path, the retry, and what the created shop looks like
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
  v_owner uuid;
  v_shop uuid;
  v_status text;
  v_open boolean;
BEGIN
  SELECT buyer INTO v_owner FROM t796;
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

  r := public.cashier_create_shop('بقالة النور', 'grocery');
  ASSERT (r->>'ok')::boolean, '796 a: create refused: ' || r::text;
  ASSERT (r->>'created')::boolean, '796 b: the first call must create';
  v_shop := (r->>'shop_id')::uuid;

  SELECT status, is_open INTO v_status, v_open FROM public.merchants WHERE id = v_shop;
  ASSERT v_status = 'pending', '796 c: a cashier shop must start pending, got ' || coalesce(v_status, 'null');
  ASSERT NOT v_open, '796 d: a pending shop must not be open';

  -- The retry: a lost answer, a second tap, a restart. Same shop, no second row.
  r := public.cashier_create_shop('اسم تاني', 'general');
  ASSERT (r->>'created')::boolean = false, '796 e: the retry created a second shop';
  ASSERT (r->>'shop_id')::uuid = v_shop, '796 f: the retry returned a different shop';
  ASSERT (SELECT count(*) FROM public.merchants WHERE owner_user_id = v_owner) = 1,
    '796 g: the account owns more than one shop';

  ASSERT EXISTS (SELECT 1 FROM public.cashier_accounts WHERE user_id = v_owner),
    '796 h: the account is not labelled a cashier account';
END $$;
RESET ROLE;

-- 5-6: a name the shop cannot use is refused before anything is created, and an
-- unknown type falls back instead of failing the whole call
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
  v_owner uuid;
  v_type text;
BEGIN
  SELECT other INTO v_owner FROM t796;
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

  r := public.cashier_create_shop('x', 'grocery');
  ASSERT (r->>'ok')::boolean = false AND r->>'reason' = 'NAME_REQUIRED',
    '796 i: a one-character name was accepted: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM public.merchants WHERE owner_user_id = v_owner),
    '796 j: the refused call still created a shop';

  r := public.cashier_create_shop('محل', 'not_a_real_type');
  ASSERT (r->>'ok')::boolean, '796 k: an unknown type failed the whole call: ' || r::text;
  SELECT type INTO v_type FROM public.merchants WHERE id = (r->>'shop_id')::uuid;
  ASSERT v_type = 'general', '796 l: an unknown type must fall back to general, got ' || coalesce(v_type, 'null');
END $$;
RESET ROLE;

-- 7: a suspended account names nothing
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
  v_owner uuid;
BEGIN
  SELECT suspended INTO v_owner FROM t796;
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

  r := public.cashier_create_shop('محل مقفول', 'grocery');
  ASSERT (r->>'ok')::boolean = false AND r->>'reason' = 'ACCOUNT_NOT_ACTIVE',
    '796 m: a suspended account was not refused: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM public.merchants WHERE owner_user_id = v_owner),
    '796 n: a suspended account now owns a shop';
END $$;
RESET ROLE;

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
