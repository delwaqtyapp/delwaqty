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
-- It did fail in CI, at acaaa547, in the `pgTAP RLS negative tests` job, at line 99 of that revision:
--   ERROR:  the merchant app opened the suspended shop (or the wrong row): expected the active shop
--   <active id>, got <suspended id> (the suspended one is <suspended id>)
-- That head's chain was 476 migrations ending at 1286, so 449's body was still live and the
-- assertion fired on the ordering. The fixture ids are elided here; the job log at that head has
-- them. The fix is supabase/migrations/1290_my_merchant_profile_active_shop.sql on this same branch.
--
-- A second red at 1d30119, at line 172, was `permission denied for table merchants` - a fixture
-- count read under `authenticated`, not the ordering. It proves nothing about which shop is
-- returned and is fixed in c0cef30e. A red for the wrong reason is not evidence.
--
-- The same failure is reproducible by hand, without the migration applied: with 449's
-- `ORDER BY created_at LIMIT 1` live the suspended shop is the older row and this file fails at
-- line 127 of 15a50c6d, the assertion on the shop id. That was verified by hand in the security
-- review of this branch, not by CI.
--
-- `Test` concluded `cancelled` at both of those heads, so it is evidence of neither a red nor a
-- green. This file runs in the pgTAP job, and that job is where a red means something.
--
-- Section 3 covers the case the fix does NOT settle: an owner with two ACTIVE shops gets the older
-- one and cannot reach the other. That is a known gap recorded in 1290's header and in
-- docs/decision-register.md, not a rule, and the assertion says so - so a shop-switching change has
-- to state what it replaced rather than quietly changing a behaviour nobody wrote down.
--
-- Fixtures are synthetic and the file rolls itself back.
-- Executed in CI at 15a50c6d, in the pgTAP job: the chain applied 477 migrations ending at 1290 and
-- this file passed there. Unexecuted in the author's environment, which has no database.
--
-- NUMBERING RULE (main's ruling, 2026-12-09): a migration number is the highest of the tree top and
-- production's applied high-water, plus one, skipping every number already claimed by a pushed file
-- on an open PR. At authoring: tree top 1286, production high-water 1285, so 1287 (#1497), 1288
-- (#1498) and 1289 (#1508) are claimed, 1290 is this branch, 1291 belongs to the DB keeper.

BEGIN;

CREATE TEMP TABLE zz1290 ON COMMIT DROP AS
SELECT gen_random_uuid() AS owner_two, gen_random_uuid() AS owner_one,
       gen_random_uuid() AS shop_active, gen_random_uuid() AS shop_suspended,
       gen_random_uuid() AS lone_suspended,
       gen_random_uuid() AS owner_three, gen_random_uuid() AS shop_old_active,
       gen_random_uuid() AS shop_new_active;

INSERT INTO auth.users(id, email)
SELECT owner_two, 'zz1290.two@example.invalid' FROM zz1290
UNION ALL SELECT owner_one, 'zz1290.one@example.invalid' FROM zz1290
UNION ALL SELECT owner_three, 'zz1290.three@example.invalid' FROM zz1290;

INSERT INTO public.users(id, email, role, user_type, verification_status, username, account_status)
SELECT owner_two, 'zz1290.two@example.invalid', 'customer', 'customer', 'approved', 'zz1290two', 'active' FROM zz1290
UNION ALL
SELECT owner_one, 'zz1290.one@example.invalid', 'customer', 'customer', 'approved', 'zz1290one', 'active' FROM zz1290
UNION ALL
SELECT owner_three, 'zz1290.three@example.invalid', 'customer', 'customer', 'approved', 'zz1290three', 'active' FROM zz1290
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

-- A third owner with two ACTIVE shops. The fix makes this deterministic and does not make it a
-- choice: the older one is returned and the merchant cannot reach the other. This fixture exists so
-- that whoever builds shop switching sees the behaviour they are replacing.
INSERT INTO public.merchants(id, name, owner_user_id, type, status, created_at)
SELECT shop_old_active, 'zz1290-open-old', owner_three, 'cafe', 'active', now() - interval '2 days' FROM zz1290
UNION ALL
SELECT shop_new_active, 'zz1290-open-new', owner_three, 'cafe', 'active', now() - interval '1 day' FROM zz1290;

-- The fixture reads back the state it just set, before anything is asserted about it.
DO $$
DECLARE v_two uuid; v_one uuid; v_active uuid; v_susp uuid;
BEGIN
  SELECT owner_two, owner_one, shop_active, shop_suspended
    INTO v_two, v_one, v_active, v_susp FROM zz1290;
  ASSERT (SELECT count(*) FROM public.merchants WHERE owner_user_id = v_two) = 2,
    'fixture: the two-shop owner does not have exactly two shops';
  ASSERT (SELECT count(*) FROM public.merchants WHERE owner_user_id = v_one) = 1,
    'fixture: the one-shop owner does not have exactly one shop';
  ASSERT (SELECT created_at FROM public.merchants WHERE id = v_susp)
         < (SELECT created_at FROM public.merchants WHERE id = v_active),
    'fixture: the suspended shop is not the older one, so this file would not be testing the order';
  ASSERT (SELECT status FROM public.merchants WHERE id = v_active) = 'active', 'fixture: active shop is not active';
  ASSERT (SELECT status FROM public.merchants WHERE id = v_susp) = 'suspended', 'fixture: suspended shop is not suspended';
  ASSERT (SELECT status FROM public.merchants WHERE id = (SELECT lone_suspended FROM zz1290)) = 'suspended',
    'fixture: the lone shop is not suspended';
  ASSERT (SELECT count(*) FROM public.merchants WHERE owner_user_id = (SELECT owner_three FROM zz1290)) = 2,
    'fixture: the two-active-shop owner does not have exactly two shops';
  ASSERT (SELECT count(*) FROM public.merchants WHERE owner_user_id = (SELECT owner_three FROM zz1290)
           AND status = 'active') = 2,
    'fixture: the two-active-shop owner does not have two ACTIVE shops, so section 3 would be testing the suspended case again';
  ASSERT (SELECT created_at FROM public.merchants WHERE id = (SELECT shop_old_active FROM zz1290))
         < (SELECT created_at FROM public.merchants WHERE id = (SELECT shop_new_active FROM zz1290)),
    'fixture: the older active shop is not the older one, so section 3 would not be testing the tie-break';
END $$;

-- The ids are stashed in session settings before the role switch: the DO blocks below run as
-- authenticated, which holds no privileges on a temp table owned by the session user.
SELECT set_config('zz1290.active', (SELECT shop_active FROM zz1290)::text, true) \g /dev/null
SELECT set_config('zz1290.suspended', (SELECT shop_suspended FROM zz1290)::text, true) \g /dev/null
SELECT set_config('zz1290.lone', (SELECT lone_suspended FROM zz1290)::text, true) \g /dev/null
SELECT set_config('zz1290.owner_two', (SELECT owner_two FROM zz1290)::text, true) \g /dev/null
SELECT set_config('zz1290.owner_one', (SELECT owner_one FROM zz1290)::text, true) \g /dev/null
SELECT set_config('zz1290.owner_three', (SELECT owner_three FROM zz1290)::text, true) \g /dev/null
SELECT set_config('zz1290.old_active', (SELECT shop_old_active FROM zz1290)::text, true) \g /dev/null
SELECT set_config('zz1290.new_active', (SELECT shop_new_active FROM zz1290)::text, true) \g /dev/null

-- ─── 1. the owner with two shops opens into the active one ───
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  jsonb_build_object('sub', current_setting('zz1290.owner_two')::uuid)::text, true) \g /dev/null
DO $$
DECLARE v jsonb; v_active uuid := current_setting('zz1290.active')::uuid;
        v_susp uuid := current_setting('zz1290.suspended')::uuid;
BEGIN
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
  jsonb_build_object('sub', current_setting('zz1290.owner_one')::uuid)::text, true) \g /dev/null
DO $$
DECLARE v jsonb; v_lone uuid := current_setting('zz1290.lone')::uuid;
BEGIN
  v := public.get_my_merchant_profile();
  ASSERT v IS NOT NULL, 'an owner whose only shop is suspended got no profile';
  ASSERT (v->>'id')::uuid = v_lone, 'the only shop the owner has was not the one returned';
END $$;
RESET ROLE;

-- ─── 3. two ACTIVE shops: deterministic, and that is not the same as right ───
-- The tie-break returns the older active shop. The merchant cannot choose between them and the app
-- has no surface to reach the other, which is a known gap written down in 1290's header, not a rule.
-- This section asserts the behaviour as it stands so a shop-switching change has to say what it
-- replaced instead of quietly changing it.
-- The fixture count below is read here, as postgres, and carried in: `authenticated` holds no SELECT
-- on public.merchants, so reading it inside the block under that role is a permission error, not an
-- assertion (CI at 1d30119: "permission denied for table merchants", line 172). The count is data
-- about the fixture, not authority the app has, and it is read before the call the section is about.
SELECT set_config('zz1290.active_count',
  (SELECT count(*)::text FROM public.merchants
    WHERE owner_user_id = current_setting('zz1290.owner_three')::uuid), true) \g /dev/null
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  jsonb_build_object('sub', current_setting('zz1290.owner_three')::uuid)::text, true) \g /dev/null
DO $$
DECLARE v jsonb; v_old uuid := current_setting('zz1290.old_active')::uuid;
        v_new uuid := current_setting('zz1290.new_active')::uuid;
BEGIN
  v := public.get_my_merchant_profile();
  ASSERT v IS NOT NULL, 'the owner with two active shops got no profile';
  ASSERT (v->>'id')::uuid = v_old,
    'with two active shops the tie-break must return the older one (the documented gap): expected '
    || v_old::text || ', got ' || COALESCE(v->>'id', 'null')
    || ' (the newer active shop is ' || v_new::text || ')';
  ASSERT v->>'status' = 'active', 'the returned shop is not active: ' || COALESCE(v->>'status','null');
  -- and the merchant cannot reach the other one: the zero-argument call is the app's only question
  ASSERT current_setting('zz1290.active_count')::bigint = 2,
    'fixture: the two active shops are not both still there (counted as postgres before the switch)';
END $$;
RESET ROLE;

ROLLBACK;
