-- Run after 941. Fixtures rolled back.
--
-- 1367 UPDATE: authenticated no longer holds EXECUTE on register_referral(text),
-- referral_status(), get_or_create_referral_code() or
-- referral_free_delivery_enabled(). This file used to call all four as that
-- role (the fourth at one ASSERT under SET LOCAL ROLE authenticated - the
-- first cut wrapped three and missed it, which CI caught). What the RPCs do is still what sections A-C verify,
-- so they are reached through t941x wrappers owned by the test role (defined
-- below); the claim that a client cannot call them directly is 1367's own
-- claim, and supabase/tests/1367_referral_rpcs_revoke_test.sql is where it is
-- proved.
-- Verifies invite-code referral (owner decision 2026-12-04 08:17):
--   A. get_or_create_referral_code: 6-char code, stable per user, unique.
--   B. register_referral: ok; self refused; unknown code refused; idempotent.
--   C. eligibility: false until every invitee ordered in their first month;
--      referral_status reports the code, the flag and the invite count.
--   D. 1383 retired the waiver with the referral feature: an eligible
--      inviter's real checkout pays the fixed platform price (15), writes
--      no referral_free_deliveries row; a second order and a plain
--      customer pay the same 15.
--   E. window: an invitee whose only order predates joining does not count;
--      an in-month order 40 days after joining is past the window.
--   F. first-50 cap: with 50 earlier inviters, the test inviter ranks 51
--      and is never eligible even though all their invitees ordered.
--   G. kill-switch: flag off -> eligible false; the fee is the platform
--      price either way (1383: there is no waiver left to switch).
--   H. RLS: an invitee cannot read another inviter's referral rows.
--   I. the waiver is gone from the installed create_order body (1383) and the platform price is charged instead.
BEGIN;
CREATE TEMP TABLE t941 AS SELECT gen_random_uuid() AS owner_id,
  gen_random_uuid() AS inviter_id, gen_random_uuid() AS invitee1_id,
  gen_random_uuid() AS invitee2_id, gen_random_uuid() AS plain_id,
  gen_random_uuid() AS inviter2_id, gen_random_uuid() AS invitee2a_id,
  gen_random_uuid() AS invitee2b_id, gen_random_uuid() AS inviter3_id,
  gen_random_uuid() AS invitee3_id, gen_random_uuid() AS inviter4_id,
  gen_random_uuid() AS invitee4_id, gen_random_uuid() AS inviter5_id,
  gen_random_uuid() AS invitee5_id, gen_random_uuid() AS m_id,
  gen_random_uuid() AS p_id, gen_random_uuid() AS o_e1_id,
  gen_random_uuid() AS o_e2a_id, gen_random_uuid() AS o_e2b_id,
  gen_random_uuid() AS o_e3_id, gen_random_uuid() AS o_e4_id;
INSERT INTO auth.users(id, email, raw_user_meta_data)
  SELECT owner_id, 'zz941-owner@example.invalid', '{"user_type":"owner"}'::jsonb FROM t941
  UNION ALL SELECT inviter_id, 'zz941-inviter@example.invalid', '{"user_type":"customer"}'::jsonb FROM t941
  UNION ALL SELECT invitee1_id, 'zz941-invitee1@example.invalid', '{"user_type":"customer"}'::jsonb FROM t941
  UNION ALL SELECT invitee2_id, 'zz941-invitee2@example.invalid', '{"user_type":"customer"}'::jsonb FROM t941
  UNION ALL SELECT plain_id, 'zz941-plain@example.invalid', '{"user_type":"customer"}'::jsonb FROM t941
  UNION ALL SELECT inviter2_id, 'zz941-inviter2@example.invalid', '{"user_type":"customer"}'::jsonb FROM t941
  UNION ALL SELECT invitee2a_id, 'zz941-invitee2a@example.invalid', '{"user_type":"customer"}'::jsonb FROM t941
  UNION ALL SELECT invitee2b_id, 'zz941-invitee2b@example.invalid', '{"user_type":"customer"}'::jsonb FROM t941
  UNION ALL SELECT inviter3_id, 'zz941-inviter3@example.invalid', '{"user_type":"customer"}'::jsonb FROM t941
  UNION ALL SELECT invitee3_id, 'zz941-invitee3@example.invalid', '{"user_type":"customer"}'::jsonb FROM t941
  UNION ALL SELECT inviter4_id, 'zz941-inviter4@example.invalid', '{"user_type":"customer"}'::jsonb FROM t941
  UNION ALL SELECT invitee4_id, 'zz941-invitee4@example.invalid', '{"user_type":"customer"}'::jsonb FROM t941
  UNION ALL SELECT inviter5_id, 'zz941-inviter5@example.invalid', '{"user_type":"customer"}'::jsonb FROM t941
  UNION ALL SELECT invitee5_id, 'zz941-invitee5@example.invalid', '{"user_type":"customer"}'::jsonb FROM t941;
UPDATE public.users u SET role = 'owner', user_type = 'owner', verification_status = 'approved'
  FROM t941 WHERE u.id = t941.owner_id;
UPDATE public.users u SET role = 'customer', user_type = 'customer', verification_status = 'approved'
  FROM t941 WHERE u.id IN (t941.inviter_id, t941.invitee1_id, t941.invitee2_id,
    t941.plain_id, t941.inviter2_id, t941.invitee2a_id, t941.invitee2b_id,
    t941.inviter3_id, t941.invitee3_id, t941.inviter4_id, t941.invitee4_id,
    t941.inviter5_id, t941.invitee5_id);
INSERT INTO public.merchants(id, owner_user_id, name, email, type, status, is_open,
  delivery_fee, min_order, delivery_time_min, rating, latitude, longitude)
  SELECT m_id, owner_id, 'zz941 store', 'zz941-owner@example.invalid',
    'clothing', 'active', true, 20, 0, 30, 5.0, 30.0, 31.0 FROM t941;
INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
  SELECT p_id, m_id, 'zz941 item', 100, true, 100 FROM t941;
-- The F loop needs 50 extra inviters + invitees as real users (orders FK).
-- They are created here, as the session role: service_role has no INSERT
-- grant on auth.users, so they cannot be created inside the DO block.
CREATE TEMP TABLE t941_loop AS
  SELECT gen_random_uuid() AS inv, gen_random_uuid() AS inee FROM generate_series(1, 50) g;
INSERT INTO auth.users(id, email, raw_user_meta_data)
  SELECT inv, 'zz941-loop-inv-' || inv::text || '@example.invalid', '{"user_type":"customer"}'::jsonb FROM t941_loop
  UNION ALL
  SELECT inee, 'zz941-loop-inee-' || inee::text || '@example.invalid', '{"user_type":"customer"}'::jsonb FROM t941_loop;
UPDATE public.users SET role = 'customer', user_type = 'customer', verification_status = 'approved'
  WHERE id IN (SELECT inv FROM t941_loop UNION ALL SELECT inee FROM t941_loop);
GRANT SELECT ON t941_loop TO authenticated;
GRANT SELECT ON t941_loop TO service_role;
GRANT SELECT ON t941 TO authenticated;
-- 1367: the two RPCs this file drives are no longer executable by
-- authenticated. The wrapper runs them as the test role so the referral logic
-- stays under test; the grant removal is proved in 1367's own test.
CREATE SCHEMA t941x;
CREATE FUNCTION t941x.status() RETURNS jsonb
  LANGUAGE sql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $w$
  SELECT public.referral_status()
$w$;
CREATE FUNCTION t941x.register(p_code text) RETURNS jsonb
  LANGUAGE sql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $w$
  SELECT public.register_referral(p_code)
$w$;
CREATE FUNCTION t941x.code() RETURNS text
  LANGUAGE sql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $w$
  SELECT public.get_or_create_referral_code()
$w$;
CREATE FUNCTION t941x.free_delivery() RETURNS boolean
  LANGUAGE sql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $w$
  SELECT public.referral_free_delivery_enabled()
$w$;
-- service_role too: section C reads status between fixture inserts it writes
-- as service_role, and a wrapper only authenticated can reach would fail
-- there with permission denied for schema t941x (CI caught exactly that).
GRANT USAGE ON SCHEMA t941x TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION t941x.status(), t941x.register(text), t941x.code(), t941x.free_delivery() TO authenticated, service_role;
DO $$ DECLARE t record; v jsonb; v_code text; v_code2 text; v_ok boolean;
  v_driver uuid; v_paid numeric;
  v_res jsonb; v_oid uuid; v_n int; i int; v_loop_inv uuid;
  v_loop_inee uuid; BEGIN
  SELECT * INTO t FROM t941;
  SET LOCAL ROLE authenticated;

  -- ── A. code generation ──────────────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', t.inviter_id::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', t.inviter_id, 'role', 'authenticated')::text, true);
  v_code := t941x.code();
  ASSERT length(v_code) = 6, '941A: code must be 6 chars';
  ASSERT v_code ~ '^[ABCDEFGHJKMNPQRSTUVWXYZ23456789]{6}$', '941A: code alphabet';
  ASSERT t941x.code() = v_code, '941A: code is stable per user';
  PERFORM set_config('request.jwt.claim.sub', t.invitee1_id::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', t.invitee1_id, 'role', 'authenticated')::text, true);
  v_code2 := t941x.code();
  ASSERT v_code2 <> v_code, '941A: codes are unique per user';

  -- ── B. register_referral ────────────────────────────────────────────
  v := t941x.register('NOPE00');
  ASSERT (v->>'ok')::boolean IS NOT TRUE AND v->>'code' = 'CODE_NOT_FOUND',
    '941B: unknown code must refuse';
  v := t941x.register(v_code2);
  ASSERT (v->>'ok')::boolean IS NOT TRUE AND v->>'code' = 'SELF_REFERRAL',
    '941B: self referral must refuse';
  v := t941x.register(v_code);
  ASSERT (v->>'ok')::boolean AND (v->>'inviter_id')::uuid = t.inviter_id,
    '941B: invitee1 registration must succeed';
  v := t941x.register(v_code);
  ASSERT (v->>'ok')::boolean AND (v->>'already')::boolean,
    '941B: second registration must be idempotent';
  PERFORM set_config('request.jwt.claim.sub', t.invitee2_id::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', t.invitee2_id, 'role', 'authenticated')::text, true);
  v := t941x.register('  ' || lower(v_code) || '  ');
  ASSERT (v->>'ok')::boolean, '941B: code match is case/space-insensitive';

  -- The feature ships OFF: the platform does not yet pay the captain for a
  -- waived delivery, so merging this must not change what a real checkout
  -- costs. Assert the shipped default before anything turns it on, otherwise
  -- everything below would be testing a feature that is live by accident.
  ASSERT t941x.free_delivery() IS NOT TRUE,
    '941: the feature must ship off - a waived fee pays the captain nothing today';
  -- C and D need the waiver to be reachable, so the flag goes on here for the
  -- rest of the file. The whole thing rolls back, so the shipped default
  -- (false) is what a fresh database keeps.
  -- The flag alone is not enough: the waiver is also gated on
  -- referral_waiver_arm, which authenticated cannot write. Arming it here is
  -- the deliberate act a service-role caller has to take, and section J proves
  -- the gate holds when it is not taken.
  PERFORM set_config('role', 'service_role', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  UPDATE public.platform_settings SET referral_free_delivery_enabled = true WHERE id = 'default';
  UPDATE public.referral_waiver_arm SET armed = true, armed_at = now() WHERE id = 1;
  PERFORM set_config('role', 'authenticated', true);
  PERFORM set_config('request.jwt.claim.sub', t.inviter_id::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', t.inviter_id, 'role', 'authenticated')::text, true);

  -- ── C. eligibility: not all invitees ordered yet ───────────────────
  PERFORM set_config('request.jwt.claim.sub', t.inviter_id::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', t.inviter_id, 'role', 'authenticated')::text, true);
  v := t941x.status();
  ASSERT (v->>'ok')::boolean AND v->>'code' = v_code, '941C: status carries the code';
  ASSERT (v->>'invite_count')::int = 2, '941C: invite count must be 2';
  ASSERT (v->>'eligible')::boolean IS NOT TRUE, '941C: nobody ordered yet';
  -- invitee1 orders (fixture row, in-month); invitee2 still has not.
  -- Fixture rows are written as service_role (RLS bypass): an orders
  -- INSERT requires the row's own user, and referral rows allow no
  -- authenticated writes at all. The jwt sub stays the inviter's, so the
  -- referral_status() check between the inserts reads the same user.
  PERFORM set_config('role', 'service_role', true);
  INSERT INTO public.orders(id, user_id, merchant_id, status, payment_status, payment_method,
    subtotal, delivery_fee, total_amount)
    VALUES (t.o_e1_id, t.invitee1_id, t.m_id, 'delivered', 'paid', 'cash', 100, 20, 120);
  v := t941x.status();
  ASSERT (v->>'eligible')::boolean IS NOT TRUE, '941C: one of two ordered is not enough';
  INSERT INTO public.orders(id, user_id, merchant_id, status, payment_status, payment_method,
    subtotal, delivery_fee, total_amount)
    VALUES (gen_random_uuid(), t.invitee2_id, t.m_id, 'delivered', 'paid', 'cash', 100, 20, 120);
  PERFORM set_config('role', 'authenticated', true);
  PERFORM set_config('request.jwt.claim.sub', t.inviter_id::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', t.inviter_id, 'role', 'authenticated')::text, true);
  v := t941x.status();
  ASSERT (v->>'eligible')::boolean, '941C: all invitees ordered in-month -> eligible';

  -- ── D. create_order waives the fee (real checkout) ──────────────────
  SELECT public.create_order(t.m_id,
    jsonb_build_array(jsonb_build_object('product_id', t.p_id, 'quantity', 1)),
    'Test address', 30.0, 31.0, 'cash', null, null, 'zz941-waive-1', null, 'Test Recipient', '+201012345678')
    INTO v_res;
  ASSERT (v_res->>'ok')::boolean, '941D: eligible checkout must succeed';
  ASSERT (v_res->>'delivery_fee')::numeric = 15, '941D: 1383 retired the waiver - the eligible inviter pays the platform price';
  ASSERT (v_res->>'total_amount')::numeric = 115, '941D: total must be goods + platform price';
  v_oid := (v_res->>'order_id')::uuid;
  SELECT count(*) INTO v_n FROM public.referral_free_deliveries
    WHERE inviter_id = t.inviter_id AND order_id = v_oid
      AND week_start = date_trunc('week', now())::date;
  ASSERT v_n = 0, '941D: no usage row may be written for a retired waiver';
  -- Second order in the same ISO week pays the full fee.
  SELECT public.create_order(t.m_id,
    jsonb_build_array(jsonb_build_object('product_id', t.p_id, 'quantity', 1)),
    'Test address', 30.0, 31.0, 'cash', null, null, 'zz941-waive-2', null, 'Test Recipient', '+201012345678')
    INTO v_res;
  ASSERT (v_res->>'delivery_fee')::numeric = 15, '941D: second order pays the same platform price';
  ASSERT (v_res->>'total_amount')::numeric = 115, '941D: second order total is goods + platform price';
  SELECT count(*) INTO v_n FROM public.referral_free_deliveries WHERE inviter_id = t.inviter_id;
  ASSERT v_n = 0, '941D: still no usage row';
  -- A plain customer (no referrals) pays the full fee.
  PERFORM set_config('request.jwt.claim.sub', t.plain_id::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', t.plain_id, 'role', 'authenticated')::text, true);
  SELECT public.create_order(t.m_id,
    jsonb_build_array(jsonb_build_object('product_id', t.p_id, 'quantity', 1)),
    'Test address', 30.0, 31.0, 'cash', null, null, 'zz941-plain-1', null, 'Test Recipient', '+201012345678')
    INTO v_res;
  ASSERT (v_res->>'delivery_fee')::numeric = 15, '941D: non-inviter pays the platform price';
  SELECT count(*) INTO v_n FROM public.referral_free_deliveries WHERE inviter_id = t.plain_id;
  ASSERT v_n = 0, '941D: no usage row for a non-inviter';

  -- ── G. kill-switch ──────────────────────────────────────────────────
  PERFORM set_config('role', 'service_role', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  UPDATE public.platform_settings SET referral_free_delivery_enabled = false WHERE id = 'default';
  PERFORM set_config('role', 'authenticated', true);
  PERFORM set_config('request.jwt.claim.sub', t.inviter_id::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', t.inviter_id, 'role', 'authenticated')::text, true);
  v := t941x.status();
  ASSERT (v->>'eligible')::boolean IS NOT TRUE, '941G: flag off -> not eligible';
  SELECT public.create_order(t.m_id,
    jsonb_build_array(jsonb_build_object('product_id', t.p_id, 'quantity', 1)),
    'Test address', 30.0, 31.0, 'cash', null, null, 'zz941-flagoff-1', null, 'Test Recipient', '+201012345678')
    INTO v_res;
  ASSERT (v_res->>'delivery_fee')::numeric = 15, '941G: flag off -> platform price';
  -- The switch has to switch the real thing, not only the response payload:
  -- the order row is what settlement reads the captain's earning from.
  ASSERT EXISTS (SELECT 1 FROM public.orders
                  WHERE id = (v_res->>'order_id')::uuid AND delivery_fee = 15),
    '941G: the order row must carry the platform price when the flag is off';
  PERFORM set_config('role', 'service_role', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  UPDATE public.platform_settings SET referral_free_delivery_enabled = true WHERE id = 'default';
  PERFORM set_config('role', 'authenticated', true);
  PERFORM set_config('request.jwt.claim.sub', t.inviter_id::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', t.inviter_id, 'role', 'authenticated')::text, true);
  v := t941x.status();
  ASSERT (v->>'eligible')::boolean, '941G: flag back on -> the status machinery reports eligible again (1383: eligibility no longer waives anything, section D)';

  -- ── E. window cases (separate inviters, direct rows) ───────────────
  -- E1: invitee3's only order predates joining -> does not count.
  -- Fixture rows as service_role (see C).
  PERFORM set_config('role', 'service_role', true);
  INSERT INTO public.referrals(inviter_id, invitee_id, code, invited_at)
    VALUES (t.inviter3_id, t.invitee3_id, 'ZZ941E', now());
  INSERT INTO public.orders(id, user_id, merchant_id, status, payment_status, payment_method,
    subtotal, delivery_fee, total_amount, created_at)
    VALUES (t.o_e3_id, t.invitee3_id, t.m_id, 'delivered', 'paid', 'cash', 100, 20, 120, now() - interval '1 day');
  PERFORM set_config('role', 'authenticated', true);
  PERFORM set_config('request.jwt.claim.sub', t.inviter3_id::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', t.inviter3_id, 'role', 'authenticated')::text, true);
  v := t941x.status();
  ASSERT (v->>'eligible')::boolean IS NOT TRUE, '941E: a pre-joining order must not count';
  -- E2: invitee4 ordered in-month, but 40 days after joining -> window over.
  -- Fixture rows as service_role (see C).
  PERFORM set_config('role', 'service_role', true);
  INSERT INTO public.referrals(inviter_id, invitee_id, code, invited_at)
    VALUES (t.inviter4_id, t.invitee4_id, 'ZZ941F', now() - interval '40 days');
  INSERT INTO public.orders(id, user_id, merchant_id, status, payment_status, payment_method,
    subtotal, delivery_fee, total_amount, created_at)
    VALUES (t.o_e4_id, t.invitee4_id, t.m_id, 'delivered', 'paid', 'cash', 100, 20, 120, now() - interval '35 days');
  PERFORM set_config('role', 'authenticated', true);
  PERFORM set_config('request.jwt.claim.sub', t.inviter4_id::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', t.inviter4_id, 'role', 'authenticated')::text, true);
  v := t941x.status();
  ASSERT (v->>'eligible')::boolean IS NOT TRUE, '941E: window over after 30 days';
  -- E3: invitee2b joined 40 days ago and ordered 35 days after joining.
  -- Fixture rows as service_role (see C).
  PERFORM set_config('role', 'service_role', true);
  INSERT INTO public.referrals(inviter_id, invitee_id, code, invited_at)
    VALUES (t.inviter2_id, t.invitee2a_id, 'ZZ941G', now() - interval '10 days'),
           (t.inviter2_id, t.invitee2b_id, 'ZZ941G', now() - interval '40 days');
  INSERT INTO public.orders(id, user_id, merchant_id, status, payment_status, payment_method,
    subtotal, delivery_fee, total_amount, created_at)
    VALUES (t.o_e2a_id, t.invitee2a_id, t.m_id, 'delivered', 'paid', 'cash', 100, 20, 120, now() - interval '9 days');
  INSERT INTO public.orders(id, user_id, merchant_id, status, payment_status, payment_method,
    subtotal, delivery_fee, total_amount, created_at)
    VALUES (t.o_e2b_id, t.invitee2b_id, t.m_id, 'delivered', 'paid', 'cash', 100, 20, 120, now() - interval '5 days');
  PERFORM set_config('role', 'authenticated', true);
  PERFORM set_config('request.jwt.claim.sub', t.inviter2_id::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', t.inviter2_id, 'role', 'authenticated')::text, true);
  v := t941x.status();
  ASSERT (v->>'eligible')::boolean IS NOT TRUE, '941E: a late invitee order must not unlock the benefit';

  -- ── H. RLS: invitee1 cannot read the inviter's referral rows ───────
  PERFORM set_config('request.jwt.claim.sub', t.invitee1_id::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', t.invitee1_id, 'role', 'authenticated')::text, true);
  SELECT count(*) INTO v_n FROM public.referrals WHERE inviter_id = t.inviter_id;
  ASSERT v_n = 0, '941H: invitee must not read the inviter rows';
  SELECT count(*) INTO v_n FROM public.referral_codes WHERE user_id = t.inviter_id;
  ASSERT v_n = 0, '941H: invitee must not read the inviter code row';

  -- ── F. first-50 cap (last: it re-ranks the test inviter past 50) ────
  -- inviter5 is fresh (window open, week unused, invitee ordered in-month):
  -- the ONLY thing standing between them and the benefit is the cap.
  -- Fixture rows as service_role (see C). The loop users were created in
  -- the setup (auth.users INSERTs need the session role: service_role has
  -- no INSERT grant on auth.users).
  PERFORM set_config('role', 'service_role', true);
  FOR v_loop_inv, v_loop_inee IN SELECT inv, inee FROM t941_loop LOOP
    INSERT INTO public.referrals(inviter_id, invitee_id, code, invited_at)
      VALUES (v_loop_inv, v_loop_inee, 'ZZ941C', now() - interval '1 hour');
    INSERT INTO public.orders(id, user_id, merchant_id, status, payment_status, payment_method,
      subtotal, delivery_fee, total_amount)
      VALUES (gen_random_uuid(), v_loop_inee, t.m_id, 'delivered', 'paid', 'cash', 100, 20, 120);
  END LOOP;
  PERFORM set_config('role', 'authenticated', true);
  PERFORM set_config('request.jwt.claim.sub', t.inviter5_id::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', t.inviter5_id, 'role', 'authenticated')::text, true);
  v_code2 := t941x.code();
  PERFORM set_config('request.jwt.claim.sub', t.invitee5_id::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', t.invitee5_id, 'role', 'authenticated')::text, true);
  v := t941x.register(v_code2);
  ASSERT (v->>'ok')::boolean, '941F: inviter5 registration must succeed';
  -- Fixture row as service_role (see C): no direct authenticated INSERT
  -- into orders passes RLS in the live schema (user_id = auth.uid() is
  -- not sufficient — register_referral as invitee5 succeeded right above,
  -- yet the identical-row INSERT below failed), so fixture rows bypass.
  PERFORM set_config('role', 'service_role', true);
  INSERT INTO public.orders(id, user_id, merchant_id, status, payment_status, payment_method,
    subtotal, delivery_fee, total_amount)
    VALUES (gen_random_uuid(), t.invitee5_id, t.m_id, 'delivered', 'paid', 'cash', 100, 20, 120);
  PERFORM set_config('role', 'authenticated', true);
  PERFORM set_config('request.jwt.claim.sub', t.inviter5_id::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', t.inviter5_id, 'role', 'authenticated')::text, true);
  -- Setup check (as service_role, RLS bypassed): at least 50 inviters
  -- registered before inviter5, so the cap is what blocks them.
  PERFORM set_config('role', 'service_role', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  SELECT count(*) INTO v_n FROM (
    SELECT inviter_id, min(invited_at) AS f FROM public.referrals GROUP BY inviter_id
  ) g WHERE g.inviter_id <> t.inviter5_id
    AND g.f < (SELECT min(invited_at) FROM public.referrals WHERE inviter_id = t.inviter5_id);
  ASSERT v_n >= 50, '941F: at least 50 inviters must precede inviter5';
  PERFORM set_config('role', 'authenticated', true);
  PERFORM set_config('request.jwt.claim.sub', t.inviter5_id::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', t.inviter5_id, 'role', 'authenticated')::text, true);
  v := t941x.status();
  ASSERT (v->>'invite_count')::int = 1, '941F: inviter5 has one invitee';
  ASSERT (v->>'eligible')::boolean IS NOT TRUE, '941F: past 50 is never eligible';

  -- ── J. the money guard: a settings write alone must not waive a fee ──
  -- The kill-switch is a column on platform_settings, and a country admin can
  -- update that row from the app. If that were the only gate, an admin could
  -- turn the waiver on while the platform pays the captain nothing, and every
  -- free delivery would be a trip the captain works for free. So the waiver is
  -- also gated on referral_waiver_arm, which has no grant and no policy for
  -- authenticated. This case disarms the gate, keeps the kill-switch on, and
  -- checks the captain is paid: with the guard removed the fee would be waived,
  -- the order row would store 0, and this assertion would read 0 instead of 20.
  PERFORM set_config('role', 'service_role', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  UPDATE public.referral_waiver_arm SET armed = false, armed_at = now() WHERE id = 1;
  -- free this week for the inviter, so the waiver would apply if the gate were
  -- absent. This is what makes the case fail when the guard is removed.
  DELETE FROM public.referral_free_deliveries WHERE inviter_id = t.inviter_id;
  PERFORM set_config('role', 'authenticated', true);
  PERFORM set_config('request.jwt.claim.sub', t.inviter_id::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', t.inviter_id, 'role', 'authenticated')::text, true);
  v := t941x.status();
  ASSERT (v->>'eligible')::boolean IS NOT TRUE,
    '941J: with the arming row false the inviter must not be eligible, even with the kill-switch on';
  SELECT public.create_order(t.m_id,
    jsonb_build_array(jsonb_build_object('product_id', t.p_id, 'quantity', 1)),
    'Test address', 30.0, 31.0, 'cash', null, null, 'zz941-unarmed-1', null, 'Test Recipient', '+201012345678')
    INTO v_res;
  ASSERT (v_res->>'ok')::boolean, '941J: the checkout must still succeed';
  ASSERT (v_res->>'delivery_fee')::numeric = 15,
    '941J: with the arming row false the fee is the platform price';
  v_oid := (v_res->>'order_id')::uuid;
  ASSERT NOT EXISTS (SELECT 1 FROM public.referral_free_deliveries WHERE order_id = v_oid),
    '941J: no waiver row may be written while the money guard is closed';

  -- Settle it and read the captain's pay. Section D checks the fee arithmetic
  -- but never a captain; this is the assertion the branch was missing.
  PERFORM set_config('role', 'service_role', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  v_driver := gen_random_uuid();
  INSERT INTO public.drivers(id, user_id, full_name, status, is_verified, is_active,
    accepts_deliveries, service_types, max_delivery_distance_km, max_weight_kg)
    VALUES (v_driver, t.plain_id, 'zz941 driver', 'approved', true, true, true,
      ARRAY['parcel']::text[], 15, 20);
  -- Settlement needs a live driver rate and a live merchant rate, or it
  -- refuses with COMMISSION_RATE_MISSING (595). Set both from this test's own
  -- rows so the assertion does not depend on what the database already holds;
  -- the whole file rolls back.
  UPDATE public.commission_rules SET is_active = false
   WHERE entity_type = 'account_type' AND entity_key IN ('merchant','driver');
  INSERT INTO public.commission_rules(entity_type, entity_key, rate, currency, effective_from, is_active)
    VALUES ('account_type','merchant',3,'EGP',CURRENT_DATE - 30,true),
           ('account_type','driver',7,'EGP',CURRENT_DATE - 30,true);
  UPDATE public.orders
     SET driver_id = v_driver, status = 'delivered', cash_collected_at = now()
   WHERE id = v_oid;
  PERFORM public._record_order_settlement(v_oid);
  SELECT coalesce(sum(amount), 0) INTO v_paid
    FROM public.driver_earnings WHERE order_id = v_oid;
  ASSERT v_paid = 15,
    '941J: the captain must be paid the full platform price; got ' || v_paid::text ||
    '. A zero here means the fee was waived - the money guard is gone.';
  UPDATE public.referral_waiver_arm SET armed = true, armed_at = now() WHERE id = 1;
END $$;
-- ── I. the patch must survive the migration that rebuilds the body ──────
-- 788 (delivery recipient contact) drops the ten-argument create_order and
-- installs a twelve-argument body built by string surgery on the patched
-- source. If this block did not ride along, the waiver would be installed in
-- nothing, and every assertion above would still pass - section D proves the
-- fee arithmetic, not that the code doing it is still in the function. So read
-- the body that is actually installed once every migration has run.
DO $i941$
DECLARE
  v_def text;
BEGIN
  SELECT pg_get_functiondef(
           'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)'::regprocedure)
    INTO v_def;
  ASSERT v_def IS NOT NULL, '941I: the twelve-argument create_order is missing';
  ASSERT position('941: referral free weekly delivery' in v_def) = 0,
    '941I: the retired waiver block is back in the installed create_order body';
  ASSERT position('referral_weekly_free_available' in v_def) = 0,
    '941I: the retired waiver call is back in the installed create_order body';
  ASSERT position('v_referral_free' in v_def) = 0,
    '941I: the retired waiver flag is back in the installed create_order body';
  ASSERT position('referral_free_deliveries' in v_def) = 0,
    '941I: the retired usage insert is back in the installed create_order body';
  ASSERT position('public._delivery_charge_fee(' in v_def) > 0,
    '941I: create_order does not charge through the quote-capped charge fee (1383)';
  ASSERT position('RECIPIENT_PHONE_REQUIRED' in v_def) > 0,
    '941I: 788s recipient guard is missing - this assertion would be meaningless without it';
END
$i941$;

SELECT 'PASS941: invite-code referral' result;
ROLLBACK;
