-- 1448: a phone becomes the owner a shop belongs to, or the operator is told why it did not.
--
-- The defect this pins is the one 1444 could not close on its own: the platform owner was refused a shop
-- with no owner (OWNER_REQUIRED) and had no way to name the villager, because the only identifier he holds
-- is a phone number and nothing in the tree turns a phone into a users.id.
--
-- Seven things are asserted, and each one is a different sentence for the operator:
--   1. a merchant creating his own shop is told OWNER_NOT_PERMITTED - the POS reads that as "carry on as
--      yourself", so it must be this reason and not a generic failure
--   2. a number nobody has is MERCHANT_NOT_FOUND, not "no such shop" and not a silent ok
--   3. a number that is not a number is PHONE_REQUIRED, refused before any query runs
--   4. an unverified number does not resolve, by 472's rule - it must be MERCHANT_NOT_FOUND even though a
--      users row carries it, because a number nobody proved is not a handle for whose money this is
--   5. exactly one verified number resolves to that account's id
--   6. the id it resolves to is what cashier_create_shop then uses: the shop is owned by the merchant, and
--      its email and phone come from the merchant's row rather than the operator's
--   7. two accounts carrying one number is REFUSED rather than resolved to one of them, and the refusal
--      carries the count. This is the case where picking wrong routes a shop's money to the wrong person,
--      so it is tested rather than left to the branch being present in the body.
--
-- CASE 7 CANNOT BE REACHED ON THE SHIPPED SCHEMA, and that is why it drops an index. 388's
-- users_normalized_phone_unique is a UNIQUE index on _normalize_egypt_phone(phone) over every non-blank
-- phone, verified or not, so two accounts cannot share a number at all and the >1 branch is dead code
-- while that index stands. Dropping it inside this transaction is the only way to exercise the branch;
-- the ROLLBACK at the end of the file restores it, and the case asserts the index is there before it
-- drops it, so a tree where it has already gone fails here instead of quietly proving nothing. What this
-- case therefore proves is the branch, not the production state: if the index is ever dropped, this is
-- what stands between two merchants and a misrouted shop, and it is now known to work.
--
-- Fixtures are named zz1448. Synthetic only.

BEGIN;

DO $test$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_villager uuid := gen_random_uuid();
  v_other uuid := gen_random_uuid();
  v_dup1 uuid := gen_random_uuid();
  v_dup2 uuid := gen_random_uuid();
  v_res jsonb;
  v_shop uuid;
  v_row record;
BEGIN
  -- the platform owner, the villager whose shop is being created, and a third account that shares no number
  INSERT INTO auth.users(id, email) VALUES
    (v_owner,    'zz1448owner@example.invalid'),
    (v_villager, 'zz1448villager@example.invalid'),
    (v_other,    'zz1448other@example.invalid')
    ON CONFLICT DO NOTHING;

  INSERT INTO public.users(id, email, role, user_type, verification_status, username, account_status,
                           phone, phone_verified_at)
    VALUES
    (v_owner,    'zz1448owner@example.invalid',    'owner',    'customer', 'approved', 'zz1448owner',    'active',
     NULL, NULL),
    (v_villager, 'zz1448villager@example.invalid', 'customer', 'customer', 'approved', 'zz1448villager', 'active',
     '+201000001448', now()),
    (v_other,    'zz1448other@example.invalid',    'customer', 'customer', 'approved', 'zz1448other',    'active',
     '+201000002448', NULL)
    -- The trigger sets a default role; restate it so the owner really is one (1444's test does the same).
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role,
                                   phone = EXCLUDED.phone,
                                   phone_verified_at = EXCLUDED.phone_verified_at,
                                   account_status = EXCLUDED.account_status;

  -- 1) the villager is not the platform owner: he may not look anybody up
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_villager, 'role', 'authenticated')::text, true);
  v_res := public.cashier_lookup_merchant_by_phone('01000001448');
  ASSERT v_res->>'reason' = 'OWNER_NOT_PERMITTED',
    format('1448: a non-owner lookup answered %s, expected OWNER_NOT_PERMITTED', v_res);

  -- from here the platform owner is the caller
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);

  -- 2) a well-formed number nobody holds
  v_res := public.cashier_lookup_merchant_by_phone('01099999999');
  ASSERT v_res->>'reason' = 'MERCHANT_NOT_FOUND',
    format('1448: an unknown number answered %s, expected MERCHANT_NOT_FOUND', v_res);

  -- 3) not a number at all, refused before the query
  v_res := public.cashier_lookup_merchant_by_phone('  ');
  ASSERT v_res->>'reason' = 'PHONE_REQUIRED',
    format('1448: a blank number answered %s, expected PHONE_REQUIRED', v_res);

  -- 4) a number that exists but was never verified does not resolve
  v_res := public.cashier_lookup_merchant_by_phone('01000002448');
  ASSERT v_res->>'reason' = 'MERCHANT_NOT_FOUND',
    format('1448: an unverified number answered %s, expected MERCHANT_NOT_FOUND (472: unverified is not a handle)', v_res);

  -- 5) the one verified number resolves to the merchant, whatever shape the operator typed
  v_res := public.cashier_lookup_merchant_by_phone('+20 100 000 1448');
  ASSERT v_res->>'ok' = 'true',
    format('1448: the verified number answered %s, expected ok', v_res);
  ASSERT (v_res->>'owner_user_id')::uuid = v_villager,
    format('1448: the verified number resolved to %s, expected the merchant %s', v_res->>'owner_user_id', v_villager);

  -- 6) and that id is what the create door uses: the shop is the merchant's, with the merchant's contact
  v_res := public.cashier_create_shop('zz1448-shop', 'general', v_villager);
  ASSERT v_res->>'ok' = 'true',
    format('1448: creating the shop for the merchant answered %s', v_res);
  ASSERT (v_res->>'owner_user_id')::uuid = v_villager,
    format('1448: the created shop is owned by %s, expected the merchant %s', v_res->>'owner_user_id', v_villager);
  v_shop := (v_res->>'shop_id')::uuid;

  SELECT owner_user_id, email, phone INTO v_row FROM public.merchants WHERE id = v_shop;
  ASSERT v_row.owner_user_id = v_villager,
    format('1448: the merchants row is owned by %s, expected the merchant', v_row.owner_user_id);
  ASSERT v_row.email = 'zz1448villager@example.invalid',
    format('1448: the shop email is %s, expected the merchant''s own', v_row.email);
  ASSERT v_row.phone = '+201000001448',
    format('1448: the shop phone is %s, expected the merchant''s own', v_row.phone);
  -- 7) two accounts, one number: refused with the count, and no id to pick
  ASSERT to_regclass('public.users_normalized_phone_unique') IS NOT NULL,
    '1448: 388''s unique normalized-phone index is gone, so this case can no longer prove anything - re-read it';
  DROP INDEX public.users_normalized_phone_unique;

  INSERT INTO auth.users(id, email) VALUES
    (v_dup1, 'zz1448dup1@example.invalid'),
    (v_dup2, 'zz1448dup2@example.invalid')
    ON CONFLICT DO NOTHING;
  INSERT INTO public.users(id, email, role, user_type, verification_status, username, account_status,
                           phone, phone_verified_at)
    VALUES
    (v_dup1, 'zz1448dup1@example.invalid', 'customer', 'customer', 'approved', 'zz1448dup1', 'active',
     '+201000003448', now()),
    (v_dup2, 'zz1448dup2@example.invalid', 'customer', 'customer', 'approved', 'zz1448dup2', 'active',
     '+201000003448', now())
    ON CONFLICT (id) DO UPDATE SET phone = EXCLUDED.phone,
                                   phone_verified_at = EXCLUDED.phone_verified_at,
                                   account_status = EXCLUDED.account_status;

  v_res := public.cashier_lookup_merchant_by_phone('01000003448');
  ASSERT v_res->>'reason' = 'MERCHANT_AMBIGUOUS',
    format('1448: two accounts on one number answered %s, expected MERCHANT_AMBIGUOUS', v_res);
  ASSERT (v_res->>'matches')::int = 2,
    format('1448: the ambiguous refusal reported %s matches, expected 2', v_res->>'matches');
  ASSERT (v_res ? 'owner_user_id') = false,
    format('1448: the ambiguous refusal carried an owner id (%s) - a machine must not pick between two accounts', v_res);
END
$test$;

ROLLBACK;
