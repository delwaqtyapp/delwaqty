-- The merchant app asks "which shop am I" with no argument, and until now the answer for an owner
-- with two shops was decided by row order.
--
-- public.get_my_merchant_profile() (449:321) reads:
--
--   SELECT * INTO v_row FROM public.merchants
--    WHERE owner_user_id = auth.uid() OR id = auth.uid()
--    ORDER BY created_at LIMIT 1;
--
-- No status filter and no tie-break. 449's own suite asserted that this returns the active shop,
-- and it passed for weeks because the two shops in its seed are inserted in one statement and share
-- one created_at, so the planner happened to walk the active one first. That is a coin landing, not
-- a rule.
--
-- This file makes the coin visible. The two shops here have created_at values that differ by a day
-- on purpose, and the suspended one is the older, so the current body returns it every time rather
-- than most of the time. Written before the fix: it must fail against the function as it stands, and
-- a green run against the unfixed body means this file is not testing what it claims to.
--
-- Fixtures are synthetic and the file rolls itself back.
-- Unexecuted in the author's environment (no database there); CI is its first run.

BEGIN;

CREATE TEMP TABLE zz1290 ON COMMIT DROP AS
SELECT gen_random_uuid() AS owner_two, gen_random_uuid() AS owner_one,
       gen_random_uuid() AS shop_active, gen_random_uuid() AS shop_suspended,
       gen_random_uuid() AS lone_suspended;

INSERT INTO auth.users(id, email)
SELECT owner_two, 'zz1290.two@example.invalid' FROM zz1290
UNION ALL SELECT owner_one, 'zz1290.one@example.invalid' FROM zz1290;

INSERT INTO public.users(id, email, role, user_type, verification_status, username, account_status)
SELECT owner_two, 'zz1290.two@example.invalid', 'customer', 'customer', 'approved', 'zz1290two', 'active' FROM zz1290
UNION ALL
SELECT owner_one, 'zz1290.one@example.invalid', 'customer', 'customer', 'approved', 'zz1290one', 'active' FROM zz1290
ON CONFLICT (id) DO NOTHING;

-- The suspended shop is the OLDER one, and the two created_at values are set explicitly so the
-- order the function sees is a fact rather than a plan.
INSERT INTO public.merchants(id, name, owner_user_id, type, status, created_at)
SELECT shop_suspended, 'zz1290-closed', owner_two, 'cafe', 'suspended', now() - interval '1 day' FROM zz1290
UNION ALL
SELECT shop_active, 'zz1290-open', owner_two, 'cafe', 'active', now() FROM zz1290;

-- A second owner with only a suspended shop: the fix must not answer NULL to that merchant, whose
-- app would then have no shop at all.
INSERT INTO public.merchants(id, name, owner_user_id, type, status, created_at)
SELECT lone_suspended, 'zz1290-only', owner_one, 'cafe', 'suspended', now() FROM zz1290;

-- The fixture reads back the state it just set, before anything is asserted about it.
DO $$
DECLARE v_two uuid; v_one uuid; v_active uuid; v_susp uuid;
BEGIN
  SELECT owner_two, owner_one, shop_active, shop_suspended
    INTO v_two, v_one, v_active, v_susp FROM zz1290;
  ASSERT (SELECT count(*) FROM public.merchants WHERE owner_user_id = v_two) = 2,
    'fixture: the two-shop owner does not have exactly two shops';
  ASSERT (SELECT created_at FROM public.merchants WHERE id = v_susp)
         < (SELECT created_at FROM public.merchants WHERE id = v_active),
    'fixture: the suspended shop is not the older one, so this file would not be testing the order';
  ASSERT (SELECT status FROM public.merchants WHERE id = v_active) = 'active', 'fixture: active shop is not active';
  ASSERT (SELECT status FROM public.merchants WHERE id = v_susp) = 'suspended', 'fixture: suspended shop is not suspended';
END $$;

-- ─── 1. the owner with two shops opens into the active one ───
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  jsonb_build_object('sub', (SELECT owner_two FROM zz1290))::text, true) \g /dev/null
DO $$
DECLARE v jsonb; v_active uuid; v_susp uuid;
BEGIN
  SELECT shop_active, shop_suspended INTO v_active, v_susp FROM zz1290;
  v := public.get_my_merchant_profile();
  ASSERT v IS NOT NULL, 'the owner with two shops got no profile at all';
  ASSERT (v->>'id')::uuid = v_active,
    'the merchant app opened the suspended shop (or the wrong row): expected the active shop '
    || v_active::text || ', got ' || COALESCE(v->>'id', 'null')
    || ' (the suspended one is ' || v_susp::text || ')';
  ASSERT v->>'status' = 'active', 'the profile returned is not the active shop: status ' || COALESCE(v->>'status','null');
END $$;
RESET ROLE;

-- ─── 2. the owner whose only shop is suspended still gets it ───
-- A suspended shop is never what the app opens into *when there is a choice*. With no choice, the
-- merchant must still resolve his own row, or his app has nothing to show.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  jsonb_build_object('sub', (SELECT owner_one FROM zz1290))::text, true) \g /dev/null
DO $$
DECLARE v jsonb; v_lone uuid;
BEGIN
  SELECT lone_suspended INTO v_lone FROM zz1290;
  v := public.get_my_merchant_profile();
  ASSERT v IS NOT NULL, 'an owner whose only shop is suspended got no profile';
  ASSERT (v->>'id')::uuid = v_lone, 'the only shop the owner has was not the one returned';
END $$;
RESET ROLE;

ROLLBACK;
