-- 1235: both merchant-side insurance refusals report failure, and keep the flag.
-- Run after 1235. Fixtures rolled back.
--
-- WHAT 1235 CHANGED. Two settlement paths answered "insurance is off" with
-- jsonb_build_object('ok', true, 'insurance_disabled', true): the caller was told the
-- call succeeded while nothing was reserved, charged or settled. 1235 rewrites that one
-- return line in each - public.admin_settle_customer_refund_from_merchant_insurance and
-- public.merchant_accept_order_shortfall - to ok = false, insurance_disabled = true,
-- 'code', 'MERCHANT_INSURANCE_OFF'. It is not an exception: the client's _ok() tests
-- ok <> true, so a raised error would be a different contract, not the same fix (1235's
-- own header says so).
--
-- WHY THIS FILE EXISTS. On master the string MERCHANT_INSURANCE_OFF appears only in
-- 1235 and its rollback; `git grep MERCHANT_INSURANCE -- supabase/tests` finds nothing.
-- 1227 calls both functions, but never with the merchant switch as the thing that
-- refused: it asserts NOT_FOUND and CAPTAIN_INSURANCE_OFF there, and reads
-- insurance_disabled only on the refund path. So a regression that put ok back to true
-- and dropped the code would pass every test we have, 1227's included.
--
-- WHAT IS ASSERTED, PER PATH, AND WHY THREE.
--   1. ok is not true - the caller stops being told a settlement happened. This is the
--      assertion a revert to ok = true fails first.
--   2. code = MERCHANT_INSURANCE_OFF - the refusal is nameable, which is the half a
--      caller can act on and the half no other test in the tree reads.
--   3. insurance_disabled is still true - 1227's contract
--      (supabase/tests/1227_two_insurance_switches_test.sql, "captain on / merchant
--      off", reads it with COALESCE((v->>'insurance_disabled')::boolean, false)), so a
--      fix that swapped the flag for a code reads as false there and breaks a test
--      master already holds.
-- Each path also asserts that nothing moved: the refused refund debits no insurance
-- balance and leaves the order paid, and the refused acceptance writes no
-- order_insurance_acceptances row. A refusal that still settles is the defect with a
-- code on it.
--
-- The calls are asserted on their return value, not on their having raised. A raised
-- error is not what 1235 chose, and a file that only proved "it raised" would be green
-- on the defect the migration describes.
--
-- THE ASSERTIONS ARE FORCED ON HERE, NOT INHERITED. plpgsql.check_asserts is a session
-- setting. ci.yml exports PGOPTIONS to turn it on for the suite, and 210 of the 215
-- asserting files rely on that and would silently assert nothing without it. This file
-- sets it itself, so it is not one of them.
--
-- THE PREAMBLE IS SEEDED, NOT ASSUMED. Settlement refuses to run without the three
-- commission rules; ci.yml seeds the same three before the suite, and they are seeded
-- here too so this file cannot pass or fail on whether that step ran. The vendor helper
-- is loaded when it is absent for the same reason: tests.create_supabase_user creates
-- the auth.users rows this fixture needs.
--
-- ON THE BODY BEFORE 1235 THIS FILE IS RED AT ASSERTION 1 IN EACH SECTION: ok is true
-- there, so "ok is not true" is false. That is the point of the file.
--
-- NOT PROVED HERE: that the app throws on the code (the client's _ok() is not in this
-- database), and the five functions 1171 owns - 1171's own file is where those live.

SET plpgsql.check_asserts = on;

-- Loaded by ci.yml before the suite; loaded here when it is absent, so a one-file run
-- on a fresh database is not the one run where this file fails for the wrong reason.
SELECT CASE WHEN to_regprocedure('tests.create_supabase_user(text,text,text,jsonb)') IS NULL
            THEN 'on' ELSE 'off' END AS load_helpers \gset
\if :load_helpers
\ir vendor/supabase_test_helpers_0_0_6.sql
\endif

BEGIN;

-- The three open-ended rates settlement refuses to run without (ci.yml seeds the same
-- three). Guarded by "no active row yet", because commission_rules_one_active_idx makes
-- a second active row for the same key a constraint error.
INSERT INTO public.commission_rules (entity_type, entity_key, rate, currency)
SELECT v.entity_type, v.entity_key, v.rate, 'EGP'
  FROM (VALUES ('account_type', 'merchant', 3),
               ('account_type', 'driver',   7),
               ('account_type', 'provider', 7)) AS v(entity_type, entity_key, rate)
 WHERE NOT EXISTS (
   SELECT 1 FROM public.commission_rules c
    WHERE c.entity_type = v.entity_type AND c.entity_key = v.entity_key AND c.is_active);

DO $$
DECLARE
  ow uuid;   -- owner: passes _is_country_admin_uid and has_permission (651 returns true for him)
  mu uuid;   -- the merchant's own user
  cu uuid;   -- the customer
  du uuid;   -- the captain
  m1 uuid := gen_random_uuid();
  d1 uuid := gen_random_uuid();
  o1 uuid := gen_random_uuid();
  o2 uuid := gen_random_uuid();
  v jsonb; v_a jsonb; v_b jsonb; v_bal numeric;
BEGIN
  ow := tests.create_supabase_user('t1235_owner',    't1235-owner@example.invalid');
  mu := tests.create_supabase_user('t1235_merchant', 't1235-merchant@example.invalid');
  cu := tests.create_supabase_user('t1235_customer', 't1235-customer@example.invalid');
  du := tests.create_supabase_user('t1235_captain',  't1235-captain@example.invalid');

  INSERT INTO public.users (id, email, role, full_name, phone)
  SELECT u.id, u.id::text || '@example.invalid', 'customer', '1235 fixture',
         '+2012' || substr(replace(u.id::text, '-', ''), 1, 8)
    FROM unnest(ARRAY[ow, mu, cu, du]) AS u(id)
  ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = ow;

  INSERT INTO public.merchants (id, owner_user_id, name, status, is_open, delivery_fee, min_order)
    VALUES (m1, mu, '1235 shop', 'active', true, 20, 20);
  INSERT INTO public.drivers (id, user_id, full_name, status, is_verified, is_active,
                              accepts_deliveries, service_types, max_delivery_distance_km, max_weight_kg)
    VALUES (d1, du, '1235 captain', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20);

  -- o1 is the paid order the merchant refund would settle; o2 is the cash order a
  -- shortfall acceptance would accept. Both are real rows, so the refusal below is
  -- measured against a settlement that could otherwise go through - not against a
  -- missing order.
  INSERT INTO public.orders (id, user_id, merchant_id, merchant_name, status, payment_status,
                             payment_method, subtotal, delivery_fee, total_amount)
    VALUES (o1, cu, m1, '1235 shop', 'delivering', 'paid', 'card', 100, 20, 120);
  INSERT INTO public.orders (id, user_id, merchant_id, merchant_name, driver_id, status,
                             payment_status, payment_method, subtotal, delivery_fee, total_amount)
    VALUES (o2, cu, m1, '1235 shop', d1, 'delivering', 'pending', 'cash', 100, 20, 120);
  INSERT INTO public.merchant_insurance_accounts (merchant_id, balance) VALUES (m1, 500)
    ON CONFLICT (merchant_id) DO UPDATE SET balance = 500;

  -- ── arrange: the merchant switch off, through the owner's own RPC ────────
  -- On first, then off, so the value moves whichever way this database starts (1227
  -- notes a fresh one starts it false) and the flip is never the "unchanged" path.
  -- Turning it off over a funded balance needs p_confirm_holdings = true.
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.set_platform_feature('insurance_merchant', true, '1235 arrange: merchant cover on', false);
  ASSERT (v->>'ok')::boolean,
    '1235 arrange: the owner must be able to turn merchant cover on, got ' || v::text;
  v := public.set_platform_feature('insurance_merchant', false, '1235 arrange: merchant cover off', true);
  ASSERT (v->>'ok')::boolean,
    '1235 arrange: the owner must be able to turn merchant cover off, got ' || v::text;
  PERFORM set_config('role', 'none', true);
  ASSERT NOT public._merchant_insurance_enabled(),
    '1235 arrange: the merchant switch must read off, or neither refusal below is being measured';

  -- ── A. public.admin_settle_customer_refund_from_merchant_insurance ───────
  -- Paid order, funded balance, owner as caller: everything 749 requires is in place,
  -- so the switch is the only thing left between this call and a real refund.
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_a := public.admin_settle_customer_refund_from_merchant_insurance(o1, 10, '1235 refusal check');
  PERFORM set_config('role', 'none', true);

  ASSERT (v_a->>'ok')::boolean IS NOT TRUE,
    '1235 A: the merchant refund must not report ok = true while merchant cover is off, got ' || v_a::text;
  ASSERT (v_a->>'code') = 'MERCHANT_INSURANCE_OFF',
    '1235 A: the merchant refund must answer MERCHANT_INSURANCE_OFF while merchant cover is off, got '
      || COALESCE(v_a->>'code', '<no code>') || ' in ' || v_a::text;
  ASSERT COALESCE((v_a->>'insurance_disabled')::boolean, false),
    '1235 A: the merchant refund must keep insurance_disabled = true, which 1227 reads, got ' || v_a::text;

  SELECT balance INTO v_bal FROM public.merchant_insurance_accounts WHERE merchant_id = m1;
  ASSERT v_bal = 500,
    '1235 A: the refused refund must not debit the merchant insurance balance, it is now '
      || COALESCE(v_bal::text, '<no row>');
  ASSERT (SELECT payment_status FROM public.orders WHERE id = o1) = 'paid',
    '1235 A: the refused refund must leave the order paid, it is now '
      || (SELECT payment_status FROM public.orders WHERE id = o1);

  -- ── B. public.merchant_accept_order_shortfall ────────────────────────────
  -- Called as the merchant the order belongs to, on a cash order with a captain, so
  -- the merchant switch is the only thing that can refuse it here.
  PERFORM set_config('request.jwt.claim.sub', mu::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_b := public.merchant_accept_order_shortfall(o2);
  PERFORM set_config('role', 'none', true);

  ASSERT (v_b->>'ok')::boolean IS NOT TRUE,
    '1235 B: accepting a shortfall must not report ok = true while merchant cover is off, got ' || v_b::text;
  ASSERT (v_b->>'code') = 'MERCHANT_INSURANCE_OFF',
    '1235 B: accepting a shortfall must answer MERCHANT_INSURANCE_OFF while merchant cover is off, got '
      || COALESCE(v_b->>'code', '<no code>') || ' in ' || v_b::text;
  ASSERT COALESCE((v_b->>'insurance_disabled')::boolean, false),
    '1235 B: accepting a shortfall must keep insurance_disabled = true, which 1227 reads, got ' || v_b::text;

  ASSERT NOT EXISTS (SELECT 1 FROM public.order_insurance_acceptances WHERE order_id = o2),
    '1235 B: the refused acceptance must write no order_insurance_acceptances row';

  -- The two refusals as they came back, so the CI log carries the evidence and not only
  -- the count of assertions that held.
  RAISE NOTICE '1235 test: refund -> %; shortfall -> %', v_a::text, v_b::text;
  RAISE NOTICE '1235 test: all assertions passed';
END $$;

ROLLBACK;
