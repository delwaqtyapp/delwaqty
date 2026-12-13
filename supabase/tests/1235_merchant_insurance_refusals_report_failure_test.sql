-- 1235: the two merchant-side insurance refusals report failure.
--
-- Run after migration 1235. Fixtures rolled back.
--
-- 1235 rewrites one line in each of two functions, turning
--   RETURN jsonb_build_object('ok', true,  'insurance_disabled', true)
-- into
--   RETURN jsonb_build_object('ok', false, 'insurance_disabled', true, 'code', 'MERCHANT_INSURANCE_OFF')
-- in public.admin_settle_customer_refund_from_merchant_insurance and in
-- public.merchant_accept_order_shortfall.
--
-- Its own postcheck reads the two bodies out of pg_proc and asserts the text changed. That is a
-- check on a string, not on an answer: a body can carry the code and still answer ok = true from
-- a different branch, and a rewrite that replaced the wrong line is invisible to a presence
-- check. Nothing before this file calls either function with the merchant switch off and reads
-- what comes back - which is the state the migration exists to change, because a caller that
-- reads ok was being told a settlement had happened.
--
-- Three assertions per function, and the third is what makes the first two mean something: the
-- refusal is proved to be the switch and not the missing order, by turning the merchant switch
-- back on and watching the same call reach the order lookup and answer NOT_FOUND. 1227's suite
-- proves that shape for the captain switch on merchant_accept_order_shortfall; the merchant half
-- is never set on either function there, so this is the case that has no test anywhere.
--
-- insurance_disabled is asserted as well as the code, because 1227's suite holds a contract on
-- it (COALESCE((v->>'insurance_disabled')::boolean, false) in the "captain on / merchant off"
-- case). A refusal that carried only a code would fail that test, so this file would be proving
-- a contract that breaks a landed one.
--
-- ok is asserted present and false, not merely "not true": a body that dropped the key would
-- satisfy every "not true" reading and still leave a caller unable to tell the answer from a
-- settlement.

BEGIN;

DO $$
DECLARE
  ow uuid := gen_random_uuid();   -- owner, who flips the switches
  u2 uuid := gen_random_uuid();   -- the shop owner's user, the caller of both refusals
  m2 uuid := gen_random_uuid();   -- their shop, which the shortfall function looks up by owner
  v jsonb;
  v_flag boolean;
BEGIN
  INSERT INTO auth.users(id,email)
    SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[ow,u2]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid', 'customer', '1235 fixture',
           '+2010931'||lpad((row_number() over ())::text,5,'0')
      FROM unnest(ARRAY[ow,u2]) x ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role='owner' WHERE id=ow;
  -- merchant_accept_order_shortfall resolves the caller's shop before it reads either switch, and
  -- answers NOT_A_MERCHANT without one: the refusal this file is about is only reachable from a
  -- merchant, so the fixture has to be one.
  INSERT INTO public.merchants(id, owner_user_id, name) VALUES (m2, u2, '1235 fixture shop');

  -- ── the switch state both refusals read: merchant OFF, captain ON ───────
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.set_platform_feature('insurance_captain', true, '1235: captain cover on', false);
  ASSERT (v->>'ok')::boolean, '1235 precondition: the captain switch must go on, got '||v::text;
  v := public.set_platform_feature('insurance_merchant', false, '1235: merchant cover off', true);
  ASSERT (v->>'ok')::boolean, '1235 precondition: the merchant switch must go off, got '||v::text;
  PERFORM set_config('role','none',true);
  SELECT enabled INTO v_flag FROM public.platform_features WHERE key='insurance_merchant';
  ASSERT v_flag IS FALSE, '1235 precondition: the merchant switch must be off for the next assertions';
  SELECT enabled INTO v_flag FROM public.platform_features WHERE key='insurance_captain';
  ASSERT v_flag IS TRUE, '1235 precondition: the captain switch must be on, or a captain refusal would answer first';

  -- ── 1. the merchant refund, refused by the merchant switch ──────────────
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.admin_settle_customer_refund_from_merchant_insurance(gen_random_uuid(), 10, '1235 case 1');
  ASSERT v ? 'ok' AND v->>'ok' = 'false',
    '1235: the merchant refund must answer ok = false while the merchant switch is off, got '||v::text;
  ASSERT (v->>'code') = 'MERCHANT_INSURANCE_OFF',
    '1235: the merchant refund must answer MERCHANT_INSURANCE_OFF, got '||v::text;
  ASSERT COALESCE((v->>'insurance_disabled')::boolean, false),
    '1235: the merchant refund must keep insurance_disabled = true, which 1227''s suite holds, got '||v::text;

  -- ── 2. the shortfall acceptance, refused by the merchant switch ─────────
  PERFORM set_config('request.jwt.claim.sub', u2::text, true);
  v := public.merchant_accept_order_shortfall(gen_random_uuid());
  ASSERT v ? 'ok' AND v->>'ok' = 'false',
    '1235: accepting a shortfall must answer ok = false while the merchant switch is off, got '||v::text;
  ASSERT (v->>'code') = 'MERCHANT_INSURANCE_OFF',
    '1235: accepting a shortfall must answer MERCHANT_INSURANCE_OFF, got '||v::text;
  ASSERT COALESCE((v->>'insurance_disabled')::boolean, false),
    '1235: accepting a shortfall must keep insurance_disabled = true, got '||v::text;

  -- ── 3. the guard is the switch, not the missing order ───────────────────
  -- With the merchant switch back on, the same two calls must get past the
  -- switch and stop at the order lookup. Without this, a refusal could be the
  -- missing row answering under a different name.
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  v := public.set_platform_feature('insurance_merchant', true, '1235: merchant cover back on', false);
  ASSERT (v->>'ok')::boolean, '1235: the merchant switch must come back on, got '||v::text;

  v := public.admin_settle_customer_refund_from_merchant_insurance(gen_random_uuid(), 10, '1235 case 3');
  ASSERT (v->>'code') = 'NOT_FOUND',
    '1235: with the merchant switch on the refund must pass the switch and stop at the order, got '||v::text;
  PERFORM set_config('request.jwt.claim.sub', u2::text, true);
  v := public.merchant_accept_order_shortfall(gen_random_uuid());
  ASSERT (v->>'code') = 'NOT_FOUND',
    '1235: with the merchant switch on the shortfall call must pass the switch and stop at the order, got '||v::text;

  PERFORM set_config('role','none',true);
  RAISE NOTICE '1235 test: both merchant refusals answer ok = false with MERCHANT_INSURANCE_OFF, and both reach the order when the switch is on';
END $$;

ROLLBACK;
